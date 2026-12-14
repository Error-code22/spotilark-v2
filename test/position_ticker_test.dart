import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/audio/audio_handler.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

/// Only the live position getter is used by the ticker. The real handler needs
/// a platform player, so this seam keeps the test on the provider, not on
/// audio_service.
class _FakePositionHandler implements PlaybackHandler {
  _FakePositionHandler(this.current);

  Duration current;

  @override
  Duration get position => current;

  /// The ticker only advances once the engine is actually playing audio; in
  /// this test we simulate that state so the first yield is the live position.
  @override
  bool get isPlayingAudio => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  test('ticker seeds the live position instead of emitting a null/zero gap', () async {
    final handler = _FakePositionHandler(const Duration(seconds: 42));
    final container = ProviderContainer(
      overrides: [audioHandlerProvider.overrideWithValue(handler)],
    );
    addTearDown(container.dispose);

    final subscription = container.listen(positionTickerProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);

    expect(
      container.read(positionTickerProvider).value,
      const Duration(seconds: 42),
      reason: 'a remount must paint the current position immediately',
    );

    subscription.close();
  });
}
