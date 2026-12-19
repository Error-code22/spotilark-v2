// Online (youtube:) lyrics lookups prefer the playlist/entry metadata that
// onlineMediaItemFor carries in extras. A Spotify-imported track keeps its
// clean Spotify title + artist there, while the MediaItem itself shows the
// matched YouTube title and channel name.

import 'package:audio_service/audio_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/lyrics/lrc_parser.dart';
import 'package:spotilark/features/lyrics/lyrics_fetcher.dart';
import 'package:spotilark/features/lyrics/lyrics_providers.dart';
import 'package:spotilark/features/playback/data/playback_providers.dart';

class _RecordingFetcher extends LyricsFetcher {
  _RecordingFetcher({this.result = const LyricsFetchResult.notFound()})
    : super(http.Client());

  final LyricsFetchResult result;
  final queries = <Track>[];

  @override
  Future<LyricsFetchResult> fetch(Track track) async {
    queries.add(track);
    return result;
  }
}

const _videoId = 'dQw4w9WgXcQ';
const _itemId = 'youtube:$_videoId';

Future<ProviderContainer> _ready(MediaItem item, LyricsFetcher fetcher) async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      mediaItemProvider.overrideWith((ref) => Stream.value(item)),
      lyricsFetcherProvider.overrideWithValue(fetcher),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await db.close();
  });
  final sub = container.listen(mediaItemProvider, (_, _) {});
  addTearDown(sub.close);
  await container.read(mediaItemProvider.future);
  return container;
}

void main() {
  test('uses clean playlist metadata from extras when present', () async {
    final fetcher = _RecordingFetcher();
    final container = await _ready(
      const MediaItem(
        id: _itemId,
        title: 'DVRST - Close Eyes (Slowed + Reverb)',
        artist: 'Chill Nation',
        duration: Duration(seconds: 144),
        extras: {
          'lyricsTitle': 'Close Eyes',
          'lyricsArtist': 'DVRST',
        },
      ),
      fetcher,
    );

    await container.read(lyricsForTrackProvider(_itemId).future);
    expect(fetcher.queries, hasLength(1));
    final track = fetcher.queries.single;
    expect(track.title, 'Close Eyes');
    expect(track.artist, 'DVRST');
    expect(track.durationMs, 144000);
  });

  test('falls back to the MediaItem title/artist without extras', () async {
    final fetcher = _RecordingFetcher();
    final container = await _ready(
      const MediaItem(
        id: _itemId,
        title: 'poster boy',
        artist: '2hollis',
        duration: Duration(seconds: 150),
      ),
      fetcher,
    );

    await container.read(lyricsForTrackProvider(_itemId).future);
    expect(fetcher.queries, hasLength(1));
    expect(fetcher.queries.single.title, 'poster boy');
    expect(fetcher.queries.single.artist, '2hollis');
  });

  test('fetchFor searches online items instead of returning notFound', () async {
    const lrc = '[00:01.00]hello';
    final fetcher = _RecordingFetcher(
      result: LyricsFetchResult.found(LrcParser.parse(lrc), 'LRCLIB', lrc),
    );
    final container = await _ready(
      const MediaItem(
        id: _itemId,
        title: 'DVRST - Close Eyes (Slowed + Reverb)',
        artist: 'Chill Nation',
        extras: {
          'lyricsTitle': 'Close Eyes',
          'lyricsArtist': 'DVRST',
        },
      ),
      fetcher,
    );

    final result = await container
        .read(lyricsFetchControllerProvider)
        .fetchFor(_itemId);
    expect(result.status, LyricsFetchStatus.found);
    expect(result.source, 'LRCLIB');
    expect(result.document!.lines.single.text, 'hello');
    expect(fetcher.queries.single.title, 'Close Eyes');
    expect(fetcher.queries.single.artist, 'DVRST');
  });
}
