/// Downloads the desktop `yt-dlp` binary from its official GitHub release.
///
/// The installer seeds a copy, but yt-dlp ages fast: YouTube changes its
/// player every few weeks and an old binary simply stops extracting. So the
/// app must be able to fetch a fresh one by itself, without a reinstall.
///
/// Only one file is fetched — `yt-dlp.exe` on Windows is a self-contained
/// PyInstaller bundle, so there is no Python and no ffmpeg to install. The
/// SHA-256 is checked against the `SHA2-256SUMS` asset published in the same
/// release before anything is written into the tools folder.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// A download that did not produce a verified binary.
class YtDlpDownloadException implements Exception {
  const YtDlpDownloadException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => cause == null
      ? 'YtDlpDownloadException: $message'
      : 'YtDlpDownloadException: $message ($cause)';
}

/// A verified binary that landed on disk.
class YtDlpDownload {
  const YtDlpDownload({
    required this.path,
    required this.bytes,
    required this.sha256,
  });

  /// Absolute path of the installed executable.
  final String path;

  final int bytes;

  /// Lower-case hex digest that was verified against the release checksums.
  final String sha256;
}

/// Fetches and verifies `yt-dlp` for this platform.
class YtDlpDownloader {
  YtDlpDownloader({
    required this.client,
    String? operatingSystem,
    this.releaseBaseUrl = defaultReleaseBaseUrl,
    this.timeout = const Duration(minutes: 3),
  }) : _operatingSystem = operatingSystem ?? Platform.operatingSystem;

  /// The `latest` tag: GitHub redirects it to the newest release.
  static const defaultReleaseBaseUrl =
      'https://github.com/yt-dlp/yt-dlp/releases/latest/download';

  final http.Client client;

  final String releaseBaseUrl;

  final Duration timeout;

  final String _operatingSystem;

  /// Release asset name for this platform.
  String get assetName => switch (_operatingSystem) {
    'windows' => 'yt-dlp.exe',
    'macos' => 'yt-dlp_macos',
    _ => 'yt-dlp_linux',
  };

  /// Downloads, verifies and atomically installs the binary into
  /// [directoryPath].
  ///
  /// The checksum is read first and the bytes second: a release that publishes
  /// no checksum for this asset is refused rather than trusted.
  Future<YtDlpDownload> downloadTo(String directoryPath) async {
    final asset = assetName;
    final sums = await _fetchText('SHA2-256SUMS');
    final expected = expectedDigest(sums, asset);
    if (expected == null) {
      throw YtDlpDownloadException(
        'The release has no SHA-256 entry for $asset.',
      );
    }

    final bytes = await _fetchBytes(asset);
    final actual = sha256.convert(bytes).toString();
    if (actual != expected) {
      throw const YtDlpDownloadException(
        'Checksum mismatch — the download was corrupted or tampered with.',
      );
    }

    final directory = Directory(directoryPath);
    try {
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }
      final target = p.join(directoryPath, asset);
      final temp = File('$target.download');
      await temp.writeAsBytes(bytes, flush: true);
      final installed = File(target);
      // Windows refuses to replace a file that a running process holds, and
      // rename-over-existing is not reliable there, so delete first.
      if (await installed.exists()) {
        await installed.delete();
      }
      await temp.rename(target);
      return YtDlpDownload(path: target, bytes: bytes.length, sha256: actual);
    } on FileSystemException catch (error) {
      throw YtDlpDownloadException(
        'Could not write the binary to $directoryPath. Close any running '
        'yt-dlp process and try again.',
        error,
      );
    }
  }

  /// Reads the digest for [asset] out of a `SHA2-256SUMS` payload.
  ///
  /// The file is one `<hex>  <name>` line per asset; extra whitespace and a
  /// leading `*` (binary-mode marker) are tolerated.
  static String? expectedDigest(String sums, String asset) {
    for (final raw in const LineSplitter().convert(sums)) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final match = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(\S+)$').firstMatch(line);
      if (match == null) continue;
      if (p.basename(match.group(2)!) == asset) {
        return match.group(1)!.toLowerCase();
      }
    }
    return null;
  }

  Future<String> _fetchText(String asset) async {
    final bytes = await _fetchBytes(asset);
    return utf8.decode(bytes, allowMalformed: true);
  }

  Future<List<int>> _fetchBytes(String asset) async {
    final uri = Uri.parse('$releaseBaseUrl/$asset');
    final http.Response response;
    try {
      response = await client.get(uri).timeout(timeout);
    } catch (error) {
      throw YtDlpDownloadException(
        'Could not reach the yt-dlp release download.',
        error,
      );
    }
    if (response.statusCode != 200) {
      throw YtDlpDownloadException(
        'Download failed with HTTP ${response.statusCode} for $asset.',
      );
    }
    return response.bodyBytes;
  }
}
