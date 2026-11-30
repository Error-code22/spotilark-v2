// M11 R2 — microphone capture seam (phone side).
//
// Plain tests: no widget tree, no Kotlin. The MethodChannel is mocked via
// TestDefaultBinaryMessengerBinding, the same pattern as system_channel_test
// and eq_controller_test. No audio is recorded and no WAV header exists here.
library;

import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/identify/data/mic_recorder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channelName = 'spotilark/identify_mic';

  group('FakeMicRecorder', () {
    test('returns configured bytes and records the max argument', () async {
      final fake = FakeMicRecorder(
        bytes: Uint8List.fromList([0x11, 0x22, 0x33]),
      );
      final result = await fake.record(max: const Duration(seconds: 3));

      expect(result, Uint8List.fromList([0x11, 0x22, 0x33]));
      expect(fake.callCount, 1);
      expect(fake.maxes, [const Duration(seconds: 3)]);
    });

    test('default max is 10 seconds', () async {
      final fake = FakeMicRecorder(bytes: Uint8List(4));
      await fake.record();
      expect(fake.maxes, [const Duration(seconds: 10)]);
    });

    test('null bytes (permission denial) returns null', () async {
      final fake = FakeMicRecorder(bytes: null);
      expect(await fake.record(), isNull);
      expect(fake.callCount, 1);
    });

    test(
      'empty bytes are returned as configured (null only for denial)',
      () async {
        final fake = FakeMicRecorder(bytes: Uint8List(0));
        expect(await fake.record(), Uint8List(0));
        expect(fake.callCount, 1);
      },
    );

    test('throws propagate with the call recorded', () async {
      final error = Exception('mic boom');
      final fake = FakeMicRecorder(bytes: null, shouldThrow: error);
      await expectLater(fake.record(), throwsA(same(error)));
      expect(fake.callCount, 1);
      expect(fake.maxes, [const Duration(seconds: 10)]);
    });
  });

  group('MethodChannelMicRecorder channel', () {
    late TestDefaultBinaryMessenger messenger;

    setUp(() {
      messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    });

    tearDown(() {
      messenger.setMockMethodCallHandler(
        const MethodChannel(channelName),
        null,
      );
    });

    MethodChannelMicRecorder recorderWith(
      Future<Object?> Function(MethodCall call) handler,
    ) {
      messenger.setMockMethodCallHandler(
        const MethodChannel(channelName),
        handler,
      );
      return MethodChannelMicRecorder();
    }

    test('channel name constant is spotilark/identify_mic', () {
      expect(channelName, 'spotilark/identify_mic');
    });

    test(
      'start is invoked on the right channel and bytes round-trip',
      () async {
        final calls = <MethodCall>[];
        final recorder = recorderWith((call) async {
          calls.add(call);
          expect(call.method, 'start');
          return Uint8List.fromList([10, 20, 30, 40]);
        });

        final bytes = await recorder.record(max: const Duration(seconds: 5));

        expect(bytes, Uint8List.fromList([10, 20, 30, 40]));
        expect(calls, hasLength(1));
        expect(calls.first.method, 'start');
        expect(calls.first.arguments, <String, Object?>{'maxSeconds': 5});

        // max is clamped to the 10 s platform cap before it reaches Kotlin.
        await recorder.record(max: const Duration(hours: 1));
        expect(calls, hasLength(2));
        expect(calls.last.arguments, <String, Object?>{'maxSeconds': 10});
      },
    );

    test('permission denial on the channel returns null', () async {
      final recorder = recorderWith((call) async {
        throw PlatformException(code: 'permission', message: 'denied');
      });
      expect(await recorder.record(), isNull);
    });

    test('empty audio on the channel returns null', () async {
      final recorder = recorderWith((call) async => Uint8List(0));
      expect(await recorder.record(), isNull);
    });

    test('null audio on the channel returns null', () async {
      final recorder = recorderWith((call) async => null);
      expect(await recorder.record(), isNull);
    });

    test(
      'unexpected platform failures propagate as PlatformException',
      () async {
        final recorder = recorderWith((call) async {
          throw PlatformException(code: 'capture_failed', message: 'dead');
        });
        await expectLater(
          recorder.record(),
          throwsA(
            isA<PlatformException>().having(
              (e) => e.code,
              'code',
              'capture_failed',
            ),
          ),
        );
      },
    );

    test('isAvailable maps the channel boolean', () async {
      final recorder = recorderWith((call) async => true);
      expect(await recorder.isAvailable(), isTrue);
    });
  });
}
