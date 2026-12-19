import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/system_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/error_logger.dart';
import '../../settings/data/settings_providers.dart';
import '../data/feedback_gateway.dart';
import '../data/feedback_models.dart';
import '../data/feedback_providers.dart';
import 'widgets/feedback_banners.dart';
import 'widgets/feedback_kind_selector.dart';
import 'widgets/feedback_pending_queue.dart';
import 'widgets/feedback_screenshot_picker.dart';

/// Settings -> Feedback: report a bug or request a feature, with optional
/// (strongly encouraged) screenshots.
///
/// No account is required. Every submission is saved to the local Drift
/// outbox first, then uploaded to Supabase; if the upload fails the card stays
/// in "Waiting to send" and is retried automatically or via Retry.
class FeedbackScreen extends ConsumerStatefulWidget {
  const FeedbackScreen({super.key});

  @override
  ConsumerState<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends ConsumerState<FeedbackScreen> {
  final _titleController = TextEditingController();
  final _detailsController = TextEditingController();
  final _contactController = TextEditingController();

  FeedbackKind _kind = FeedbackKind.bug;
  final List<String> _images = [];
  bool _includeLogs = true;
  String? _formError;
  String? _imageError;
  FeedbackSubmitOutcome? _outcome;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(feedbackControllerProvider.notifier).syncPending());
    });
  }

  @override
  void dispose() {
    _titleController.dispose();
    _detailsController.dispose();
    _contactController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    if (_images.length >= kMaxFeedbackImages) return;
    setState(() => _imageError = null);
    final path = await ref.read(fileChannelProvider).pickFeedbackImageCopy();
    if (!mounted || path == null || path.trim().isEmpty) return;
    if (_images.length >= kMaxFeedbackImages) return;
    try {
      final file = File(path);
      if (await file.exists() &&
          await file.length() > kMaxFeedbackImageBytes) {
        try {
          await file.delete();
        } catch (_) {
          // Best-effort cleanup of the private copy.
        }
        if (!mounted) return;
        setState(() {
          _imageError =
              'That image is larger than 10 MB. Choose a smaller screenshot.';
        });
        return;
      }
    } catch (_) {
      // If the size cannot be read now, upload validates it again.
    }
    if (!mounted) return;
    setState(() {
      _images.add(path);
      _imageError = null;
    });
  }

  void _removeImage(int index) {
    if (index < 0 || index >= _images.length) return;
    final path = _images[index];
    setState(() {
      _images.removeAt(index);
      _imageError = null;
    });
    unawaited(_deleteDraftImage(path));
  }

  Future<void> _deleteDraftImage(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Unreferenced private copy; harmless if it stays.
    }
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    var details = _detailsController.text.trim();
    if (details.isEmpty) {
      setState(() {
        _formError = _kind == FeedbackKind.bug
            ? 'Please describe what happened.'
            : 'Please describe what you would like.';
        _outcome = null;
      });
      return;
    }
    if (_includeLogs) {
      final logTail = readLogTail();
      if (logTail.isNotEmpty) {
        details = '$details\n\n--- Recent error logs ---\n$logTail';
      }
    }
    setState(() {
      _formError = null;
      _imageError = null;
      _outcome = null;
    });

    AppInfo? info;
    try {
      info = await ref.read(appInfoProvider.future);
    } catch (_) {
      info = null;
    }
    if (!mounted) return;

    try {
      final outcome = await ref
          .read(feedbackControllerProvider.notifier)
          .submit(
            kind: _kind,
            title: _titleController.text.trim(),
            details: details,
            contact: _contactController.text,
            appVersion: info?.version ?? '',
            buildNumber: info?.buildNumber ?? '',
            platform: Platform.operatingSystem,
            imagePaths: _images,
          );
      if (!mounted) return;
      // The report now lives in the outbox, which owns the screenshots until
      // upload succeeds. Clear the form without deleting those copies.
      _titleController.clear();
      _detailsController.clear();
      _contactController.clear();
      setState(() {
        _images.clear();
        _outcome = outcome;
        _formError = null;
      });
    } on FeedbackException catch (error) {
      if (!mounted) return;
      setState(() {
        _formError = error.message;
        _outcome = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _formError =
            'Could not save your feedback on this device. Please try again.';
        _outcome = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent =
        theme.extension<SpotilarkPalette>()?.accent ??
        SpotilarkPalette.defaultAccent;
    final weak = theme.colorScheme.onSurface.withValues(alpha: 0.62);
    final feedbackState = ref.watch(feedbackControllerProvider);
    final submitting = feedbackState.submitting;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Send feedback'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/settings'),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                FeedbackIntroCard(accent: accent, weak: weak),
                const SizedBox(height: 18),
                Text(
                  'What is this about?',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                FeedbackKindSelector(
                  selected: _kind,
                  enabled: !submitting,
                  onChanged: (kind) => setState(() {
                    _kind = kind;
                    if (_formError != null) _formError = null;
                  }),
                ),
                const SizedBox(height: 16),
                TextField(
                  key: const ValueKey('feedback-title-field'),
                  controller: _titleController,
                  enabled: !submitting,
                  textInputAction: TextInputAction.next,
                  maxLength: 120,
                  decoration: const InputDecoration(
                    labelText: 'Title (optional)',
                    hintText: 'Short summary, e.g. Playlist vanishes on restart',
                    border: OutlineInputBorder(),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('feedback-details-field'),
                  controller: _detailsController,
                  enabled: !submitting,
                  minLines: 5,
                  maxLines: 10,
                  maxLength: 4000,
                  decoration: InputDecoration(
                    labelText: _kind.detailsLabel,
                    hintText: _kind.detailsHint,
                    alignLabelWithHint: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FeedbackScreenshotPicker(
                  paths: _images,
                  enabled: !submitting,
                  onAdd: _pickImage,
                  onRemove: _removeImage,
                  errorText: _imageError,
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('feedback-contact-field'),
                  controller: _contactController,
                  enabled: !submitting,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Contact (optional)',
                    hintText: 'Email or username if you want a reply',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  key: const ValueKey('feedback-include-logs'),
                  title: const Text('Include recent error logs'),
                  subtitle: const Text('Attaches the last 200 log lines to help diagnose the issue.'),
                  value: _includeLogs,
                  onChanged: submitting ? null : (value) => setState(() => _includeLogs = value ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                ),
                if (_formError != null) ...[
                  const SizedBox(height: 12),
                  FeedbackMessageBanner(
                    key: const ValueKey('feedback-error'),
                    icon: Icons.error_outline,
                    color: theme.colorScheme.error,
                    text: _formError!,
                  ),
                ],
                if (_outcome != null) ...[
                  const SizedBox(height: 12),
                  FeedbackMessageBanner(
                    key: const ValueKey('feedback-outcome'),
                    icon: _outcome!.sent
                        ? Icons.mark_email_read_outlined
                        : Icons.schedule_send_outlined,
                    color: accent,
                    text: _outcome!.message,
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton.icon(
                  key: const ValueKey('feedback-submit'),
                  onPressed: submitting ? null : _submit,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  icon: submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded),
                  label: Text(submitting ? 'Sending...' : 'Send feedback'),
                ),
                if (feedbackState.pending.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  FeedbackPendingQueue(
                    pending: feedbackState.pending,
                    syncing: feedbackState.syncing,
                    onRetry: () => unawaited(
                      ref
                          .read(feedbackControllerProvider.notifier)
                          .syncPending(),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Text(
                  'Spotilark sends the report and any screenshots to the '
                  'developer\u2019s feedback inbox. Nothing else from your '
                  'library is included.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: weak,
                    height: 1.4,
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
