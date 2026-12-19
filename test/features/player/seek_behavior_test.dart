/// Tests for seek behavior fix (Report B fix).
///
/// Verifies online (YouTube) source detection and the seek strategy that
/// skips the pause/seek/play cycle for online streams while keeping it for
/// playing local sources.
library;

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/core/audio/audio_handler.dart';

void main() {
  group('isOnlineMediaItem', () {
    test('detects MediaItem with youtube source as online', () {
      final onlineItem = MediaItem(
        id: 'youtube:dQw4w9WgXcQ',
        title: 'Test',
        extras: {
          'source': 'youtube',
          'streamUrl': 'https://...',
          'videoId': 'dQw4w9WgXcQ',
        },
      );

      expect(isOnlineMediaItem(onlineItem), isTrue);
    });

    test('treats local, downloaded, and null-extras items as local', () {
      expect(
        isOnlineMediaItem(
          MediaItem(id: 'content://media/1', title: 'Local'),
        ),
        isFalse,
      );
      expect(
        isOnlineMediaItem(
          MediaItem(
            id: 'youtube:abc',
            title: 'Saved',
            extras: const {'source': 'download', 'downloadPath': '/tmp/a'},
          ),
        ),
        isFalse,
      );
      expect(
        isOnlineMediaItem(
          MediaItem(id: 'youtube:abc', title: 'No extras', extras: null),
        ),
        isFalse,
      );
    });
  });

  group('shouldPauseAroundSeek', () {
    test('pauses only for a playing local source', () {
      expect(
        shouldPauseAroundSeek(isOnline: false, wasPlaying: true),
        isTrue,
      );
      expect(
        shouldPauseAroundSeek(isOnline: false, wasPlaying: false),
        isFalse,
      );
      expect(
        shouldPauseAroundSeek(isOnline: true, wasPlaying: true),
        isFalse,
      );
      expect(
        shouldPauseAroundSeek(isOnline: true, wasPlaying: false),
        isFalse,
      );
    });
  });
}
