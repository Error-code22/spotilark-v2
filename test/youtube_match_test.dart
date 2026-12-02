import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/streaming/online_search.dart';
import 'package:spotilark/features/streaming/youtube_match.dart';

OnlineTrack _track(String title, {String uploader = ''}) => OnlineTrack(
  videoId: 'id-${title.hashCode}',
  title: title,
  uploader: uploader,
);

void main() {
  test('rejects unrelated YouTube results instead of playing the first', () {
    final results = [
      _track(
        'Juice WRLD - Tales Of The Toxic (FULL SONG)',
        uploader: '999vibes',
      ),
      _track('Cursed - Juice WRLD (Unreleased)', uploader: 'Aidespade'),
    ];

    expect(
      bestYouTubeMatch(results, artist: 'Sinorix', title: 'Narcotics'),
      isNull,
    );
  });

  test('accepts a result whose title and uploader match', () {
    final results = [
      _track(
        'Juice WRLD - Tales Of The Toxic (FULL SONG)',
        uploader: '999vibes',
      ),
      _track('Sinorix - Narcotics (Official Audio)', uploader: 'Sinorix'),
    ];

    final match = bestYouTubeMatch(
      results,
      artist: 'Sinorix',
      title: 'Narcotics',
    );
    expect(match?.title, 'Sinorix - Narcotics (Official Audio)');
  });

  test('ignores punctuation, case and feat credits', () {
    final results = [
      _track(
        'BoyWithUke - Toxic (feat. Somebody) [Official Video]',
        uploader: 'BoyWithUke',
      ),
    ];

    final match = bestYouTubeMatch(
      results,
      artist: 'BoyWithUke',
      title: 'Toxic',
    );
    expect(match, isNotNull);
  });

  test('requires the artist to appear somewhere in the result', () {
    final results = [
      _track('Narcotics (Official Audio)', uploader: 'Some Other Band'),
    ];

    expect(
      bestYouTubeMatch(results, artist: 'Sinorix', title: 'Narcotics'),
      isNull,
    );
  });

  test('ignores featured artists that the video title leaves out', () {
    final results = [
      _track(
        'LOCATION 58 - BURUKLYN BOYZ ( Dir By AllDayAmar )',
        uploader: 'BURUKLYN BOYZ',
      ),
    ];

    final match = bestYouTubeMatch(
      results,
      artist: 'BURUKLYN BOYZ',
      title: 'Location 58 (feat. AJAY & Mr Right)',
    );
    expect(match, isNotNull);
  });

  test('returns null when there are no results', () {
    expect(
      bestYouTubeMatch(const [], artist: 'Sinorix', title: 'Narcotics'),
      isNull,
    );
  });
}
