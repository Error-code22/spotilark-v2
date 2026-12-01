// M11 — phone-side Identify client tests.
///
/// Covers: the canRecognize gate, success round-trip, failure codes, timeout,
/// relay/missing-capability/not-connected refusals, empty audio, and that the
/// sent audio is raw PCM (the host adds the WAV header) and never leaks into a
/// failure message.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/connect/data/connect_providers.dart';
import 'package:spotilark/features/connect/data/connect_transport.dart';
import 'package:spotilark/features/connect/data/fake_connect_transport.dart';
import 'package:spotilark/features/connect/domain/connect_client_controller.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';
import 'package:spotilark/features/identify/domain/recognizer.dart';

/// A controller that starts in a fixed state, for the refusal gates.
class _FixedClient extends ConnectClientController {
  _FixedClient(this.initial);
  final ConnectClientState initial;

  @override
  ConnectClientState build() => initial;
}

Uint8List _pcm([int length = 3200]) =>
    Uint8List.fromList(List<int>.generate(length, (i) => i % 256));

void main() {
  group('ConnectClientState.canRecognize', () {
    test('true only when connected on the LAN with the capability', () {
      const state = ConnectClientState(
        status: ConnectClientStatus.connected,
        capabilities: [ConnectCapabilities.recognize],
      );
      expect(state.canRecognize, isTrue);
    });

    test('false before the connection is up', () {
      const state = ConnectClientState(status: ConnectClientStatus.idle);
      expect(state.canRecognize, isFalse);
    });

    test('false on the relay route', () {
      const state = ConnectClientState(
        status: ConnectClientStatus.connected,
        route: ConnectClientRoute.relay,
        capabilities: [ConnectCapabilities.recognize],
      );
      expect(state.canRecognize, isFalse);
    });

    test('false when the host did not advertise recognize', () {
      const state = ConnectClientState(
        status: ConnectClientStatus.connected,
        capabilities: [ConnectCapabilities.remoteControl],
      );
      expect(state.canRecognize, isFalse);
    });
  });

  group('ConnectClientController.recognize', () {
    late ProviderContainer container;
    late FakeConnectNetwork network;
    late FakeConnectClientTransport clientTransport;
    late FakeConnectHostTransport hostTransport;
    late ConnectClientController controller;
    late ConnectPeer peer;
    var disposed = false;

    setUp(() async {
      disposed = false;
      network = FakeConnectNetwork();
      clientTransport = network.createClient();
      hostTransport = network.createHost();
      await hostTransport.start();

      container = ProviderContainer(
        overrides: [
          connectClientTransportFactoryProvider.overrideWithValue(
            () => clientTransport,
          ),
          connectDeviceNameProvider.overrideWithValue('Pixel'),
          connectClockProvider.overrideWithValue(() => DateTime(2026, 11, 30)),
          connectLanProbeProvider.overrideWithValue((_, _) async => true),
          connectApprovalPollIntervalProvider.overrideWithValue(
            const Duration(milliseconds: 10),
          ),
          connectApprovalTimeoutProvider.overrideWithValue(
            const Duration(seconds: 5),
          ),
          databaseProvider.overrideWithValue(
            AppDatabase.forTesting(NativeDatabase.memory()),
          ),
        ],
      );
      controller = container.read(connectClientProvider.notifier);

      final peerFuture = hostTransport.peers.first;
      network.connect(clientTransport, hostTransport);
      await clientTransport.connect('192.168.1.10', hostTransport.port);
      peer = await peerFuture;
    });

    tearDown(() {
      if (!disposed) container.dispose();
    });

    Future<void> connect() async {
      await controller.pair(host: '192.168.1.10', port: 8787, code: '123456');
      await pumpEventQueue();
      peer.send(
        const ConnectPairRequired(
          reason: 'pairingRequired',
          attemptsRemaining: 5,
        ).toJson(),
      );
      await pumpEventQueue();
      peer.send(
        const ConnectPaired(
          token: 'token-1',
          hostId: 'host-1',
          hostName: 'Test PC',
        ).toJson(),
      );
      peer.send(
        const ConnectWelcome(
          hostId: 'host-1',
          hostName: 'Test PC',
          capabilities: ConnectCapabilities.all,
        ).toJson(),
      );
      await pumpEventQueue();
      expect(controller.state.isConnected, isTrue);
      expect(controller.state.canRecognize, isTrue);
    }

    test('success round-trip carries every field', () async {
      await connect();

      final future = controller.recognize(
        pcm: _pcm(),
        sampleRate: 16000,
        durationMs: 100,
      );
      await pumpEventQueue();

      final request = clientTransport.messagesOfType<ConnectRecognize>().single;
      expect(request.format, 'pcm16');
      expect(request.sampleRate, 16000);
      expect(request.durationMs, 100);
      // Raw PCM: the host writes the 44-byte WAV header, so sending one here
      // would double-wrap the clip and break recognition on the PC.
      expect(base64Decode(request.audio), _pcm());

      peer.send(
        ConnectRecognized(
          id: request.id,
          key: 'shazam-key-123',
          title: 'Test Song',
          artist: 'Test Artist',
          album: 'Test Album',
          artworkUrl: 'https://example.com/art.jpg',
          score: 0.94,
          matchedTrackId: 42,
        ).toJson(),
      );

      final result = await future;
      expect(result, isA<RecognitionSuccess>());
      final success = result as RecognitionSuccess;
      expect(success.key, 'shazam-key-123');
      expect(success.title, 'Test Song');
      expect(success.artist, 'Test Artist');
      expect(success.album, 'Test Album');
      expect(success.artworkUrl, 'https://example.com/art.jpg');
      expect(success.score, 0.94);
      expect(success.matchedTrackId, 42);
    });

    test('failure code and message pass through', () async {
      await connect();

      final future = controller.recognize(
        pcm: _pcm(),
        sampleRate: 16000,
        durationMs: 100,
      );
      await pumpEventQueue();
      final request = clientTransport.messagesOfType<ConnectRecognize>().single;

      peer.send(
        ConnectRecognizeFailed(
          id: request.id,
          code: ConnectRecognizeFailed.noMatch,
          message: 'No match found',
        ).toJson(),
      );

      final result = await future;
      expect(result, isA<RecognitionFailure>());
      final failure = result as RecognitionFailure;
      expect(failure.code, RecognitionFailure.noMatch);
      expect(failure.message, 'No match found');
    });

    test('unknown reply id does not complete the request', () async {
      await connect();

      final future = controller.recognize(
        pcm: _pcm(),
        sampleRate: 16000,
        durationMs: 100,
        timeout: const Duration(milliseconds: 60),
      );
      await pumpEventQueue();

      peer.send(
        const ConnectRecognized(id: 'wrong-id', key: 'k', title: 't').toJson(),
      );

      await expectLater(future, throwsA(isA<TimeoutException>()));
    });

    test('short timeout throws TimeoutException', () async {
      await connect();

      final future = controller.recognize(
        pcm: _pcm(),
        sampleRate: 16000,
        durationMs: 100,
        timeout: const Duration(milliseconds: 50),
      );

      await expectLater(future, throwsA(isA<TimeoutException>()));
    });

    test('relay route refuses without sending', () async {
      final relayContainer = ProviderContainer(
        overrides: [
          connectClientProvider.overrideWith(
            () => _FixedClient(
              const ConnectClientState(
                status: ConnectClientStatus.connected,
                route: ConnectClientRoute.relay,
                capabilities: ConnectCapabilities.all,
              ),
            ),
          ),
        ],
      );
      addTearDown(relayContainer.dispose);

      final relay = relayContainer.read(connectClientProvider.notifier);
      await expectLater(
        relay.recognize(pcm: _pcm(), sampleRate: 16000, durationMs: 100),
        throwsA(
          isA<ConnectProtocolException>().having(
            (e) => e.message,
            'message',
            'Identify only works when both devices are on the same Wi-Fi.',
          ),
        ),
      );
    });

    test('missing capability refuses', () async {
      final noCapContainer = ProviderContainer(
        overrides: [
          connectClientProvider.overrideWith(
            () => _FixedClient(
              const ConnectClientState(
                status: ConnectClientStatus.connected,
                capabilities: [ConnectCapabilities.remoteControl],
              ),
            ),
          ),
        ],
      );
      addTearDown(noCapContainer.dispose);

      final noCap = noCapContainer.read(connectClientProvider.notifier);
      await expectLater(
        noCap.recognize(pcm: _pcm(), sampleRate: 16000, durationMs: 100),
        throwsA(
          isA<ConnectProtocolException>().having(
            (e) => e.message,
            'message',
            'This PC cannot identify music.',
          ),
        ),
      );
    });

    test('not connected refuses', () async {
      final idleContainer = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(
            AppDatabase.forTesting(NativeDatabase.memory()),
          ),
        ],
      );
      addTearDown(idleContainer.dispose);

      final idle = idleContainer.read(connectClientProvider.notifier);
      await expectLater(
        idle.recognize(pcm: _pcm(), sampleRate: 16000, durationMs: 100),
        throwsA(
          isA<ConnectProtocolException>().having(
            (e) => e.message,
            'message',
            'Connect to a PC first.',
          ),
        ),
      );
    });

    test('empty audio fails before sending', () async {
      await connect();

      final result = await controller.recognize(
        pcm: Uint8List(0),
        sampleRate: 16000,
        durationMs: 0,
      );

      expect(result, isA<RecognitionFailure>());
      final failure = result as RecognitionFailure;
      expect(failure.code, RecognitionFailure.unavailable);
      expect(failure.message, 'No audio was captured.');
      expect(clientTransport.messagesOfType<ConnectRecognize>(), isEmpty);
    });

    test('audio never appears in a failure message', () async {
      await connect();
      final pcm = _pcm();
      final audioBase64 = base64Encode(pcm);

      final future = controller.recognize(
        pcm: pcm,
        sampleRate: 16000,
        durationMs: 100,
      );
      await pumpEventQueue();
      final request = clientTransport.messagesOfType<ConnectRecognize>().single;

      peer.send(
        ConnectRecognizeFailed(
          id: request.id,
          code: ConnectRecognizeFailed.noMatch,
          message: 'No match',
        ).toJson(),
      );

      final failure = await future as RecognitionFailure;
      expect(failure.message, isNot(contains(audioBase64)));
      expect(failure.toString(), isNot(contains(audioBase64)));
    });

    test('a lost connection completes pending work as unavailable', () async {
      await connect();

      final future = controller.recognize(
        pcm: _pcm(),
        sampleRate: 16000,
        durationMs: 100,
        timeout: const Duration(seconds: 10),
      );
      await pumpEventQueue();

      await controller.disconnect();

      final result = await future;
      expect(result, isA<RecognitionFailure>());
      final failure = result as RecognitionFailure;
      expect(failure.code, RecognitionFailure.unavailable);
      expect(failure.message, 'The connection to your PC was lost.');
    });

    test('dispose completes pending work as unavailable', () async {
      await connect();

      final future = controller.recognize(
        pcm: _pcm(),
        sampleRate: 16000,
        durationMs: 100,
        timeout: const Duration(seconds: 10),
      );
      await pumpEventQueue();

      container.dispose();
      disposed = true;

      final result = await future;
      expect(result, isA<RecognitionFailure>());
      final failure = result as RecognitionFailure;
      expect(failure.code, RecognitionFailure.unavailable);
      expect(failure.message, 'The connection to your PC was lost.');
    });
  });
}
