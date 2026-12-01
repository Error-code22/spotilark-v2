// M11 — phone-side Identify flow tests.
///
/// Uses FakeMicRecorder, a controller test double, and in-memory DB.
/// Covers: start->done saves history, save-history off, cancel discards,
/// null audio copy, failure copy.

import 'dart:async';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/connect/data/connect_providers.dart';
import 'package:spotilark/features/connect/domain/connect_client_controller.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';
import 'package:spotilark/features/identify/data/identify_flow.dart';
import 'package:spotilark/features/identify/data/identify_providers.dart';
import 'package:spotilark/features/identify/data/identify_settings.dart';
import 'package:spotilark/features/identify/data/mic_recorder.dart';
import 'package:spotilark/features/identify/domain/recognizer.dart';

void main() {
  group('IdentifyFlow (M11 phone side)', () {
    late ProviderContainer container;
    late FakeMicRecorder fakeMic;
    late _TestConnectClientController fakeController;
    late AppDatabase database;

    setUp(() {
      fakeMic = FakeMicRecorder(
        bytes: Uint8List.fromList(List.filled(3200, 0x41)), // ~100ms
      );
      database = AppDatabase.forTesting(NativeDatabase.memory());
      fakeController = _TestConnectClientController();

      container = ProviderContainer(
        overrides: [
          micRecorderProvider.overrideWithValue(fakeMic),
          connectClientProvider.overrideWith(() => fakeController),
          databaseProvider.overrideWithValue(database),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await database.close();
    });

    test('start -> done saves history when saveHistory is on', () async {
      // Enable save history
      final settings = IdentifySettings(AppSettingsStore(database));
      await settings.setSaveHistory(true);

      // Configure controller to succeed
      fakeController.canRecognizeValue = true;
      fakeController.recognizeResult = () => Future.value(
        const RecognitionSuccess(
          key: 'shazam-123',
          title: 'Test Song',
          artist: 'Test Artist',
          album: 'Test Album',
          artworkUrl: 'https://example.com/art.jpg',
          score: 0.94,
          matchedTrackId: 42,
        ),
      );

      final flow = container.read(identifyFlowProvider.notifier);
      await flow.start();

      // Wait for the flow to complete
      await _waitForStatus(container, IdentifyStatus.done);

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.done);
      expect(state.result, isNotNull);
      expect(state.result!.title, 'Test Song');
      expect(state.result!.key, 'shazam-123');

      // Check history was saved - wait a bit for unawaited insert
      await Future.delayed(const Duration(milliseconds: 50));
      final history = await database.listRecognitions();
      expect(history, hasLength(1));
      expect(history.first.shazamKey, 'shazam-123');
      expect(history.first.title, 'Test Song');
      expect(history.first.artist, 'Test Artist');
      expect(history.first.deviceLabel, 'Phone');
      expect(history.first.clipMs, greaterThan(0));
    });

    test(
      'start -> done does NOT save history when saveHistory is off',
      () async {
        // Disable save history
        final settings = IdentifySettings(AppSettingsStore(database));
        await settings.setSaveHistory(false);

        fakeController.canRecognizeValue = true;
        fakeController.recognizeResult = () => Future.value(
          const RecognitionSuccess(
            key: 'shazam-456',
            title: 'Another Song',
            artist: 'Another Artist',
            album: 'Another Album',
            score: 0.88,
          ),
        );

        final flow = container.read(identifyFlowProvider.notifier);
        await flow.start();

        await _waitForStatus(container, IdentifyStatus.done);

        // Check history was NOT saved
        final history = await database.listRecognitions();
        expect(history, isEmpty);
      },
    );

    test('cancel during recording discards and returns to idle', () async {
      fakeController.canRecognizeValue = true;
      // Make recognize never complete (we'll cancel before it's called)
      final completer = Completer<RecognitionResult>();
      fakeController.recognizeResult = () => completer.future;
      // Make mic recording slow so we can cancel during it
      fakeMic.shouldThrow = null;
      fakeMic.bytes = null; // Will be set after delay

      final flow = container.read(identifyFlowProvider.notifier);
      final startFuture = flow.start();

      // Wait for recording to start
      await _waitForStatus(container, IdentifyStatus.recording);

      // Cancel during recording - this should prevent sending
      flow.cancel();

      // Give it a moment to process cancel
      await Future.delayed(const Duration(milliseconds: 50));
      await container.pump();

      // Should return to idle
      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.idle);

      // The recognize should never have been called
      expect(fakeController.recognizeCallCount, 0);

      // Clean up
      completer.complete(
        const RecognitionFailure(
          code: RecognitionFailure.noMatch,
          message: 'Cancelled',
        ),
      );
      await startFuture;
    });

    test('cancel during sending discards result and returns to idle', () async {
      fakeController.canRecognizeValue = true;
      final completer = Completer<RecognitionResult>();
      fakeController.recognizeResult = () => completer.future;

      final flow = container.read(identifyFlowProvider.notifier);
      final startFuture = flow.start();

      // Wait for sending state
      await _waitForStatus(container, IdentifyStatus.sending);

      // Cancel during sending
      flow.cancel();

      // Complete the recognize (should be discarded)
      completer.complete(
        const RecognitionSuccess(
          key: 'shazam-789',
          title: 'Should Be Discarded',
          artist: 'Artist',
          album: 'Album',
          score: 0.9,
        ),
      );

      // Should return to idle
      await _waitForStatus(container, IdentifyStatus.idle);

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.idle);
      expect(state.result, isNull);

      await startFuture;
    });

    test('null audio from mic returns mic denied error copy', () async {
      fakeController.canRecognizeValue = true;
      fakeMic.bytes = null; // Simulates permission denial

      final flow = container.read(identifyFlowProvider.notifier);
      await flow.start();

      await _waitForStatus(container, IdentifyStatus.error);

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.error);
      expect(state.error, 'Spotilark needs microphone access to identify.');
    });

    test('empty audio from mic returns mic denied error copy', () async {
      fakeController.canRecognizeValue = true;
      fakeMic.bytes = Uint8List(0); // Empty capture

      final flow = container.read(identifyFlowProvider.notifier);
      await flow.start();

      await _waitForStatus(container, IdentifyStatus.error);

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.error);
      expect(state.error, 'Spotilark needs microphone access to identify.');
    });

    test('PlatformException from mic returns mic error copy', () async {
      fakeController.canRecognizeValue = true;
      fakeMic.shouldThrow = PlatformException(
        code: 'capture_failed',
        message: 'mic error',
      );

      final flow = container.read(identifyFlowProvider.notifier);
      await flow.start();

      await _waitForStatus(container, IdentifyStatus.error);

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.error);
      expect(state.error, 'Could not use the microphone.');
    });

    test('recognition failure maps to correct error copy (noMatch)', () async {
      fakeController.canRecognizeValue = true;
      fakeController.recognizeResult = () => Future.value(
        const RecognitionFailure(
          code: RecognitionFailure.noMatch,
          message: 'No match found',
        ),
      );

      final flow = container.read(identifyFlowProvider.notifier);
      await flow.start();

      await _waitForStatus(container, IdentifyStatus.error);

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.error);
      expect(
        state.error,
        "Couldn't identify this. Try again closer to the speaker.",
      );
    });

    test('recognition failure maps to correct error copy (busy)', () async {
      fakeController.canRecognizeValue = true;
      fakeController.recognizeResult = () => Future.value(
        const RecognitionFailure(
          code: RecognitionFailure.busy,
          message: 'Busy',
        ),
      );

      final flow = container.read(identifyFlowProvider.notifier);
      await flow.start();

      await _waitForStatus(container, IdentifyStatus.error);

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.error);
      expect(state.error, 'Still listening to the last one…');
    });

    test('recognition failure maps to correct error copy (timeout)', () async {
      fakeController.canRecognizeValue = true;
      fakeController.recognizeResult = () => Future.value(
        const RecognitionFailure(
          code: RecognitionFailure.timeout,
          message: 'Timeout',
        ),
      );

      final flow = container.read(identifyFlowProvider.notifier);
      await flow.start();

      await _waitForStatus(container, IdentifyStatus.error);

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.error);
      expect(state.error, 'Your PC took too long to answer.');
    });

    test('recognition failure maps to correct error copy (notAllowed)', () async {
      fakeController.canRecognizeValue = true;
      fakeController.recognizeResult = () => Future.value(
        const RecognitionFailure(
          code: RecognitionFailure.notAllowed,
          message: 'Not allowed',
        ),
      );

      final flow = container.read(identifyFlowProvider.notifier);
      await flow.start();

      await _waitForStatus(container, IdentifyStatus.error);

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.error);
      expect(
        state.error,
        "Your PC hasn't allowed Identify. Turn it on there: Connect → Identify.",
      );
    });

    test(
      'recognition failure maps to correct error copy (unavailable with shazamio hint)',
      () async {
        fakeController.canRecognizeValue = true;
        fakeController.recognizeResult = () => Future.value(
          const RecognitionFailure(
            code: RecognitionFailure.unavailable,
            message: 'shazamio not installed',
          ),
        );

        final flow = container.read(identifyFlowProvider.notifier);
        await flow.start();

        await _waitForStatus(container, IdentifyStatus.error);

        final state = container.read(identifyFlowProvider);
        expect(state.status, IdentifyStatus.error);
        expect(
          state.error,
          "Shazamio isn't installed on your PC. See Settings → Identify there.",
        );
      },
    );

    test(
      'recognition failure maps to correct error copy (unavailable generic)',
      () async {
        fakeController.canRecognizeValue = true;
        fakeController.recognizeResult = () => Future.value(
          const RecognitionFailure(
            code: RecognitionFailure.unavailable,
            message: 'Some other error',
          ),
        );

        final flow = container.read(identifyFlowProvider.notifier);
        await flow.start();

        await _waitForStatus(container, IdentifyStatus.error);

        final state = container.read(identifyFlowProvider);
        expect(state.status, IdentifyStatus.error);
        expect(state.error, "Identify isn't available right now.");
      },
    );

    test('recognition failure maps to correct error copy (tooLarge)', () async {
      fakeController.canRecognizeValue = true;
      fakeController.recognizeResult = () => Future.value(
        const RecognitionFailure(
          code: RecognitionFailure.tooLarge,
          message: 'Too large',
        ),
      );

      final flow = container.read(identifyFlowProvider.notifier);
      await flow.start();

      await _waitForStatus(container, IdentifyStatus.error);

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.error);
      expect(state.error, "Identify isn't available right now.");
    });

    test('recognition failure maps to correct error copy (upstream)', () async {
      fakeController.canRecognizeValue = true;
      fakeController.recognizeResult = () => Future.value(
        const RecognitionFailure(
          code: RecognitionFailure.upstream,
          message: 'Upstream error',
        ),
      );

      final flow = container.read(identifyFlowProvider.notifier);
      await flow.start();

      await _waitForStatus(container, IdentifyStatus.error);

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.error);
      expect(state.error, "Identify isn't available right now.");
    });

    test('canRecognize false (not connected) shows pair error copy', () async {
      // Create a controller with disconnected state
      fakeController.canRecognizeValue = false;
      fakeController.isConnectedValue = false;
      fakeController.isRelayValue = false;
      fakeController.capabilitiesValue = [];

      final flow = container.read(identifyFlowProvider.notifier);
      await flow.start();

      await _waitForStatus(container, IdentifyStatus.error);

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.error);
      expect(
        state.error,
        'Pair a PC first — Identify needs Spotilark running on your computer.',
      );
    });

    test('canRecognize false (relay) shows relay error copy', () async {
      fakeController.canRecognizeValue = false;
      fakeController.isConnectedValue = true;
      fakeController.isRelayValue = true;
      fakeController.capabilitiesValue = [ConnectCapabilities.recognize];

      final flow = container.read(identifyFlowProvider.notifier);
      await flow.start();

      await _waitForStatus(container, IdentifyStatus.error);

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.error);
      expect(
        state.error,
        'Identify only works when both devices are on the same Wi-Fi.',
      );
    });

    test(
      'canRecognize false (missing capability) shows capability error copy',
      () async {
        fakeController.canRecognizeValue = false;
        fakeController.isConnectedValue = true;
        fakeController.isRelayValue = false;
        fakeController.capabilitiesValue = [];

        final flow = container.read(identifyFlowProvider.notifier);
        await flow.start();

        await _waitForStatus(container, IdentifyStatus.error);

        final state = container.read(identifyFlowProvider);
        expect(state.status, IdentifyStatus.error);
        expect(state.error, 'Update Spotilark on your PC to use Identify.');
      },
    );

    test('busy gate shows busy error copy', () async {
      fakeController.canRecognizeValue = true;
      // Make the first recognize slow
      final completer = Completer<RecognitionResult>();
      fakeController.recognizeResult = () => completer.future;

      final flow = container.read(identifyFlowProvider.notifier);
      // Start first one
      final firstStart = flow.start();

      // Wait for it to be busy (recording or sending)
      await _waitForStatus(container, IdentifyStatus.recording);

      // Immediately start second one - should be gated by isBusy
      await flow.start();
      await _waitForStatus(container, IdentifyStatus.error);

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.error);
      expect(state.error, 'Still listening to the last one…');

      // Clean up
      completer.complete(
        const RecognitionSuccess(
          key: 'k',
          title: 't',
          artist: 'a',
          album: 'al',
          score: 0.5,
        ),
      );
      await firstStart;
    });

    test('reset returns to idle', () async {
      fakeController.canRecognizeValue = true;
      fakeController.recognizeResult = () => Future.value(
        const RecognitionSuccess(
          key: 'k',
          title: 't',
          artist: 'a',
          album: 'al',
          score: 0.5,
        ),
      );

      final flow = container.read(identifyFlowProvider.notifier);
      await flow.start();
      await _waitForStatus(container, IdentifyStatus.done);

      flow.reset();

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.idle);
      expect(state.result, isNull);
      expect(state.error, isNull);
    });

    test('elapsed ticks while recording', () async {
      fakeController.canRecognizeValue = true;
      fakeController.recognizeResult = () => Future.value(
        const RecognitionSuccess(
          key: 'k',
          title: 't',
          artist: 'a',
          album: 'al',
          score: 0.5,
        ),
      );
      // A real capture takes seconds; hold the mic open long enough to observe
      // one tick, then let the flow finish normally.
      fakeMic.delay = const Duration(milliseconds: 1500);

      final flow = container.read(identifyFlowProvider.notifier);
      final startFuture = flow.start();

      await _waitForStatus(container, IdentifyStatus.recording);
      await Future.delayed(const Duration(milliseconds: 1100));
      await container.pump();

      final state = container.read(identifyFlowProvider);
      expect(state.status, IdentifyStatus.recording);
      expect(state.elapsed.inSeconds, greaterThanOrEqualTo(1));

      await startFuture;
      expect(container.read(identifyFlowProvider).status, IdentifyStatus.done);
    });
  });
}

/// Test double for ConnectClientController that allows controlling behavior.
class _TestConnectClientController extends ConnectClientController {
  _TestConnectClientController() : super();

  bool canRecognizeValue = true;
  bool isConnectedValue = true;
  bool isRelayValue = false;
  List<String> capabilitiesValue = [ConnectCapabilities.recognize];
  Future<RecognitionResult> Function()? recognizeResult;
  int recognizeCallCount = 0;

  @override
  ConnectClientState build() {
    return ConnectClientState(
      status: isConnectedValue
          ? ConnectClientStatus.connected
          : ConnectClientStatus.idle,
      route: isRelayValue ? ConnectClientRoute.relay : ConnectClientRoute.local,
      capabilities: capabilitiesValue,
      hostName: 'Test PC',
    );
  }

  @override
  bool get canRecognize => canRecognizeValue;

  @override
  Future<RecognitionResult> recognize({
    required Uint8List pcm,
    int sampleRate = 16000,
    required int durationMs,
    Duration timeout = const Duration(seconds: 20),
  }) {
    recognizeCallCount++;
    if (recognizeResult != null) {
      return recognizeResult!();
    }
    return Future.value(
      const RecognitionFailure(
        code: RecognitionFailure.noMatch,
        message: 'No match',
      ),
    );
  }
}

Future<void> _waitForStatus(
  ProviderContainer container,
  IdentifyStatus status,
) async {
  for (var i = 0; i < 50; i++) {
    final state = container.read(identifyFlowProvider);
    if (state.status == status) return;
    await Future.delayed(const Duration(milliseconds: 20));
    await container.pump();
  }
  // Final check
  final state = container.read(identifyFlowProvider);
  expect(state.status, status, reason: 'Timed out waiting for status $status');
}
