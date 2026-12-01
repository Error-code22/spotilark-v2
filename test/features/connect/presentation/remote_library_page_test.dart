/// Widget tests for RemoteLibraryPage row tap behavior.
/// Uses a fake ConnectClientController that extends the real one.
library;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/connect/data/connect_providers.dart';
import 'package:spotilark/features/connect/domain/connect_client_controller.dart';
import 'package:spotilark/features/connect/domain/connect_models.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';
import 'package:spotilark/features/connect/presentation/remote_library_page.dart';
import 'package:spotilark/features/connect/presentation/remote_library_provider.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';
import 'package:spotilark/core/audio/audio_handler.dart';

void main() {
  // Initialize Flutter binding for tests that create PlaybackHandler
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RemoteLibraryPage row tap', () {
    late ProviderContainer container;
    late _FakeClient client;
    late _FakeAudioHandler audioHandler;

    setUp(() {
      audioHandler = _FakeAudioHandler();
      client = _FakeClient();

      container = ProviderContainer(
        overrides: [
          connectClientProvider.overrideWith(() => client),
          audioHandlerProvider.overrideWithValue(audioHandler),
        ],
      );
    });

    tearDown(() {
      container.dispose();
    });

    testWidgets(
      'tapping a row on Android invokes play callback with correct index',
      (WidgetTester tester) async {
        // Run with Android platform
        debugDefaultTargetPlatformOverride = TargetPlatform.android;

        try {
          // Load library page first to initialize the notifier
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const MaterialApp(home: RemoteLibraryPage()),
            ),
          );
          await tester.pumpAndSettle();

          // Now set up fake client as connected with media grant (after notifier is initialized)
          client.setConnected(
            hostId: 'host-123',
            hostName: 'Test PC',
            mediaToken: 'valid-token',
            mediaHost: '192.168.1.50',
            mediaPort: 8787,
          );

          // Set library items
          final libraryNotifier = container.read(
            remoteLibraryProvider.notifier,
          );
          libraryNotifier.state = libraryNotifier.state.copyWith(
            items: List.generate(
              5,
              (i) => ConnectLibraryItem(
                id: i + 1,
                title: 'Track ${i + 1}',
                artist: 'Artist',
                album: 'Album',
                durationMs: 180000,
                sizeBytes: 5000000,
                mimeType: 'audio/mpeg',
              ),
            ),
            loading: false,
          );
          await tester.pumpAndSettle();

          // Find and tap the 3rd row (index 2)
          final listTiles = find.byType(ListTile);
          expect(listTiles, findsAtLeastNWidgets(3));
          await tester.tap(listTiles.at(2));
          await tester.pumpAndSettle();

          // Verify audio handler was called
          expect(audioHandler.lastItems, isNotNull);
          expect(
            audioHandler.lastItems!.length,
            equals(3),
          ); // 5 items from index 2 = 3 items (capped at 200)
          expect(audioHandler.lastStartIndex, equals(0)); // Queue starts at 0
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'tapping a row on desktop shows snackbar and does not invoke play callback',
      (WidgetTester tester) async {
        // Run with Windows platform (desktop)
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;

        try {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const MaterialApp(home: RemoteLibraryPage()),
            ),
          );
          await tester.pumpAndSettle();

          client.setConnected(
            hostId: 'host-123',
            hostName: 'Test PC',
            mediaToken: 'valid-token',
            mediaHost: '192.168.1.50',
            mediaPort: 8787,
          );

          final libraryNotifier = container.read(
            remoteLibraryProvider.notifier,
          );
          libraryNotifier.state = libraryNotifier.state.copyWith(
            items: List.generate(
              5,
              (i) => ConnectLibraryItem(
                id: i + 1,
                title: 'Track ${i + 1}',
                artist: 'Artist',
                album: 'Album',
                durationMs: 180000,
                sizeBytes: 5000000,
                mimeType: 'audio/mpeg',
              ),
            ),
            loading: false,
          );
          await tester.pumpAndSettle();

          // Tap the first row
          final listTiles = find.byType(ListTile);
          await tester.tap(listTiles.first);
          await tester.pumpAndSettle();

          // Verify snackbar shown
          expect(
            find.text('Playing from your PC works on Android for now.'),
            findsOneWidget,
          );

          // Verify audio handler was NOT called
          expect(audioHandler.lastItems, isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'tapping a row when not connected shows "Lost the connection" snackbar',
      (WidgetTester tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;

        try {
          // Don't connect - just show page
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const MaterialApp(home: RemoteLibraryPage()),
            ),
          );
          await tester.pumpAndSettle();

          // Manually set some items to test tap
          final libraryNotifier = container.read(
            remoteLibraryProvider.notifier,
          );
          libraryNotifier.state = libraryNotifier.state.copyWith(
            items: List.generate(
              1,
              (i) => ConnectLibraryItem(
                id: 1,
                title: 'Track 1',
                artist: 'Artist',
                album: 'Album',
                durationMs: 180000,
                sizeBytes: 5000000,
                mimeType: 'audio/mpeg',
              ),
            ),
            loading: false,
            error: null,
          );
          await tester.pumpAndSettle();

          // Tap the row
          final listTiles = find.byType(ListTile);
          await tester.tap(listTiles.first);
          await tester.pumpAndSettle();

          // Verify snackbar shown
          expect(find.text('Lost the connection to your PC.'), findsOneWidget);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  });
}

/// Fake ConnectClientController that allows setting connected state directly.
class _FakeClient extends ConnectClientController {
  ConnectClientState? _fakeState;

  @override
  ConnectClientState build() {
    // Return the fake state if set, otherwise default
    return _fakeState ?? const ConnectClientState();
  }

  void setConnected({
    required String hostId,
    required String hostName,
    required String mediaToken,
    required String mediaHost,
    required int mediaPort,
  }) {
    _fakeState = ConnectClientState(
      status: ConnectClientStatus.connected,
      hostName: hostName,
      capabilities: [ConnectCapabilities.remoteLibrary],
      mediaToken: mediaToken,
      mediaExpiresAtMs: DateTime.now()
          .add(const Duration(hours: 12))
          .millisecondsSinceEpoch,
      mediaHost: mediaHost,
      targetPort: mediaPort,
      pairing: ConnectClientPairing(
        hostId: hostId,
        hostName: hostName,
        hostAddress: mediaHost,
        port: mediaPort,
        token: 'pairing-token',
        pairedAt: DateTime.now(),
      ),
    );
    state = _fakeState!;
  }

  @override
  Future<void> connect({
    required String host,
    required int port,
    String? code,
  }) async {
    // Override to do nothing
  }

  @override
  Future<void> disconnect() async {
    state = const ConnectClientState();
  }

  @override
  bool sendCommand(ConnectCommandAction action, {Duration? position}) {
    return true;
  }
}

/// Fake audio handler that captures queue calls for testing.
class _FakeAudioHandler extends PlaybackHandler {
  List<MediaItem>? lastItems;
  int? lastStartIndex;

  _FakeAudioHandler() : super();

  @override
  Future<void> setQueueAndPlay(
    List<MediaItem> items, {
    int startIndex = 0,
  }) async {
    lastItems = items;
    lastStartIndex = startIndex;
  }
}
