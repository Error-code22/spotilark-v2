import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';
import 'package:spotilark/features/connect/domain/live_room_guest_controller.dart';
import 'package:spotilark/features/live/live_providers.dart';

const _hostListener = RoomListener(id: 'host', name: 'Studio PC', isHost: true);
const _guestListener = RoomListener(
  id: 'guest',
  name: 'Phone',
  isHost: false,
);
const _listeners = <RoomListener>[_hostListener, _guestListener];

const _track = RoomTrack(
  source: 'youtube',
  id: 'abc',
  title: 'Toxic',
  artist: 'BoyWithUke',
  durationMs: 168000,
);

/// Fake Spotilark host: speaks JSON text frames exactly like the LAN
/// transport, replies to hello with pairRequired, and accepts roomJoin when
/// the code matches [expectedCode].
Future<HttpServer> _fakeHost({required String expectedCode}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    if (!WebSocketTransformer.isUpgradeRequest(request)) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    final socket = await WebSocketTransformer.upgrade(request);
    socket.listen((data) {
      final ConnectMessage message;
      try {
        message = ConnectMessage.decode(
          jsonDecode(data as String) as Map<String, dynamic>,
        );
      } catch (_) {
        socket.add(
          jsonEncode(
            const ConnectError(code: 'badFrame', message: 'bad frame').toJson(),
          ),
        );
        return;
      }
      if (message is ConnectHello) {
        socket.add(
          jsonEncode(
            const ConnectPairRequired(reason: 'pairingRequired').toJson(),
          ),
        );
      } else if (message is ConnectRoomJoin) {
        if (message.code != expectedCode) {
          socket.add(
            jsonEncode(
              const ConnectError(
                code: 'badCode',
                message: 'No live room with that code.',
              ).toJson(),
            ),
          );
          return;
        }
        socket.add(
          jsonEncode(
            const ConnectRoomWelcome(
              roomId: 'room-1',
              code: 'K7M2QX',
              hostName: 'Studio PC',
              role: 'guest',
              listeners: _listeners,
              state: RoomState(
                roomId: 'room-1',
                seq: 0,
                serverTimeMs: 1000,
                playing: true,
                positionMs: 1000,
                durationMs: 168000,
                track: _track,
                listeners: _listeners,
              ),
            ).toJson(),
          ),
        );
        socket.add(
          jsonEncode(
            const ConnectRoomState(
              roomId: 'room-1',
              seq: 1,
              serverTimeMs: 2000,
              playing: true,
              positionMs: 2500,
              durationMs: 168000,
              track: _track,
              listeners: _listeners,
            ).toJson(),
          ),
        );
      }
    });
  });
  return server;
}

Future<LiveRoomGuestState> _waitFor(
  ProviderContainer container,
  bool Function(LiveRoomGuestState) predicate, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    final state = container.read(liveRoomGuestProvider);
    if (predicate(state)) return state;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  return container.read(liveRoomGuestProvider);
}

void main() {
  test('join sends JSON text frames and joins the room', () async {
    final server = await _fakeHost(expectedCode: 'K7M2QX');
    addTearDown(server.close);
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(liveRoomGuestProvider.notifier);
    await notifier.join(
      host: '127.0.0.1',
      port: server.port,
      code: 'K7M2QX',
      displayName: 'Phone',
    );

    final state = await _waitFor(
      container,
      (s) => s.status == LiveRoomStatus.joined && s.latestRoomState.seq >= 1,
    );

    expect(state.status, LiveRoomStatus.joined);
    expect(state.hostName, 'Studio PC');
    expect(state.roomId, 'room-1');
    expect(state.latestRoomState.track?.title, 'Toxic');
    expect(state.latestRoomState.positionMs, 2500);
    expect(state.latestRoomState.seq, 1);

    notifier.leave();
    expect(container.read(liveRoomGuestProvider).status, LiveRoomStatus.idle);
  });

  test('wrong code surfaces the host error message', () async {
    final server = await _fakeHost(expectedCode: 'K7M2QX');
    addTearDown(server.close);
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(liveRoomGuestProvider.notifier);
    await notifier.join(
      host: '127.0.0.1',
      port: server.port,
      code: 'AAAAAA',
      displayName: 'Phone',
    );

    final state = await _waitFor(
      container,
      (s) => s.status == LiveRoomStatus.error,
    );

    expect(state.status, LiveRoomStatus.error);
    expect(state.error, contains('No live room'));
  });

  test('unreachable host becomes an error state instead of throwing', () async {
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final closedPort = probe.port;
    await probe.close();
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(liveRoomGuestProvider.notifier);
    await notifier.join(
      host: '127.0.0.1',
      port: closedPort,
      code: 'K7M2QX',
      displayName: 'Phone',
    );

    final state = container.read(liveRoomGuestProvider);
    expect(state.status, LiveRoomStatus.error);
    expect(state.error, isNotNull);
  });
}
