/// One-shot messages produced by playback plumbing.
///
/// The progressive queue filler keeps running after the screen that started
/// playback may be gone, so it cannot show a snackbar itself. It reports here
/// instead; a persistent shell listener owns the presentation. Reports are
/// coalesced, so ten dead videos produce one message rather than ten.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A message waiting for the shell to present it.
class PlaybackNotice {
  const PlaybackNotice({required this.id, required this.message});

  /// Monotonic id so a listener can dismiss exactly the notice it showed
  /// without racing a newer one.
  final int id;

  final String message;
}

class PlaybackNoticeController extends Notifier<PlaybackNotice?> {
  /// Small window so consecutive skips in one filler run collapse together.
  static const Duration _flushDelay = Duration(milliseconds: 1200);

  Timer? _flushTimer;
  int _pendingSkips = 0;
  int _nextId = 0;

  @override
  PlaybackNotice? build() {
    ref.onDispose(() => _flushTimer?.cancel());
    return null;
  }

  /// Records an online entry the queue could not resolve.
  void reportSkippedOnlineTrack() {
    _pendingSkips++;
    _flushTimer?.cancel();
    _flushTimer = Timer(_flushDelay, _flushSkips);
  }

  void _flushSkips() {
    final count = _pendingSkips;
    _pendingSkips = 0;
    if (count == 0) return;

    state = PlaybackNotice(
      id: ++_nextId,
      message: count == 1
          ? 'Skipped an unavailable track.'
          : 'Skipped $count unavailable tracks.',
    );
  }

  /// Called once the listener handed [id] to the ScaffoldMessenger. A newer
  /// notice is left untouched.
  void dismiss(int id) {
    if (state?.id == id) state = null;
  }
}

final playbackNoticeProvider =
    NotifierProvider<PlaybackNoticeController, PlaybackNotice?>(
      PlaybackNoticeController.new,
    );
