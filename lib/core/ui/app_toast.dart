/// Pill-shaped toast that pops at the top of the app.
///
/// Replaces [SnackBar] across Spotilark. Toasts are managed by
/// [toastProvider] and rendered by [ToastOverlay], which should be inserted
/// once at the top of the app tree (see `SpotilarkApp` in `main.dart`).
///
/// Usage:
/// ```dart
/// ref.read(toastProvider.notifier).show('Playing on PC');
/// // or from a non-ProviderScope context:
/// showPillToast(context, 'Playing on PC');
/// ```
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One toast entry.
class ToastEntry {
  const ToastEntry({
    required this.id,
    required this.message,
    this.duration = const Duration(seconds: 3),
    this.actionLabel,
    this.onAction,
  });

  final String id;
  final String message;
  final Duration duration;
  final String? actionLabel;
  final VoidCallback? onAction;
}

/// Manages the active toast queue. Multiple toasts stack vertically at top.
class ToastController extends Notifier<List<ToastEntry>> {
  final _timers = <Timer>[];
  int _nextId = 0;

  @override
  List<ToastEntry> build() {
    ref.onDispose(() {
      for (final t in _timers) {
        t.cancel();
      }
      _timers.clear();
    });
    return [];
  }

  /// Shows a pill toast at the top. Dismisses automatically after [duration].
  void show(
    String message, {
    Duration duration = const Duration(seconds: 3),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_nextId++}';
    state = [
      ...state,
      ToastEntry(
        id: id,
        message: message,
        duration: duration,
        actionLabel: actionLabel,
        onAction: onAction,
      ),
    ];
    final t = Timer(duration, () => dismiss(id));
    _timers.add(t);
  }

  /// Removes one toast by id (timer expiry or action tap).
  void dismiss(String id) {
    if (!ref.mounted) return;
    state = state.where((entry) => entry.id != id).toList();
  }

  /// Dismisses all toasts.
  void clear() {
    state = const [];
  }
}

/// Active toasts.
final toastProvider = NotifierProvider<ToastController, List<ToastEntry>>(
  ToastController.new,
);

/// Number of currently mounted [ToastOverlay] widgets. When at least one is
/// mounted, [showPillToast] uses the overlay (via [toastProvider]) instead of
/// a [SnackBar].
int _mountedToastOverlays = 0;

/// Number of mounted [ToastOverlay] widgets.
@visibleForTesting
int get mountedToastOverlayCount => _mountedToastOverlays;

/// Shows a SnackBar fallback with the same content/action as a pill toast.
void _showSnackBarFallback(
  ScaffoldMessengerState? messenger,
  String text, {
  required Duration duration,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  if (messenger == null) return;
  final action = actionLabel == null || onAction == null
      ? null
      : SnackBarAction(label: actionLabel, onPressed: onAction);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(24, 40, 24, 0),
        shape: const StadiumBorder(),
        duration: duration,
        content: Text(text),
        action: action,
      ),
    );
}

/// Shows a pill toast using a captured [ProviderContainer] and fallback
/// [ScaffoldMessengerState]. Useful after an async gap when the launching
/// widget (and its context) may have unmounted.
void showPillToastCaptured({
  required ProviderContainer container,
  required ScaffoldMessengerState? messenger,
  required String text,
  Duration duration = const Duration(seconds: 3),
  String? actionLabel,
  VoidCallback? onAction,
}) {
  if (_mountedToastOverlays > 0) {
    container
        .read(toastProvider.notifier)
        .show(
          text,
          duration: duration,
          actionLabel: actionLabel,
          onAction: onAction,
        );
    return;
  }
  _showSnackBarFallback(
    messenger,
    text,
    duration: duration,
    actionLabel: actionLabel,
    onAction: onAction,
  );
}

/// Shows a pill toast at the top of the app from any BuildContext.
///
/// When a [ToastOverlay] is mounted and a [ProviderScope] ancestor is
/// available, the toast is pushed to [toastProvider] and rendered once by the
/// overlay. Otherwise (e.g. isolated widget tests without an overlay, or no
/// ProviderScope) it falls back to a floating [SnackBar].
void showPillToast(
  BuildContext context,
  String text, {
  Duration duration = const Duration(seconds: 3),
  String? actionLabel,
  VoidCallback? onAction,
}) {
  if (_mountedToastOverlays > 0) {
    try {
      ProviderScope.containerOf(context)
          .read(toastProvider.notifier)
          .show(
            text,
            duration: duration,
            actionLabel: actionLabel,
            onAction: onAction,
          );
      return;
    } catch (_) {
      // No ProviderScope available — fall through to the SnackBar fallback.
    }
  }

  _showSnackBarFallback(
    ScaffoldMessenger.maybeOf(context),
    text,
    duration: duration,
    actionLabel: actionLabel,
    onAction: onAction,
  );
}

/// Renders the toast queue at the top of the screen. Place once in the app
/// tree (e.g. inside [SpotilarkApp]'s builder).
class ToastOverlay extends ConsumerStatefulWidget {
  const ToastOverlay({super.key});

  @override
  ConsumerState<ToastOverlay> createState() => _ToastOverlayState();
}

class _ToastOverlayState extends ConsumerState<ToastOverlay> {
  @override
  void initState() {
    super.initState();
    _mountedToastOverlays++;
  }

  @override
  void dispose() {
    _mountedToastOverlays--;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final toasts = ref.watch(toastProvider);
    if (toasts.isEmpty) return const SizedBox.shrink();

    // (keeps the null-aware element Dart 3.8+ syntax happy)
    return Stack(
      fit: StackFit.expand,
      children: List.generate(toasts.length, (index) {
        final entry = toasts[index];
        // Stack from top: first toast highest, each subsequent one lower.
        final top = 56.0 + (index * 64.0);
        return Positioned(
          top: top,
          left: 0,
          right: 0,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _PillToast(entry: entry),
            ),
          ),
        );
      }),
    );
  }
}

/// Single pill toast widget.
class _PillToast extends ConsumerWidget {
  const _PillToast({required this.entry});

  final ToastEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final hasAction = entry.actionLabel != null && entry.onAction != null;
    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: EdgeInsets.fromLTRB(16, 10, hasAction ? 8 : 16, 10),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(1000),
          border: Border.all(
            color: cs.onSurface.withValues(alpha: 0.12),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                entry.message,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: cs.onSurface.withValues(alpha: 0.95),
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (hasAction) ...[
              const SizedBox(width: 4),
              TextButton(
                onPressed: () {
                  ref.read(toastProvider.notifier).dismiss(entry.id);
                  entry.onAction?.call();
                },
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(entry.actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
