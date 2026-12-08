import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:spotilark/features/downloads/data/download_models.dart';
import 'package:spotilark/features/downloads/data/download_playback.dart';

void main() {
  final track = DownloadedTrack(
    videoId: 'abcdefghijk',
    title: 'Saved song',
    uploader: 'Uploader',
    duration: const Duration(minutes: 4, seconds: 2),
    thumbnailUrl: 'https://example.test/thumb.jpg',
    path: p.join('data', 'downloads', 'abcdefghijk.m4a'),
    bytes: 5000,
    downloadedAt: DateTime.fromMillisecondsSinceEpoch(1763000000000),
  );

  test('keeps the youtube id so the rest of the app still knows the track', () {
    final item = downloadedMediaItem(track);

    expect(item.id, 'youtube:abcdefghijk');
    expect(item.title, 'Saved song');
    expect(item.artist, 'Uploader');
    expect(item.duration, const Duration(minutes: 4, seconds: 2));
    expect(item.artUri.toString(), 'https://example.test/thumb.jpg');
  });

  test('points playback at the file and marks it as a download', () {
    final item = downloadedMediaItem(track);

    expect(item.extras!['source'], 'download');
    expect(item.extras!['videoId'], 'abcdefghijk');
    expect(item.extras!['streamUrl'], Uri.file(track.path).toString());
    expect(item.extras!['downloadPath'], track.path);
    expect(item.extras!['artUrl'], 'https://example.test/thumb.jpg');
  });

  test('omits empty optional metadata', () {
    final barren = DownloadedTrack(
      videoId: 'zzzzzzzzzzz',
      title: 'No extras',
      path: p.join('data', 'downloads', 'zzzzzzzzzzz.webm'),
      bytes: 1,
      downloadedAt: DateTime.fromMillisecondsSinceEpoch(0),
    );

    final item = downloadedMediaItem(barren);
    expect(item.artist, isNull);
    expect(item.duration, isNull);
    expect(item.artUri, isNull);
    expect(item.extras!.containsKey('artUrl'), isFalse);
  });

  test('prefers the saved cover sidecar over the remote URL', () {
    final artworkPath = p.join('data', 'downloads', 'abcdefghijk.jpg');
    final withArt = DownloadedTrack(
      videoId: 'abcdefghijk',
      title: 'Saved song',
      thumbnailUrl: 'https://example.test/thumb.jpg',
      artworkPath: artworkPath,
      path: p.join('data', 'downloads', 'abcdefghijk.m4a'),
      bytes: 5000,
      downloadedAt: DateTime.fromMillisecondsSinceEpoch(0),
    );

    final item = downloadedMediaItem(withArt);

    expect(item.artUri, Uri.file(artworkPath));
  });
}
