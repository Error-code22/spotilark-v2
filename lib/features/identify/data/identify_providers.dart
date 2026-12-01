/// Riverpod wiring for the Identify feature (host + phone side).
///
/// Exposes a recognizer that is built from the host settings. The provider
/// returns a lazy wrapper so settings are read on first use — not at build time —
/// which keeps construction synchronous and testable. Tests override this provider
/// with [FakeRecognizer].
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/app_settings_store.dart';
import '../../../core/db/database_provider.dart';
import '../../connect/data/connect_providers.dart';
import '../../connect/data/helper_locator.dart';
import '../data/identify_flow.dart';
import '../data/identify_settings.dart';
import '../data/mic_recorder.dart';
import '../data/shazamio_recognizer.dart';
import '../domain/recognizer.dart';

/// A recognizer that resolves its configuration lazily on first use.
///
/// This keeps the provider synchronously constructible while still reading
/// [IdentifySettings] at call time (not at build time). The wrapper caches the
/// resolved [Recognizer] so subsequent calls are fast.
class _LazyRecognizer implements Recognizer {
  _LazyRecognizer(this._ref);

  final Ref _ref;
  Recognizer? _resolved;
  bool _resolving = false;

  @override
  Future<RecognitionResult> recognize(RecognitionRequest request) async {
    // Fast path: already resolved
    if (_resolved != null) {
      return _resolved!.recognize(request);
    }

    // Avoid re-entrancy if recognize() is called recursively (shouldn't happen)
    if (_resolving) {
      return const RecognitionFailure(
        code: RecognitionFailure.unavailable,
        message: 'Recognizer initialization re-entered.',
      );
    }
    _resolving = true;

    try {
      _resolved = await _resolveRecognizer();
      if (_resolved == null) {
        return const RecognitionFailure(
          code: RecognitionFailure.notAllowed,
          message: 'Identify is not enabled on this host.',
        );
      }
      return await _resolved!.recognize(request);
    } finally {
      _resolving = false;
    }
  }

  Future<Recognizer?> _resolveRecognizer() async {
    final settings = IdentifySettings(
      AppSettingsStore(_ref.read(databaseProvider)),
    );

    // Check if paired devices are allowed to identify
    final allowed = await settings.allowPairedDevices();
    if (!allowed) return null;

    // Android host is not supported (no Python runtime for shazamio)
    if (Platform.isAndroid) return null;

    // Resolve Python path and helper script
    final pythonPath = await settings.pythonPath();
    final helperScript = resolveHelperScript();
    if (helperScript == null) return null;

    return ShazamioRecognizer(
      pythonPath: pythonPath,
      helperScriptPath: helperScript,
    );
  }
}

/// Provider for the host-side recognizer. Returns a [Recognizer] that reads
/// settings lazily on first use, or null when the feature is disabled, the
/// helper script is missing, or the platform is Android.
///
/// Tests override this with [FakeRecognizer]:
/// ```dart
/// overrides: [identifyRecognizerProvider.overrideWithValue(FakeRecognizer())]
/// ```
final identifyRecognizerProvider = Provider<Recognizer>((ref) {
  return _LazyRecognizer(ref);
});

/// Provider for the microphone recorder (phone side).
///
/// Uses [MethodChannelMicRecorder] on Android; tests override with [FakeMicRecorder].
final micRecorderProvider = Provider<MicRecorder>((ref) {
  return MethodChannelMicRecorder();
});

/// Provider for the Identify flow controller (phone side).
///
/// Drives the one-shot flow: idle → recording → sending → done/error.
/// Tests override [connectClientProvider] with a test double and provide an
/// in-memory [AppDatabase].
final identifyFlowProvider = NotifierProvider<IdentifyFlow, IdentifyState>(
  IdentifyFlow.new,
);
