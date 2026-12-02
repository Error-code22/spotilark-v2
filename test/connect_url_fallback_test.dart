/// Focused test for the "phone resolves the direct audio URL" fast path:
/// a `kind:'url'` ConnectPlayTrack whose bridge play throws and carries a
/// `videoId` must fall back to the YouTube (yt-dlp) path.
library;

import 'dart:async';
import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/connect/data/connect_providers.dart';
import 'package:spotilark/features/connect/data/connect_transport.dart';
import 'package:spotilark/features/connect/domain/connect_models.dart';
import 'package:spotilark/features/connect/domain/connect_playback_bridge.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';

void main() {
  group('Connect host URL fast-path fallback', () {
    test(
      'url playTrack that throws falls back to youtube when videoId present',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        final bridge = _FallbackBridge();
        // First playTrack (kind:'url') throws; the second (kind:'youtube')
        // succeeds, proving the fallback happened.
        bridge.failNextPlayTrack = true;

        final transport = _MinimalHostTransport();
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            connectHostTransportFactoryProvider.overrideWithValue(
              () => transport,
            ),
            connectPlaybackBridgeProvider.overrideWithValue(bridge),
            connectDeviceNameProvider.overrideWithValue('Test PC'),
            connectClockProvider.overrideWithValue(
              () => DateTime(2026, 11, 16, 12),
            ),
            connectRandomProvider.overrideWithValue(Random(1)),
          ],
        );
        addTearDown(container.dispose);

        final host = container.read(connectHostProvider.notifier);
        await host.start();
        expect(container.read(connectHostProvider).isListening, isTrue);

        final peer = transport.newPeer();
        await pumpEventQueue();

        // Pair the peer so it is authenticated.
        peer.receive(
          const ConnectHello(
            deviceId: 'phone-1',
            deviceName: 'Pixel',
            deviceType: ConnectDeviceType.mobile,
          ),
        );
        await pumpEventQueue();
        expect(
          peer.messagesOfType<ConnectPairRequired>().last.reason,
          'pairingRequired',
        );

        peer.receive(
          ConnectPairRequest(
            code: container.read(connectHostProvider).pairingCode!,
            deviceId: 'phone-1',
            deviceName: 'Pixel',
            deviceType: ConnectDeviceType.mobile,
          ),
        );
        await pumpEventQueue();
        expect(peer.messagesOfType<ConnectPaired>(), isNotEmpty);

        // Send a kind:'url' playTrack with a videoId. The bridge's first
        // playTrack throws, so the host must fall through to youtube.
        peer.receive(
          ConnectPlayTrack(
            trackRef: <String, dynamic>{
              'kind': 'url',
              'id': 'https://example.test/direct-audio.m4a',
              'videoId': 'abcdefghijk',
              'artist': 'The Artist',
              'title': 'The Title',
              'query': 'The Artist The Title',
              'durationMs': 240000,
            },
            quality: 'balanced128',
          ),
        );
        await pumpEventQueue();

        // The bridge must have seen two playTrack calls: the original url
        // (which threw) and the youtube fallback (which succeeded).
        expect(bridge.playTrackRequests, hasLength(2));
        expect(bridge.playTrackRequests[0].trackRef['kind'], 'url');
        expect(bridge.playTrackRequests[0].trackRef['id'],
            'https://example.test/direct-audio.m4a');
        expect(bridge.playTrackRequests[1].trackRef['kind'], 'youtube');
        expect(bridge.playTrackRequests[1].trackRef['id'], 'abcdefghijk');

        // The phone must not receive a playTrackFailed (fallback succeeded).
        expect(peer.messagesOfType<ConnectPlayTrackFailed>(), isEmpty);
      },
    );

    test(
      'url playTrack that throws with no videoId rethrows and fails',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        final bridge = _FallbackBridge();
        bridge.failNextPlayTrack = true;

        final transport = _MinimalHostTransport();
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            connectHostTransportFactoryProvider.overrideWithValue(
              () => transport,
            ),
            connectPlaybackBridgeProvider.overrideWithValue(bridge),
            connectDeviceNameProvider.overrideWithValue('Test PC'),
            connectClockProvider.overrideWithValue(
              () => DateTime(2026, 11, 16, 12),
            ),
            connectRandomProvider.overrideWithValue(Random(1)),
          ],
        );
        addTearDown(container.dispose);

        final host = container.read(connectHostProvider.notifier);
        await host.start();

        final peer = transport.newPeer();
        await pumpEventQueue();

        peer.receive(
          const ConnectHello(
            deviceId: 'phone-2',
            deviceName: 'Pixel',
            deviceType: ConnectDeviceType.mobile,
          ),
        );
        await pumpEventQueue();

        peer.receive(
          ConnectPairRequest(
            code: container.read(connectHostProvider).pairingCode!,
            deviceId: 'phone-2',
            deviceName: 'Pixel',
            deviceType: ConnectDeviceType.mobile,
          ),
        );
        await pumpEventQueue();
        expect(peer.messagesOfType<ConnectPaired>(), isNotEmpty);

        // kind:'url' with no videoId: bridge throws, no fallback, phone gets
        // a playTrackFailed.
        peer.receive(
          ConnectPlayTrack(
            trackRef: <String, dynamic>{
              'kind': 'url',
              'id': 'https://example.test/direct-audio.m4a',
              'artist': 'The Artist',
              'title': 'The Title',
            },
            quality: 'balanced128',
          ),
        );
        await pumpEventQueue();

        expect(bridge.playTrackRequests, hasLength(1));
        final failed = peer.messagesOfType<ConnectPlayTrackFailed>().single;
        expect(failed.code, ConnectPlayTrackFailed.unavailable);
      },
    );
  });
}

/// A fake bridge that records playTrack requests and can fail the next one.
class _FallbackBridge implements ConnectPlaybackBridge {
  _FallbackBridge();

  bool failNextPlayTrack = false;
  final List<ConnectPlayTrack> playTrackRequests = <ConnectPlayTrack>[];

  @override
  ConnectPlaybackSnapshot snapshot() => const ConnectPlaybackSnapshot();

  @override
  Future<void> execute(ConnectCommand command) async {}

  @override
  Future<void> playOnline(ConnectPlayOnline request) async {}

  @override
  Future<String> playTrack(
    ConnectPlayTrack request, {
    required String peerId,
  }) async {
    playTrackRequests.add(request);
    if (failNextPlayTrack) {
      failNextPlayTrack = false;
      throw ConnectPlayTrackFailed(
        requestId: 'req-1',
        code: ConnectPlayTrackFailed.unavailable,
        message: 'direct URL playback failed',
      );
    }
    return 'request-id';
  }

  @override
  Future<ConnectMediaResolution> resolve(ConnectResolve request) async {
    return ConnectMediaResolution(
      videoId: request.videoId,
      streamUrl: 'https://example.test/${request.videoId}.m4a',
    );
  }
}

/// A minimal fake host transport that emits peers on a stream.
class _MinimalHostTransport implements ConnectHostTransport {
  _MinimalHostTransport();

  final StreamController<ConnectPeer> _peersController =
      StreamController<ConnectPeer>.broadcast();
  final List<_MinimalPeer> _peers = <_MinimalPeer>[];
  int _port = 0;

  @override
  Stream<ConnectPeer> get peers => _peersController.stream;

  @override
  int get port => _port;

  @override
  List<String> get addresses => const ['192.168.1.20'];

  @override
  Future<void> start({int port = 8787}) async {
    _port = port;
  }

  @override
  Future<void> stop() async {
    for (final peer in _peers) {
      await peer.close();
    }
    _peers.clear();
    await _peersController.close();
  }

  _MinimalPeer newPeer() {
    final peer = _MinimalPeer('peer-${_peers.length + 1}');
    _peers.add(peer);
    _peersController.add(peer);
    return peer;
  }
}

class _MinimalPeer implements ConnectPeer {
  _MinimalPeer(this.id);

  @override
  final String id;

  @override
  final String label = '192.168.1.42';

  final StreamController<Map<String, dynamic>> _incoming =
      StreamController<Map<String, dynamic>>.broadcast();
  final List<Map<String, dynamic>> sent = <Map<String, dynamic>>[];
  bool closed = false;

  @override
  Stream<Map<String, dynamic>> get messages => _incoming.stream;

  @override
  void send(Map<String, dynamic> message) => sent.add(message);

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _incoming.close();
  }

  void receive(ConnectMessage message) {
    if (!_incoming.isClosed) _incoming.add(message.toJson());
  }

  List<T> messagesOfType<T extends ConnectMessage>() {
    return sent
        .map(ConnectMessage.decode)
        .whereType<T>()
        .toList(growable: false);
  }
}
