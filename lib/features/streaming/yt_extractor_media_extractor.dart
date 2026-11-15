/// Android backend: NewPipe Extractor through the `yt_extractor` plugin.
///
/// NewPipe does the signature deciphering on-device, so mobile never runs a
/// bundled yt-dlp binary. The plugin is Android-only; desktop uses
/// `yt_dlp_media_extractor.dart` instead.
library;

import 'package:yt_extractor/yt_extractor.dart' as yt;

import 'media_extractor.dart';
import 'stream_models.dart';

class YtExtractorMediaExtractor implements MediaExtractor {
  YtExtractorMediaExtractor({yt.YtExtractor? extractor})
    : _extractor = extractor ?? yt.YtExtractor();

  final yt.YtExtractor _extractor;

  @override
  Future<MediaExtraction> extract(String videoId) async {
    final info = await _extractor.getStreamInfo(
      'https://www.youtube.com/watch?v=$videoId',
    );

    return MediaExtraction(
      videoId: info.id.isEmpty ? videoId : info.id,
      title: info.name,
      uploader: info.uploaderName,
      duration: Duration(seconds: info.duration),
      thumbnailUrl: info.thumbnailUrl,
      fetchedAt: DateTime.now(),
      audioStreams: [
        for (final stream in info.audioStreams)
          if (stream.url.isNotEmpty) _audioStream(stream),
      ],
      videoStreams: [
        for (final stream in info.videoStreams)
          if (stream.url.isNotEmpty) _videoStream(stream, muxed: true),
        for (final stream in info.videoOnlyStreams)
          if (stream.url.isNotEmpty) _videoStream(stream, muxed: false),
      ],
    );
  }

  MediaStream _audioStream(yt.AudioStream stream) {
    return MediaStream(
      url: stream.url,
      hasAudio: true,
      hasVideo: false,
      mimeType: _audioMime(stream.format, stream.codec),
      codec: stream.codec,
      bitrateKbps: _toKbps(stream.averageBitrate, stream.bitrate),
      formatId: '${stream.itag}',
    );
  }

  MediaStream _videoStream(yt.VideoStream stream, {required bool muxed}) {
    return MediaStream(
      url: stream.url,
      hasAudio: muxed,
      hasVideo: true,
      mimeType: _videoMime(stream.format, stream.codec),
      codec: stream.codec,
      bitrateKbps: _toKbps(stream.bitrate, stream.bitrate),
      height: stream.height,
      width: stream.width,
      fps: stream.fps,
      formatId: '${stream.itag}',
    );
  }

  /// NewPipe reports kbps; some extractors report bps. Normalise either.
  int _toKbps(int primary, int fallback) {
    final value = primary > 0 ? primary : fallback;
    if (value <= 0) return 0;
    return value > 10000 ? (value / 1000).round() : value;
  }

  String? _audioMime(String? format, String? codec) {
    final f = (format ?? '').toLowerCase();
    final c = (codec ?? '').toLowerCase();
    if (f.contains('m4a') ||
        f.contains('mp4') ||
        c.contains('mp4a') ||
        c.contains('aac')) {
      return 'audio/mp4';
    }
    if (f.contains('webm') || f.contains('opus') || c.contains('opus')) {
      return 'audio/webm';
    }
    return null;
  }

  String? _videoMime(String? format, String? codec) {
    final f = (format ?? '').toLowerCase();
    final c = (codec ?? '').toLowerCase();
    if (f.contains('webm') || c.contains('vp9') || c.contains('vp8')) {
      return 'video/webm';
    }
    if (f.contains('mp4') ||
        c.contains('avc') ||
        c.contains('h264') ||
        c.contains('av01')) {
      return 'video/mp4';
    }
    return null;
  }
}
