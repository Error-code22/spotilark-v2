import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/app_settings_store.dart';
import '../db/database_provider.dart';
import 'file_channel.dart';
import 'system_channel.dart';

/// M8f — Android system integration shared by Settings and playback.
final systemChannelProvider = Provider<SystemChannel>(
  (ref) => const SystemChannel(),
);

/// v7 — SAF-backed backup / cover picker. A plain provider so widget tests can
/// override it with an in-memory fake.
final fileChannelProvider = Provider<FileChannel>((ref) => const FileChannel());

/// Battery-optimization exemption state (PLAN.md §4 risk 1). Re-read after a
/// request and when the app resumes — the system dialog is another activity.
final batteryOptimizationIgnoredProvider = FutureProvider<bool>((ref) {
  return ref.watch(systemChannelProvider).isIgnoringBatteryOptimizations();
});

final notificationsGrantedProvider = FutureProvider<bool>((ref) {
  return ref.watch(systemChannelProvider).notificationsGranted();
});

/// Asks for POST_NOTIFICATIONS once per install, on the first play.
///
/// Android only shows the dialog twice before "don't ask again", so the app
/// asks ONCE and records it; after a denial the Settings → Playback row is the
/// retry path (including a jump to system settings). Marking "asked" before
/// playback even starts is fine: the request is fire-and-forget and never
/// gates audio.
final notificationPromptProvider = Provider<NotificationPrompt>(
  NotificationPrompt.new,
);

class NotificationPrompt {
  NotificationPrompt(this._ref);

  final Ref _ref;

  static const _askedKey = 'settings.notifications.asked';

  Future<void> maybeRequest() async {
    final channel = _ref.read(systemChannelProvider);
    try {
      final store = AppSettingsStore(_ref.read(databaseProvider));
      if (await store.get(_askedKey) == '1') return;

      final granted = await channel.notificationsGranted();
      if (!granted) await channel.requestNotifications();
      await store.set(_askedKey, '1');
      _ref.invalidate(notificationsGrantedProvider);
    } catch (_) {
      // Playback must never depend on a permission prompt; a failed write
      // just means it may ask again next launch.
    }
  }
}
