import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/auth/account_providers.dart';
import 'package:spotilark/core/platform/file_channel.dart';
import 'package:spotilark/features/connect/domain/connect_host_controller.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';
import 'package:spotilark/features/connect/domain/live_room_guest_controller.dart';
import 'package:spotilark/features/live/widgets/live_guest_view.dart';
import 'package:spotilark/features/live/widgets/live_home_view.dart';
import 'package:spotilark/features/live/widgets/live_host_view.dart';
import 'package:spotilark/features/live/widgets/live_qr_dialog.dart';
import 'package:spotilark/features/live/widgets/live_qr_scanner.dart';

const _onlineCode =
    'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789-_AbCdEfG';

const _listeners = <RoomListener>[
  RoomListener(id: 'host', name: 'Studio PC', isHost: true),
  RoomListener(id: 'guest-1', name: 'A very long listener name', isHost: false),
  RoomListener(id: 'live:guest-2', name: 'Remote friend', isHost: false),
];

Future<void> _pumpAt(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(320, 568),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('home view fits a narrow phone with every action reachable', (
    tester,
  ) async {
    await _pumpAt(
      tester,
      ProviderScope(
        overrides: [
          accountGatewayProvider.overrideWithValue(null),
          liveQrScanSupportedProvider.overrideWithValue(true),
        ],
        child: LiveHomeView(
          rooms: const [],
          scanning: false,
          joining: false,
          joinError: null,
          onRescan: () {},
          onJoin: (_) {},
          onOpenRoom: () {},
          onJoinCode: (_) {},
          onScanQr: () {},
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Open your room'), findsOneWidget);
    expect(find.text('Join'), findsOneWidget);
    expect(find.byTooltip('Scan QR code'), findsOneWidget);
  });

  testWidgets('host view fits a narrow phone with online code and listeners', (
    tester,
  ) async {
    await _pumpAt(
      tester,
      LiveHostView(
        room: const LiveRoomInfo(
          roomId: 'room-1',
          code: 'K7M2QX',
          isOpen: true,
          listeners: _listeners,
          onlineRoomId: '11111111-1111-1111-1111-111111111111',
          onlineCode: _onlineCode,
          allowRemote: true,
        ),
        currentTrackIsLocal: true,
        onKick: (_) {},
        onEnd: () {},
        onToggleRemote: () {},
        onCopyLanCode: () {},
        onCopyOnlineCode: () {},
        onShowQr: () {},
        lanHost: '192.168.1.42',
        lanPort: 8787,
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text("You're live"), findsOneWidget);
  });

  testWidgets('guest view fits a narrow phone with long names', (
    tester,
  ) async {
    await _pumpAt(
      tester,
      LiveGuestView(
        state: const LiveRoomGuestState(
          status: LiveRoomStatus.joined,
          hostName: 'A host with a very long computer name',
          listeners: _listeners,
          latestRoomState: RoomState(
            roomId: 'room-1',
            seq: 1,
            serverTimeMs: 1,
            playing: true,
            positionMs: 1000,
            durationMs: 180000,
            track: RoomTrack(
              source: 'youtube',
              id: 'abc',
              title: 'A very long now playing track title that wraps',
              artist: 'An artist with a long name',
              durationMs: 180000,
            ),
            listeners: _listeners,
          ),
        ),
        onLeave: () {},
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('host view fits a short landscape window with both codes', (
    tester,
  ) async {
    await _pumpAt(
      tester,
      LiveHostView(
        room: const LiveRoomInfo(
          roomId: 'room-1',
          code: 'K7M2QX',
          isOpen: true,
          listeners: _listeners,
          onlineRoomId: '11111111-1111-1111-1111-111111111111',
          onlineCode: _onlineCode,
          allowRemote: true,
        ),
        currentTrackIsLocal: true,
        onKick: (_) {},
        onEnd: () {},
        onToggleRemote: () {},
        onCopyLanCode: () {},
        onCopyOnlineCode: () {},
        onShowQr: () {},
        lanHost: '192.168.1.42',
        lanPort: 8787,
      ),
      size: const Size(640, 360),
    );

    expect(tester.takeException(), isNull);
    expect(find.text("You're live"), findsOneWidget);
    // The page scrolls, so the end-room action is still reachable.
    final end = find.text('End room');
    await tester.scrollUntilVisible(
      end,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(end, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('QR sheet scrolls to Share in a short landscape window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => showLiveQrSheet(
                  context: context,
                  lanCode: 'K7M2QX',
                  lanHost: '192.168.1.42',
                  lanPort: 8787,
                  onlineCode: _onlineCode,
                  allowRemote: true,
                  fileChannel: FileChannel(),
                ),
                child: const Text('Open QR'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open QR'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final share = find.widgetWithText(FilledButton, 'Share');
    expect(share, findsNWidgets(2));
    await tester.ensureVisible(share.last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('QR sheet scrolls to Share on a phone with both invite codes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => showLiveQrSheet(
                  context: context,
                  lanCode: 'K7M2QX',
                  lanHost: '192.168.1.42',
                  lanPort: 8787,
                  onlineCode: _onlineCode,
                  allowRemote: true,
                  fileChannel: FileChannel(),
                ),
                child: const Text('Open QR'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open QR'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final share = find.widgetWithText(FilledButton, 'Share');
    expect(share, findsNWidgets(2));
    await tester.ensureVisible(share.last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('guest local-file banner points to Rooms nearby', (
    tester,
  ) async {
    await _pumpAt(
      tester,
      LiveGuestView(
        state: const LiveRoomGuestState(
          status: LiveRoomStatus.joined,
          hostName: 'Droner-X390',
          isRemote: true,
          silentForLocalTrack: true,
          listeners: _listeners,
          latestRoomState: RoomState(
            roomId: 'room-1',
            seq: 1,
            serverTimeMs: 1,
            playing: true,
            positionMs: 1000,
            durationMs: 180000,
            track: RoomTrack(
              source: 'local',
              id: '13',
              title: 'Local host track',
              artist: 'Artist',
              durationMs: 180000,
            ),
            listeners: _listeners,
          ),
        ),
        onLeave: () {},
      ),
    );

    expect(tester.takeException(), isNull);
    expect(
      find.textContaining('Local file on the host\'s device'),
      findsOneWidget,
    );
    expect(
      find.textContaining('join the room under Rooms nearby'),
      findsOneWidget,
    );
  });
}
