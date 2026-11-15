/// Desktop-only smoke test for the M1 resolver backend.
///
/// Usage:
///   dart run tool/stream_smoke.dart [videoId]
///
/// Requires `yt-dlp` on PATH (or SPOTILARK_YTDLP). Mobile uses the
/// yt_extractor/NewPipe path instead; this tool never runs on a phone.
library;

import 'dart:io';

import 'package:spotilark/features/streaming/yt_dlp_media_extractor.dart';

Future<void> main(List<String> args) async {
  final videoId = args.isEmpty ? 'dQw4w9WgXcQ' : args.first;
  final extractor = YtDlpMediaExtractor();
  final media = await extractor.extract(videoId);

  stdout.writeln('${media.title} — ${media.uploader}');
  stdout.writeln('duration: ${media.duration.inSeconds}s');
  stdout.writeln('audio streams: ${media.audioStreams.length}');
  stdout.writeln('video streams: ${media.videoStreams.length}');

  for (final stream in media.audioStreams.take(5)) {
    stdout.writeln(
      '  audio ${stream.bitrateKbps} kbps · ${stream.mimeType} · '
      '${stream.codec}',
    );
  }
  for (final stream in media.videoStreams.take(5)) {
    stdout.writeln(
      '  video ${stream.height}p · ${stream.mimeType} · ${stream.codec} · '
      'muxed=${stream.isMuxed}',
    );
  }
}
