// M8a — settings-cluster persistence: per-tab sort, density, theme mode and
// accent round-trips through the v4 app_settings kv table, plus graceful
// degradation when no database is wired at all.
//
// Plain tests on purpose (lyrics_resolution_test IO rule): no widget tree,
// real in-memory drift db, no timers started (sleepTimerProvider's default
// build only reads kv — its clock lives in sleep_timer_test.dart).
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/core/db/library_sort.dart';
import 'package:spotilark/core/theme/theme_controller.dart';
import 'package:spotilark/features/library/data/library_providers.dart';
import 'package:spotilark/features/lyrics/lyrics_providers.dart';
import 'package:spotilark/features/settings/data/settings_providers.dart';

late AppDatabase db;

/// Container over the shared in-memory db; self-disposes at test end.
ProviderContainer container() {
  final c = ProviderContainer(
    overrides: [databaseProvider.overrideWithValue(db)],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  test('per-tab sort persists across containers', () async {
    final store = AppSettingsStore(db);
    final a = container();
    a.read(tabSortProvider.notifier)
      ..set(LibraryTab.artists, LibrarySort.mostPlayed)
      ..set(LibraryTab.video, LibrarySort.longestDuration);
    await pumpEventQueue();

    expect(await store.get('settings.sort.artists'), 'mostPlayed');
    expect(await store.get('settings.sort.video'), 'longestDuration');

    final b = container();
    // Defaults first (restore is fire-and-forget), restored value after.
    expect(b.read(tabSortProvider)[LibraryTab.artists], LibrarySort.aToZ);
    await pumpEventQueue();
    expect(b.read(tabSortProvider)[LibraryTab.artists], LibrarySort.mostPlayed);
    expect(
      b.read(tabSortProvider)[LibraryTab.video],
      LibrarySort.longestDuration,
    );
    // Tabs never touched keep their default.
    expect(b.read(tabSortProvider)[LibraryTab.music], LibrarySort.aToZ);
  });

  test(
    'video folders sort persists independently of the Video tab sort',
    () async {
      final a = container();
      a.read(videoFolderSortProvider.notifier).set(LibrarySort.mostCount);
      await pumpEventQueue();
      expect(
        await AppSettingsStore(db).get('settings.sort.videoFolders'),
        'mostCount',
      );

      final b = container();
      expect(b.read(videoFolderSortProvider), LibrarySort.newest);
      await pumpEventQueue();
      expect(b.read(videoFolderSortProvider), LibrarySort.mostCount);
      // The Video tab's own sort is untouched.
      expect(b.read(tabSortProvider)[LibraryTab.video], LibrarySort.newest);
    },
  );

  test('row density persists across containers', () async {
    final a = container();
    a.read(densityProvider.notifier).set(ListDensity.big);
    await pumpEventQueue();
    expect(await AppSettingsStore(db).get('settings.density'), 'big');

    final b = container();
    expect(b.read(densityProvider), ListDensity.medium);
    await pumpEventQueue();
    expect(b.read(densityProvider), ListDensity.big);
  });

  test('cover shape persists across containers', () async {
    final a = container();
    a.read(coverShapeProvider.notifier).set(CoverShape.squircle);
    await pumpEventQueue();
    expect(await AppSettingsStore(db).get('settings.coverShape'), 'squircle');

    final b = container();
    expect(b.read(coverShapeProvider), CoverShape.circle);
    await pumpEventQueue();
    expect(b.read(coverShapeProvider), CoverShape.squircle);
  });

  test('theme mode persists across containers', () async {
    final a = container();
    a.read(themeModeProvider.notifier).set(ThemeMode.dark);
    await pumpEventQueue();
    expect(await AppSettingsStore(db).get('settings.theme.mode'), 'dark');

    final b = container();
    expect(b.read(themeModeProvider), ThemeMode.system);
    await pumpEventQueue();
    expect(b.read(themeModeProvider), ThemeMode.dark);
  });

  test('online lyrics toggle persists across containers', () async {
    final a = container();
    a.read(lyricsOnlineProvider.notifier).set(false);
    await pumpEventQueue();
    expect(await AppSettingsStore(db).get('settings.lyrics.online'), '0');

    final b = container();
    expect(b.read(lyricsOnlineProvider), isTrue); // default before restore
    await pumpEventQueue();
    expect(b.read(lyricsOnlineProvider), isFalse);
  });

  test('accent persists by NAME across containers', () async {
    final a = container();
    a.read(accentProvider.notifier).set(Accents.sky);
    await pumpEventQueue();
    expect(await AppSettingsStore(db).get('settings.theme.accent'), 'Sky');

    final b = container();
    expect(b.read(accentProvider).name, Accents.factory.name); // starts restore
    await pumpEventQueue();
    expect(b.read(accentProvider).name, 'Sky');
    expect(b.read(accentProvider).color, Accents.sky.color);

    // Unknown stored names fall back to the factory default, never throw.
    await AppSettingsStore(db).set('settings.theme.accent', 'RebrandedAway');
    final c = container();
    c.read(accentProvider); // starts restore (fire-and-forget — needs a lead)
    await pumpEventQueue();
    expect(c.read(accentProvider).name, Accents.factory.name);
  });

  test('all preferences degrade to defaults without a database', () async {
    // Simulates a missing database WITHOUT letting drift_flutter lazily
    // construct a real file-backed instance (that needs ServicesBinding and
    // a resolvable path — probe-verified it escapes as an unhandled async
    // error in plain tests). Every store access must survive this throw.
    final bare = ProviderContainer(
      overrides: [
        databaseProvider.overrideWith((ref) => throw StateError('no db')),
      ],
    );
    addTearDown(bare.dispose);

    expect(bare.read(tabSortProvider)[LibraryTab.music], LibrarySort.aToZ);
    expect(bare.read(videoFolderSortProvider), LibrarySort.newest);
    expect(bare.read(densityProvider), ListDensity.medium);
    expect(bare.read(coverShapeProvider), CoverShape.circle);
    expect(bare.read(themeModeProvider), ThemeMode.system);
    expect(bare.read(accentProvider).name, Accents.factory.name);
    expect(bare.read(sleepTimerProvider).active, isFalse);
    expect(bare.read(lyricsOnlineProvider), isTrue);

    // Writes without a database must not throw either — the in-memory
    // choice still applies for the session.
    bare
        .read(tabSortProvider.notifier)
        .set(LibraryTab.music, LibrarySort.newest);
    bare.read(videoFolderSortProvider.notifier).set(LibrarySort.aToZ);
    bare.read(densityProvider.notifier).set(ListDensity.small);
    bare.read(coverShapeProvider.notifier).set(CoverShape.squircle);
    bare.read(themeModeProvider.notifier).set(ThemeMode.light);
    bare.read(accentProvider.notifier).set(Accents.mint);
    bare.read(sleepTimerProvider.notifier).cancel();
    bare.read(lyricsOnlineProvider.notifier).set(false);

    expect(bare.read(tabSortProvider)[LibraryTab.music], LibrarySort.newest);
    expect(bare.read(videoFolderSortProvider), LibrarySort.aToZ);
    expect(bare.read(densityProvider), ListDensity.small);
    expect(bare.read(coverShapeProvider), CoverShape.squircle);
    expect(bare.read(themeModeProvider), ThemeMode.light);
    expect(bare.read(accentProvider).name, 'Mint');
    expect(bare.read(lyricsOnlineProvider), isFalse);

    await pumpEventQueue(); // failed restores/writes settle silently
  });
}
