/// Host-side service for handling `recognize` requests from paired peers.
///
/// One instance per [ConnectHostController]. Holds busy flag, last-start time,
/// failure backoff, and the last result. Enforces size caps, rate limits,
/// and backoff per M11 §4.3. Never logs, echoes, or persists request audio.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../identify/domain/recognizer.dart';
import '../domain/connect_protocol.dart';

/// Clock function for injectable time in tests.
typedef Clock = DateTime Function();

/// Configuration for rate limiting and backoff.
class RecognizeConfig {
  const RecognizeConfig({
    this.maxAudioBase64Length = 512000,
    this.maxDecodedBytes = 384000,
    this.minSampleRate = 8000,
    this.maxSampleRate = 48000,
    this.minGap = const Duration(seconds: 3),
    this.maxPerHour = 20,
    this.backoffAfterFailures = 2,
    this.initialBackoff = const Duration(minutes: 1),
    this.maxBackoff = const Duration(minutes: 15),
    this.recognitionTimeout = const Duration(seconds: 15),
  });

  /// Maximum length of the base64 `audio` string (M11 §4.3).
  final int maxAudioBase64Length;

  /// Maximum decoded audio bytes (12 s @ 16 kHz 16-bit mono = 384,000).
  final int maxDecodedBytes;

  /// Allowed sample rate range.
  final int minSampleRate;
  final int maxSampleRate;

  /// Minimum gap between recognition calls (M11 §4.3: 1 per 3 s).
  final Duration minGap;

  /// Maximum calls per rolling hour (M11 §4.3: 20 per hour).
  final int maxPerHour;

  /// Number of consecutive upstream/timeout failures before backoff engages.
  final int backoffAfterFailures;

  /// Initial backoff duration (doubles each time, capped at maxBackoff).
  final Duration initialBackoff;

  /// Maximum backoff duration.
  final Duration maxBackoff;

  /// Wall-clock timeout for the recognizer call.
  final Duration recognitionTimeout;
}

/// Service that handles `recognize` requests for a single host controller.
class RecognizeService {
  RecognizeService({
    required this.recognizer,
    required this.config,
    required this.clock,
  });

  final Recognizer? recognizer;
  final RecognizeConfig config;
  final Clock clock;

  bool _busy = false;
  DateTime? _lastStart;
  final List<DateTime> _recentStarts = <DateTime>[];
  int _consecutiveUpstreamFailures = 0;
  Duration _currentBackoff = Duration.zero;
  DateTime? _backoffUntil;
  RecognitionResult? _lastResult;

  /// Handles a `recognize` request and returns the appropriate reply message.
  ///
  /// Validates size caps, sample rate, and duration before decoding base64.
  /// Enforces one-in-flight, rate limits, and backoff. Returns
  /// [ConnectRecognized] on success or [ConnectRecognizeFailed] on failure.
  Future<ConnectMessage> handle(ConnectRecognize request) async {
    // Validate base64 length before decoding
    if (request.audio.length > config.maxAudioBase64Length) {
      return ConnectRecognizeFailed(
        id: request.id,
        code: ConnectRecognizeFailed.tooLarge,
        message: 'Audio payload exceeds maximum size.',
      );
    }

    // Decode base64
    Uint8List decoded;
    try {
      decoded = base64Decode(request.audio);
    } on FormatException {
      return ConnectRecognizeFailed(
        id: request.id,
        code: ConnectRecognizeFailed.upstream,
        message: 'Invalid base64 audio data.',
      );
    }

    // Validate decoded size
    if (decoded.length > config.maxDecodedBytes) {
      return ConnectRecognizeFailed(
        id: request.id,
        code: ConnectRecognizeFailed.tooLarge,
        message: 'Decoded audio exceeds maximum duration.',
      );
    }

    // Validate sample rate
    if (request.sampleRate < config.minSampleRate ||
        request.sampleRate > config.maxSampleRate) {
      return ConnectRecognizeFailed(
        id: request.id,
        code: ConnectRecognizeFailed.upstream,
        message: 'Unsupported sample rate: ${request.sampleRate} Hz.',
      );
    }

    // Validate duration (must be positive and reasonable)
    if (request.durationMs <= 0 || request.durationMs > 12000) {
      return ConnectRecognizeFailed(
        id: request.id,
        code: ConnectRecognizeFailed.upstream,
        message: 'Invalid duration: ${request.durationMs} ms.',
      );
    }

    final now = clock();

    // Check backoff
    if (_backoffUntil != null && now.isBefore(_backoffUntil!)) {
      return ConnectRecognizeFailed(
        id: request.id,
        code: ConnectRecognizeFailed.busy,
        message: 'Host is backing off after recognition failures.',
      );
    }

    // Check busy (one in flight)
    if (_busy) {
      return ConnectRecognizeFailed(
        id: request.id,
        code: ConnectRecognizeFailed.busy,
        message: 'Still processing the last request.',
      );
    }

    // Check minimum gap since last start
    if (_lastStart != null) {
      final gap = now.difference(_lastStart!);
      if (gap < config.minGap) {
        return ConnectRecognizeFailed(
          id: request.id,
          code: ConnectRecognizeFailed.busy,
          message: 'Please wait before sending another request.',
        );
      }
    }

    // Check hourly rate limit (rolling window)
    _recentStarts.removeWhere(
      (t) => now.difference(t) > const Duration(hours: 1),
    );
    if (_recentStarts.length >= config.maxPerHour) {
      return ConnectRecognizeFailed(
        id: request.id,
        code: ConnectRecognizeFailed.busy,
        message: 'Hourly recognition limit reached.',
      );
    }

    // If recognizer is unavailable (e.g., Identify disabled, helper missing, Android)
    if (recognizer == null) {
      return ConnectRecognizeFailed(
        id: request.id,
        code: ConnectRecognizeFailed.notAllowed,
        message: 'Identify is not available on this host.',
      );
    }
    // Use local variable to satisfy null-safety (recognizer is a public field)
    final recognizerInstance = recognizer!;

    // Mark busy and record start time
    _busy = true;
    _lastStart = now;
    _recentStarts.add(now);

    try {
      // Call recognizer with timeout
      final result = await recognizerInstance
          .recognize(
            RecognitionRequest(
              audio: decoded,
              format: request.format,
              sampleRate: request.sampleRate,
              durationMs: request.durationMs,
            ),
          )
          .timeout(
            config.recognitionTimeout,
            onTimeout: () {
              throw TimeoutException('Recognition timed out');
            },
          );

      _lastResult = result;
      // A returned failure is still a failure: upstream/timeout codes must
      // count toward backoff just like a thrown error does.
      if (result is RecognitionFailure) {
        _onFailure(result.code);
      } else {
        _onSuccess(result);
      }
      return _toRecognized(request.id, result);
    } on TimeoutException {
      _onFailure(RecognitionFailure.timeout);
      return ConnectRecognizeFailed(
        id: request.id,
        code: ConnectRecognizeFailed.timeout,
        message: 'Recognition timed out.',
      );
    } catch (e) {
      // Recognizer threw unexpectedly (should not happen with proper implementation)
      _onFailure(RecognitionFailure.upstream);
      return ConnectRecognizeFailed(
        id: request.id,
        code: ConnectRecognizeFailed.upstream,
        message: 'Recognition failed: $e',
      );
    } finally {
      _busy = false;
    }
  }

  void _onSuccess(RecognitionResult result) {
    _consecutiveUpstreamFailures = 0;
    _currentBackoff = Duration.zero;
    _backoffUntil = null;
  }

  void _onFailure(String code) {
    if (code == RecognitionFailure.upstream ||
        code == RecognitionFailure.timeout) {
      _consecutiveUpstreamFailures++;
      if (_consecutiveUpstreamFailures >= config.backoffAfterFailures) {
        _currentBackoff = _currentBackoff == Duration.zero
            ? config.initialBackoff
            : (Duration(milliseconds: _currentBackoff.inMilliseconds * 2));
        if (_currentBackoff > config.maxBackoff) {
          _currentBackoff = config.maxBackoff;
        }
        _backoffUntil = clock().add(_currentBackoff);
      }
    } else {
      // Other failures (noMatch, lowScore, etc.) don't trigger backoff
      _consecutiveUpstreamFailures = 0;
      _currentBackoff = Duration.zero;
      _backoffUntil = null;
    }
  }

  ConnectMessage _toRecognized(String id, RecognitionResult result) {
    return switch (result) {
      RecognitionSuccess(
        :final key,
        :final title,
        :final artist,
        :final album,
        :final artworkUrl,
        :final score,
        :final matchedTrackId,
      ) =>
        ConnectRecognized(
          id: id,
          key: key,
          title: title,
          artist: artist,
          album: album,
          artworkUrl: artworkUrl,
          score: score,
          matchedTrackId: matchedTrackId,
        ),
      RecognitionFailure(:final code, :final message) => ConnectRecognizeFailed(
        id: id,
        code: code,
        message: message,
      ),
    };
  }

  /// Resets all rate limiting and backoff state. Called when the host stops.
  void reset() {
    _busy = false;
    _lastStart = null;
    _recentStarts.clear();
    _consecutiveUpstreamFailures = 0;
    _currentBackoff = Duration.zero;
    _backoffUntil = null;
    _lastResult = null;
  }
}
