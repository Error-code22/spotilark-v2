/// Tests for RecognizeService with FakeRecognizer and injected clock.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/connect/data/recognize_service.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';
import 'package:spotilark/features/identify/data/fake_recognizer.dart';
import 'package:spotilark/features/identify/domain/recognizer.dart';

void main() {
  late FakeRecognizer fakeRecognizer;

  setUp(() {
    fakeRecognizer = FakeRecognizer();
  });

  RecognizeService createService({
    RecognizeConfig? config,
    Clock? clock,
    Recognizer? recognizer,
  }) {
    return RecognizeService(
      config: config ?? const RecognizeConfig(),
      clock: clock ?? DateTime.now,
      recognizer: recognizer ?? fakeRecognizer,
    );
  }

  ConnectRecognize makeRequest({
    String id = 'r-1',
    String audio = 'dGVzdA==', // base64 "test"
    int sampleRate = 16000,
    int durationMs = 5000,
    String format = 'pcm16',
  }) {
    return ConnectRecognize(
      id: id,
      audio: audio,
      sampleRate: sampleRate,
      durationMs: durationMs,
      format: format,
    );
  }

  group('RecognizeService', () {
    test('success reply fields', () async {
      fakeRecognizer.scriptSuccess(
        key: 'test-key',
        title: 'Test Title',
        artist: 'Test Artist',
        album: 'Test Album',
        artworkUrl: 'http://artwork.url',
        score: 0.95,
      );

      final service = createService();
      final request = makeRequest();
      final reply = await service.handle(request);

      expect(reply, isA<ConnectRecognized>());
      final recognized = reply as ConnectRecognized;
      expect(recognized.id, 'r-1');
      expect(recognized.key, 'test-key');
      expect(recognized.title, 'Test Title');
      expect(recognized.artist, 'Test Artist');
      expect(recognized.album, 'Test Album');
      expect(recognized.artworkUrl, 'http://artwork.url');
      expect(recognized.score, 0.95);
    });

    test('invalid base64 → upstream', () async {
      final service = createService();
      final request = makeRequest(audio: 'not-valid-base64!');
      final reply = await service.handle(request);

      expect(reply, isA<ConnectRecognizeFailed>());
      final failed = reply as ConnectRecognizeFailed;
      expect(failed.code, ConnectRecognizeFailed.upstream);
    });

    test('oversize base64 → tooLarge', () async {
      final service = createService();
      final largeAudio = String.fromCharCodes(
        List.filled(600000, 0x41),
      ); // > 512000
      final request = makeRequest(audio: largeAudio);
      final reply = await service.handle(request);

      expect(reply, isA<ConnectRecognizeFailed>());
      final failed = reply as ConnectRecognizeFailed;
      expect(failed.code, ConnectRecognizeFailed.tooLarge);
    });

    test('oversize decoded → tooLarge', () async {
      final service = createService(
        config: const RecognizeConfig(maxDecodedBytes: 100),
      );
      // "test" base64 = 4 bytes decoded, but we'll make a larger one
      final largeAudio = base64Encode(
        Uint8List.fromList(List.filled(200, 0x41)),
      ); // 200 bytes
      final request = makeRequest(audio: largeAudio);
      final reply = await service.handle(request);

      expect(reply, isA<ConnectRecognizeFailed>());
      final failed = reply as ConnectRecognizeFailed;
      expect(failed.code, ConnectRecognizeFailed.tooLarge);
    });

    test('second call while busy → busy', () async {
      final completer = Completer<RecognitionResult>();
      fakeRecognizer.scriptThrow(completer.future);

      final service = createService();
      final request = makeRequest();

      // First call - will hang
      final firstFuture = service.handle(request);
      await Future.delayed(Duration.zero); // let it start

      // Second call while first is in flight
      final secondReply = await service.handle(makeRequest(id: 'r-2'));
      expect(secondReply, isA<ConnectRecognizeFailed>());
      expect(
        (secondReply as ConnectRecognizeFailed).code,
        ConnectRecognizeFailed.busy,
      );

      // Complete the first
      completer.complete(
        const RecognitionSuccess(
          key: 'k',
          title: 't',
          artist: 'a',
          album: 'al',
          score: 0.5,
        ),
      );
      await firstFuture;
    });

    test('gap/backoff → busy', () async {
      var clockTime = DateTime.fromMillisecondsSinceEpoch(1000000);
      final service = createService(
        config: const RecognizeConfig(minGap: Duration(seconds: 3)),
        clock: () => clockTime,
      );

      fakeRecognizer.scriptSuccess(
        key: 'k1',
        title: 't1',
        artist: 'a1',
        album: 'al1',
        score: 0.9,
      );

      // First call succeeds
      final r1 = await service.handle(makeRequest(id: 'r-1'));
      expect(r1, isA<ConnectRecognized>());

      // Second call immediately - should be busy due to minGap
      final r2 = await service.handle(makeRequest(id: 'r-2'));
      expect(r2, isA<ConnectRecognizeFailed>());
      expect((r2 as ConnectRecognizeFailed).code, ConnectRecognizeFailed.busy);

      // Advance clock past minGap
      clockTime = clockTime.add(const Duration(seconds: 4));
      fakeRecognizer.scriptSuccess(
        key: 'k2',
        title: 't2',
        artist: 'a2',
        album: 'al2',
        score: 0.9,
      );

      // Third call should succeed
      final r3 = await service.handle(makeRequest(id: 'r-3'));
      expect(r3, isA<ConnectRecognized>());
    });

    test('over 10/min → busy', () async {
      var clockTime = DateTime.fromMillisecondsSinceEpoch(1000000);
      final service = createService(
        config: const RecognizeConfig(maxPerHour: 3), // small limit for test
        clock: () => clockTime,
      );

      // Make 3 successful calls
      for (var i = 0; i < 3; i++) {
        fakeRecognizer.scriptSuccess(
          key: 'k$i',
          title: 't$i',
          artist: 'a$i',
          album: 'al$i',
          score: 0.9,
        );
        final r = await service.handle(makeRequest(id: 'r-$i'));
        expect(r, isA<ConnectRecognized>());
        clockTime = clockTime.add(const Duration(seconds: 10));
      }

      // 4th call should be busy (rate limited)
      fakeRecognizer.scriptSuccess(
        key: 'k4',
        title: 't4',
        artist: 'a4',
        album: 'al4',
        score: 0.9,
      );
      final r4 = await service.handle(makeRequest(id: 'r-4'));
      expect(r4, isA<ConnectRecognizeFailed>());
      expect((r4 as ConnectRecognizeFailed).code, ConnectRecognizeFailed.busy);
    });

    test('recognizer failure code passthrough', () async {
      fakeRecognizer.scriptFailure(
        code: RecognitionFailure.noMatch,
        message: 'No match found',
      );

      final service = createService();
      final request = makeRequest();
      final reply = await service.handle(request);

      expect(reply, isA<ConnectRecognizeFailed>());
      final failed = reply as ConnectRecognizeFailed;
      expect(failed.code, ConnectRecognizeFailed.noMatch);
      expect(failed.message, 'No match found');
    });

    test('audio bytes never appear in reply message', () async {
      fakeRecognizer.scriptSuccess(
        key: 'k',
        title: 't',
        artist: 'a',
        album: 'al',
        score: 0.9,
      );

      final service = createService();
      const audioBase64 = 'dGVzdA=='; // "test"
      final request = makeRequest(audio: audioBase64);
      final reply = await service.handle(request);

      final replyJson = reply.toJson();
      final replyString = replyJson.toString();

      // The base64 audio should not appear in the reply
      expect(replyString, isNot(contains(audioBase64)));
      expect(replyString, isNot(contains('test')));
    });

    test('invalid sample rate → upstream', () async {
      final service = createService();
      final request = makeRequest(sampleRate: 5000); // below min
      final reply = await service.handle(request);

      expect(reply, isA<ConnectRecognizeFailed>());
      final failed = reply as ConnectRecognizeFailed;
      expect(failed.code, ConnectRecognizeFailed.upstream);
    });

    test('invalid duration → upstream', () async {
      final service = createService();
      final request = makeRequest(durationMs: 0);
      final reply = await service.handle(request);

      expect(reply, isA<ConnectRecognizeFailed>());
      final failed = reply as ConnectRecognizeFailed;
      expect(failed.code, ConnectRecognizeFailed.upstream);
    });

    test('returned upstream failures engage backoff after two', () async {
      var now = DateTime(2026, 1, 1, 12);
      final service = createService(
        clock: () => now,
        config: const RecognizeConfig(
          minGap: Duration.zero,
          backoffAfterFailures: 2,
        ),
      );
      fakeRecognizer.scriptFailure(code: RecognitionFailure.upstream);

      await service.handle(makeRequest(id: 'r-1'));
      now = now.add(const Duration(seconds: 1));
      await service.handle(makeRequest(id: 'r-2'));
      now = now.add(const Duration(seconds: 1));

      final reply = await service.handle(makeRequest(id: 'r-3'));
      expect(reply, isA<ConnectRecognizeFailed>());
      expect(
        (reply as ConnectRecognizeFailed).code,
        ConnectRecognizeFailed.busy,
      );
      // The third request never reached the recognizer.
      expect(fakeRecognizer.callCount, 2);
    });
  });
}
