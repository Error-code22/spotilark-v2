// M10 — the progressive mixed playlist queue. The first entry starts
// immediately, online rows resolve only when they enter the two-row lookahead,
// and the filler waits for the live index to advance before resolving more.
import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/core/audio/audio_handler.dart';
import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/platform/system_providers.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';
import 'package:spotilark/features/streaming/media_extractor.dart';
import 'package:spotilark/features/streaming/playlist_playback.dart';
import 'package:spotilark/features/streaming/stream_models.dart';
import 'package:spotilark/features/streaming/stream_resolver.dart';
import 'package:spotilark/features/streaming/streaming_providers.dart';

class _RecordingHandler implements PlaybackHandler {
  List<MediaItem>? firstQueue;
  final added = <MediaItem>[];
  final indices = StreamController<int?>.broadcast();

  int? index = 0;

  @override
  Future<void> setQueueAndPlay(
    List<MediaItem> items, {
    int startIndex = 0,
  }) async {
    firstQueue = items;
  }

  @override
  Future<void> addToQueue(
    List<MediaItem> items, {
    bool playNext = false,
  }) async {
    added.addAll(items);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {}

  @override
  int? get currentIndex => index;

  @override
  Stream<int?> get currentIndexStream => indices.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _CountingExtractor implements MediaExtractor {
  int calls = 0;

  @override
  Future<MediaExtraction> extract(String videoId) async {
    calls++;
    return MediaExtraction(
      videoId: videoId,
      title: 'Video $videoId',
      uploader: 'Uploader',
      duration: const Duration(seconds: 30),
      fetchedAt: DateTime(2026, 1, 1),
      audioStreams: [
        MediaStream(
          url: 'https://cdn.test/$videoId.m4a',
          hasAudio: true,
          hasVideo: false,
          mimeType: 'audio/mp4',
          bitrateKbps: 128,
        ),
      ],
    );
  }
}

class _SilentPrompt extends NotificationPrompt {
  _SilentPrompt(super.ref);

  @override
  Future<void> maybeRequest() async {}
}

class _Harness extends ConsumerWidget {
  const _Harness({required this.entries, required this.onDone});

  final List<PlaylistEntry> entries;
  final void Function(Object? error) onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () async {
            try {
              await playPlaylistEntries(ref, entries);
              onDone(null);
            } catch (error) {
              onDone(error);
            }
          },
          child: const Text('play'),
        ),
      ),
    );
  }
}

Track _track(int id) => Track(
  id: id,
  title: 'Local $id',
  artist: 'Artist',
  album: 'Album',
  durationMs: 30000,
  sizeBytes: 0,
  dateAddedSec: 0,
  dateModifiedSec: 0,
  mimeType: 'audio/mpeg',
  isVideo: false,
  folderPath: '/music',
  fileName: 'local$id.mp3',
  isHidden: false,
  isUserHidden: false,
  playCount: 0,
  isFavorite: false,
  favoritedAtMs: 0,
  lastPlayedAtMs: 0,
  listenedMs: 0,
  isHiddenSuppressed: false,
  isDeleted: false,
);

PlaylistEntry _local(int id, int position) => PlaylistEntry(
  id: position + 1,
  playlistId: 1,
  position: position,
  sourceKey: 'local:$id',
  track: _track(id),
);

PlaylistEntry _online(String videoId, int position) => PlaylistEntry(
  id: position + 100,
  playlistId: 1,
  position: position,
  sourceKey: 'youtube:$videoId',
  videoId: videoId,
  title: 'Online $videoId',
  uploader: 'Uploader',
  durationMs: 30000,
);

void main() {
  testWidgets('resolves online rows only as they enter the lookahead', (
    tester,
  ) async {
    final handler = _RecordingHandler();
    final extractor = _CountingExtractor();
    Object? error;

    final entries = [
      _local(1, 0),
      _online('aaaaaaaaaaa', 1),
      _online('bbbbbbbbbbb', 2),
      _online('ccccccccccc', 3),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioHandlerProvider.overrideWithValue(handler),
          streamResolverProvider.overrideWithValue(StreamResolver(extractor)),
          notificationPromptProvider.overrideWith(
            (ref) => _SilentPrompt(ref),
          ),
        ],
        child: MaterialApp(
          home: _Harness(entries: entries, onDone: (value) => error = value),
        ),
      ),
    );

    await tester.tap(find.text('play'));
    await tester.pump();
    await tester.pump();

    expect(error, isNull);
    expect(handler.firstQueue, hasLength(1));
    expect(handler.firstQueue!.single.title, 'Local 1');
    expect(
      extractor.calls,
      2,
      reason: 'only the two rows inside the lookahead are resolved',
    );
    expect(
      handler.added.map((item) => item.extras?['videoId']),
      ['aaaaaaaaaaa', 'bbbbbbbbbbb'],
    );

    // Normal playback advances the live index: the filler resolves the next
    // online row instead of having queued the whole playlist up front.
    handler.index = 1;
    handler.indices.add(1);
    await tester.pump();
    await tester.pump();

    expect(extractor.calls, 3);
    expect(
      handler.added.map((item) => item.extras?['videoId']),
      ['aaaaaaaaaaa', 'bbbbbbbbbbb', 'ccccccccccc'],
    );

    await handler.indices.close();
    await tester.pumpWidget(const SizedBox());
  });
}
