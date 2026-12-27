/// Unit tests for the M13 room frames: round-trip, lenient decode, pong time.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';

void main() {
  group('ConnectCapabilities.liveRoom', () {
    test('is in all but not legacy', () {
      expect(ConnectCapabilities.all, contains(ConnectCapabilities.liveRoom));
      expect(
        ConnectCapabilities.legacy,
        isNot(contains(ConnectCapabilities.liveRoom)),
      );
    });

    test('supports helper finds liveRoom', () {
      expect(
        ConnectCapabilities.supports(
          ConnectCapabilities.all,
          ConnectCapabilities.liveRoom,
        ),
        isTrue,
      );
    });
  });

  group('ConnectPong.serverTimeMs', () {
    test('round-trips with optional serverTimeMs', () {
      final pong = ConnectPong(sentAtMs: 1000, serverTimeMs: 2000);
      final decoded = ConnectMessage.decode(pong.toJson()) as ConnectPong;
      expect(decoded.sentAtMs, 1000);
      expect(decoded.serverTimeMs, 2000);
    });

    test('round-trips without serverTimeMs (older peer)', () {
      final pong = ConnectPong(sentAtMs: 1000);
      final decoded = ConnectMessage.decode(pong.toJson()) as ConnectPong;
      expect(decoded.serverTimeMs, isNull);
    });

    test('decodes serverTimeMs leniently from JSON', () {
      final json = {
        'v': connectProtocolVersion,
        'type': 'pong',
        'payload': {'sentAtMs': '1000', 'serverTimeMs': '2000'},
      };
      final decoded = ConnectMessage.decode(json) as ConnectPong;
      expect(decoded.sentAtMs, 1000);
      expect(decoded.serverTimeMs, 2000);
    });
  });

  group('Room frames round-trip', () {
    test('roomJoin round-trips', () {
      const original = ConnectRoomJoin(code: 'K7M2QX', displayName: 'Sam');
      final decoded =
          ConnectMessage.decode(original.toJson()) as ConnectRoomJoin;
      expect(decoded.code, 'K7M2QX');
      expect(decoded.displayName, 'Sam');
    });

    test('roomJoin lenient decode (missing displayName defaults)', () {
      final json = {
        'v': connectProtocolVersion,
        'type': 'roomJoin',
        'payload': {'code': 'K7M2QX'},
      };
      final decoded = ConnectMessage.decode(json) as ConnectRoomJoin;
      expect(decoded.code, 'K7M2QX');
      expect(decoded.displayName, 'Listener');
    });

    test('roomWelcome round-trips with listeners and state', () {
      const original = ConnectRoomWelcome(
        roomId: 'room-1',
        code: 'K7M2QX',
        hostName: "Droner's PC",
        role: 'guest',
        listeners: [
          RoomListener(id: 'dev_a', name: 'Droner', isHost: true),
          RoomListener(id: 'dev_b', name: 'Sam', isHost: false),
        ],
        state: RoomState(
          roomId: 'room-1',
          seq: 1,
          serverTimeMs: 1_795_000_000_000,
          playing: false,
          positionMs: 0,
          durationMs: 214000,
          track: null,
          listeners: [],
        ),
      );
      final decoded =
          ConnectMessage.decode(original.toJson()) as ConnectRoomWelcome;
      expect(decoded.roomId, 'room-1');
      expect(decoded.code, 'K7M2QX');
      expect(decoded.hostName, "Droner's PC");
      expect(decoded.role, 'guest');
      expect(decoded.listeners, hasLength(2));
      expect(decoded.listeners.first.name, 'Droner');
      expect(decoded.listeners.first.isHost, isTrue);
      expect(decoded.state.seq, 1);
      expect(decoded.state.playing, isFalse);
    });

    test('roomState round-trips with a track', () {
      const original = ConnectRoomState(
        roomId: 'room-1',
        seq: 42,
        serverTimeMs: 1_795_000_000_000,
        playing: true,
        positionMs: 41230,
        durationMs: 214000,
        track: RoomTrack(
          source: 'youtube',
          id: 'dQw4w9WgXcQ',
          title: 'Never Gonna Give You Up',
          artist: 'Rick Astley',
          durationMs: 214000,
          artUrl: null,
        ),
        listeners: [RoomListener(id: 'dev_a', name: 'Droner', isHost: true)],
      );
      final decoded =
          ConnectMessage.decode(original.toJson()) as ConnectRoomState;
      expect(decoded.seq, 42);
      expect(decoded.playing, isTrue);
      expect(decoded.positionMs, 41230);
      expect(decoded.track, isNotNull);
      expect(decoded.track!.source, 'youtube');
      expect(decoded.track!.id, 'dQw4w9WgXcQ');
      expect(decoded.listeners, hasLength(1));
    });

    test('RoomTrack carries optional LAN relayed stream fields', () {
      const track = RoomTrack(
        source: 'youtube',
        id: 'dQw4w9WgXcQ',
        title: 'Never Gonna Give You Up',
        artist: 'Rick Astley',
        durationMs: 214000,
        streamUrl:
            'https://rr1---sn-test.googlevideo.com/videoplayback?expire=9999999999&itag=140',
        streamHeaders: {'User-Agent': 'Spotilark'},
      );
      final decoded = RoomTrack.fromJson(track.toJson());
      expect(decoded, track);
      expect(decoded.streamUrl, track.streamUrl);
      expect(decoded.streamHeaders, {'User-Agent': 'Spotilark'});

      // Older senders omit the fields; decode must stay lenient.
      final legacy = RoomTrack.fromJson({
        'source': 'youtube',
        'id': 'abc',
        'title': 'Legacy',
        'artist': '',
        'durationMs': 1000,
      });
      expect(legacy.streamUrl, isNull);
      expect(legacy.streamHeaders, isNull);
      expect(track == legacy, isFalse);
    });

    test('roomClosed round-trips with reason', () {
      const original = ConnectRoomClosed(reason: 'ended');
      final decoded =
          ConnectMessage.decode(original.toJson()) as ConnectRoomClosed;
      expect(decoded.reason, 'ended');
    });

    test('roomClosed lenient decode defaults reason to ended', () {
      final json = {
        'v': connectProtocolVersion,
        'type': 'roomClosed',
        'payload': {},
      };
      final decoded = ConnectMessage.decode(json) as ConnectRoomClosed;
      expect(decoded.reason, 'ended');
    });
  });

  group('RoomTrack', () {
    test('round-trips local track', () {
      const original = RoomTrack(
        source: 'local',
        id: '8123',
        title: 'Song',
        artist: 'Artist',
        durationMs: 214000,
        artUrl: null,
      );
      final decoded =
          ConnectMessage.decode(
                const ConnectRoomState(
                  roomId: 'r',
                  seq: 1,
                  serverTimeMs: 0,
                  playing: false,
                  positionMs: 0,
                  durationMs: 0,
                  track: original,
                  listeners: [],
                ).toJson(),
              )
              as ConnectRoomState;
      expect(decoded.track, original);
    });

    test('fromJson leniently defaults missing fields', () {
      final track = RoomTrack.fromJson({});
      expect(track.source, 'local');
      expect(track.id, '');
      expect(track.title, '');
      expect(track.artist, '');
      expect(track.durationMs, 0);
      expect(track.artUrl, isNull);
    });
  });

  group('RoomListener', () {
    test('round-trips', () {
      const original = RoomListener(id: 'dev_a', name: 'Sam', isHost: false);
      final decoded =
          ConnectMessage.decode(
                const ConnectRoomWelcome(
                  roomId: 'r',
                  code: 'c',
                  hostName: 'h',
                  role: 'guest',
                  listeners: [original],
                  state: RoomState(
                    roomId: 'r',
                    seq: 1,
                    serverTimeMs: 0,
                    playing: false,
                    positionMs: 0,
                    durationMs: 0,
                    listeners: [],
                  ),
                ).toJson(),
              )
              as ConnectRoomWelcome;
      expect(decoded.listeners, hasLength(1));
      expect(decoded.listeners.first, original);
    });

    test('fromJson leniently defaults missing fields', () {
      final listener = RoomListener.fromJson({});
      expect(listener.id, '');
      expect(listener.name, 'Listener');
      expect(listener.isHost, isFalse);
    });
  });

  group('Room state snapshot', () {
    test('RoomState round-trips and equals', () {
      const original = RoomState(
        roomId: 'room-1',
        seq: 7,
        serverTimeMs: 1_795_000_000_000,
        playing: true,
        positionMs: 5000,
        durationMs: 214000,
        track: null,
        listeners: [],
      );
      final decoded = RoomState.fromJson(original.toJson());
      expect(decoded, original);
    });

    test('RoomState lenient decode of missing fields', () {
      final state = RoomState.fromJson({'roomId': 'r'});
      expect(state.roomId, 'r');
      expect(state.seq, 0);
      expect(state.serverTimeMs, 0);
      expect(state.playing, isFalse);
      expect(state.positionMs, 0);
      expect(state.durationMs, 0);
      expect(state.track, isNull);
      expect(state.listeners, isEmpty);
    });

    test('unknown frame types still decode to ConnectUnknown', () {
      final message = ConnectMessage.decode({
        'v': connectProtocolVersion,
        'type': 'roomFuture',
        'payload': {'x': 1},
      });
      expect(message, isA<ConnectUnknown>());
      expect((message as ConnectUnknown).type, 'roomFuture');
    });
  });
}
