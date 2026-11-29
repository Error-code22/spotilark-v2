import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/identify/data/fake_recognizer.dart';
import 'package:spotilark/features/identify/domain/recognizer.dart';

void main() {
  group('FakeRecognizer', () {
    RecognitionRequest request({
      List<int> audio = const [1, 2, 3, 4],
      String format = 'pcm16',
      int sampleRate = 16000,
      int durationMs = 6000,
    }) => RecognitionRequest(
      audio: audio,
      format: format,
      sampleRate: sampleRate,
      durationMs: durationMs,
    );

    test('success scripts a result', () async {
      final fake = FakeRecognizer();
      fake.scriptSuccess(
        key: 'shazam-key-1',
        title: 'Song Title',
        artist: 'Artist Name',
        album: 'Album Name',
        artworkUrl: 'https://example.com/art.jpg',
        score: 0.94,
        matchedTrackId: 42,
      );

      final result = await fake.recognize(request());

      expect(result, isA<RecognitionSuccess>());
      final success = result as RecognitionSuccess;
      expect(success.key, 'shazam-key-1');
      expect(success.title, 'Song Title');
      expect(success.artist, 'Artist Name');
      expect(success.album, 'Album Name');
      expect(success.artworkUrl, 'https://example.com/art.jpg');
      expect(success.score, 0.94);
      expect(success.matchedTrackId, 42);
    });

    test('failure scripts a code', () async {
      final fake = FakeRecognizer();
      fake.scriptFailure(code: 'noMatch', message: 'Nothing matched.');

      final result = await fake.recognize(request());

      expect(result, isA<RecognitionFailure>());
      final failure = result as RecognitionFailure;
      expect(failure.code, 'noMatch');
      expect(failure.message, 'Nothing matched.');
    });

    test('defaults to a canned success when nothing is scripted', () async {
      final fake = FakeRecognizer();
      final result = await fake.recognize(request());
      expect(result, isA<RecognitionSuccess>());
      expect((result as RecognitionSuccess).key, 'canned-key');
    });

    test('records the requests it saw: count and fields', () async {
      final fake = FakeRecognizer();
      await fake.recognize(
        request(audio: Uint8List(8), sampleRate: 16000, durationMs: 6000),
      );
      await fake.recognize(
        request(audio: Uint8List(16), sampleRate: 48000, durationMs: 10000),
      );

      expect(fake.callCount, 2);
      expect(fake.requests, hasLength(2));
      expect(fake.requests.first.format, 'pcm16');
      expect(fake.requests.first.sampleRate, 16000);
      expect(fake.requests.first.durationMs, 6000);
      expect(fake.requests.last.sampleRate, 48000);
      expect(fake.requests.last.audio, Uint8List(16));
    });

    test('a later scripted result applies to later calls', () async {
      final fake = FakeRecognizer();
      fake.scriptFailure(code: 'busy', message: 'Still listening.');
      final first = await fake.recognize(request());
      expect((first as RecognitionFailure).code, 'busy');

      fake.scriptSuccess(
        key: 'k',
        title: 't',
        artist: 'a',
        album: 'al',
        score: 0.5,
      );
      final second = await fake.recognize(request());
      expect((second as RecognitionSuccess).key, 'k');
    });

    test('scripted throw propagates', () async {
      final fake = FakeRecognizer()..scriptThrow(Exception('boom'));
      await expectLater(fake.recognize(request()), throwsA(isA<Exception>()));
      expect(fake.callCount, 1);
    });

    test('scriptThrow clears the scripted result', () async {
      final fake = FakeRecognizer()
        ..scriptSuccess(key: 'k', title: 't', artist: 'a', album: 'al')
        ..scriptThrow(Exception('boom'));
      await expectLater(fake.recognize(request()), throwsA(isA<Exception>()));
    });
  });
}
