import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/streaming/media_extractor.dart';
import 'package:spotilark/features/streaming/presentation/stream_test_screen.dart';
import 'package:spotilark/features/streaming/stream_models.dart';
import 'package:spotilark/features/streaming/stream_resolver.dart';
import 'package:spotilark/features/streaming/streaming_providers.dart';

class _FakeExtractor implements MediaExtractor {
  _FakeExtractor(this.result);

  final MediaExtraction result;

  @override
  Future<MediaExtraction> extract(String videoId) async => result;
}

class _FailingExtractor implements MediaExtractor {
  @override
  Future<MediaExtraction> extract(String videoId) async {
    throw const StreamResolutionException('Extraction failed on purpose.');
  }
}

Widget _app(StreamResolver resolver) {
  return ProviderScope(
    overrides: [streamResolverProvider.overrideWithValue(resolver)],
    child: const MaterialApp(home: StreamTestScreen()),
  );
}

void main() {
  testWidgets('resolves audio and renders the selected rendition', (
    tester,
  ) async {
    final extraction = MediaExtraction(
      videoId: 'dQw4w9WgXcQ',
      title: 'Never Gonna Give You Up',
      uploader: 'Rick Astley',
      duration: const Duration(seconds: 213),
      fetchedAt: DateTime.now(),
      audioStreams: const [
        MediaStream(
          url: 'https://example.test/audio.m4a',
          hasAudio: true,
          hasVideo: false,
          mimeType: 'audio/mp4',
          codec: 'mp4a.40.2',
          bitrateKbps: 128,
        ),
      ],
    );

    await tester.pumpWidget(
      _app(StreamResolver(_FakeExtractor(extraction))),
    );
    await tester.ensureVisible(find.text('Resolve audio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resolve audio'));
    await tester.pumpAndSettle();

    expect(find.text('Never Gonna Give You Up'), findsOneWidget);
    expect(find.textContaining('audio/mp4'), findsOneWidget);
    expect(find.textContaining('Rick Astley'), findsOneWidget);
    expect(find.textContaining('URL valid until'), findsOneWidget);
  });

  testWidgets('shows the typed resolver error', (tester) async {
    await tester.pumpWidget(_app(StreamResolver(_FailingExtractor())));
    await tester.ensureVisible(find.text('Resolve audio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resolve audio'));
    await tester.pumpAndSettle();

    expect(find.text('Extraction failed on purpose.'), findsOneWidget);
  });
}
