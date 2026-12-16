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
  });

  final String id;
  final String message;
  final Duration duration;
}

/// Manages the active toast queue. Multiple toasts stack vertically at top.
class ToastController extends Notifier<List<ToastEntry>> {
  @override
  List<ToastEntry> build() => [];

  /// Shows a pill toast at the top. Dismisses automatically after [duration].
  void show(String message, {Duration duration = const Duration(seconds: 3)}) {
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    state = [...state, ToastEntry(id: id, message: message, duration: duration)];
    Timer(duration, () {
      if (ref.mounted) {
        state = state.where((entry) => entry.id != id).toList();
      }
    });
  }

  /// Dismisses all toasts.
  void clear() {
    state = const [];
  }
}

/// Active toasts.
final toastProvider =
    NotifierProvider<ToastController, List<ToastEntry>>(ToastController.new);

/// Shows a pill toast at the top of the app from any BuildContext.
///
/// Requires a [ProviderScope] ancestor. Falls back to a floating [SnackBar]
/// if Riverpod isn't available (shouldn't happen in production).
void showPillToast(BuildContext context, String text,
    {Duration duration = const Duration(seconds: 3)}) {
  try {
    final container = ProviderScope.containerOf(context);
    container.read(toastProvider.notifier).show(text, duration: duration);
    return;
  } catch (_) {}
  // Fallback: floating snackbar near top.
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(24, 40, 24, 0),
        shape: const StadiumBorder(),
        duration: duration,
        content: Text(text),
      ),
    );
}

/// Renders the toast queue at the top of the screen. Place once in the app
/// tree (e.g. inside [SpotilarkApp]'s builder).
class ToastOverlay extends ConsumerWidget {
  const ToastOverlay({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final toasts = ref.watch(toastProvider);
    if (toasts.isEmpty) return const SizedBox.shrink();

    return Stack(
      fit: StackFit.expand,
      children: List.generate(toasts.length, (index) {
        final entry = toasts[index];
        // Stack from top: first toast highest, each subsequent one lower.
        final top = 56.0 + (index * 72.0);
        return Positioned(
          top: top,
          left: 0,
          right: 0,
          child: _PillToast(message: entry.message),
        );
      }),
    );
  }
}

/// Single pill toast widget.
class _PillToast extends StatelessWidget {
  const _PillToast({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.92),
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
            Text(
              message,
              style: theme.textTheme.labelMedium?.copyWith(
                color: cs.onSurface.withValues(alpha: 0.95),
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
