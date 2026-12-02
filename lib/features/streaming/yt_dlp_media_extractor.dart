/// Desktop backend: the system `yt-dlp` binary.
///
/// Mobile never invokes this; `streaming_providers.dart` only constructs it on
/// desktop. `-J` asks yt-dlp for the same normalized metadata/format list the
/// Android extractor returns, so [StreamResolver] stays platform-agnostic.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'js_runtime.dart';
import 'media_extractor.dart';
import 'quickjs_downloader.dart';
import 'stream_models.dart';

/// Injectable for tests; matches the subset of [Process.run] we use.
typedef ProcessRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);

class YtDlpMediaExtractor implements MediaExtractor {
  YtDlpMediaExtractor({
    String? binary,
    String? cookieFile,
    this.timeout = const Duration(seconds: 60),
    ProcessRunner? runner,
    this._quickJsDownloader,
  }) : _binary = binary ?? Platform.environment['SPOTILARK_YTDLP'] ?? 'yt-dlp',
       _cookieFile = cookieFile ?? _environmentCookieFile(),
       _runner = runner ?? Process.run;

  final String _binary;
  final String? _cookieFile;
  final Duration timeout;
  final ProcessRunner _runner;
  final QuickJsDownloader? _quickJsDownloader;

  String? _toolsDirectory;

  Future<String?> _resolveToolsDirectory() async {
    if (_toolsDirectory != null) return _toolsDirectory;
    try {
      final appData = await getApplicationSupportDirectory();
      _toolsDirectory = p.join(appData.path, 'tools');
      return _toolsDirectory;
    } catch (_) {
      return null;
    }
  }

  /// Builds `--js-runtimes` args, installing QuickJS once when no runtime
  /// exists. QuickJS next to yt-dlp and Node/Deno on `PATH` are found without
  /// any download.
  Future<List<String>> _jsRuntimeArgs() async {
    final toolsDir = await _resolveToolsDirectory();
    if (toolsDir == null) {
      return JsRuntime(toolsDirectory: '').args(ytDlpBinary: _binary);
    }
    return ensureJsRuntime(
      toolsDirectory: toolsDir,
      ytDlpBinary: _binary,
      downloader: _quickJsDownloader,
    );
  }

  static String? _environmentCookieFile() {
    final path = Platform.environment['SPOTILARK_COOKIES'];
    return path == null || path.isEmpty ? null : path;
  }

  /// YouTube now requires JS execution for stream signatures (yt-dlp 2026+).
  /// yt-dlp supports Deno, Node.js, QuickJS and Bun via `--js-runtimes`.
  /// We do **not** bundle a ~60MB runtime with the app. Instead, QuickJS
  /// (~4MB) is downloaded on first use into the app's tools folder so normal
  /// users never pay a big download. Until then, YouTube extraction reports a
  /// clear "runtime missing" error pointing at Settings -> Tools -> YouTube
  /// engine.
  @override
  Future<MediaExtraction> extract(String videoId) async {
    final jsArgs = await _jsRuntimeArgs();

    final args = <String>[
      '-J',
      '--no-playlist',
      '--no-warnings',
      '--skip-download',
      if (_cookieFile != null) ...['--cookies', _cookieFile],
      if (jsArgs.isNotEmpty) ...jsArgs,
      'https://www.youtube.com/watch?v=$videoId',
    ];

    final ProcessResult result;
    try {
      result = await _runner(_binary, args).timeout(timeout);
    } on ProcessException catch (error) {
      throw StreamResolutionException(
        'yt-dlp could not be started. Install it or set SPOTILARK_YTDLP.',
        error,
      );
    } on TimeoutException catch (error) {
      throw StreamResolutionException('yt-dlp timed out.', error);
    }

    if (result.exitCode != 0) {
      final stderr = '${result.stderr}'.trim();
      final lower = stderr.toLowerCase();
      if (lower.contains('javascript runtime') ||
          lower.contains('js runtime')) {
        throw const StreamResolutionException(
          'YouTube needs a JavaScript runtime. Open Settings > Tools > '
          'YouTube engine and install it.',
        );
      }
      throw StreamResolutionException(
        stderr.isEmpty
            ? 'yt-dlp exited with code ${result.exitCode}.'
            : stderr.split('\n').first,
      );
    }

    final stdout = '${result.stdout}'.trim();
    if (stdout.isEmpty) {
      throw const StreamResolutionException('yt-dlp returned no metadata.');
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(stdout);
    } on FormatException catch (error) {
      throw StreamResolutionException('yt-dlp returned invalid JSON.', error);
    }
    if (decoded is! Map) {
      throw const StreamResolutionException('yt-dlp returned unexpected JSON.');
    }

    return parseYtDlpExtraction(
      Map<String, dynamic>.from(decoded),
      fallbackVideoId: videoId,
      fetchedAt: DateTime.now(),
    );
  }
}

/// Normalizes the `-J` payload. Public so the mapping is unit-testable
/// without spawning a process.
MediaExtraction parseYtDlpExtraction(
  Map<String, dynamic> json, {
  required String fallbackVideoId,
  required DateTime fetchedAt,
}) {
  final id = _asString(json['id']) ?? fallbackVideoId;
  final formats = json['formats'];

  final audio = <MediaStream>[];
  final video = <MediaStream>[];

  if (formats is List) {
    for (final raw in formats) {
      if (raw is! Map) continue;
      final format = Map<String, dynamic>.from(raw);

      final url = _asString(format['url']);
      if (url == null || url.isEmpty) continue;

      // HLS/DASH manifests are not direct media files. yt-dlp now lists
      // `m3u8_native` renditions alongside progressive https ones; picking one
      // would hand the player a playlist URL (and often a silent video).
      final protocol = _asString(format['protocol']);
      if (protocol != null &&
          protocol.isNotEmpty &&
          !protocol.startsWith('http')) {
        continue;
      }

      final acodec = _asString(format['acodec']) ?? 'none';
      final vcodec = _asString(format['vcodec']) ?? 'none';
      final hasAudio = acodec.isNotEmpty && acodec != 'none';
      final hasVideo = vcodec.isNotEmpty && vcodec != 'none';
      if (!hasAudio && !hasVideo) continue;

      final ext = _asString(format['ext']);
      final stream = MediaStream(
        url: url,
        hasAudio: hasAudio,
        hasVideo: hasVideo,
        mimeType: _mimeType(ext, video: hasVideo),
        codec: hasVideo ? vcodec : acodec,
        bitrateKbps: _asInt(
          hasVideo
              ? (format['vbr'] ?? format['tbr'])
              : (format['abr'] ?? format['tbr']),
        ),
        height: _asInt(format['height']),
        width: _asInt(format['width']),
        fps: _asInt(format['fps']),
        formatId: _asString(format['format_id']) ?? '',
        headers: _httpHeaders(format['http_headers']),
      );

      if (hasVideo) {
        video.add(stream);
      } else {
        audio.add(stream);
      }
    }
  }

  return MediaExtraction(
    videoId: id,
    title: _asString(json['title']) ?? id,
    uploader: _asString(json['uploader']) ?? _asString(json['channel']) ?? '',
    duration: Duration(seconds: _asInt(json['duration'])),
    thumbnailUrl: _thumbnail(json),
    fetchedAt: fetchedAt,
    audioStreams: audio,
    videoStreams: video,
  );
}

String? _thumbnail(Map<String, dynamic> json) {
  final direct = _asString(json['thumbnail']);
  if (direct != null && direct.isNotEmpty) return direct;

  final thumbnails = json['thumbnails'];
  if (thumbnails is List && thumbnails.isNotEmpty) {
    final last = thumbnails.last;
    if (last is Map) return _asString(last['url']);
  }
  return null;
}

String? _mimeType(String? ext, {required bool video}) {
  return switch ((ext ?? '').toLowerCase()) {
    'm4a' => 'audio/mp4',
    'mp4' => video ? 'video/mp4' : 'audio/mp4',
    'webm' => video ? 'video/webm' : 'audio/webm',
    'opus' => 'audio/opus',
    'mp3' => 'audio/mpeg',
    _ => null,
  };
}

Map<String, String> _httpHeaders(Object? raw) {
  if (raw is! Map) return const <String, String>{};
  return <String, String>{
    for (final entry in raw.entries)
      if (entry.value != null) entry.key.toString(): entry.value.toString(),
  };
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

String? _asString(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}
