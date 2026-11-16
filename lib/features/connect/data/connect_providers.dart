/// Riverpod wiring for Connect.
///
/// Long-lived services are providers (never static singletons): the host and
/// client controllers keep their sockets/pairing alive across screens, and
/// tests override every seam with fakes.
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_settings_store.dart';
import '../../../core/db/database_provider.dart';
import '../../playback/data/playback_providers.dart';
import '../../streaming/streaming_providers.dart';
import '../data/connect_store.dart';
import '../data/connect_transport.dart';
import '../data/lan_connect_transport.dart';
import '../data/playback_handler_connect_bridge.dart';
import '../domain/connect_client_controller.dart';
import '../domain/connect_host_controller.dart';
import '../domain/connect_playback_bridge.dart';

/// Injectable clock for code expiry and protocol request ids. Tests move it
/// forward instead of sleeping.
final connectClockProvider = Provider<DateTime Function()>((ref) {
  return DateTime.now;
});

/// Best-effort human name for this device. Connect never blocks on a device
/// info plugin, so the hostname (or a platform label) is enough.
final connectDeviceNameProvider = Provider<String>((ref) {
  final hostname = Platform.localHostname.trim();
  if (hostname.isNotEmpty && hostname.toLowerCase() != 'localhost') {
    return hostname;
  }
  return Platform.isAndroid ? 'Android phone' : 'This PC';
});

/// Source of pairing codes. Tests override with a seeded [Random] so code
/// rotation is deterministic; production uses a secure source.
final connectRandomProvider = Provider<Random>((ref) => Random.secure());

final connectStoreProvider = Provider<ConnectStore>((ref) {
  return ConnectStore(AppSettingsStore(ref.watch(databaseProvider)));
});

final connectHostTransportFactoryProvider =
    Provider<ConnectHostTransportFactory>((ref) {
      return LanConnectHostTransport.new;
    });

final connectClientTransportFactoryProvider =
    Provider<ConnectClientTransportFactory>((ref) {
      return LanConnectClientTransport.new;
    });

final connectPlaybackBridgeProvider = Provider<ConnectPlaybackBridge>((ref) {
  return PlaybackHandlerConnectBridge(
    handler: ref.watch(audioHandlerProvider),
    resolver: ref.watch(streamResolverProvider),
    // A delegated online play replaces the queue, so stop any progressive
    // playlist filler exactly like a local online play does.
    onBeforeHostPlay: () => ref.read(queueSessionProvider.notifier).cancel(),
  );
});

final connectHostProvider =
    NotifierProvider<ConnectHostController, ConnectHostState>(
      ConnectHostController.new,
    );

final connectClientProvider =
    NotifierProvider<ConnectClientController, ConnectClientState>(
      ConnectClientController.new,
    );
