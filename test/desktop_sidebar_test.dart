import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/theme/lark_tokens.dart';
import 'package:spotilark/core/ui/app_toast.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/library/presentation/widgets/desktop_sidebar.dart';

const _navPillKey = ValueKey('desktop-sidebar-nav-pill');
const _libraryCardKey = ValueKey('desktop-sidebar-library-card');

Track _track(int id, String title) => Track(
  id: id,
  title: title,
  artist: 'Artist $id',
  album: 'Album $id',
  durationMs: 180000,
  isVideo: false,
  isHidden: false,
  fileName: 'song$id.mp3',
  folderPath: '/music',
  albumId: null,
  albumArtist: null,
  trackNumber: null,
  year: null,
  genre: null,
  sizeBytes: 0,
  dateAddedSec: 0,
  dateModifiedSec: 0,
  mimeType: 'audio/mpeg',
  bitrate: null,
  playCount: 0,
  isFavorite: false,
  favoritedAtMs: 0,
  lastPlayedAtMs: 0,
  listenedMs: 0,
  isHiddenSuppressed: false,
  isDeleted: false,
  isUserHidden: false,
);

AlbumGroup _album(String name) => AlbumGroup(
  album: name,
  count: 1,
  newestSec: 0,
  totalMs: 180000,
  plays: 0,
  albumId: 1,
);

ArtistGroup _artist(String name) => ArtistGroup(
  artist: name,
  count: 1,
  newestSec: 0,
  totalMs: 180000,
  plays: 0,
  albumId: 1,
);

Future<void> _pumpSidebar(
  WidgetTester tester, {
  required Size size,
  List<Track> tracks = const [],
  List<AlbumGroup> albums = const [],
  List<ArtistGroup> artists = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tracksProvider.overrideWith((ref) => Stream.value(tracks)),
        albumsProvider.overrideWith((ref) => Stream.value(albums)),
        artistsProvider.overrideWith((ref) => Stream.value(artists)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: DesktopSidebar(selectedIndex: 1, onSelect: (_) {}),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('renders library card below nav pill with matching chrome', (
    tester,
  ) async {
    await _pumpSidebar(
      tester,
      size: const Size(1280, 720),
      tracks: [_track(1, 'One'), _track(2, 'Two')],
      albums: [_album('First Album')],
      artists: [_artist('A'), _artist('B'), _artist('C')],
    );

    expect(tester.takeException(), isNull);
    final navFinder = find.byKey(_navPillKey);
    final cardFinder = find.byKey(_libraryCardKey);
    expect(navFinder, findsOneWidget);
    expect(cardFinder, findsOneWidget);

    final navRect = tester.getRect(navFinder);
    final cardRect = tester.getRect(cardFinder);

    expect(cardRect.top, greaterThan(navRect.bottom));
    expect(cardRect.top - navRect.bottom, moreOrLessEquals(16, epsilon: 0.01));
    expect(cardRect.left, moreOrLessEquals(navRect.left, epsilon: 0.01));
    expect(cardRect.right, moreOrLessEquals(navRect.right, epsilon: 0.01));

    final container = tester.widget<Container>(cardFinder);
    final decoration = container.decoration! as BoxDecoration;
    final theme = Theme.of(tester.element(cardFinder));
    expect(decoration.color, theme.colorScheme.surface);
    expect(decoration.borderRadius, LarkTokens.cardRadius);
    expect(decoration.border, isNotNull);
    expect(decoration.boxShadow, LarkTokens.shadowSoft);

    expect(find.text('Library'), findsOneWidget);
    Finder inCard(String text) =>
        find.descendant(of: cardFinder, matching: find.text(text));
    expect(inCard('Songs'), findsOneWidget);
    expect(inCard('Albums'), findsOneWidget);
    expect(inCard('Artists'), findsOneWidget);
    expect(inCard('2'), findsOneWidget);
    expect(inCard('1'), findsOneWidget);
    expect(inCard('3'), findsOneWidget);
  });

  testWidgets('does not overflow at 1280x720 or short 1024x560 window', (
    tester,
  ) async {
    await _pumpSidebar(
      tester,
      size: const Size(1280, 720),
      tracks: [_track(1, 'One'), _track(2, 'Two')],
      albums: [_album('First Album')],
      artists: [_artist('A'), _artist('B'), _artist('C')],
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(_libraryCardKey), findsOneWidget);

    await _pumpSidebar(
      tester,
      size: const Size(1024, 560),
      tracks: [_track(1, 'One'), _track(2, 'Two')],
      albums: [_album('First Album')],
      artists: [_artist('A'), _artist('B'), _artist('C')],
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(_libraryCardKey), findsOneWidget);
  });

  testWidgets('collapses to compact icon-only card', (tester) async {
    await _pumpSidebar(
      tester,
      size: const Size(1280, 720),
      tracks: [_track(1, 'One'), _track(2, 'Two')],
      albums: [_album('First Album')],
      artists: [_artist('A'), _artist('B'), _artist('C')],
    );

    final navFinder = find.byKey(_navPillKey);
    final cardFinder = find.byKey(_libraryCardKey);
    final navWidthBefore = tester.getSize(navFinder).width;
    final cardWidthBefore = tester.getSize(cardFinder).width;

    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(cardFinder, findsOneWidget);

    final navWidthAfter = tester.getSize(navFinder).width;
    final cardWidthAfter = tester.getSize(cardFinder).width;
    expect(navWidthAfter, lessThan(navWidthBefore));
    expect(cardWidthAfter, lessThan(cardWidthBefore));
    expect(navWidthAfter, moreOrLessEquals(48, epsilon: 0.01));
    expect(cardWidthAfter, moreOrLessEquals(navWidthAfter, epsilon: 0.01));

    expect(find.text('Library'), findsNothing);
    expect(find.text('Songs'), findsNothing);
    expect(find.text('Albums'), findsNothing);
    expect(find.text('Artists'), findsNothing);

    expect(find.byTooltip('Library'), findsOneWidget);
    expect(find.byTooltip('Songs'), findsOneWidget);
    expect(find.byTooltip('Albums'), findsOneWidget);
    expect(find.byTooltip('Artists'), findsOneWidget);
  });

  testWidgets('Upload nav item shows a top pill toast, not a SnackBar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tracksProvider.overrideWith((ref) => Stream.value(const [])),
          albumsProvider.overrideWith((ref) => Stream.value(const [])),
          artistsProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Positioned.fill(
                  child: DesktopSidebar(selectedIndex: 1, onSelect: (_) {}),
                ),
                const Positioned.fill(child: ToastOverlay()),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Upload'));
    await tester.pump();

    expect(find.text("Upload isn't available yet"), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(ToastOverlay), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
