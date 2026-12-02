/// Downloads the QuickJS-ng runtime that yt-dlp needs to solve YouTube's
/// player JavaScript challenges (yt-dlp 2026+).
///
/// yt-dlp only enables Deno by default, but Deno is ~60 MB. QuickJS-ng is
/// ~1.9 MB, so Spotilark installs it on first use into the app's tools folder
/// and passes `--js-runtimes quickjs:<path>` to yt-dlp.
///
/// The release is pinned and every download is verified against the SHA-256
/// GitHub publishes for that asset. A corrupted or tampered binary is refused
/// before it reaches the tools folder.
library;

import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// A download that did not produce a verified binary.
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
  const QuickJsDownload({
    required this.path,
    required this.bytes,
    required this.sha256,
  });

  /// Absolute path of the installed executable.
  final String path;

  final int bytes;

  /// Lower-case hex digest that was verified against the published checksum.
  final String sha256;
}

/// Fetches and verifies QuickJS for this platform.
class QuickJsDownloader {
  QuickJsDownloader({
    required this.client,
    this.timeout = const Duration(minutes: 3),
    String? operatingSystem,
    String? architecture,
  }) : _operatingSystem = operatingSystem ?? Platform.operatingSystem,
       _architecture = architecture ?? _hostArchitecture();

  /// Pinned release. The digests below belong to exactly this tag, so the
  /// download stays reproducible and a changed asset is rejected.
  static const version = 'v0.18.0';

  /// The pinned release download root (GitHub release assets are immutable).
  static const releaseBaseUrl =
      'https://github.com/quickjs-ng/quickjs/releases/download/$version';

  final http.Client client;

  final Duration timeout;

  final String _operatingSystem;

  final String _architecture;

  /// Release asset names keyed by `<os>-<arch>`.
  static const _assets = <String, String>{
    'windows-x64': 'qjs-windows-x86_64.exe',
    'linux-x64': 'qjs-linux-x86_64',
    'linux-arm64': 'qjs-linux-aarch64',
    'macos-x64': 'qjs-darwin-x86_64',
    'macos-arm64': 'qjs-darwin-arm64',
  };

  /// SHA-256 published by GitHub for every asset in [version].
  static const _digests = <String, String>{
    'qjs-windows-x86_64.exe':
        'ff03398d74ea6e6bd3a8e58058f7003225abcac229d7d57775b7aaae812a49c7',
    'qjs-linux-x86_64':
        '85ded23b9fabe8c1644fc40a8d2bbdd71157affcbd807359c618cc717ee24d7d',
    'qjs-linux-aarch64':
        '2c005c7171424a598d31c53c8dc4a0ae2e4958eb6fbb37908c885a307c78187c',
    'qjs-darwin-x86_64':
        'fa2c5dc78095daff566b32fab995ced12927875253b84216b91b834af2ef2b74',
    'qjs-darwin-arm64':
        '91fe89916d3b0a6c01c4dc8382a99c3c1fd91ecfc214aa81ca051902bcce590d',
  };

  /// The name yt-dlp looks for when it is handed a folder.
  String get executableName =>
      _operatingSystem == 'windows' ? 'qjs.exe' : 'qjs';

  /// Release asset for this machine, or null when the platform is unsupported.
  String? get assetName => _assets['$_operatingSystem-$_architecture'];

  /// Downloads, verifies and atomically installs QuickJS into
  /// [directoryPath]. Returns the absolute executable path.
  Future<String> downloadTo(String directoryPath) async {
    final asset = assetName;
    if (asset == null) {
      throw QuickJsDownloadException(
        'No QuickJS build is available for $_operatingSystem-$_architecture.',
      );
    }
    final expected = _digests[asset];
    if (expected == null) {
      throw QuickJsDownloadException('No published checksum for $asset.');
    }

    final directory = Directory(directoryPath);
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    final target = p.join(directoryPath, executableName);

    final bytes = await _fetchBytes(asset);
    final actual = sha256.convert(bytes).toString();
    if (actual != expected) {
      throw const QuickJsDownloadException(
        'Checksum mismatch — the QuickJS download was corrupted or tampered '
        'with.',
      );
    }

    final temp = File('$target.download');
    await temp.writeAsBytes(bytes, flush: true);
    final installed = File(target);
    // Windows refuses to replace a file a running process holds, so delete
    // first; rename-over-existing is not reliable there either.
    if (await installed.exists()) {
      await installed.delete();
    }
    await temp.rename(target);

    return target;
  }

  Future<List<int>> _fetchBytes(String asset) async {
    final uri = Uri.parse('$releaseBaseUrl/$asset');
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

  static String _hostArchitecture() {
    final abi = Abi.current();
    return switch (abi) {
      Abi.windowsX64 => 'x64',
      Abi.linuxX64 => 'x64',
      Abi.linuxArm64 => 'arm64',
      Abi.macosX64 => 'x64',
      Abi.macosArm64 => 'arm64',
      _ => 'unknown',
    };
  }
}
