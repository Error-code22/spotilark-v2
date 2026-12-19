import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/feedback_models.dart';

/// Local outbox list: reports saved on this device that have not reached
/// Supabase yet. Retries happen automatically, but a manual Retry is offered
/// so the user never has to wonder whether their report is stuck.
class FeedbackPendingQueue extends StatelessWidget {
  const FeedbackPendingQueue({
    super.key,
    required this.pending,
    required this.syncing,
    required this.onRetry,
  });

  final List<FeedbackReport> pending;
  final bool syncing;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (pending.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    return Container(
      key: const ValueKey('feedback-pending-queue'),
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
              Icon(Icons.cloud_upload_outlined, size: 20, color: accent),
              const SizedBox(width: 8),
              Text(
                'Waiting to send',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${pending.length}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Spacer(),
              TextButton.icon(
                key: const ValueKey('feedback-retry'),
                onPressed: syncing ? null : onRetry,
                icon: syncing
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh, size: 18),
                label: Text(syncing ? 'Sending...' : 'Retry'),
              ),
            ],
          ),
          Text(
            'Saved on this device. Spotilark sends pending reports '
            'automatically when it can reach the feedback service.',
            style: theme.textTheme.bodySmall?.copyWith(color: weak, height: 1.35),
          ),
          for (final report in pending)
            _PendingCard(report: report, accent: accent, weak: weak),
        ],
      ),
    );
  }
}

class _PendingCard extends StatelessWidget {
  const _PendingCard({
    required this.report,
    required this.accent,
    required this.weak,
  });

  final FeedbackReport report;
  final Color accent;
  final Color weak;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final images = report.imagePaths.length;
    final error = report.lastError?.trim();

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                report.kind == FeedbackKind.bug
                    ? Icons.bug_report_outlined
                    : Icons.lightbulb_outline,
                size: 16,
                color: accent,
              ),
              const SizedBox(width: 6),
              Text(
                report.kind.label,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                formatFeedbackTime(report.createdAtMs),
                style: theme.textTheme.bodySmall?.copyWith(color: weak),
              ),
            ],
          ),
          if (report.title.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              report.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            report.details,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.78),
              height: 1.35,
            ),
          ),
          if (images > 0) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(Icons.attach_file, size: 14, color: weak),
                const SizedBox(width: 4),
                Text(
                  '$images screenshot${images == 1 ? '' : 's'}',
                  style: theme.textTheme.bodySmall?.copyWith(color: weak),
                ),
              ],
            ),
          ],
          if (error != null && error.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 14,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    'Last attempt: $error',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                      height: 1.3,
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

/// Short local timestamp for the outbox card, e.g. `18 Dec, 14:05`.
String formatFeedbackTime(int createdAtMs) {
  final dt = DateTime.fromMillisecondsSinceEpoch(
    createdAtMs,
    isUtc: true,
  ).toLocal();
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final hour = dt.hour.toString().padLeft(2, '0');
  final minute = dt.minute.toString().padLeft(2, '0');
  return '${dt.day} ${months[dt.month - 1]}, $hour:$minute';
}
