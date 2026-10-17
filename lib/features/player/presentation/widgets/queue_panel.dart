import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/format.dart';
import '../../../playback/data/playback_providers.dart';

/// The play queue page — Lark's `MotionPlayingListFragment` /
/// `play_queue_root_container` (Screen-Spec §6.2). Slides up over the full
/// player on a 400 ms `Cubic(0.2, 0, 0.4, 1)` (the `show_playing_list`
/// transition). The cover stays visible above it, per the ConstraintSet.
class QueuePanel extends ConsumerWidget {
  const QueuePanel({
    super.key,
    required this.onSelect,
    required this.onDismiss,
    required this.currentId,
  });

  /// Tapping a row seeks the session to it (handler.skipToQueueItem).
  final ValueChanged<int> onSelect;

  /// Handle tap or drag-down closes the panel (`top_click_mask` behaviour).
  final VoidCallback onDismiss;

  /// The currently-playing MediaItem.id, for the accent highlight.
  final String? currentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final queueAsync = ref.watch(queueProvider);
    final queue = queueAsync.value ?? const <MediaItem>[];

    // The panel surface IS the rows' Material (paints the colour, clips the
    // rounded corners): a DecoratedBox/Container background sitting between
    // ListTiles and their Material ancestor hides ink splashes and
    // selectedTileColor — Flutter debug-asserts it, and rightly so.
    return Material(
      color: theme.colorScheme.surface,
      elevation: 10,
      shadowColor: Colors.black.withValues(alpha: 0.35),
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Column(
        children: [
          // Grab handle: tap or drag down to close (back key does the same
          // one level up via the shell's didPopRoute).
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onDismiss,
            onVerticalDragEnd: (d) {
              if (d.velocity.pixelsPerSecond.dy >= 0) onDismiss();
            },
            child: Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Text('Playing queue', style: theme.textTheme.titleMedium),
                const SizedBox(width: 8),
                Text(
                  '${queue.length}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: queue.isEmpty
                ? Center(
                    child: Text(
                      'Nothing in the queue yet',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: queue.length,
                    itemBuilder: (context, index) {
                      final item = queue[index];
                      final isCurrent = item.id == currentId;
                      final accent = theme.colorScheme.primary;

                      return ListTile(
                        selected: isCurrent,
                        selectedTileColor:
                            accent.withValues(alpha: 0.08),
                        leading: isCurrent
                            ? Icon(Icons.graphic_eq, color: accent)
                            : Text(
                                '${index + 1}',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme
                                      .colorScheme.onSurface.withValues(alpha: 0.4),
                                ),
                              ),
                        title: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isCurrent ? accent : null,
                            fontWeight: isCurrent ? FontWeight.w600 : null,
                          ),
                        ),
                        subtitle: item.artist == null
                            ? null
                            : Text(
                                item.artist!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                        trailing: Text(
                          item.duration == null
                              ? ''
                              : formatDuration(item.duration!),
                          style: theme.textTheme.labelSmall,
                        ),
                        onTap: () => onSelect(index),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
