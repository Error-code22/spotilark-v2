import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/connect/data/connect_providers.dart';
import 'package:spotilark/features/connect/domain/connect_models.dart';

void main() {
  test('host notices reach listeners in order, even with repeated text', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final seen = <ConnectHostNoticeKind>[];
    container.listen<ConnectHostNotice?>(
      connectHostNoticeProvider,
      (previous, next) {
        if (next != null) seen.add(next.kind);
      },
    );

    final controller = container.read(connectHostNoticeProvider.notifier);
    controller.show(
      const ConnectHostNotice(
        kind: ConnectHostNoticeKind.received,
        message: 'Receiving a track from your phone…',
      ),
    );
    controller.show(
      const ConnectHostNotice(
        kind: ConnectHostNoticeKind.working,
        message: 'Fetching it from YouTube…',
      ),
    );
    controller.show(
      const ConnectHostNotice(
        kind: ConnectHostNoticeKind.playing,
        message: 'Playing it.',
      ),
    );

    expect(seen, [
      ConnectHostNoticeKind.received,
      ConnectHostNoticeKind.working,
      ConnectHostNoticeKind.playing,
    ]);
  });

  test('only failed notices are errors', () {
    const received = ConnectHostNotice(
      kind: ConnectHostNoticeKind.received,
      message: 'Receiving…',
    );
    const failed = ConnectHostNotice(
      kind: ConnectHostNoticeKind.failed,
      message: 'Could not play: no results.',
    );

    expect(received.isError, isFalse);
    expect(failed.isError, isTrue);
  });
}
