// showPillToast: single toast via ToastOverlay when mounted, SnackBar fallback
// when no overlay is mounted.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/ui/app_toast.dart';

void main() {
  testWidgets('showPillToast renders only the overlay pill when mounted', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Positioned.fill(child: const ToastOverlay()),
                Builder(
                  builder: (context) => Center(
                    child: ElevatedButton(
                      onPressed: () =>
                          showPillToast(context, 'Connection lost'),
                      child: const Text('toast'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(mountedToastOverlayCount, 1);

    await tester.tap(find.text('toast'));
    await tester.pump();

    expect(find.text('Connection lost'), findsOneWidget);
    expect(find.byType(ToastOverlay), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold)),
    );
    final toasts = container.read(toastProvider);
    expect(toasts, hasLength(1));
    expect(toasts.single.message, 'Connection lost');

    // Unmount the overlay/provider so the toast timer is cancelled and the
    // mounted overlay count returns to zero.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(mountedToastOverlayCount, 0);
  });

  testWidgets('showPillToast falls back to SnackBar without ToastOverlay', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showPillToast(context, 'Fallback toast'),
                  child: const Text('toast'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(mountedToastOverlayCount, 0);

    await tester.tap(find.text('toast'));
    await tester.pump();

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Fallback toast'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold)),
    );
    expect(container.read(toastProvider), isEmpty);

    // Unmount to cancel the SnackBar timer and dispose the provider.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(mountedToastOverlayCount, 0);
  });

  testWidgets('toast action runs its callback and dismisses the pill', (
    tester,
  ) async {
    var undone = false;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Positioned.fill(child: const ToastOverlay()),
                Builder(
                  builder: (context) => Center(
                    child: ElevatedButton(
                      onPressed: () => showPillToast(
                        context,
                        'Removed',
                        actionLabel: 'Undo',
                        onAction: () => undone = true,
                      ),
                      child: const Text('toast'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('toast'));
    await tester.pump();
    expect(find.text('Removed'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(undone, isTrue);
    expect(find.text('Removed'), findsNothing);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold)),
    );
    expect(container.read(toastProvider), isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
