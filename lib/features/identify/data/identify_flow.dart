// M11 — phone-side Identify flow controller.
///
/// Drives the one-shot flow: idle → recording → sending → done/error.
/// No retry loop; no audio retained after the call.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:spotilark/core/db/app_database.dart';
import 'package:spotilark/core/db/app_settings_store.dart';
import 'package:spotilark/core/db/database_provider.dart';
import 'package:spotilark/features/connect/data/connect_providers.dart';
import 'package:spotilark/features/connect/domain/connect_client_controller.dart';
import 'package:spotilark/features/connect/domain/connect_protocol.dart';
import 'package:spotilark/features/identify/data/identify_providers.dart';
import 'package:spotilark/features/identify/data/identify_settings.dart';
import 'package:spotilark/features/identify/data/mic_recorder.dart';
import 'package:spotilark/features/identify/data/recognition_history.dart';
import 'package:spotilark/features/identify/domain/recognizer.dart';

/// Status of the Identify flow.
enum IdentifyStatus { idle, recording, sending, done, error }

/// Immutable state for the Identify flow.
class IdentifyState {
  const IdentifyState({
    required this.status,
    this.elapsed = Duration.zero,
    this.result,
    this.error,
  });

  final IdentifyStatus status;
  final Duration elapsed;
  final RecognitionSuccess? result;
  final String? error;

  bool get isBusy =>
      status == IdentifyStatus.recording || status == IdentifyStatus.sending;

  IdentifyState copyWith({
    IdentifyStatus? status,
    Duration? elapsed,
    RecognitionSuccess? result,
    String? error,
    bool clearResult = false,
    bool clearError = false,
  }) {
    return IdentifyState(
      status: status ?? this.status,
      elapsed: elapsed ?? this.elapsed,
      result: clearResult ? null : result ?? this.result,
      error: clearError ? null : error ?? this.error,
    );
  }
}

/// Notifier driving the Identify flow.
///
/// One-shot flow:
/// - [start()] gates on [ConnectClientState.canRecognize], records one clip
///   (max 10 s, platform-enforced), ticks elapsed once per second, then calls
///   [ConnectClientController.recognize].
/// - On success, optionally persists to history if [IdentifySettings.saveHistory]
///   is true, then goes to [IdentifyStatus.done].
/// - All error outcomes map to the exact copy from M11 §9.
/// - [cancel()] discards an in-flight capture when it returns; never sends.
/// - [reset()] returns to idle.
class IdentifyFlow extends Notifier<IdentifyState> {
  Timer? _elapsedTimer;

  /// Increments on every start/cancel/reset. Async steps compare their captured
  /// value after each await so a cancelled run can never write state again.
  int _runId = 0;

  /// The run that is currently holding the microphone, if any. A cancelled
  /// capture keeps this until the platform call returns, so [start] cannot open
  /// a second capture while the first is still recording.
  int? _captureToken;

  @override
  IdentifyState build() {
    ref.onDispose(_dispose);
    return const IdentifyState(status: IdentifyStatus.idle);
  }

  void _dispose() {
    _elapsedTimer?.cancel();
    _elapsedTimer = null;
  }

  ConnectClientController get _controller =>
      ref.read(connectClientProvider.notifier);
  MicRecorder get _mic => ref.read(micRecorderProvider);
  AppDatabase get _database => ref.read(databaseProvider);

  /// Starts a one-shot Identify flow.
  ///
  /// Returns immediately; the flow runs asynchronously and updates state.
  Future<void> start() async {
    // Already busy? Gate per M11 §9 "busy" copy. A cancelled capture still
    // holds the microphone until the platform call returns.
    if (state.isBusy || _captureToken != null) {
      state = state.copyWith(
        status: IdentifyStatus.error,
        error: 'Still listening to the last one…',
        clearResult: true,
      );
      return;
    }

    // Gate on canRecognize (connected, not relay, capability present).
    if (!_controller.canRecognize) {
      final error = _mapCanRecognizeFailure(_controller.state);
      state = state.copyWith(
        status: IdentifyStatus.error,
        error: error,
        clearResult: true,
      );
      return;
    }

    final run = ++_runId;
    _captureToken = run;

    // Recording phase.
    state = state.copyWith(
      status: IdentifyStatus.recording,
      elapsed: Duration.zero,
      clearResult: true,
      clearError: true,
    );
    _startElapsedTicker();

    Uint8List? pcm;
    try {
      pcm = await _mic.record(max: const Duration(seconds: 10));
    } on PlatformException {
      if (_captureToken == run) _captureToken = null;
      if (run != _runId) return;
      _stopElapsedTicker();
      state = state.copyWith(
        status: IdentifyStatus.error,
        error: 'Could not use the microphone.',
        clearResult: true,
      );
      return;
    } catch (_) {
      if (_captureToken == run) _captureToken = null;
      if (run != _runId) return;
      _stopElapsedTicker();
      state = state.copyWith(
        status: IdentifyStatus.error,
        error: 'Could not use the microphone.',
        clearResult: true,
      );
      return;
    }
    if (_captureToken == run) _captureToken = null;
    if (run != _runId) return;

    _stopElapsedTicker();

    // Permission denied / empty capture.
    if (pcm == null || pcm.isEmpty) {
      state = state.copyWith(
        status: IdentifyStatus.error,
        error: 'Spotilark needs microphone access to identify.',
        clearResult: true,
      );
      return;
    }

    final clipMs = _estimateDurationMs(pcm);

    // Sending phase.
    state = state.copyWith(status: IdentifyStatus.sending, clearError: true);

    RecognitionResult result;
    try {
      result = await _controller.recognize(
        pcm: pcm,
        sampleRate: 16000,
        durationMs: clipMs,
        timeout: const Duration(seconds: 20),
      );
    } on TimeoutException {
      if (run != _runId) return;
      state = state.copyWith(
        status: IdentifyStatus.error,
        error: 'Your PC took too long to answer.',
        clearResult: true,
      );
      return;
    } on ConnectProtocolException catch (e) {
      if (run != _runId) return;
      state = state.copyWith(
        status: IdentifyStatus.error,
        error: e.message,
        clearResult: true,
      );
      return;
    }

    // Cancelled or reset while sending — discard the result.
    if (run != _runId) return;

    switch (result) {
      case RecognitionSuccess(
        :final key,
        :final title,
        :final artist,
        :final album,
        :final artworkUrl,
        :final score,
        :final matchedTrackId,
      ):
        // History is best-effort: a failed insert must not hide a match that
        // the PC already found.
        try {
          final settings = IdentifySettings(AppSettingsStore(_database));
          if (await settings.saveHistory()) {
            await _database.insertRecognition(
              RecognitionRecord(
                shazamKey: key,
                title: title,
                artist: artist,
                album: album,
                artworkUrl: artworkUrl,
                score: score,
                matchedTrackId: matchedTrackId,
                deviceLabel: 'Phone',
                clipMs: clipMs,
                createdAtMs: DateTime.now().millisecondsSinceEpoch,
              ),
            );
          }
        } catch (_) {
          // Ignore; the result card still shows.
        }
        if (run != _runId) return;
        state = state.copyWith(
          status: IdentifyStatus.done,
          result: result,
          clearError: true,
        );

      case RecognitionFailure(:final code, :final message):
        state = state.copyWith(
          status: IdentifyStatus.error,
          error: _mapFailureCode(code, message),
          clearResult: true,
        );
    }
  }

  /// Cancels an in-flight Identify flow.
  ///
  /// The UI returns to idle immediately. Any capture still running is discarded
  /// when the platform call returns, and a reply already in flight is ignored;
  /// nothing is sent after a cancel. The microphone stays held until the capture
  /// call returns, so [start] refuses a second run until then.
  void cancel() {
    _runId++;
    _stopElapsedTicker();
    state = const IdentifyState(status: IdentifyStatus.idle);
  }

  /// Resets the flow to idle.
  void reset() {
    _runId++;
    _stopElapsedTicker();
    state = const IdentifyState(status: IdentifyStatus.idle);
  }

  void _startElapsedTicker() {
    _elapsedTimer?.cancel();
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!ref.mounted) return;
      if (state.status != IdentifyStatus.recording) {
        _stopElapsedTicker();
        return;
      }
      state = state.copyWith(
        elapsed: state.elapsed + const Duration(seconds: 1),
      );
    });
  }

  void _stopElapsedTicker() {
    _elapsedTimer?.cancel();
    _elapsedTimer = null;
  }

  int _estimateDurationMs(Uint8List pcm) {
    // PCM16 mono @ 16 kHz: 2 bytes per sample, 16000 samples/sec.
    // durationMs = (bytes / 2) / 16000 * 1000 = bytes * 1000 / 32000 = bytes / 32
    return (pcm.length / 32).round();
  }

  /// Maps the canRecognize failure reason to the exact M11 §9 copy.
  String _mapCanRecognizeFailure(ConnectClientState cs) {
    if (!cs.isConnected) {
      return 'Pair a PC first — Identify needs Spotilark running on your computer.';
    }
    if (cs.isRelay) {
      return 'Identify only works when both devices are on the same Wi-Fi.';
    }
    // Connected, not relay, but missing capability.
    return 'Update Spotilark on your PC to use Identify.';
  }

  /// Maps a [RecognitionFailure] code to the exact M11 §9 copy.
  String _mapFailureCode(String code, String message) {
    return switch (code) {
      RecognitionFailure.busy => 'Still listening to the last one…',
      RecognitionFailure.timeout => 'Your PC took too long to answer.',
      RecognitionFailure.noMatch =>
        'Couldn\'t identify this. Try again closer to the speaker.',
      RecognitionFailure.lowScore => 'Not sure. Best guess: $message.',
      RecognitionFailure.notAllowed =>
        'Your PC hasn\'t allowed Identify. Turn it on there: Connect → Identify.',
      RecognitionFailure.unavailable => _mapUnavailable(message),
      RecognitionFailure.tooLarge => "Identify isn't available right now.",
      RecognitionFailure.upstream => "Identify isn't available right now.",
      _ => "Identify isn't available right now.",
    };
  }

  /// Maps unavailable with optional hint to the exact copy.
  String _mapUnavailable(String message) {
    final lower = message.toLowerCase();
    if (lower.contains('shazamio') ||
        lower.contains('import') ||
        lower.contains('not installed') ||
        lower.contains('not found')) {
      return "Shazamio isn't installed on your PC. See Settings → Identify there.";
    }
    return "Identify isn't available right now.";
  }
}
