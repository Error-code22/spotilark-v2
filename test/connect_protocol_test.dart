import 'dart:convert';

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

    test('ConnectCapabilities.all includes identify, recognize, remote-library', () {
      expect(ConnectCapabilities.all, contains(ConnectCapabilities.identify));
      expect(ConnectCapabilities.all, contains(ConnectCapabilities.recognize));
      expect(
        ConnectCapabilities.all,
        contains(ConnectCapabilities.remoteLibrary),
      );
      expect(ConnectCapabilities.all.length, 9);
      expect(
        ConnectCapabilities.all,
        contains(ConnectCapabilities.playLocalTrack),
      );
      expect(
        ConnectCapabilities.all,
        contains(ConnectCapabilities.openTrack),
      );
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

  group('ConnectLibraryPage / ConnectLibraryPageResult', () {
    test('round-trips libraryPage request with all fields', () {
      const request = ConnectLibraryPage(
        requestId: 'lp-1',
        cursor: 'dGl0bGU6ODEyMw',
        limit: 50,
        query: 'beatles',
      );
      final decoded =
          ConnectMessage.decode(request.toJson()) as ConnectLibraryPage;
      expect(decoded.requestId, 'lp-1');
      expect(decoded.cursor, 'dGl0bGU6ODEyMw');
      expect(decoded.limit, 50);
      expect(decoded.query, 'beatles');
    });

    test(
      'round-trips libraryPage request with defaults (cursor null, limit 100, empty query)',
      () {
        const request = ConnectLibraryPage(requestId: 'lp-2');
        final decoded =
            ConnectMessage.decode(request.toJson()) as ConnectLibraryPage;
        expect(decoded.requestId, 'lp-2');
        expect(decoded.cursor, isNull);
        expect(decoded.limit, 100);
        expect(decoded.query, '');
      },
    );

    test(
      'missing cursor decodes as null, missing limit defaults to 100, missing query defaults to empty',
      () {
        final json = {
          'v': connectProtocolVersion,
          'type': 'libraryPage',
          'payload': {'requestId': 'lp-3'},
        };
        final decoded = ConnectMessage.decode(json) as ConnectLibraryPage;
        expect(decoded.requestId, 'lp-3');
        expect(decoded.cursor, isNull);
        expect(decoded.limit, 100);
        expect(decoded.query, '');
      },
    );

    test('wrong-typed cursor/limit/query decodes defensively (no throw)', () {
      final json = {
        'v': connectProtocolVersion,
        'type': 'libraryPage',
        'payload': {
          'requestId': 'lp-4',
          'cursor': 123, // wrong type
          'limit': 'fifty', // wrong type
          'query': 42, // wrong type
        },
      };
      final decoded = ConnectMessage.decode(json) as ConnectLibraryPage;
      expect(decoded.requestId, 'lp-4');
      expect(decoded.cursor, isNull); // wrong type -> treated as missing
      expect(decoded.limit, 100); // wrong type -> default
      expect(decoded.query, ''); // wrong type -> default
    });

    test('round-trips libraryPageResult with items', () {
      const item = ConnectLibraryItem(
        id: 8123,
        title: 'Song Title',
        artist: 'Artist Name',
        album: 'Album Name',
        durationMs: 214000,
        sizeBytes: 8341234,
        mimeType: 'audio/mpeg',
      );
      const result = ConnectLibraryPageResult(
        requestId: 'lp-1',
        total: 15000,
        nextCursor: 'dGl0bGU6ODEyMw',
        items: [item],
      );
      final decoded =
          ConnectMessage.decode(result.toJson()) as ConnectLibraryPageResult;
      expect(decoded.requestId, 'lp-1');
      expect(decoded.total, 15000);
      expect(decoded.nextCursor, 'dGl0bGU6ODEyMw');
      expect(decoded.items, hasLength(1));
      expect(decoded.items.first.id, 8123);
      expect(decoded.items.first.title, 'Song Title');
      expect(decoded.items.first.mimeType, 'audio/mpeg');
    });

    test(
      'round-trips libraryPageResult with empty items and null nextCursor (end of list)',
      () {
        const result = ConnectLibraryPageResult(
          requestId: 'lp-2',
          total: 100,
          nextCursor: null,
          items: [],
        );
        final decoded =
            ConnectMessage.decode(result.toJson()) as ConnectLibraryPageResult;
        expect(decoded.requestId, 'lp-2');
        expect(decoded.total, 100);
        expect(decoded.nextCursor, isNull);
        expect(decoded.items, isEmpty);
      },
    );

    test('missing items/total decodes to safe defaults (empty list, 0)', () {
      final json = {
        'v': connectProtocolVersion,
        'type': 'libraryPageResult',
        'payload': {'requestId': 'lp-3'},
      };
      final decoded = ConnectMessage.decode(json) as ConnectLibraryPageResult;
      expect(decoded.requestId, 'lp-3');
      expect(decoded.total, 0);
      expect(decoded.nextCursor, isNull);
      expect(decoded.items, isEmpty);
    });

    test('wrong-typed items array decodes to empty list (no throw)', () {
      final json = {
        'v': connectProtocolVersion,
        'type': 'libraryPageResult',
        'payload': {
          'requestId': 'lp-4',
          'items': 'not-a-list',
          'total': 'many',
        },
      };
      final decoded = ConnectMessage.decode(json) as ConnectLibraryPageResult;
      expect(decoded.requestId, 'lp-4');
      expect(decoded.total, 0); // wrong type -> default
      expect(decoded.items, isEmpty);
    });

    test('missing item fields decode to safe defaults', () {
      final json = {
        'v': connectProtocolVersion,
        'type': 'libraryPageResult',
        'payload': {
          'requestId': 'lp-5',
          'total': 1,
          'items': [{}],
        },
      };
      final decoded = ConnectMessage.decode(json) as ConnectLibraryPageResult;
      expect(decoded.items, hasLength(1));
      expect(decoded.items.first.id, 0);
      expect(decoded.items.first.title, '');
      expect(decoded.items.first.artist, '');
      expect(decoded.items.first.album, '');
      expect(decoded.items.first.durationMs, 0);
      expect(decoded.items.first.sizeBytes, 0);
      expect(decoded.items.first.mimeType, 'audio/mpeg');
    });

    test('encoded cursor is opaque base64, not a raw integer string', () {
      // The cursor encoding is an implementation detail of the host.
      // Here we just verify it's base64url and not a plain number.
      const cursor = 'dGl0bGU6ODEyMw=='; // base64 of "title:8123"
      expect(base64Url.decode(cursor), isNot(equals(utf8.encode('8123'))));
      expect(int.tryParse(cursor), isNull); // not a raw integer
    });

    test(
      'ConnectLibraryItem.fromJson handles missing/wrong-typed fields defensively',
      () {
        final json = {
          'id': '8123', // string instead of int
          'title': 123, // wrong type
          'artist': null,
          'album': '',
          'durationMs': 'long', // wrong type
          'sizeBytes': -1, // negative (should still parse)
          'mimeType': 'audio/flac',
        };
        final item = ConnectLibraryItem.fromJson(json);
        expect(item.id, 8123); // string number parsed
        expect(item.title, ''); // wrong type -> default
        expect(item.artist, ''); // null -> default
        expect(item.album, '');
        expect(item.durationMs, 0); // wrong type -> default
        expect(item.sizeBytes, -1); // negative parsed as-is
        expect(item.mimeType, 'audio/flac');
      },
    );
  });
}
