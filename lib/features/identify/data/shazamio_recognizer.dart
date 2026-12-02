/// Host-side [Recognizer] that runs `tools/shazamio_helper.py` with the user's
/// own Python interpreter.
///
/// The audio bytes are written to a temp WAV file we own; the helper is
/// invoked with args `[helperScriptPath, tempPath]` only — never a shell
/// string, never peer-controlled data in a command line — and the temp file is
/// always deleted in `finally`, including on timeout. shazamio itself is
/// imported by the helper script from the user's Python environment; this
/// package never imports or bundles it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../domain/recognizer.dart';

/// Runs a process and returns its [ProcessResult]. Injectable so tests never
/// need a real Python installation.
typedef ProcessRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);

class ShazamioRecognizer extends Recognizer {
  ShazamioRecognizer({
    required this.pythonPath,
    required this.helperScriptPath,
    ProcessRunner? runner,
    Directory? tempDirectory,
    this.timeout = const Duration(seconds: 20),
    this.lowScoreCutoff = 0.5,
  }) : _runner = runner ?? _startProcess,
       _tempDirectory = tempDirectory ?? Directory.systemTemp;

  /// Python interpreter used to run the helper (e.g. `python` / `python3`).
  final String pythonPath;

  /// Path of `tools/shazamio_helper.py`.
  final String helperScriptPath;

  /// Wall-clock budget for one helper run.
  final Duration timeout;

  /// Scores below this are still returned as a success — the UI renders the
  /// "not sure, best guess" copy from the score. It is not a hard failure.
  final double lowScoreCutoff;

  final ProcessRunner _runner;
  final Directory _tempDirectory;
  int _counter = 0;

  static Future<ProcessResult> _startProcess(
    String executable,
    List<String> arguments,
  ) async {
    final process = await Process.start(
      executable,
      arguments,
      runInShell: false,
    );
    // Drain both streams before awaiting the exit code so a full pipe buffer
    // on either side cannot deadlock the child.
    final stdout = process.stdout.transform(utf8.decoder).join();
    final stderr = process.stderr.transform(utf8.decoder).join();
    final out = await stdout;
    final err = await stderr;
    final exitCode = await process.exitCode;
    return ProcessResult(process.pid, exitCode, out, err);
  }

  @override
  Future<RecognitionResult> recognize(RecognitionRequest request) async {
    final Uint8List wav;
    if (request.format == 'wav') {
      wav = request.audio;
    } else if (request.format == 'pcm16') {
      wav = _pcm16ToWav(request.audio, request.sampleRate);
    } else {
      return RecognitionFailure(
        code: RecognitionFailure.unavailable,
        message: 'Unsupported capture format: ${request.format}',
      );
    }

    final name =
        'spotilark_identify_${DateTime.now().microsecondsSinceEpoch}'
        '_${_counter++}.wav';
    final tempFile = File(
      '${_tempDirectory.path}${Platform.pathSeparator}$name',
    );
    try {
      await tempFile.writeAsBytes(wav, flush: true);
      final ProcessResult result;
      try {
        result = await _runner(pythonPath, [
          helperScriptPath,
          tempFile.path,
        ]).timeout(timeout);
      } on TimeoutException {
        return RecognitionFailure(
          code: RecognitionFailure.timeout,
          message: 'Recognition timed out after ${timeout.inMilliseconds} ms.',
        );
      } on ProcessException catch (e) {
        return RecognitionFailure(
          code: RecognitionFailure.unavailable,
          message: 'Could not start "$pythonPath": ${e.message}',
        );
      }
      return _parse(result);
    } finally {
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {
        // Best effort — cleanup must never mask the real result.
      }
    }
  }

  /// Prepends a 44-byte little-endian RIFF/WAVE header (PCM, mono, 16-bit).
  static Uint8List _pcm16ToWav(Uint8List pcm, int sampleRate) {
    final header = Uint8List(44);
    final bd = ByteData.sublistView(header);
    void tag(int offset, String s) {
      for (var i = 0; i < s.length; i++) {
        header[offset + i] = s.codeUnitAt(i);
      }
    }

    tag(0, 'RIFF');
    bd.setUint32(4, 36 + pcm.length, Endian.little);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    bd.setUint32(16, 16, Endian.little); // fmt chunk size
    bd.setUint16(20, 1, Endian.little); // audio format: PCM
    bd.setUint16(22, 1, Endian.little); // channels: mono
    bd.setUint32(24, sampleRate, Endian.little);
    bd.setUint32(28, sampleRate * 2, Endian.little); // byte rate, 16-bit mono
    bd.setUint16(32, 2, Endian.little); // block align
    bd.setUint16(34, 16, Endian.little); // bits per sample
    tag(36, 'data');
    bd.setUint32(40, pcm.length, Endian.little);

    final out = Uint8List(44 + pcm.length);
    out.setAll(0, header);
    out.setAll(44, pcm);
    return out;
  }

  RecognitionResult _parse(ProcessResult result) {
    final json = _lastJsonObject(result.stdout);
    if (json == null) {
      if (result.exitCode != 0) {
        final snippet = _clip(result.stderr, 300);
        return RecognitionFailure(
          code: RecognitionFailure.upstream,
          message:
              'Helper exited with code ${result.exitCode}'
              '${snippet.isEmpty ? '' : ': $snippet'}',
        );
      }
      return RecognitionFailure(
        code: RecognitionFailure.upstream,
        message: 'Helper printed no parsable JSON.',
      );
    }

    if (json['ok'] != true) {
      final error = json['error'] == null ? 'unknown' : '${json['error']}';
      final detail = _clip('${json['detail'] ?? ''}', 300);
      if (error == 'import') {
        return RecognitionFailure(
          code: RecognitionFailure.unavailable,
          message:
              'shazamio is not installed in the configured Python'
              '${detail.isEmpty ? '' : ': $detail'}',
        );
      }
      return RecognitionFailure(
        code: RecognitionFailure.upstream,
        message:
            'Recognition failed upstream ($error)'
            '${detail.isEmpty ? '' : ': $detail'}',
      );
    }

    final track = json['track'];
    final matches = json['matches'];
    if (track is! Map || matches is! List || matches.isEmpty) {
      return RecognitionFailure(
        code: RecognitionFailure.noMatch,
        message: "Couldn't identify this audio.",
      );
    }
    final title = track['title'];
    if (title == null || '$title'.isEmpty) {
      return RecognitionFailure(
        code: RecognitionFailure.noMatch,
        message: "Couldn't identify this audio.",
      );
    }

    String? artworkUrl;
    final images = track['images'];
    if (images is Map) {
      for (final key in const ['coverart', 'coverarthq']) {
        final value = images[key];
        if (value is String && value.isNotEmpty) {
          artworkUrl = value;
          break;
        }
      }
    }

    String? youtubeVideoId;
    final youtube = json['youtube'];
    if (youtube is Map) {
      final videoId = youtube['videoId'];
      if (videoId is String && videoId.isNotEmpty) {
        youtubeVideoId = videoId;
      }
    }

    return RecognitionSuccess(
      key: '${track['key'] ?? ''}',
      title: '$title',
      artist: '${track['subtitle'] ?? ''}',
      album: track['album'] == null ? '' : '${track['album']}',
      artworkUrl: artworkUrl,
      score: _maxScore(matches),
      matchedTrackId: null,
      youtubeVideoId: youtubeVideoId,
    );
  }

  /// Last stdout line that parses as a JSON object, or null.
  static Map<String, dynamic>? _lastJsonObject(String stdout) {
    final lines = stdout.split('\n');
    for (var i = lines.length - 1; i >= 0; i--) {
      final line = lines[i].trim();
      if (line.isEmpty || !line.startsWith('{')) continue;
      try {
        final decoded = jsonDecode(line);
        if (decoded is Map<String, dynamic>) return decoded;
      } catch (_) {
        // Not JSON — keep scanning upwards.
      }
    }
    return null;
  }

  /// Max numeric `score` in [matches]; missing/garbage scores count as 0.
  static double _maxScore(List matches) {
    var max = 0.0;
    for (final m in matches) {
      if (m is Map && m['score'] is num) {
        final s = (m['score'] as num).toDouble();
        if (s > max) max = s;
      }
    }
    return max;
  }

  static String _clip(String value, int max) {
    final trimmed = value.trim();
    if (trimmed.length <= max) return trimmed;
    return '${trimmed.substring(0, max)}…';
  }

  @override
  String toString() =>
      'ShazamioRecognizer(python: $pythonPath, helper: $helperScriptPath, '
      'timeout: $timeout, lowScoreCutoff: $lowScoreCutoff)';
}
