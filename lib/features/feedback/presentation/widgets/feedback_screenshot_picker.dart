import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/feedback_gateway.dart';

/// Screenshot attachments for a feedback report. Screenshots are optional but
/// strongly encouraged because they usually explain a bug faster than text.
class FeedbackScreenshotPicker extends StatelessWidget {
  const FeedbackScreenshotPicker({
    super.key,
    required this.paths,
    required this.onAdd,
    required this.onRemove,
    this.errorText,
    this.enabled = true,
  });

  final List<String> paths;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;
  final String? errorText;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);
    final canAddMore = paths.length < kMaxFeedbackImages;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.image_outlined, size: 20, color: accent),
              const SizedBox(width: 8),
              Text(
                'Screenshots',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Encouraged',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                '${paths.length}/$kMaxFeedbackImages',
                style: theme.textTheme.bodySmall?.copyWith(color: weak),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'A screenshot often explains the problem faster than words. '
            'Add up to $kMaxFeedbackImages images.',
            style: theme.textTheme.bodySmall?.copyWith(color: weak, height: 1.35),
          ),
          if (paths.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (var i = 0; i < paths.length; i++)
                  _ScreenshotThumb(
                    key: ValueKey('feedback-thumb-$i'),
                    path: paths[i],
                    index: i,
                    enabled: enabled,
                    onRemove: onRemove,
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const ValueKey('feedback-add-image'),
            onPressed: canAddMore && enabled ? onAdd : null,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: Text(
              canAddMore
                  ? (paths.isEmpty ? 'Add screenshot' : 'Add another screenshot')
                  : 'Maximum $kMaxFeedbackImages screenshots',
            ),
          ),
          if (errorText != null && errorText!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 16,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    errorText!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ScreenshotThumb extends StatelessWidget {
  const _ScreenshotThumb({
    super.key,
    required this.path,
    required this.index,
    required this.enabled,
    required this.onRemove,
  });

  final String path;
  final int index;
  final bool enabled;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 84,
      height: 84,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(path),
                fit: BoxFit.cover,
                cacheWidth: 240,
                errorBuilder: (_, _, _) => Container(
                  color: theme.colorScheme.surfaceContainerHighest,
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 3,
            right: 3,
            child: Material(
              color: theme.colorScheme.surface.withValues(alpha: 0.92),
              shape: const CircleBorder(),
              child: InkWell(
                key: ValueKey('feedback-remove-image-$index'),
                customBorder: const CircleBorder(),
                onTap: enabled ? () => onRemove(index) : null,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.close,
                    size: 15,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
