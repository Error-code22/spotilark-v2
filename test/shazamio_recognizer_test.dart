// R2/M11 — host-side ShazamioRecognizer: injected process runner, temp WAV
// lifecycle, defensive JSON parsing. No real Python, no network, no audio.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/identify/data/shazamio_recognizer.dart';
import 'package:spotilark/features/identify/domain/recognizer.dart';

const helperPath = '/repo/tools/shazamio_helper.py';

late Directory tempDir;

RecognitionRequest pcmRequest({int sampleRate = 16000, int bytes = 320}) =>
    RecognitionRequest(
      audio: Uint8List.fromList(List<int>.generate(bytes, (i) => i & 0xff)),
      format: 'pcm16',
      sampleRate: sampleRate,
      durationMs: 10,
    );

String okJson({Object? track, Object? matches, Object? youtube}) => jsonEncode({
  'ok': true,
  'track':
      track ??
      {
        'key': 'k1',
        'title': 'Song',
        'subtitle': 'Artist',
        'album': 'Album',
        'images': {'coverart': 'http://art', 'coverarthq': 'http://hq'},
      },
  'matches':
      matches ??
      [
        {'score': 0.3},
        {'score': 0.91},
        {'score': 'garbage'},
      ],
  'youtube': youtube,
});

void main() {
  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('spotilark_recognizer_test_');
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });
  });

  test('successful parse: key/title/artist/album/artwork/score', () async {
    final recognizer = ShazamioRecognizer(
      pythonPath: 'python3',
      helperScriptPath: helperPath,
      tempDirectory: tempDir,
      runner: (exe, args) async => ProcessResult(1, 0, okJson(), ''),
    );
    final result = await recognizer.recognize(pcmRequest());
    expect(result, isA<RecognitionSuccess>());
    final success = result as RecognitionSuccess;
    expect(success.key, 'k1');
    expect(success.title, 'Song');
    expect(success.artist, 'Artist');
    expect(success.album, 'Album');
    expect(success.artworkUrl, 'http://art'); // coverart wins over coverarthq
    expect(success.score, 0.91); // max numeric score, garbage ignored
    expect(success.matchedTrackId, isNull);
    expect(success.youtubeVideoId, isNull);
  });

  test('parses the YouTube video id Shazam supplied', () async {
    final recognizer = ShazamioRecognizer(
      pythonPath: 'python3',
      helperScriptPath: helperPath,
      tempDirectory: tempDir,
      runner: (exe, args) async => ProcessResult(
        1,
        0,
        okJson(
          youtube: {
            'videoId': 'L4jNLQLB3Oc',
            'caption': 'LOCATION 58 - BURUKLYN BOYZ',
          },
        ),
        '',
      ),
    );
    final success =
        await recognizer.recognize(pcmRequest()) as RecognitionSuccess;
    expect(success.youtubeVideoId, 'L4jNLQLB3Oc');
  });

  test('ignores an empty or malformed youtube object', () async {
    final recognizer = ShazamioRecognizer(
      pythonPath: 'python3',
      helperScriptPath: helperPath,
      tempDirectory: tempDir,
      runner: (exe, args) async =>
          ProcessResult(1, 0, okJson(youtube: {'videoId': ''}), ''),
    );
    final success =
        await recognizer.recognize(pcmRequest()) as RecognitionSuccess;
    expect(success.youtubeVideoId, isNull);
  });

  test(
    'coerces non-string fields and falls back to coverarthq/empty album',
    () async {
      final recognizer = ShazamioRecognizer(
        pythonPath: 'python3',
        helperScriptPath: helperPath,
        tempDirectory: tempDir,
        runner: (exe, args) async => ProcessResult(
          1,
          0,
          okJson(
            track: {
              'key': 12345,
              'title': 'Song',
              'subtitle': 42,
              'images': {'coverarthq': 'http://hq'},
            },
            matches: [
              {'score': 0.5},
            ],
          ),
          '',
        ),
      );
      final success =
          await recognizer.recognize(pcmRequest()) as RecognitionSuccess;
      expect(success.key, '12345');
      expect(success.artist, '42');
      expect(success.album, '');
      expect(success.artworkUrl, 'http://hq');
      expect(success.score, 0.5);
    },
  );

  test(
    'args are exactly [helperScriptPath, tempPath]; temp wav has a '
    '44-byte header + payload while the runner runs, and is deleted after',
    () async {
      String? executable;
      List<String>? args;
      Uint8List? duringBytes;
      final recognizer = ShazamioRecognizer(
        pythonPath: 'python3',
        helperScriptPath: helperPath,
        tempDirectory: tempDir,
        runner: (exe, a) async {
          executable = exe;
          args = List.of(a);
          duringBytes = await File(a[1]).readAsBytes();
          return ProcessResult(7, 0, okJson(), '');
        },
      );
      final pcm = pcmRequest();
      final result = await recognizer.recognize(pcm);
      expect(result, isA<RecognitionSuccess>());
      expect(executable, 'python3');
      expect(args!.length, 2);
      expect(args![0], helperPath);
      final tempPath = args![1];
      final fileName = tempPath.split(RegExp(r'[/\\]')).last;
      expect(fileName, startsWith('spotilark_identify_'));
      expect(fileName, endsWith('.wav'));

      expect(duringBytes!.length, 44 + pcm.audio.length);
      final bd = ByteData.sublistView(duringBytes!);
      expect(String.fromCharCodes(duringBytes!.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(duringBytes!.sublist(8, 12)), 'WAVE');
      expect(String.fromCharCodes(duringBytes!.sublist(36, 40)), 'data');
      expect(bd.getUint32(24, Endian.little), 16000);
      expect(bd.getUint32(28, Endian.little), 32000); // byte rate 16 kHz * 2
      expect(bd.getUint16(34, Endian.little), 16); // bits per sample
      expect(bd.getUint32(40, Endian.little), pcm.audio.length);
      expect(duringBytes!.sublist(44), pcm.audio);

      // Deleted after success.
      expect(File(tempPath).existsSync(), isFalse);
      expect(tempDir.listSync(), isEmpty);
    },
  );

  test('temp file deleted after the runner throws', () async {
    var calls = 0;
    final recognizer = ShazamioRecognizer(
      pythonPath: 'python3',
      helperScriptPath: helperPath,
      tempDirectory: tempDir,
      runner: (exe, args) async {
        calls++;
        throw StateError('boom');
      },
    );
    await expectLater(
      recognizer.recognize(pcmRequest()),
      throwsA(isA<StateError>()),
    );
    expect(calls, 1);
    expect(tempDir.listSync(), isEmpty);
  });

  test(
    'ProcessException (python missing) -> unavailable, temp deleted',
    () async {
      final recognizer = ShazamioRecognizer(
        pythonPath: 'definitely-not-python',
        helperScriptPath: helperPath,
        tempDirectory: tempDir,
        runner: (exe, args) async =>
            throw ProcessException('cannot run', <String>[]),
      );
      final result = await recognizer.recognize(pcmRequest());
      expect(result, isA<RecognitionFailure>());
      final failure = result as RecognitionFailure;
      expect(failure.code, RecognitionFailure.unavailable);
      expect(failure.message, contains('definitely-not-python'));
      expect(tempDir.listSync(), isEmpty);
    },
  );

  test('timeout -> RecognitionFailure.timeout, temp file deleted', () async {
    String? tempPath;
    final recognizer = ShazamioRecognizer(
      pythonPath: 'python3',
      helperScriptPath: helperPath,
      tempDirectory: tempDir,
      timeout: const Duration(milliseconds: 20),
      runner: (exe, args) {
        tempPath = args[1];
        return Completer<ProcessResult>().future; // never completes
      },
    );
    final result = await recognizer.recognize(pcmRequest());
    expect(result, isA<RecognitionFailure>());
    expect((result as RecognitionFailure).code, RecognitionFailure.timeout);
    expect(File(tempPath!).existsSync(), isFalse);
    expect(tempDir.listSync(), isEmpty);
  });

  test('import error -> unavailable with detail', () async {
    final recognizer = ShazamioRecognizer(
      pythonPath: 'python3',
      helperScriptPath: helperPath,
      tempDirectory: tempDir,
      runner: (exe, args) async => ProcessResult(
        1,
        0,
        jsonEncode({
          'ok': false,
          'error': 'import',
          'detail': "No module named 'shazamio'",
        }),
        '',
      ),
    );
    final failure =
        await recognizer.recognize(pcmRequest()) as RecognitionFailure;
    expect(failure.code, RecognitionFailure.unavailable);
    expect(failure.message, contains("No module named 'shazamio'"));
  });

  test('decode / network / unknown errors -> upstream with detail', () async {
    for (final error in const ['decode', 'network', 'unknown']) {
      final recognizer = ShazamioRecognizer(
        pythonPath: 'python3',
        helperScriptPath: helperPath,
        tempDirectory: tempDir,
        runner: (exe, args) async => ProcessResult(
          1,
          0,
          jsonEncode({'ok': false, 'error': error, 'detail': 'd-$error'}),
          '',
        ),
      );
      final failure =
          await recognizer.recognize(pcmRequest()) as RecognitionFailure;
      expect(failure.code, RecognitionFailure.upstream, reason: error);
      expect(failure.message, contains('d-$error'), reason: error);
    }
  });

  test('detail is trimmed to 300 chars', () async {
    final longDetail = 'x' * 500;
    final recognizer = ShazamioRecognizer(
      pythonPath: 'python3',
      helperScriptPath: helperPath,
      tempDirectory: tempDir,
      runner: (exe, args) async => ProcessResult(
        1,
        0,
        jsonEncode({'ok': false, 'error': 'decode', 'detail': longDetail}),
        '',
      ),
    );
    final failure =
        await recognizer.recognize(pcmRequest()) as RecognitionFailure;
    expect(failure.message, contains('x' * 300));
    expect(failure.message, isNot(contains('x' * 301)));
    expect(failure.message, endsWith('…'));
  });

  test(
    'non-JSON stdout with non-zero exit -> upstream with stderr snippet',
    () async {
      final recognizer = ShazamioRecognizer(
        pythonPath: 'python3',
        helperScriptPath: helperPath,
        tempDirectory: tempDir,
        runner: (exe, args) async =>
            ProcessResult(1, 2, 'not json at all', 'ffmpeg exploded badly'),
      );
      final failure =
          await recognizer.recognize(pcmRequest()) as RecognitionFailure;
      expect(failure.code, RecognitionFailure.upstream);
      expect(failure.message, contains('2'));
      expect(failure.message, contains('ffmpeg exploded badly'));
    },
  );

  test('ok:true with empty matches -> noMatch', () async {
    final recognizer = ShazamioRecognizer(
      pythonPath: 'python3',
      helperScriptPath: helperPath,
      tempDirectory: tempDir,
      runner: (exe, args) async => ProcessResult(1, 0, okJson(matches: []), ''),
    );
    final failure =
        await recognizer.recognize(pcmRequest()) as RecognitionFailure;
    expect(failure.code, RecognitionFailure.noMatch);
  });

  test('ok:true with missing track or empty title -> noMatch', () async {
    // Raw JSON, not okJson(): its `track ??` fallback would hide the case.
    for (final stdout in [
      jsonEncode({
        'ok': true,
        'matches': [
          {'score': 0.9},
        ],
      }),
      jsonEncode({
        'ok': true,
        'track': {'key': 'k', 'title': ''},
        'matches': [
          {'score': 0.9},
        ],
      }),
      jsonEncode({
        'ok': true,
        'track': {'key': 'k'},
        'matches': [
          {'score': 0.9},
        ],
      }),
    ]) {
      final recognizer = ShazamioRecognizer(
        pythonPath: 'python3',
        helperScriptPath: helperPath,
        tempDirectory: tempDir,
        runner: (exe, args) async => ProcessResult(1, 0, stdout, ''),
      );
      final failure =
          await recognizer.recognize(pcmRequest()) as RecognitionFailure;
      expect(failure.code, RecognitionFailure.noMatch, reason: stdout);
    }
  });

  test(
    'score below cutoff still returns RecognitionSuccess with that score',
    () async {
      final recognizer = ShazamioRecognizer(
        pythonPath: 'python3',
        helperScriptPath: helperPath,
        tempDirectory: tempDir,
        lowScoreCutoff: 0.9,
        runner: (exe, args) async => ProcessResult(
          1,
          0,
          okJson(
            matches: [
              {'score': 0.31},
            ],
          ),
          '',
        ),
      );
      final result = await recognizer.recognize(pcmRequest());
      expect(result, isA<RecognitionSuccess>());
      expect((result as RecognitionSuccess).score, 0.31);
    },
  );

  test(
    "format 'wav' writes the bytes as-is, without a second header",
    () async {
      Uint8List? duringBytes;
      final recognizer = ShazamioRecognizer(
        pythonPath: 'python3',
        helperScriptPath: helperPath,
        tempDirectory: tempDir,
        runner: (exe, args) async {
          duringBytes = await File(args[1]).readAsBytes();
          return ProcessResult(1, 0, okJson(), '');
        },
      );
      final wavBytes = Uint8List.fromList(
        List<int>.generate(100, (i) => (i * 7) & 0xff),
      );
      final result = await recognizer.recognize(
        RecognitionRequest(
          audio: wavBytes,
          format: 'wav',
          sampleRate: 16000,
          durationMs: 3,
        ),
      );
      expect(result, isA<RecognitionSuccess>());
      expect(duringBytes, wavBytes);
    },
  );

  test('unsupported format -> unavailable, no runner call, no file', () async {
    var calls = 0;
    final recognizer = ShazamioRecognizer(
      pythonPath: 'python3',
      helperScriptPath: helperPath,
      tempDirectory: tempDir,
      runner: (exe, args) async {
        calls++;
        return ProcessResult(1, 0, okJson(), '');
      },
    );
    final result = await recognizer.recognize(
      RecognitionRequest(
        audio: Uint8List(10),
        format: 'aac',
        sampleRate: 16000,
        durationMs: 1,
      ),
    );
    final failure = result as RecognitionFailure;
    expect(failure.code, RecognitionFailure.unavailable);
    expect(failure.message, contains('aac'));
    expect(calls, 0);
    expect(tempDir.listSync(), isEmpty);
  });

  test('extra stdout lines before the JSON still parse', () async {
    final recognizer = ShazamioRecognizer(
      pythonPath: 'python3',
      helperScriptPath: helperPath,
      tempDirectory: tempDir,
      runner: (exe, args) async => ProcessResult(
        1,
        0,
        'some helper log line\n'
            'another warning: 100%\n'
            '${okJson()}\n',
        '',
      ),
    );
    final result = await recognizer.recognize(pcmRequest());
    expect(result, isA<RecognitionSuccess>());
    expect((result as RecognitionSuccess).key, 'k1');
  });

  test('toString contains no temp path or audio', () async {
    final recognizer = ShazamioRecognizer(
      pythonPath: 'python3',
      helperScriptPath: helperPath,
      tempDirectory: tempDir,
      runner: (exe, args) async => ProcessResult(1, 0, okJson(), ''),
    );
    await recognizer.recognize(pcmRequest());
    final s = recognizer.toString();
    expect(s, contains('python3'));
    expect(s, isNot(contains('spotilark_identify_')));
    expect(s, isNot(contains('.wav')));
  });
}
