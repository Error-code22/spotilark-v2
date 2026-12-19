import 'package:flutter/material.dart';

/// Intro card at the top of the feedback screen: no account needed, saved
/// locally first and sent automatically later.
class FeedbackIntroCard extends StatelessWidget {
  const FeedbackIntroCard({
    super.key,
    required this.accent,
    required this.weak,
  });

  final Color accent;
  final Color weak;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          accent.withValues(alpha: 0.1),
          theme.cardColor,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.chat_bubble_outline, size: 20, color: accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Tell us what broke or what you would love to see. No account '
              'needed: reports save on this device first, then send '
              'automatically when Spotilark can reach the feedback service.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: weak,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Inline success / queued / error banner shown above the submit button.
class FeedbackMessageBanner extends StatelessWidget {
  const FeedbackMessageBanner({
    super.key,
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 19, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
