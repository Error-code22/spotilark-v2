/// Tests for remoteMediaItem and startRemotePlayback queue logic.
library;

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/connect/domain/connect_client_controller.dart';
import 'package:spotilark/features/connect/domain/connect_models.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';
import 'package:spotilark/features/connect/presentation/remote_playback.dart';
import 'package:spotilark/core/audio/audio_handler.dart';

void main() {
  // Initialize Flutter binding for tests that create PlaybackHandler
  TestWidgetsFlutterBinding.ensureInitialized();

  group('remoteMediaItem', () {
    test('builds correct streamUrl in extras', () {
      final item = remoteMediaItem(
        trackId: 42,
        host: '192.168.1.50',
        port: 8787,
        token: 'abc123token',
        title: 'Test Track',
        artist: 'Test Artist',
        album: 'Test Album',
        durationMs: 180000,
        artworkUrl: null,
        hostId: 'host-123',
      );

      expect(item.extras, isNotNull);
      expect(
        item.extras!['streamUrl'],
        equals('http://192.168.1.50:8787/media/abc123token/42'),
      );
      expect(item.extras!['remote'], isTrue);
    });

    test('id has no numeric suffix and is valid URI', () {
      final item = remoteMediaItem(
        trackId: 42,
        host: '192.168.1.50',
        port: 8787,
        token: 'abc123token',
        title: 'Test Track',
        artist: 'Test Artist',
        album: 'Test Album',
        durationMs: 180000,
        artworkUrl: null,
        hostId: 'host-123',
      );

      // ID format: remote:host-123:42 (no numeric suffix at the end of the URI path)
      expect(item.id, equals('remote:host-123:42'));
      expect(Uri.tryParse(item.id), isNotNull);
    });

    test('id without hostId is remote:trackId', () {
      final item = remoteMediaItem(
        trackId: 42,
        host: '192.168.1.50',
        port: 8787,
        token: 'abc123token',
        title: 'Test Track',
        artist: 'Test Artist',
        album: 'Test Album',
        durationMs: 180000,
        artworkUrl: null,
        hostId: null,
      );

      expect(item.id, equals('remote:42'));
      expect(Uri.tryParse(item.id), isNotNull);
    });

    test('extras carries remote:true and no numeric trackId', () {
      final item = remoteMediaItem(
        trackId: 42,
        host: '192.168.1.50',
        port: 8787,
        token: 'abc123token',
        title: 'Test Track',
        artist: 'Test Artist',
        album: 'Test Album',
        durationMs: 180000,
        artworkUrl: null,
        hostId: 'host-123',
      );

      expect(item.extras!['remote'], isTrue);
      expect(item.extras!.containsKey('trackId'), isFalse);
      // streamUrl is present but trackId is not
    });

    test('artUri is set only for valid http(s) artworkUrl', () {
      // Valid http
      final item1 = remoteMediaItem(
        trackId: 1,
        host: 'h',
        port: 1,
        token: 't',
        title: 't',
        artist: 'a',
        album: 'b',
        durationMs: 1,
        artworkUrl: 'http://example.com/art.jpg',
      );
      expect(item1.artUri, isNotNull);
      expect(item1.artUri!.scheme, equals('http'));

      // Valid https
      final item2 = remoteMediaItem(
        trackId: 2,
        host: 'h',
        port: 1,
        token: 't',
        title: 't',
        artist: 'a',
        album: 'b',
        durationMs: 1,
        artworkUrl: 'https://example.com/art.jpg',
      );
      expect(item2.artUri, isNotNull);
      expect(item2.artUri!.scheme, equals('https'));

      // Invalid scheme
      final item3 = remoteMediaItem(
        trackId: 3,
        host: 'h',
        port: 1,
        token: 't',
        title: 't',
        artist: 'a',
        album: 'b',
        durationMs: 1,
        artworkUrl: 'file:///local/art.jpg',
      );
      expect(item3.artUri, isNull);

      // Empty
      final item4 = remoteMediaItem(
        trackId: 4,
        host: 'h',
        port: 1,
        token: 't',
        title: 't',
        artist: 'a',
        album: 'b',
        durationMs: 1,
        artworkUrl: '',
      );
      expect(item4.artUri, isNull);

      // Null
      final item5 = remoteMediaItem(
        trackId: 5,
        host: 'h',
        port: 1,
        token: 't',
        title: 't',
        artist: 'a',
        album: 'b',
        durationMs: 1,
        artworkUrl: null,
      );
      expect(item5.artUri, isNull);
    });

    test('metadata fields are set correctly', () {
      final item = remoteMediaItem(
        trackId: 99,
        host: '192.168.1.50',
        port: 8787,
        token: 'token',
        title: 'My Title',
        artist: 'My Artist',
        album: 'My Album',
        durationMs: 210000,
        artworkUrl: null,
      );

      expect(item.title, equals('My Title'));
      expect(item.artist, equals('My Artist'));
      expect(item.album, equals('My Album'));
      expect(item.duration, equals(const Duration(milliseconds: 210000)));
    });
  });

  group('startRemotePlayback queue cap', () {
    late List<MediaItem> capturedItems;
    late int capturedStartIndex;
    late ConnectClientState clientState;
    late _FakeController fakeController;
    late _FakeAudioHandler fakeAudioHandler;
    late List<ConnectLibraryItem> rows;

    setUp(() {
      capturedItems = [];
      capturedStartIndex = -1;

      // Build 250 test rows
      rows = List.generate(
        250,
        (i) => ConnectLibraryItem(
          id: i + 1,
          title: 'Track $i',
          artist: 'Artist $i',
          album: 'Album',
          durationMs: 180000,
          sizeBytes: 5000000,
          mimeType: 'audio/mpeg',
        ),
      );

      // Valid client state with grant
      final clock = DateTime.now().millisecondsSinceEpoch;
      clientState = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: 'valid-token',
        mediaExpiresAtMs: clock + 3600_000, // 1 hour from now
        mediaHost: '192.168.1.50',
        targetPort: 8787,
        pairing: ConnectClientPairing(
          hostId: 'host-123',
          hostName: 'Test PC',
          hostAddress: '192.168.1.50',
          port: 8787,
          token: 'pairing-token',
          pairedAt: DateTime.now(),
        ),
      );

      fakeController = _FakeController();
      fakeAudioHandler = _FakeAudioHandler(
        onSetQueueAndPlay: (items, startIndex) async {
          capturedItems = items;
          capturedStartIndex = startIndex;
        },
      );
    });

    test('250 loaded rows from index 200 produce 50 items', () async {
      // Start at index 200, should get 50 items (250 - 200 = 50, capped at 200)
      final success = await startRemotePlayback(
        clientController: fakeController,
        clientState: clientState,
        rows: rows,
        startIndex: 200,
        audioHandler: fakeAudioHandler,
        playCallback: (items, startIndex) async {
          capturedItems = items;
          capturedStartIndex = startIndex;
        },
      );

      expect(success, isTrue);
      expect(capturedItems.length, equals(50));
      expect(capturedStartIndex, equals(0)); // Queue starts at 0
      // First item should be track 201 (index 200)
      expect(
        capturedItems.first.extras!['streamUrl'],
        contains('/media/valid-token/201'),
      );
      // Last item should be track 250
      expect(
        capturedItems.last.extras!['streamUrl'],
        contains('/media/valid-token/250'),
      );
    });

    test('startIndex 0 with 250 rows produces 200 items (cap)', () async {
      final success = await startRemotePlayback(
        clientController: fakeController,
        clientState: clientState,
        rows: rows,
        startIndex: 0,
        audioHandler: fakeAudioHandler,
        playCallback: (items, startIndex) async {
          capturedItems = items;
          capturedStartIndex = startIndex;
        },
      );

      expect(success, isTrue);
      expect(capturedItems.length, equals(200));
      expect(capturedStartIndex, equals(0));
      expect(
        capturedItems.first.extras!['streamUrl'],
        contains('/media/valid-token/1'),
      );
      expect(
        capturedItems.last.extras!['streamUrl'],
        contains('/media/valid-token/200'),
      );
    });

    test('all items have stream URLs', () async {
      await startRemotePlayback(
        clientController: fakeController,
        clientState: clientState,
        rows: rows,
        startIndex: 100,
        audioHandler: fakeAudioHandler,
        playCallback: (items, startIndex) async {
          capturedItems = items;
        },
      );

      for (final item in capturedItems) {
        expect(item.extras!['streamUrl'], isNotNull);
        expect(item.extras!['streamUrl'], isA<String>());
        expect(
          (item.extras!['streamUrl'] as String).startsWith('http://'),
          isTrue,
        );
      }
    });

    test('all items carry an artwork URL derived from the media grant', () async {
      await startRemotePlayback(
        clientController: fakeController,
        clientState: clientState,
        rows: rows,
        startIndex: 100,
        audioHandler: fakeAudioHandler,
        playCallback: (items, startIndex) async {
          capturedItems = items;
        },
      );

      // Items start at rows[100]; artworkUrlFor uses the row id (not the
      // remote: prefixed MediaItem id).
      for (var i = 0; i < capturedItems.length; i++) {
        final rowId = rows[100 + i].id;
        final item = capturedItems[i];
        expect(item.artUri, isNotNull);
        expect(item.artUri!.scheme, equals('http'));
        expect(
          item.artUri!.toString(),
          equals(clientState.artworkUrlFor(rowId)),
        );
      }
    });

    test('returns false when no valid token', () async {
      final invalidState = clientState.copyWith(
        mediaToken: null,
        clearMediaGrant: true,
      );

      final success = await startRemotePlayback(
        clientController: fakeController,
        clientState: invalidState,
        rows: rows,
        startIndex: 0,
        audioHandler: fakeAudioHandler,
        playCallback: (items, startIndex) async {
          capturedItems = items;
        },
      );

      expect(success, isFalse);
      expect(capturedItems, isEmpty);
    });

    test('returns false when token expired', () async {
      final expiredState = clientState.copyWith(
        mediaExpiresAtMs: DateTime.now().millisecondsSinceEpoch - 1000,
      );

      final success = await startRemotePlayback(
        clientController: fakeController,
        clientState: expiredState,
        rows: rows,
        startIndex: 0,
        audioHandler: fakeAudioHandler,
        playCallback: (items, startIndex) async {
          capturedItems = items;
        },
      );

      expect(success, isFalse);
    });

    test('returns false when host unknown', () async {
      final noHostState = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: 'valid-token',
        mediaExpiresAtMs: DateTime.now().millisecondsSinceEpoch + 3600_000,
        mediaHost: null,
        targetPort: 8787,
        pairing: clientState.pairing,
      );

      final success = await startRemotePlayback(
        clientController: fakeController,
        clientState: noHostState,
        rows: rows,
        startIndex: 0,
        audioHandler: fakeAudioHandler,
        playCallback: (items, startIndex) async {
          capturedItems = items;
        },
      );

      expect(success, isFalse);
    });

    test('returns false when startIndex out of bounds', () async {
      final success = await startRemotePlayback(
        clientController: fakeController,
        clientState: clientState,
        rows: rows,
        startIndex: 300, // Out of bounds
        audioHandler: fakeAudioHandler,
      );

      expect(success, isFalse);
    });

    test('pauses host via sendCommand(pause)', () async {
      await startRemotePlayback(
        clientController: fakeController,
        clientState: clientState,
        rows: rows,
        startIndex: 0,
        audioHandler: fakeAudioHandler,
        playCallback: (items, startIndex) async {
          capturedItems = items;
        },
      );

      expect(fakeController.lastCommand, equals(ConnectCommandAction.pause));
    });
  });

  group('platform agnostic playback', () {
    late ConnectClientState clientState;
    late _FakeController fakeController;
    late _FakeAudioHandler fakeAudioHandler;
    late List<ConnectLibraryItem> rows;

    setUp(() {
      rows = List.generate(
        10,
        (i) => ConnectLibraryItem(
          id: i + 1,
          title: 'Track $i',
          artist: 'Artist',
          album: 'Album',
          durationMs: 180000,
          sizeBytes: 5000000,
          mimeType: 'audio/mpeg',
        ),
      );

      final clock = DateTime.now().millisecondsSinceEpoch;
      clientState = ConnectClientState(
        status: ConnectClientStatus.connected,
        mediaToken: 'valid-token',
        mediaExpiresAtMs: clock + 3600_000,
        mediaHost: '192.168.1.50',
        targetPort: 8787,
        pairing: ConnectClientPairing(
          hostId: 'host-123',
          hostName: 'Test PC',
          hostAddress: '192.168.1.50',
          port: 8787,
          token: 'pairing-token',
          pairedAt: DateTime.now(),
        ),
      );

      fakeController = _FakeController();
      fakeAudioHandler = _FakeAudioHandler(onSetQueueAndPlay: (_, _) async {});
    });

    test('desktop client builds and starts the queue', () async {
      var callbackInvoked = false;
      List<MediaItem>? capturedItems;

      final success = await startRemotePlayback(
        clientController: fakeController,
        clientState: clientState,
        rows: rows,
        startIndex: 0,
        audioHandler: fakeAudioHandler,
        playCallback: (items, startIndex) async {
          callbackInvoked = true;
          capturedItems = items;
        },
      );

      expect(success, isTrue);
      expect(callbackInvoked, isTrue);
      expect(capturedItems, isNotNull);
      expect(capturedItems!.length, equals(10));
      expect(capturedItems!.first.extras!['streamUrl'],
          contains('/media/valid-token/1'));
    });

    test('mobile client builds and starts the queue', () async {
      var callbackInvoked = false;
      List<MediaItem>? capturedItems;

      final success = await startRemotePlayback(
        clientController: fakeController,
        clientState: clientState,
        rows: rows,
        startIndex: 0,
        audioHandler: fakeAudioHandler,
        playCallback: (items, startIndex) async {
          callbackInvoked = true;
          capturedItems = items;
        },
      );

      expect(success, isTrue);
      expect(callbackInvoked, isTrue);
      expect(capturedItems, isNotNull);
      expect(capturedItems!.length, equals(10));
      expect(capturedItems!.first.extras!['streamUrl'],
          contains('/media/valid-token/1'));
    });
  });
}

/// Fake controller that records the last command sent.
class _FakeController extends ConnectClientController {
  ConnectCommandAction? lastCommand;

  @override
  bool sendCommand(ConnectCommandAction action, {Duration? position}) {
    lastCommand = action;
    return true;
  }
}

/// Fake audio handler that captures queue calls.
class _FakeAudioHandler extends PlaybackHandler {
  final Future<void> Function(List<MediaItem> items, int startIndex)?
  onSetQueueAndPlay;

  _FakeAudioHandler({this.onSetQueueAndPlay}) : super();

  @override
  Future<void> setQueueAndPlay(
    List<MediaItem> items, {
    int startIndex = 0,
  }) async {
    if (onSetQueueAndPlay != null) {
      await onSetQueueAndPlay!(items, startIndex);
    }
  }
}
