import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/feedback_models.dart';

/// Two-card picker for "Bug report" vs "Feature request". The selected kind
/// drives the details label/hint and the Supabase `kind` value.
class FeedbackKindSelector extends StatelessWidget {
  const FeedbackKindSelector({
    super.key,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
  });

  final FeedbackKind selected;
  final ValueChanged<FeedbackKind> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _KindCard(
                key: const ValueKey('feedback-kind-bug'),
                kind: FeedbackKind.bug,
                icon: Icons.bug_report_outlined,
                selected: selected == FeedbackKind.bug,
                accent: accent,
                enabled: enabled,
                onTap: () => onChanged(FeedbackKind.bug),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _KindCard(
                key: const ValueKey('feedback-kind-feature'),
                kind: FeedbackKind.feature,
                icon: Icons.lightbulb_outline,
                selected: selected == FeedbackKind.feature,
                accent: accent,
                enabled: enabled,
                onTap: () => onChanged(FeedbackKind.feature),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          selected.blurb,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
          ),
        ),
      ],
    );
  }
}

class _KindCard extends StatelessWidget {
  const _KindCard({
    super.key,
    required this.kind,
    required this.icon,
    required this.selected,
    required this.accent,
    required this.enabled,
    required this.onTap,
  });

  final FeedbackKind kind;
  final IconData icon;
  final bool selected;
  final Color accent;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.65);
    final borderColor = selected
        ? accent.withValues(alpha: 0.8)
        : theme.colorScheme.onSurface.withValues(alpha: 0.14);
    final fillColor = selected
        ? Color.alphaBlend(accent.withValues(alpha: 0.14), theme.cardColor)
        : theme.cardColor;

    return Semantics(
      button: true,
      selected: selected,
      label: kind.label,
      child: Opacity(
        opacity: enabled ? 1 : 0.6,
        child: Material(
          color: fillColor,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: enabled ? onTap : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: borderColor,
                  width: selected ? 1.5 : 1,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 19, color: selected ? accent : weak),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      kind.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
