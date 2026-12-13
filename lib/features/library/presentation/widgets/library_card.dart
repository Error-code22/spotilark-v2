import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/lark_tokens.dart';

/// A sticker-style card used in the library grid (playlists, albums, folders).
///
/// The card shows a cover widget on top, then a title and optional subtitle.
/// It uses [LarkTokens] for all geometry and motion values so the visual
/// language stays consistent across the app.
class LibraryCard extends StatefulWidget {
  const LibraryCard({
    super.key,
    required this.cover,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.onLongPress,
  });

  /// Cover art widget (typically a [PlaylistCover] or [LibraryCover]).
  final Widget cover;

  /// Primary text, one line with ellipsis.
  final String title;

  /// Optional secondary text, one line with ellipsis.
  final String? subtitle;

  /// Called when the card is tapped.
  final VoidCallback onTap;

  /// Called when the card is long-pressed.
  final VoidCallback? onLongPress;

  @override
  State<LibraryCard> createState() => _LibraryCardState();
}

class _LibraryCardState extends State<LibraryCard> {
  double _scale = 1.0;

  void _onHighlightChanged(bool highlighted) {
    setState(() {
      _scale = highlighted ? LarkTokens.pressScale : 1.0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final weak = palette?.contentWeak ?? cs.onSurfaceVariant;

    return AnimatedScale(
      scale: _scale,
      duration: _scale < 1.0 ? LarkTokens.pressIn : LarkTokens.pressOut,
      curve: Curves.easeOut,
      child: Material(
        color: cs.surfaceContainerHigh,
        borderRadius: LarkTokens.cardRadius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onHighlightChanged: _onHighlightChanged,
          borderRadius: LarkTokens.cardRadius,
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(
                color: cs.outlineVariant,
                width: LarkTokens.strokeThin,
              ),
              borderRadius: LarkTokens.cardRadius,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Cover takes full width; height is driven by the cover widget.
                widget.cover,
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (widget.subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          widget.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodySmall?.copyWith(color: weak),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A horizontally laid-out chip used for smart playlist filters at the top of
/// the Playlists tab.
///
/// Fixed height 38 (ZYX's filter-chip height); radius and motion come from
/// [LarkTokens]. Theme colors only.
class LibraryChip extends StatelessWidget {
  const LibraryChip({
    super.key,
    required this.icon,
    required this.label,
    this.count,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String? count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? cs.primary;
    final weak = palette?.contentWeak ?? cs.onSurfaceVariant;

    return Material(
      color: cs.surfaceContainerHigh,
      borderRadius: LarkTokens.chipRadius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: LarkTokens.chipRadius,
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            border: Border.all(
              color: cs.outlineVariant,
              width: LarkTokens.strokeThin,
            ),
            borderRadius: LarkTokens.chipRadius,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: accent),
              const SizedBox(width: 8),
              Text(
                label,
                style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
              if (count != null) ...[
                const SizedBox(width: 6),
                Text(count!, style: tt.bodySmall?.copyWith(color: weak)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
