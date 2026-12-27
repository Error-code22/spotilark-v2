/// Riverpod providers for the self-hosted music server feature.
///
/// [serverControllerProvider] owns profile storage, connection status and
/// auto-selection. It is testable by overriding [serverApiClientProvider] and
/// [serverProfileStoreProvider].
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'package:spotilark/core/db/database_provider.dart';
import 'server_api_client.dart';
import 'server_profile_store.dart';
import 'server_models.dart';

/// Injectables [http.Client] so tests can swap in [MockClient].
final httpClientProvider = Provider<http.Client>((ref) {
  return http.Client();
});

/// The API client used by the server feature.
final serverApiClientProvider = Provider<ServerApiClient>((ref) {
  return ServerApiClient(ref.read(httpClientProvider));
});

/// Persisted profile store backed by the drift `app_settings` table.
final serverProfileStoreProvider = Provider<ServerProfileStore>((ref) {
  return ServerProfileStore(ref.read(databaseProvider));
});

/// Connection status of the auto-selected server.
enum ServerConnectionStatus { disconnected, connecting, connected, offline }

/// State exposed by [ServerController].
class ServerControllerState {
  const ServerControllerState({
    this.profiles = const <ServerProfile>[],
    this.selectedProfileId,
    this.activeProfile,
    this.status = ServerConnectionStatus.disconnected,
    this.error,
    this.activeServerName,
    this.pingMs,
    this.trackCount,
  });

  final List<ServerProfile> profiles;
  final String? selectedProfileId;
  final ServerProfile? activeProfile;
  final ServerConnectionStatus status;
  final String? error;
  final String? activeServerName;
  final int? pingMs;
  final int? trackCount;

  bool get isConnected => status == ServerConnectionStatus.connected;
  bool get isConnecting => status == ServerConnectionStatus.connecting;
  bool get isOffline => status == ServerConnectionStatus.offline;

  ServerControllerState copyWith({
    List<ServerProfile>? profiles,
    String? selectedProfileId,
    bool clearSelectedProfileId = false,
    ServerProfile? activeProfile,
    bool clearActiveProfile = false,
    ServerConnectionStatus? status,
    String? error,
    bool clearError = false,
    String? activeServerName,
    int? pingMs,
    int? trackCount,
  }) {
    return ServerControllerState(
      profiles: profiles ?? this.profiles,
      selectedProfileId: clearSelectedProfileId
          ? null
          : selectedProfileId ?? this.selectedProfileId,
      activeProfile: clearActiveProfile
          ? null
          : activeProfile ?? this.activeProfile,
      status: status ?? this.status,
      error: clearError ? null : error ?? this.error,
      activeServerName: activeServerName ?? this.activeServerName,
      pingMs: pingMs ?? this.pingMs,
      trackCount: trackCount ?? this.trackCount,
    );
  }
}

/// Manages profiles, connection status and auto-selection of the reachable
/// server.
///
/// Auto-connect tries profiles in order — selected/preferred first, then the
/// rest — pinging each until one answers. The first success becomes the active
/// server. When the active server fails mid-load, [refresh] re-pings it and
/// then falls back to any other reachable profile.
///
/// No timers are used: connection is established on app/library open, on
/// settings change, or on explicit retry, so there is nothing to leak.
class ServerController extends Notifier<ServerControllerState> {
  ServerApiClient get _api => ref.read(serverApiClientProvider);
  ServerProfileStore get _store => ref.read(serverProfileStoreProvider);

  @override
  ServerControllerState build() => const ServerControllerState();

  /// Restores persisted profiles + selected id, then auto-connects.
  Future<void> init() async {
    final profiles = await _store.readProfiles();
    final selectedId = await _store.readSelectedId();
    if (!ref.mounted) return;
    state = state.copyWith(profiles: profiles, selectedProfileId: selectedId);
    if (selectedId != null && profiles.any((p) => p.id == selectedId)) {
      await _activate(profiles.firstWhere((p) => p.id == selectedId));
    } else if (profiles.isNotEmpty) {
      await connect();
    }
  }

  /// Tries every configured profile (selected first, then the rest) with a
  /// ping; the first reachable one becomes the active server.
  Future<void> connect() async {
    final profiles = state.profiles;
    if (profiles.isEmpty) {
      state = state.copyWith(
        status: ServerConnectionStatus.offline,
        error:
            'No music server configured. Add your Home or School laptop in Settings.',
        activeProfile: null,
        clearActiveProfile: true,
      );
      return;
    }
    final ordered = <ServerProfile>[];
    if (state.selectedProfileId != null) {
      ServerProfile? p;
      for (final candidate in profiles) {
        if (candidate.id == state.selectedProfileId) {
          p = candidate;
          break;
        }
      }
      if (p != null) ordered.add(p);
    }
    ordered.addAll(profiles.where((p) => p.id != state.selectedProfileId));

    state = state.copyWith(status: ServerConnectionStatus.connecting, clearError: true);
    for (final profile in ordered) {
      if (await _activate(profile)) return;
    }
    state = state.copyWith(
      status: ServerConnectionStatus.offline,
      error: "Can't reach any configured server. Check Tailscale/Wi-Fi.",
      activeProfile: null,
      clearActiveProfile: true,
    );
  }

  /// Re-pings the active server; if it is unreachable, falls back to any other
  /// reachable profile (auto-fallback).
  Future<void> refresh() async {
    final active = state.activeProfile;
    if (active == null) {
      await connect();
      return;
    }
    if (await _activate(active)) return;
    final others = state.profiles.where((p) => p.id != active.id).toList();
    if (state.selectedProfileId != null &&
        state.selectedProfileId != active.id &&
        others.any((p) => p.id == state.selectedProfileId)) {
      others.sort((a, b) => a.id == state.selectedProfileId ? -1 : 1);
    }
    for (final p in others) {
      if (await _activate(p)) return;
    }
    state = state.copyWith(
      status: ServerConnectionStatus.offline,
      error: "Can't reach any configured server. Check Tailscale/Wi-Fi.",
      activeProfile: null,
      clearActiveProfile: true,
    );
  }

  /// Selects and activates [profileId] (persists the choice).
  Future<void> selectProfile(String profileId) async {
    ServerProfile? profile;
    for (final candidate in state.profiles) {
      if (candidate.id == profileId) {
        profile = candidate;
        break;
      }
    }
    if (profile == null) return;
    await _activate(profile);
  }

  /// Switches the active server to [profileId] and persists the choice.
  Future<void> switchProfile(String profileId) async => selectProfile(profileId);

  /// Persists [profile] (add or update).
  Future<void> saveProfile(ServerProfile profile) async {
    final existing = state.profiles.indexWhere((p) => p.id == profile.id);
    final updated = <ServerProfile>[];
    if (existing >= 0) {
      updated.addAll(state.profiles);
      updated[existing] = profile;
    } else {
      updated.addAll([...state.profiles, profile]);
    }
    await _store.writeProfiles(updated);
    if (!ref.mounted) return;
    state = state.copyWith(profiles: updated);
  }

  /// Removes [profileId], deselecting it if it was active or selected.
  Future<void> removeProfile(String profileId) async {
    final updated = state.profiles.where((p) => p.id != profileId).toList(growable: false);
    await _store.writeProfiles(updated);
    if (!ref.mounted) return;
    final wasActive = state.activeProfile?.id == profileId;
    state = state.copyWith(
      profiles: updated,
      selectedProfileId:
          state.selectedProfileId == profileId ? null : state.selectedProfileId,
      activeProfile: wasActive ? null : state.activeProfile,
      clearActiveProfile: wasActive,
      status: wasActive ? ServerConnectionStatus.disconnected : state.status,
      error: wasActive ? null : state.error,
    );
  }

  /// Pings [profile] and, on success, makes it the active server and persists
  /// the selection. Returns true on success.
  Future<bool> _activate(ServerProfile profile) async {
    final stopwatch = Stopwatch()..start();
    ServerPing ping;
    try {
      ping = await _api.ping(profile);
    } on ServerApiException {
      return false;
    } catch (_) {
      return false;
    }
    stopwatch.stop();
    state = state.copyWith(
      status: ServerConnectionStatus.connected,
      error: null,
      activeProfile: profile,
      activeServerName: ping.serverName,
      pingMs: stopwatch.elapsed.inMilliseconds,
      trackCount: ping.trackCount,
      selectedProfileId: profile.id,
    );
    await _store.writeSelectedId(profile.id);
    return true;
  }

  ServerProfile? profileById(String id) {
    for (final p in state.profiles) {
      if (p.id == id) return p;
    }
    return null;
  }
}

final serverControllerProvider =
    NotifierProvider<ServerController, ServerControllerState>(
  ServerController.new,
);
