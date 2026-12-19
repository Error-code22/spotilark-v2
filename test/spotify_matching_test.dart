import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/streaming/online_playlist.dart';
import 'package:spotilark/features/streaming/online_search.dart';
import 'package:spotilark/features/streaming/spotify_playlist.dart';

class _FakeSearch implements OnlineSearch {
  _FakeSearch(this.handler);

  final Future<List<OnlineTrack>> Function(String query, int call) handler;
  final queries = <String>[];
  int _calls = 0;

  @override
  Future<List<OnlineTrack>> search(String query) {
    final call = _calls++;
    queries.add(query);
    return handler(query, call);
  }
}

OnlineTrack _hit(String videoId, String title) => OnlineTrack(
  videoId: videoId,
  title: title,
  uploader: 'Uploader',
  duration: const Duration(seconds: 120),
);

void main() {
  const tracks = [
    SpotifyTrack(title: 'One', artist: 'A'),
    SpotifyTrack(title: 'Two', artist: 'B'),
    SpotifyTrack(title: 'Three', artist: 'C'),
  ];

  test('matches in parallel, keeps track order, and reports progress', () async {
    final completers = <String, Completer<List<OnlineTrack>>>{};
    final search = _FakeSearch((query, _) {
      final completer = Completer<List<OnlineTrack>>();
      completers[query] = completer;
      return completer.future;
    });
    final progress = <String>[];

    final future = matchSpotifyTracksToYouTubeWithSearch(
      search,
      tracks,
      concurrency: 3,
      onProgress: (done, total) => progress.add('$done/$total'),
    );

    // All three searches start without waiting for each other.
    await Future<void>.delayed(Duration.zero);
    expect(completers.keys, containsAll(['A - One', 'B - Two', 'C - Three']));

    // Finish out of order: slowest is the first track, then the last, then two.
    completers['C - Three']!.complete([_hit('CCCCCCCCCCC', 'Three')]);
    completers['B - Two']!.complete([_hit('BBBBBBBBBBB', 'Two')]);
    await Future<void>.delayed(Duration.zero);
    expect(progress, ['1/3', '2/3']);
    completers['A - One']!.complete([_hit('AAAAAAAAAAA', 'One')]);

    final matched = await future;
    expect(matched.map((t) => t.videoId).toList(), [
      'AAAAAAAAAAA',
      'BBBBBBBBBBB',
      'CCCCCCCCCCC',
    ]);
    expect(progress.last, '3/3');
  });

  test('skips tracks without a YouTube result', () async {
    final search = _FakeSearch((query, _) async {
      if (query == 'B - Two') return [_hit('BBBBBBBBBBB', 'Two')];
      return [const OnlineTrack(videoId: '', title: '')];
    });

    final matched = await matchSpotifyTracksToYouTubeWithSearch(search, tracks);
    expect(matched.map((t) => t.videoId).toList(), ['BBBBBBBBBBB']);
  });

  test('surfaces the search error when every lookup fails', () async {
    final search = _FakeSearch(
      (_, _) async => throw const OnlineSearchException(
        'yt-dlp could not be started. Install it or set SPOTILARK_YTDLP.',
      ),
    );

    await expectLater(
      matchSpotifyTracksToYouTubeWithSearch(search, tracks),
      throwsA(
        isA<OnlinePlaylistException>().having(
          (e) => e.message,
          'message',
          contains('yt-dlp could not be started'),
        ),
      ),
    );
  });

  test('keeps clean Spotify title/artist and takes only the video id', () async {
    final search = _FakeSearch(
      (query, _) async => [
        OnlineTrack(
          videoId: 'AAAAAAAAAAA',
          title: 'One (Official Audio) [Slowed + Reverb]',
          uploader: 'Chill Nation',
          duration: const Duration(seconds: 143),
          thumbnailUrl: 'https://i.ytimg.com/vi/AAAAAAAAAAA/hqdefault.jpg',
        ),
      ],
    );
    const tracks = [
      SpotifyTrack(title: 'One', artist: 'Artist A', durationMs: 140000),
    ];

    final matched = await matchSpotifyTracksToYouTubeWithSearch(search, tracks);
    final track = matched.single;
    expect(track.videoId, 'AAAAAAAAAAA');
    expect(track.title, 'One');
    expect(track.uploader, 'Artist A');
    expect(track.duration, const Duration(seconds: 143));
    expect(track.thumbnailUrl, contains('maxresdefault'));
  });

  test('falls back to the YouTube hit when Spotify artist is unknown', () async {
    final search = _FakeSearch(
      (query, _) async => [_hit('AAAAAAAAAAA', 'Some Video')],
    );
    const tracks = [
      SpotifyTrack(title: 'Song', artist: 'Unknown Artist'),
    ];

    final matched = await matchSpotifyTracksToYouTubeWithSearch(search, tracks);
    final track = matched.single;
    expect(track.title, 'Song');
    expect(track.uploader, 'Uploader');
  });

  test('returns empty for an empty track list', () async {
    final search = _FakeSearch((_, _) async => const []);
    expect(await matchSpotifyTracksToYouTubeWithSearch(search, const []), isEmpty);
    expect(search.queries, isEmpty);
  });
}
