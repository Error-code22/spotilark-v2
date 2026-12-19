/// Streams a release asset to disk and verifies its size and SHA-256 digest.
library;

import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'github_release_client.dart';
import 'update_models.dart';

class DownloadedUpdate {
  const DownloadedUpdate({
    required this.filePath,
    required this.bytes,
    required this.sha256,
  });

  final String filePath;
  final int bytes;
  final String sha256;
}

class ReleaseDownloader {
  ReleaseDownloader({
    required this.client,
    String token = '',
    this.timeout = const Duration(seconds: 30),
    this.chunkTimeout = const Duration(seconds: 45),
  }) : _token = token.trim();

  final http.Client client;
  final String _token;
  final Duration timeout;
  final Duration chunkTimeout;

  static const int _progressStep = 256 * 1024;

  /// Downloads [asset] into [targetDir] and verifies it before returning.
  ///
  /// A private-repository token switches the request to the GitHub API asset
  /// URL with `Accept: application/octet-stream`; without a token the public
  /// `browser_download_url` is fetched.
  Future<DownloadedUpdate> download({
    required AppRelease release,
    required ReleaseAsset asset,
    required Directory targetDir,
    void Function(int received, int? total)? onProgress,
  }) async {
    final useApi = _token.isNotEmpty && asset.apiUrl.isNotEmpty;
    final uri = Uri.parse(useApi ? asset.apiUrl : asset.browserDownloadUrl);
    final request = http.Request('GET', uri)
      ..headers.addAll(
        githubHeaders(accept: 'application/octet-stream', token: useApi ? _token : ''),
      );

    final http.StreamedResponse response;
    try {
      response = await client.send(request).timeout(timeout);
    } on TimeoutException catch (error) {
      throw UpdateException(
        'GitHub took too long to start the download. Try again.',
        error,
      );
    } on SocketException catch (error) {
      throw UpdateException(
        'Could not reach GitHub to download the update. Check your connection.',
        error,
      );
    } on http.ClientException catch (error) {
      throw UpdateException(
        'Could not reach GitHub to download the update. Check your connection.',
        error,
      );
    } catch (error) {
      throw UpdateException(
        'Could not reach GitHub to download the update. Check your connection.',
        error,
      );
    }

    if (response.statusCode != 200) {
      throw UpdateException(
        'Download failed with HTTP ${response.statusCode} for ${asset.name}.',
      );
    }

    final headerLength = response.contentLength;
    final total = headerLength != null && headerLength > 0
        ? headerLength
        : (asset.size > 0 ? asset.size : null);
    final expectedDigest = asset.sha256;

    await targetDir.create(recursive: true);
    final target = File(p.join(targetDir.path, _safeFileName(asset.name)));
    final part = File('${target.path}.part');

    IOSink? sink;
    final digestCollector = _DigestCollector();
    final hasher = sha256.startChunkedConversion(digestCollector);
    var received = 0;
    var lastReported = 0;

    try {
      if (await part.exists()) await part.delete();
      sink = part.openWrite();

      await for (final chunk in response.stream.timeout(chunkTimeout)) {
        sink.add(chunk);
        hasher.add(chunk);
        received += chunk.length;
        if (received - lastReported >= _progressStep) {
          lastReported = received;
          onProgress?.call(received, total);
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      hasher.close();

      final digest = digestCollector.value;
      if (digest == null) {
        throw const UpdateException('The update download was empty.');
      }
      if (asset.size > 0 && received != asset.size) {
        throw UpdateException(
          'The update download was incomplete ($received of ${asset.size} bytes).',
        );
      }
      if (expectedDigest != null &&
          expectedDigest.isNotEmpty &&
          digest.toString() != expectedDigest) {
        throw const UpdateException(
          'The downloaded update failed its SHA-256 check and was removed.',
        );
      }

      if (await target.exists()) await target.delete();
      await part.rename(target.path);
      onProgress?.call(received, total ?? received);
      return DownloadedUpdate(
        filePath: target.path,
        bytes: received,
        sha256: digest.toString(),
      );
    } on UpdateException {
      await _cleanup(sink, part);
      rethrow;
    } on TimeoutException catch (error) {
      await _cleanup(sink, part);
      throw UpdateException(
        'The update download timed out. Check your connection and try again.',
        error,
      );
    } on SocketException catch (error) {
      await _cleanup(sink, part);
      throw UpdateException(
        'The update download was interrupted. Check your connection and try again.',
        error,
      );
    } on http.ClientException catch (error) {
      await _cleanup(sink, part);
      throw UpdateException(
        'The update download was interrupted. Check your connection and try again.',
        error,
      );
    } catch (error) {
      await _cleanup(sink, part);
      throw UpdateException('Could not save the update download.', error);
    }
  }

  Future<void> _cleanup(IOSink? sink, File part) async {
    try {
      await sink?.close();
    } catch (_) {
      // Best effort; the download already failed.
    }
    try {
      if (await part.exists()) await part.delete();
    } catch (_) {
      // Leave the .part file for cleanup on the next attempt.
    }
  }

  String _safeFileName(String raw) {
    final base = p.basename(raw).replaceAll(RegExp(r'[^A-Za-z0-9._+-]'), '_');
    return base.isEmpty || base == '.' || base == '..' ? 'update.bin' : base;
  }
}

class _DigestCollector implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}
