/// Downloads the QuickJS JavaScript runtime that yt-dlp needs to extract
/// YouTube stream signatures (yt-dlp 2026+).
///
/// QuickJS is ~4MB vs Deno's ~60MB, and it's downloaded on first use so
/// normal users never pay for a feature they don't touch. The binary is
/// stored in the app's tools folder next to shazamio_helper.py.
library;

import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// A download that did not produce a usable binary.
class QuickJsDownloadException implements Exception {
  const QuickJsDownloadException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => cause == null
      ? 'QuickJsDownloadException: $message'
      : 'QuickJsDownloadException: $message ($cause)';
}

/// A verified QuickJS executable that landed on disk.
class QuickJsDownload {
  const QuickJsDownload({required this.path, required this.bytes});

  /// Absolute path of the installed QuickJS executable.
  final String path;

  final int bytes;
}

/// Fetches and installs the QuickJS runtime for this platform.
class QuickJsDownloader {
  QuickJsDownloader({
    required this.client,
    this.timeout = const Duration(minutes: 3),
  });

  static const _releaseBaseUrl =
      'https://github.com/quickjs-ng/quickjs-ng/releases/latest/download';

  final http.Client client;

  final Duration timeout;

  /// Release asset name for this platform.
  String get _assetName => switch (Platform.operatingSystem) {
    'windows' => 'quickjs-ng.exe',
    _ => 'quickjs-ng',
  };

  /// Downloads QuickJS into [directoryPath] if it isn't already there.
  ///
  /// Returns the absolute path of the executable.
  Future<String> downloadTo(String directoryPath) async {
    final directory = Directory(directoryPath);
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    final target = p.join(directoryPath, _assetName);

    // Already installed — reuse it.
    if (await File(target).exists()) {
      return target;
    }

    final bytes = await _fetchBytes(_assetName);
    final temp = File('$target.download');
    await temp.writeAsBytes(bytes, flush: true);
    final installed = File(target);
    // Windows refuses to replace a file that a running process holds, so
    // delete first.
    if (await installed.exists()) {
      await installed.delete();
    }
    await temp.rename(target);

    return target;
  }

  Future<List<int>> _fetchBytes(String asset) async {
    final uri = Uri.parse('$_releaseBaseUrl/$asset');
    final http.Response response;
    try {
      response = await client.get(uri).timeout(timeout);
    } catch (error) {
      throw QuickJsDownloadException(
        'Could not reach the QuickJS release download.',
        error,
      );
    }
    if (response.statusCode != 200) {
      throw QuickJsDownloadException(
        'Download failed with HTTP ${response.statusCode} for $asset.',
      );
    }
    return response.bodyBytes;
  }
}
