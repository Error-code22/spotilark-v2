/// The slice of a running yt-dlp process the queue needs.
///
/// `Process.run` is wrong here: downloads are long and progress only exists as
/// a stream. This tiny interface also makes the queue testable without ever
/// spawning a real binary.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A started download process.
abstract interface class DownloadProcess {
  /// stdout, decoded and split into lines (`--newline` progress arrives here).
  Stream<String> get lines;

  /// Exit code; completes when the process exits for any reason.
  Future<int> get exitCode;

  /// Everything stderr received, available after [exitCode] completes.
  Future<String> get stderrText;

  /// Sends a termination signal. Returns false when the process was already
  /// gone.
  bool kill();
}

/// Starts a process. Injectable so tests never touch the filesystem or yt-dlp.
typedef DownloadProcessStarter =
    Future<DownloadProcess> Function(String binary, List<String> arguments);

/// Spawns the real binary.
Future<DownloadProcess> startDownloadProcess(
  String binary,
  List<String> arguments,
) async {
  final process = await Process.start(binary, arguments);
  return _IoDownloadProcess(process);
}

class _IoDownloadProcess implements DownloadProcess {
  _IoDownloadProcess(this._process) {
    _lines = _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .asBroadcastStream();
    // stderr must be drained even when nobody reads it, or a chatty failure
    // can fill the pipe and stall the process on Windows.
    _stderrDone = _process.stderr
        .transform(utf8.decoder)
        .forEach(_stderr.write);
  }

  final Process _process;
  final StringBuffer _stderr = StringBuffer();

  late final Stream<String> _lines;
  late final Future<void> _stderrDone;

  @override
  Stream<String> get lines => _lines;

  @override
  Future<int> get exitCode => _process.exitCode;

  @override
  Future<String> get stderrText async {
    try {
      await _stderrDone;
    } catch (_) {
      // A broken stderr pipe is not worth reporting over the exit code.
    }
    return _stderr.toString();
  }

  @override
  bool kill() => _process.kill();
}
