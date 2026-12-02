/// Memories screen: "On this day, you were listening to..."
///
/// M12 foundation feature. Simple and functional — UI/UX polish deferred.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../data/memories_provider.dart';

/// "On this day" — tracks played on this month/day in previous years.
class MemoriesScreen extends ConsumerWidget {
  const MemoriesScreen({super.key});

  static const routeName = 'memories';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(memoriesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Memories'),
        centerTitle: true,
      ),
      body: async.when(
        data: (rows) {
          if (rows.isEmpty) {
            return const _EmptyState();
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: rows.length,
            itemBuilder: (context, index) {
              final row = rows[index];
              return _MemoryRow(row: row);
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Error: $error')),
      ),
    );
  }
}

/// One memory row: title + artist + "X years ago" + play count.
class _MemoryRow extends StatelessWidget {
  const _MemoryRow({required this.row});

  final PlayOnThisDayRow row;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: Theme.of(context)
              .colorScheme
              .surfaceContainer
              .withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Center(child: Icon(Icons.music_note)),
      ),
      title: Text(
        row.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        row.artist.isNotEmpty ? row.artist : 'Unknown artist',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            row.yearsAgoLabel,
            style: Theme.of(context).textTheme.labelSmall,
          ),
          Text(
            '${row.playCount} play${row.playCount == 1 ? '' : 's'} on this day',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
    );
  }
}

/// Empty state when there's no history yet.
class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.timer_off, size: 64, color: Colors.grey),
          const SizedBox(height: 16),
          Text(
            'No memories yet',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            'Play some music and we\'ll remember what you heard on this day.',
            style: Theme.of(context).textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
