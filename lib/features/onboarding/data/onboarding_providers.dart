import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_settings_store.dart';
import '../../../core/db/database_provider.dart';

/// First-run onboarding flag.
///
/// Defaults to `true` so a render-only widget test (and a user who never
/// reaches the app root) is never covered by the overlay. The app root calls
/// [OnboardingSeenController.restore], which flips it to `false` exactly when
/// the persisted marker is absent. That means a fresh install sees the guide
/// as soon as the setting read completes; existing installs never flash it.
class OnboardingSeenController extends Notifier<bool> {
  static const _key = 'settings.onboarding.seen';
  var _restored = false;

  @override
  bool build() => true;

  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    try {
      final raw = await AppSettingsStore(ref.read(databaseProvider)).get(_key);
      if (raw != '1') state = false;
    } catch (_) {
      // If storage cannot be read, showing the guide again is harmless.
      state = false;
    }
  }

  Future<void> complete() async {
    state = true;
    try {
      await AppSettingsStore(ref.read(databaseProvider)).set(_key, '1');
    } catch (_) {
      // The session flag still prevents the overlay from returning.
    }
  }
}

final onboardingSeenProvider = NotifierProvider<OnboardingSeenController, bool>(
  OnboardingSeenController.new,
);
