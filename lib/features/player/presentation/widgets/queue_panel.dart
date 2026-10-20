import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/format.dart';
import '../../../../core/widgets/playing_wave.dart';
import '../../../playback/data/playback_providers.dart';

/// The play queue page — Lark's `MotionPlayingListFragment` /
/// `play_queue_root_container` (Screen-Spec §6.2). Slides up over the full
/// player on a 400 ms `Cubic(0.2, 0, 0.4, 1)` (the `show_playing_list`
/// transition). M6b: fills 84.4% of the view (dump `13_player_queue`) — the
/// header above it carries `progress_top`/`action_play_top`, so this panel
/// ends with the §6.2 `menu_layout` (direct mode picks) where Lark puts it.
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
    final playing = ref.watch(isPlayingProvider);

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
            key: const ValueKey('queue-handle'),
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
                            ? PlayingWave(
                                size: 20,
                                color: accent,
                                animate: playing,
                              )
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

          // ── §6.2 `menu_layout`: direct mode picks (action_shuffle /
          // action_loop / action_loop_one) — the main transport is behind
          // the panel now, so mode control lives here.
          const Divider(height: 1),
          Padding(
            padding: EdgeInsets.only(
              left: 8,
              right: 8,
              bottom: MediaQuery.viewPaddingOf(context).bottom + 4,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _ModeButton(mode: PlayMode.shuffle, icon: Icons.shuffle),
                _ModeButton(mode: PlayMode.all, icon: Icons.repeat),
                _ModeButton(mode: PlayMode.single, icon: Icons.repeat_one),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One §6.2 menu_layout mode button; accent-tinted while its mode is active.
class _ModeButton extends ConsumerWidget {
  const _ModeButton({required this.mode, required this.icon});

  final PlayMode mode;
  final IconData icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final current = ref.watch(playModeProvider);
    final active = current == mode;

    return IconButton(
      onPressed: () => ref.read(playModeProvider.notifier).set(mode),
      icon: Icon(
        icon,
        color: active
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurface.withValues(alpha: 0.6),
      ),
    );
  }
}
