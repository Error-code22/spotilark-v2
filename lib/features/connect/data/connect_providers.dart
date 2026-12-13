/// Riverpod wiring for Connect.
///
/// Long-lived services are providers (never static singletons): the host and
/// client controllers keep their sockets/pairing alive across screens, and
/// tests override every seam with fakes.
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/account_providers.dart';
import '../../../core/db/app_settings_store.dart';
import '../../../core/db/database_provider.dart';
import '../../identify/data/identify_providers.dart';
import '../../playback/data/playback_providers.dart';
import '../../streaming/streaming_providers.dart';
import '../data/connect_relay.dart';
import '../data/connect_store.dart';
import '../data/connect_transport.dart';
import '../data/lan_connect_transport.dart';
import '../data/phone_media_server.dart';
import '../data/playback_handler_connect_bridge.dart';
import '../data/recognize_service.dart';
import '../data/relay_connect_transport.dart';
import '../domain/connect_client_controller.dart';
import '../domain/connect_host_controller.dart';
import '../domain/connect_models.dart';
import '../domain/connect_playback_bridge.dart';
import '../domain/connect_relay_models.dart';
import '../domain/media_access.dart';

/// Injectable clock for code expiry and protocol request ids. Tests move it
/// forward instead of sleeping.
final connectClockProvider = Provider<DateTime Function()>((ref) {
  return DateTime.now;
});

/// Whether this build runs on Android.
///
/// Connect uses it to pick the default role (desktop hosts, phone is a client)
/// and to hide the PC-only Identify controls. Injectable so widget tests can
/// exercise the Android host UI on any test runner.
final connectIsAndroidProvider = Provider<bool>((ref) => Platform.isAndroid);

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

/// In-memory store for media access tokens (M12 §5/§11).
///
/// Minted after welcome, revoked on disconnect/unpair, memory only, never logged.
final connectMediaTokenStoreProvider = Provider<MediaTokenStore>((ref) {
  return MediaTokenStore(now: () => ref.read(connectClockProvider)());
});

final connectStoreProvider = Provider<ConnectStore>((ref) {
  return ConnectStore(AppSettingsStore(ref.watch(databaseProvider)));
});

/// The relay backend, or null when this build has no Supabase config.
///
/// The account layer owns the Supabase client and session. Creating this
/// provider is free; the relay only opens the network when a transport calls
/// it. Tests that do not override the account layer get null.
final connectRelayProvider = Provider<ConnectRelayApi?>((ref) {
  final account = ref.watch(accountGatewayProvider);
  if (account == null) return null;

  final relay = ConnectRelay(
    account: account,
    store: ref.watch(connectStoreProvider),
    platform: Platform.operatingSystem,
  );
  ref.onDispose(relay.dispose);
  return relay;
});

/// How long the client waits for a `paired`/`welcome` after sending hello.
final connectHandshakeTimeoutProvider = Provider<Duration>((ref) {
  return const Duration(seconds: 15);
});

/// Poll cadence while a phone is waiting for the PC to approve it.
final connectApprovalPollIntervalProvider = Provider<Duration>((ref) {
  return const Duration(seconds: 2);
});

/// How long a pairing request may wait for approval before giving up.
final connectApprovalTimeoutProvider = Provider<Duration>((ref) {
  return connectRelayPairingTtl;
});

/// Cheap TCP check before choosing LAN over the relay. A private address on a
/// foreign network either fails immediately or at the 2 s timeout; the phone
/// then joins the relay instead. Tests override this to force either route.
final connectLanProbeProvider = Provider<ConnectLanProbe>((ref) {
  return probeConnectLan;
});

Future<bool> probeConnectLan(String host, int port) async {
  if (host.isEmpty || port < 1 || port > 65535) return false;
  try {
    final socket = await Socket.connect(
      host,
      port,
      timeout: const Duration(seconds: 2),
    );
    socket.destroy();
    return true;
  } catch (_) {
    return false;
  }
}

final connectHostTransportFactoryProvider =
    Provider<ConnectHostTransportFactory>((ref) {
      final relay = ref.watch(connectRelayProvider);
      if (relay == null) return LanConnectHostTransport.new;

      final deviceName = ref.watch(connectDeviceNameProvider);
      return () => CompositeConnectHostTransport(
        lan: LanConnectHostTransport(),
        createRelay: () => RelayConnectHostTransport(
          relay: relay,
          deviceName: deviceName,
          platform: Platform.operatingSystem,
        ),
      );
    });

final connectClientTransportFactoryProvider =
    Provider<ConnectClientTransportFactory>((ref) {
      return LanConnectClientTransport.new;
    });

/// Builds the phone-side relay transport. Kept separate from the LAN factory
/// so existing fakes never need to know about relay channels.
final connectRelayClientTransportFactoryProvider =
    Provider<ConnectRelayClientTransportFactory>((ref) {
      final relay = ref.watch(connectRelayProvider);
      final deviceName = ref.watch(connectDeviceNameProvider);
      return (channel) {
        if (relay == null) {
          throw const ConnectRelayException(
            'Remote Connect is not configured in this build.',
          );
        }
        return RelayConnectClientTransport(
          relay: relay,
          channel: channel,
          deviceName: deviceName,
        );
      };
    });

final connectPlaybackBridgeProvider = Provider<ConnectPlaybackBridge>((ref) {
  return PlaybackHandlerConnectBridge(
    handler: ref.watch(audioHandlerProvider),
    resolver: ref.watch(streamResolverProvider),
    database: ref.watch(databaseProvider),
    mediaTokens: ref.watch(connectMediaTokenStoreProvider),
    // A delegated online play replaces the queue, so stop any progressive
    // playlist filler exactly like a local online play does.
    onBeforeHostPlay: () => ref.read(queueSessionProvider.notifier).cancel(),
  );
});

/// Configuration for the recognize service (rate limits, timeouts, etc.).
final recognizeConfigProvider = Provider<RecognizeConfig>((ref) {
  return const RecognizeConfig();
});

/// Service for handling `recognize` requests. One per host controller instance.
final recognizeServiceProvider = Provider<RecognizeService>((ref) {
  return RecognizeService(
    recognizer: ref.watch(identifyRecognizerProvider),
    config: ref.watch(recognizeConfigProvider),
    clock: ref.watch(connectClockProvider),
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

/// The latest "Play on PC" progress notice, or null before the first request.
///
/// The desktop UI listens to this and shows a toast. Each notice is a new
/// object, so two identical messages still notify.
final connectHostNoticeProvider =
    NotifierProvider<ConnectHostNoticeController, ConnectHostNotice?>(
      ConnectHostNoticeController.new,
    );

class ConnectHostNoticeController extends Notifier<ConnectHostNotice?> {
  @override
  ConnectHostNotice? build() => null;

  void show(ConnectHostNotice notice) => state = notice;
}

/// Phone-side HTTP server for serving local files to the PC over LAN.
///
/// One instance per app lifetime. Starts lazily on first `serveFile()`.
/// Stops on dispose (app close or test teardown).
final phoneMediaServerProvider = Provider<PhoneMediaServer>((ref) {
  final server = PhoneMediaServer();
  ref.onDispose(server.stop);
  return server;
});
