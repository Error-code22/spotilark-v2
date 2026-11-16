// Verifies the shared playback-notice API used by the global skip snackbar.
//
// testWidgets (not plain test) so tester.pump advances the fake clock and the
// controller's 1200ms flush timer can fire.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/playback/data/playback_notice.dart';

void main() {
  testWidgets('coalesces consecutive skips into one notice', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final n = container.read(playbackNoticeProvider.notifier);
    n.reportSkippedOnlineTrack();
    n.reportSkippedOnlineTrack();

    await tester.pump(const Duration(milliseconds: 1300));

    expect(
      container.read(playbackNoticeProvider)?.message,
      'Skipped 2 unavailable tracks.',
    );
  });

  testWidgets('a single skip reports the singular message', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final n = container.read(playbackNoticeProvider.notifier);
    n.reportSkippedOnlineTrack();

    await tester.pump(const Duration(milliseconds: 1300));

    expect(
      container.read(playbackNoticeProvider)?.message,
      'Skipped an unavailable track.',
    );
  });

  testWidgets('dismiss(id) clears the notice it showed', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final n = container.read(playbackNoticeProvider.notifier);
    n.reportSkippedOnlineTrack();
    await tester.pump(const Duration(milliseconds: 1300));

    final notice = container.read(playbackNoticeProvider);
    expect(notice, isNotNull);

    n.dismiss(notice!.id);
    expect(container.read(playbackNoticeProvider), isNull);
  });
}
