// Search history — persisted to `app_settings` (search.history), local only.
//
// Uses a real in-memory AppDatabase + ProviderContainer override, mirroring
// vault_pin_test.dart.
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/search/data/search_history_provider.dart';

late AppDatabase db;

ProviderContainer createContainer() {
  final c = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  group('SearchHistoryNotifier', () {
    test('starts empty', () {
      final c = createContainer();
      expect(c.read(searchHistoryProvider), isEmpty);
    });

    test('add records newest first and dedupes by moving to front', () async {
      final c = createContainer();
      final notifier = c.read(searchHistoryProvider.notifier);

      await notifier.add('one');
      await notifier.add('two');
      await notifier.add('one'); // 'one' moves to front

      expect(c.read(searchHistoryProvider), equals(['one', 'two']));
    });

    test('removes a single query', () async {
      final c = createContainer();
      final notifier = c.read(searchHistoryProvider.notifier);

      await notifier.add('one');
      await notifier.add('two');
      await notifier.remove('one');

      expect(c.read(searchHistoryProvider), equals(['two']));
    });

    test('clears all history', () async {
      final c = createContainer();
      final notifier = c.read(searchHistoryProvider.notifier);

      await notifier.add('one');
      await notifier.clear();

      expect(c.read(searchHistoryProvider), isEmpty);
    });

    test('ignores empty queries', () async {
      final c = createContainer();
      final notifier = c.read(searchHistoryProvider.notifier);

      await notifier.add('');
      await notifier.add('   ');

      expect(c.read(searchHistoryProvider), isEmpty);
    });

    test('caps at 50 entries, dropping the oldest', () async {
      final c = createContainer();
      final notifier = c.read(searchHistoryProvider.notifier);

      for (var i = 0; i < 55; i++) {
        await notifier.add('track $i');
      }

      final history = c.read(searchHistoryProvider);
      expect(history.length, 50);
      expect(history.first, 'track 54');
      expect(history.last, 'track 5');
    });

    test('restores across containers from the same database', () async {
      final c1 = createContainer();
      await c1.read(searchHistoryProvider.notifier).add('remember me');
      await c1.read(searchHistoryProvider.notifier).add('and me too');

      final c2 = createContainer();
      await c2.read(searchHistoryProvider.notifier).loaded;
      expect(
        c2.read(searchHistoryProvider),
        equals(['and me too', 'remember me']),
      );
    });
  });
}
