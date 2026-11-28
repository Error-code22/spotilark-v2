import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/connect/domain/connect_models.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';

void main() {
  group('Connect protocol v1', () {
    test('round-trips hello, pair and welcome frames', () {
      final hello = ConnectMessage.decode(
        const ConnectHello(
          deviceId: 'phone-1',
          deviceName: 'Pixel',
          deviceType: ConnectDeviceType.mobile,
          token: 'token-1',
        ).toJson(),
      );
      expect(hello, isA<ConnectHello>());
      final decodedHello = hello as ConnectHello;
      expect(decodedHello.deviceId, 'phone-1');
      expect(decodedHello.token, 'token-1');
      expect(decodedHello.capabilities, ConnectCapabilities.all);

      final pair =
          ConnectMessage.decode(
                const ConnectPairRequest(
                  code: '123456',
                  deviceId: 'phone-1',
                  deviceName: 'Pixel',
                  deviceType: ConnectDeviceType.mobile,
                ).toJson(),
              )
              as ConnectPairRequest;
      expect(pair.code, '123456');

      final paired =
          ConnectMessage.decode(
                const ConnectPaired(
                  token: 'token-2',
                  hostId: 'host-1',
                  hostName: 'Studio PC',
                ).toJson(),
              )
              as ConnectPaired;
      expect(paired.hostName, 'Studio PC');

      final welcome =
          ConnectMessage.decode(
                const ConnectWelcome(
                  hostId: 'host-1',
                  hostName: 'Studio PC',
                  capabilities: [ConnectCapabilities.remoteControl],
                  playback: ConnectPlaybackSnapshot(
                    playing: true,
                    positionMs: 12000,
                    durationMs: 180000,
                    mediaId: 'youtube:abc',
                    title: 'A song',
                    artist: 'An artist',
                    index: 0,
                    queueLength: 1,
                    canNext: false,
                    canPrevious: false,
                  ),
                ).toJson(),
              )
              as ConnectWelcome;
      expect(welcome.playback.title, 'A song');
      expect(welcome.playback.positionMs, 12000);
      expect(welcome.capabilities, [ConnectCapabilities.remoteControl]);
    });

    test('round-trips commands, state, resolve results and errors', () {
      final seek =
          ConnectMessage.decode(
                const ConnectCommand(
                  action: ConnectCommandAction.seek,
                  positionMs: 42000,
                ).toJson(),
              )
              as ConnectCommand;
      expect(seek.action, ConnectCommandAction.seek);
      expect(seek.positionMs, 42000);

      final state =
          ConnectMessage.decode(
                const ConnectState(
                  stateSeq: 7,
                  playback: ConnectPlaybackSnapshot(
                    playing: false,
                    positionMs: 5000,
                    durationMs: 60000,
                    title: 'Song',
                  ),
                ).toJson(),
              )
              as ConnectState;
      expect(state.stateSeq, 7);
      expect(state.playback.playing, isFalse);

      final resolved =
          ConnectMessage.decode(
                const ConnectResolved(
                  requestId: 'req-1',
                  resolution: ConnectMediaResolution(
                    videoId: 'abc',
                    streamUrl: 'https://example.test/audio',
                    headers: {'User-Agent': 'test'},
                    title: 'Song',
                    durationMs: 60000,
                  ),
                ).toJson(),
              )
              as ConnectResolved;
      expect(resolved.resolution?.streamUrl, 'https://example.test/audio');
      expect(resolved.resolution?.headers['User-Agent'], 'test');

      final failed =
          ConnectMessage.decode(
                const ConnectResolved(
                  requestId: 'req-2',
                  error: 'No stream',
                ).toJson(),
              )
              as ConnectResolved;
      expect(failed.resolution, isNull);
      expect(failed.error, 'No stream');

      final error =
          ConnectMessage.decode(
                const ConnectError(
                  code: 'authRequired',
                  message: 'Pair first',
                  requestId: 'req-3',
                ).toJson(),
              )
              as ConnectError;
      expect(error.code, 'authRequired');
      expect(error.requestId, 'req-3');
    });

    test('ping and pong carry the original timestamp', () {
      final ping =
          ConnectMessage.decode(const ConnectPing(sentAtMs: 1234).toJson())
              as ConnectPing;
      final pong =
          ConnectMessage.decode(ConnectPong(sentAtMs: ping.sentAtMs).toJson())
              as ConnectPong;
      expect(pong.sentAtMs, 1234);
    });

    test('unknown message types decode to ConnectUnknown', () {
      final message = ConnectMessage.decode({
        'v': connectProtocolVersion,
        'type': 'futureThing',
        'payload': {'x': 1},
      });
      expect(message, isA<ConnectUnknown>());
      expect((message as ConnectUnknown).type, 'futureThing');
      expect(message.payload['x'], 1);
    });

    test('wrong protocol version is rejected', () {
      expect(
        () => ConnectMessage.decode({
          'v': 99,
          'type': 'hello',
          'payload': {
            'deviceId': 'phone-1',
            'deviceName': 'Pixel',
            'deviceType': 'mobile',
          },
        }),
        throwsA(isA<ConnectProtocolException>()),
      );
    });

    test('malformed frames and payloads are rejected', () {
      expect(
        () => ConnectMessage.decode('not a map'),
        throwsA(isA<ConnectProtocolException>()),
      );
      expect(
        () => ConnectMessage.decode({
          'v': connectProtocolVersion,
          'type': 'pair',
          'payload': {'code': '123456'},
        }),
        throwsA(isA<ConnectProtocolException>()),
      );
      expect(
        () => ConnectMessage.decode({
          'v': connectProtocolVersion,
          'type': 'command',
          'payload': {'action': 'dance'},
        }),
        throwsA(isA<ConnectProtocolException>()),
      );
    });

    test('playOnline keeps the metadata hint', () {
      final play =
          ConnectMessage.decode(
                const ConnectPlayOnline(
                  videoId: 'abc',
                  quality: 'dataSaver64',
                  title: 'A video',
                  uploader: 'Uploader',
                  durationMs: 90000,
                  thumbnailUrl: 'https://example.test/thumb.jpg',
                ).toJson(),
              )
              as ConnectPlayOnline;
      expect(play.videoId, 'abc');
      expect(play.quality, 'dataSaver64');
      expect(play.durationMs, 90000);
    });

    test('missing capabilities field decodes to legacy trio', () {
      final helloJson = {
        'v': connectProtocolVersion,
        'type': 'hello',
        'payload': {
          'deviceId': 'phone-1',
          'deviceName': 'Pixel',
          'deviceType': 'mobile',
        },
      };
      final hello = ConnectMessage.decode(helloJson) as ConnectHello;
      expect(hello.capabilities, ConnectCapabilities.legacy);
      expect(hello.capabilities.length, 3);
      expect(
        hello.capabilities,
        containsAll([
          ConnectCapabilities.remoteControl,
          ConnectCapabilities.playOnHost,
          ConnectCapabilities.resolveDelegate,
        ]),
      );

      final welcomeJson = {
        'v': connectProtocolVersion,
        'type': 'welcome',
        'payload': {
          'hostId': 'host-1',
          'hostName': 'Studio PC',
          'playback': ConnectPlaybackSnapshot.idle.toJson(),
        },
      };
      final welcome = ConnectMessage.decode(welcomeJson) as ConnectWelcome;
      expect(welcome.capabilities, ConnectCapabilities.legacy);
      expect(welcome.capabilities.length, 3);
    });

    test('explicit empty capabilities list stays empty', () {
      final helloJson = {
        'v': connectProtocolVersion,
        'type': 'hello',
        'payload': {
          'deviceId': 'phone-1',
          'deviceName': 'Pixel',
          'deviceType': 'mobile',
          'capabilities': <String>[],
        },
      };
      final hello = ConnectMessage.decode(helloJson) as ConnectHello;
      expect(hello.capabilities, isEmpty);

      final welcomeJson = {
        'v': connectProtocolVersion,
        'type': 'welcome',
        'payload': {
          'hostId': 'host-1',
          'hostName': 'Studio PC',
          'capabilities': <String>[],
          'playback': ConnectPlaybackSnapshot.idle.toJson(),
        },
      };
      final welcome = ConnectMessage.decode(welcomeJson) as ConnectWelcome;
      expect(welcome.capabilities, isEmpty);
    });

    test('explicit capabilities list round-trips unchanged', () {
      const customCaps = [ConnectCapabilities.remoteControl, 'custom-cap'];
      final helloJson = {
        'v': connectProtocolVersion,
        'type': 'hello',
        'payload': {
          'deviceId': 'phone-1',
          'deviceName': 'Pixel',
          'deviceType': 'mobile',
          'capabilities': customCaps,
        },
      };
      final hello = ConnectMessage.decode(helloJson) as ConnectHello;
      expect(hello.capabilities, customCaps);

      final welcomeJson = {
        'v': connectProtocolVersion,
        'type': 'welcome',
        'payload': {
          'hostId': 'host-1',
          'hostName': 'Studio PC',
          'capabilities': customCaps,
          'playback': ConnectPlaybackSnapshot.idle.toJson(),
        },
      };
      final welcome = ConnectMessage.decode(welcomeJson) as ConnectWelcome;
      expect(welcome.capabilities, customCaps);
    });

    test('ConnectCapabilities.all includes identify and remote-library', () {
      expect(ConnectCapabilities.all, contains(ConnectCapabilities.identify));
      expect(
        ConnectCapabilities.all,
        contains(ConnectCapabilities.remoteLibrary),
      );
      expect(ConnectCapabilities.all.length, 5);
    });

    test('unknown capability strings from newer peer are preserved', () {
      const futureCaps = [
        ConnectCapabilities.remoteControl,
        'future-capability-xyz',
        ConnectCapabilities.identify,
      ];
      final helloJson = {
        'v': connectProtocolVersion,
        'type': 'hello',
        'payload': {
          'deviceId': 'phone-1',
          'deviceName': 'Pixel',
          'deviceType': 'mobile',
          'capabilities': futureCaps,
        },
      };
      final hello = ConnectMessage.decode(helloJson) as ConnectHello;
      expect(hello.capabilities, futureCaps);
      expect(hello.capabilities, contains('future-capability-xyz'));
    });

    test('ConnectCapabilities.supports helper works', () {
      expect(
        ConnectCapabilities.supports(
          ConnectCapabilities.all,
          ConnectCapabilities.identify,
        ),
        isTrue,
      );
      expect(
        ConnectCapabilities.supports(
          ConnectCapabilities.legacy,
          ConnectCapabilities.identify,
        ),
        isFalse,
      );
      expect(
        ConnectCapabilities.supports(
          <String>[],
          ConnectCapabilities.remoteControl,
        ),
        isFalse,
      );
    });
  });

  group('Connect models', () {
    test('snapshots round-trip and copyWith updates one field', () {
      const snapshot = ConnectPlaybackSnapshot(
        playing: true,
        positionMs: 1000,
        durationMs: 2000,
        mediaId: 'youtube:abc',
        title: 'Song',
        artist: 'Artist',
        artUrl: 'https://example.test/art.jpg',
        index: 2,
        queueLength: 5,
        canNext: true,
        canPrevious: true,
      );
      final decoded = ConnectPlaybackSnapshot.fromJson(snapshot.toJson());
      expect(decoded, snapshot);

      final paused = snapshot.copyWith(playing: false);
      expect(paused.playing, isFalse);
      expect(paused.title, 'Song');
      expect(paused.positionMs, 1000);
    });

    test('client pairing round-trips', () {
      final pairing = ConnectClientPairing(
        hostId: 'host-1',
        hostName: 'Studio PC',
        hostAddress: '192.168.1.20',
        port: 8787,
        token: 'token-1',
        pairedAt: DateTime(2026, 11, 16, 12),
      );
      final decoded = ConnectClientPairing.fromJson(pairing.toJson());
      expect(decoded, pairing);
      expect(decoded.copyWith(port: 9000).port, 9000);
    });
  });
}
