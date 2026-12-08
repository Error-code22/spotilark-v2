import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:spotilark/features/downloads/data/download_engine.dart';
import 'package:spotilark/features/downloads/data/download_models.dart';
import 'package:spotilark/features/downloads/data/download_process.dart';
import 'package:spotilark/features/downloads/data/download_repository.dart';

/// A process the test controls: emit lines, close, then choose an exit code.
class FakeDownloadProcess implements DownloadProcess {
  FakeDownloadProcess({this.stderr = ''});

  final StreamController<String> _lines = StreamController<String>();
  final Completer<int> _exit = Completer<int>();
  final String stderr;

  @override
  Stream<String> get lines => _lines.stream;

  @override
  Future<int> get exitCode => _exit.future;

  @override
  Future<String> get stderrText async => stderr;

  @override
  bool kill() {
    if (!_exit.isCompleted) _exit.complete(1);
    if (!_lines.isClosed) unawaited(_lines.close());
    return true;
  }

  void finish(int code) {
    if (!_exit.isCompleted) _exit.complete(code);
  }

  Future<void> closeLines() async {
    if (!_lines.isClosed) await _lines.close();
  }

  void emit(String line) {
    if (!_lines.isClosed) _lines.add(line);
  }
}

void main() {
  late Directory temp;
  late DownloadRepository repository;

  const videoId = 'dQw4w9WgXcQ';

  DownloadRequest request({String id = videoId, String title = 'A song'}) {
    return DownloadRequest(
      videoId: id,
      title: title,
      uploader: 'Uploader',
      duration: const Duration(minutes: 3, seconds: 32),
      thumbnailUrl: 'https://example.test/thumb.jpg',
    );
  }

  /// Writes the audio file the real yt-dlp would have produced.
  void writeOutput(
    String template, {
    String extension = 'm4a',
    int size = 4096,
  }) {
    final path = template.replaceAll('%(ext)s', extension);
    File(path).writeAsBytesSync(List<int>.filled(size, 7));
  }

  DownloadProcessStarter starter({
    required List<String> output,
    required int exitCode,
    String stderr = '',
    String? writeExtension,
    void Function(String template)? onTemplate,
    void Function(FakeDownloadProcess process)? onProcess,
    Duration delay = Duration.zero,
  }) {
    return (binary, args) async {
      final process = FakeDownloadProcess(stderr: stderr);
      onProcess?.call(process);
      final template = args[args.indexOf('-o') + 1];
      onTemplate?.call(template);
      Future<void>(() async {
        if (delay > Duration.zero) await Future<void>.delayed(delay);
        for (final line in output) {
          process.emit(line);
        }
        await process.closeLines();
        if (writeExtension != null)
          writeOutput(template, extension: writeExtension);
        process.finish(exitCode);
      });
      return process;
    };
  }

  DownloadEngine engineWith(DownloadProcessStarter processStarter) {
    return DownloadEngine(
      repository: repository,
      binary: () => 'yt-dlp',
      starter: processStarter,
      progressInterval: Duration.zero,
      timeout: const Duration(seconds: 5),
    );
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('download_engine_test');
    repository = DownloadRepository(temp);
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  test('a successful run saves, indexes and reports the track', () async {
    final engine = engineWith(
      starter(
        output: [
          '[download] Destination: somewhere',
          '[download]  12.5% of 1.00MiB at 1.00MiB/s ETA 00:01',
          '[download]  87.5% of 1.00MiB at 1.00MiB/s ETA 00:00',
          '[download] 100% of 1.00MiB in 00:02 at 1.00MiB/s',
        ],
        exitCode: 0,
        writeExtension: 'm4a',
      ),
    );
    await engine.load();

    final progresses = <double>[];
    engine.state.addListener(() {
      final jobs = engine.state.value.jobs;
      if (jobs.isNotEmpty) progresses.add(jobs.first.progress);
    });

    await engine.enqueue(request());
    await engine.idle;

    final state = engine.state.value;
    final track = state.trackFor(videoId);
    expect(track, isNotNull);
    expect(track!.title, 'A song');
    expect(track.uploader, 'Uploader');
    expect(track.bytes, 4096);
    expect(track.extension, 'm4a');
    expect(File(track.path).existsSync(), isTrue);
    expect(state.jobs.single.stage, DownloadStage.completed);
    expect(track.bytes, state.totalBytes);
    // Intermediate progress was published, not just the final 100%.
    expect(progresses.any((value) => value > 0 && value < 1), isTrue);

    // The index survives a reload.
    final reloaded = await repository.readIndex();
    expect(reloaded.keys, [videoId]);
  });

  test('a video run records its kind and the cover sidecar', () async {
    final engine = engineWith((binary, args) async {
      final process = FakeDownloadProcess();
      final template = args[args.indexOf('-o') + 1];
      Future<void>(() async {
        writeOutput(template, extension: 'mp4', size: 4096);
        writeOutput(template, extension: 'jpg', size: 32);
        await process.closeLines();
        process.finish(0);
      });
      return process;
    });
    await engine.load();

    await engine.enqueue(
      const DownloadRequest(
        videoId: videoId,
        title: 'A clip',
        kind: DownloadMediaKind.video,
      ),
    );
    await engine.idle;

    final track = engine.state.value.trackFor(videoId)!;
    expect(track.kind, DownloadMediaKind.video);
    expect(track.isVideo, isTrue);
    expect(track.path, endsWith('.mp4'));
    expect(track.artworkPath, endsWith('.jpg'));
    expect(File(track.artworkPath!).existsSync(), isTrue);

    // The new fields round-trip through the index.
    final reloaded = await repository.readIndex();
    expect(reloaded[videoId]!.kind, DownloadMediaKind.video);
    expect(reloaded[videoId]!.artworkPath, track.artworkPath);
  });

  test('a failing run leaves no file and reports stderr', () async {
    final engine = engineWith(
      starter(
        output: ['[download]   3.0% of 1.00MiB'],
        exitCode: 1,
        stderr: 'ERROR: Video unavailable\nmore detail',
      ),
    );
    await engine.load();

    await engine.enqueue(request());
    await engine.idle;

    final state = engine.state.value;
    expect(state.tracks, isEmpty);
    expect(state.jobs.single.stage, DownloadStage.failed);
    expect(state.jobs.single.message, 'ERROR: Video unavailable');
    expect(
      Directory(temp.path)
          .listSync()
          .whereType<File>()
          .where((file) => p.basename(file.path).startsWith('$videoId.'))
          .isEmpty,
      isTrue,
    );
  });

  test('a finished process with no file is a failure', () async {
    final engine = engineWith(starter(output: const [], exitCode: 0));
    await engine.load();

    await engine.enqueue(request());
    await engine.idle;

    expect(engine.state.value.tracks, isEmpty);
    expect(engine.state.value.jobs.single.stage, DownloadStage.failed);
    expect(
      engine.state.value.jobs.single.message,
      'yt-dlp finished but wrote no audio file.',
    );
  });

  test('a missing binary fails the job instead of throwing', () async {
    final engine = DownloadEngine(
      repository: repository,
      binary: () => null,
      starter: starter(output: const [], exitCode: 0),
    );
    await engine.load();

    await engine.enqueue(request());
    await engine.idle;

    expect(engine.state.value.jobs.single.stage, DownloadStage.failed);
    expect(engine.state.value.jobs.single.message, contains('yt-dlp was not'));
  });

  test('jobs run one at a time', () async {
    var active = 0;
    var maxActive = 0;
    final engine = DownloadEngine(
      repository: repository,
      binary: () => 'yt-dlp',
      progressInterval: Duration.zero,
      starter: (binary, args) async {
        final process = FakeDownloadProcess();
        active++;
        maxActive = math.max(maxActive, active);
        final template = args[args.indexOf('-o') + 1];
        Future<void>(() async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          writeOutput(template, size: 32);
          active--;
          await process.closeLines();
          process.finish(0);
        });
        return process;
      },
    );
    await engine.load();

    await engine.enqueue(request(id: 'aaaaaaaaaaa', title: 'One'));
    await engine.enqueue(request(id: 'bbbbbbbbbbb', title: 'Two'));
    await engine.idle;

    expect(maxActive, 1);
    expect(engine.state.value.tracks.keys.toSet(), {
      'aaaaaaaaaaa',
      'bbbbbbbbbbb',
    });
  });

  test('enqueueing the same id twice only downloads once', () async {
    var started = 0;
    final engine = engineWith((binary, args) async {
      started++;
      final process = FakeDownloadProcess();
      final template = args[args.indexOf('-o') + 1];
      Future<void>(() async {
        writeOutput(template, size: 8);
        await process.closeLines();
        process.finish(0);
      });
      return process;
    });
    await engine.load();

    await engine.enqueue(request());
    await engine.enqueue(request());
    await engine.idle;
    await engine.enqueue(request());
    await engine.idle;

    expect(started, 1);
    expect(engine.state.value.jobs.length, 1);
  });

  test('cancelling a running download removes its partial file', () async {
    final started = Completer<void>();
    final engine = engineWith((binary, args) async {
      final fake = FakeDownloadProcess();
      final template = args[args.indexOf('-o') + 1];
      File(template.replaceAll('%(ext)s', 'm4a.part')).writeAsBytesSync([1]);
      if (!started.isCompleted) started.complete();
      return fake;
    });
    await engine.load();

    await engine.enqueue(request());
    // Wait until the fake process exists, then cancel. The engine kills it
    // whether it is already running or still starting.
    await started.future;
    await engine.cancel(videoId);
    await engine.idle;

    expect(engine.state.value.jobs.single.stage, DownloadStage.cancelled);
    expect(engine.state.value.tracks, isEmpty);
    expect(File(p.join(temp.path, '$videoId.m4a.part')).existsSync(), isFalse);
  });

  test('deleting a saved track removes the file and the index entry', () async {
    final engine = engineWith(
      starter(output: const [], exitCode: 0, writeExtension: 'webm'),
    );
    await engine.load();
    await engine.enqueue(request());
    await engine.idle;

    final track = engine.state.value.trackFor(videoId)!;
    await engine.delete(videoId);

    expect(File(track.path).existsSync(), isFalse);
    expect(engine.state.value.tracks, isEmpty);
    expect(engine.state.value.jobs, isEmpty);
    expect(await repository.readIndex(), isEmpty);
  });

  test('a failed download can be retried and then succeeds', () async {
    var attempts = 0;
    final engine = engineWith((binary, args) async {
      attempts++;
      final process = FakeDownloadProcess(
        stderr: attempts == 1 ? 'ERROR: temporary failure\n' : '',
      );
      final template = args[args.indexOf('-o') + 1];
      Future<void>(() async {
        if (attempts > 1) writeOutput(template, size: 128);
        await process.closeLines();
        process.finish(attempts > 1 ? 0 : 1);
      });
      return process;
    });
    await engine.load();

    await engine.enqueue(request());
    await engine.idle;
    expect(engine.state.value.jobs.single.stage, DownloadStage.failed);
    expect(engine.state.value.tracks, isEmpty);

    await engine.retry(videoId);
    await engine.idle;

    expect(attempts, 2);
    final state = engine.state.value;
    expect(state.jobs.single.stage, DownloadStage.completed);
    expect(state.trackFor(videoId), isNotNull);
    expect(state.jobs.single.message, isNull);
  });

  test('retry is a no-op for a saved track or an active job', () async {
    final engine = engineWith(
      starter(output: const [], exitCode: 0, writeExtension: 'm4a'),
    );
    await engine.load();

    await engine.enqueue(request());
    await engine.idle;
    await engine.retry(videoId);
    await engine.idle;

    // Still one completed job, not a second run.
    expect(engine.state.value.jobs, hasLength(1));
    expect(engine.state.value.jobs.single.stage, DownloadStage.completed);
  });

  test('clearFinished keeps active jobs', () async {
    final engine = engineWith(starter(output: const [], exitCode: 1));
    await engine.load();
    await engine.enqueue(request());
    await engine.idle;

    engine.clearFinished();

    expect(engine.state.value.jobs, isEmpty);
  });

  group('buildDownloadArguments', () {
    test('audio asks for audio only, with a no-ffmpeg cover sidecar', () {
      final args = buildDownloadArguments(
        videoId: videoId,
        outputTemplate: r'C:\downloads\dQw4w9WgXcQ.%(ext)s',
      );

      expect(args, contains('--no-playlist'));
      expect(args, contains('--newline'));
      expect(args, contains('bestaudio[ext=m4a]/bestaudio/best'));
      expect(args, contains('--write-thumbnail'));
      expect(args.last, 'https://www.youtube.com/watch?v=$videoId');
      expect(args, isNot(contains('--extract-audio')));
      expect(args, isNot(contains('--audio-format')));
      expect(args, isNot(contains('--embed-thumbnail')));
      expect(args, isNot(contains('--convert-thumbnails')));
      expect(args, isNot(contains('--ffmpeg-location')));
    });

    test('audio with ffmpeg converts and embeds the cover', () {
      final args = buildDownloadArguments(
        videoId: videoId,
        outputTemplate: r'C:\downloads\dQw4w9WgXcQ.%(ext)s',
        hasFfmpeg: true,
      );

      expect(
        args,
        containsAllInOrder([
          '--write-thumbnail',
          '--convert-thumbnails',
          'jpg',
          '--embed-thumbnail',
        ]),
      );
      expect(args, isNot(contains('--merge-output-format')));
    });

    test('video without ffmpeg stays a progressive single file', () {
      final args = buildDownloadArguments(
        videoId: videoId,
        outputTemplate: r'C:\downloads\dQw4w9WgXcQ.%(ext)s',
        kind: DownloadMediaKind.video,
      );

      expect(args, contains('best[ext=mp4]/best'));
      expect(args, isNot(contains('--merge-output-format')));
      expect(args, isNot(contains('--embed-thumbnail')));
      // Still asks for a cover; the sidecar works without ffmpeg.
      expect(args, contains('--write-thumbnail'));
    });

    test('video with ffmpeg merges video + audio into mp4', () {
      final args = buildDownloadArguments(
        videoId: videoId,
        outputTemplate: r'C:\downloads\dQw4w9WgXcQ.%(ext)s',
        kind: DownloadMediaKind.video,
        hasFfmpeg: true,
      );

      expect(
        args,
        contains('bestvideo[ext=mp4]+bestaudio[ext=m4a]/best[ext=mp4]/best'),
      );
      expect(
        args,
        containsAllInOrder(['--merge-output-format', 'mp4']),
      );
      expect(args, contains('--embed-thumbnail'));
    });
  });

  group('parseDownloadPercent', () {
    test('reads yt-dlp progress lines', () {
      expect(parseDownloadPercent('[download]   0.0% of 3.12MiB'), 0);
      expect(parseDownloadPercent('[download]  42.3% of 3.12MiB'), 42.3);
      expect(parseDownloadPercent('[download] 100% of 3.12MiB in 00:06'), 100);
    });

    test('ignores unrelated lines', () {
      expect(parseDownloadPercent('[youtube] Extracting URL'), isNull);
      expect(parseDownloadPercent('[download] Destination: song.m4a'), isNull);
      expect(parseDownloadPercent(''), isNull);
    });
  });
}
