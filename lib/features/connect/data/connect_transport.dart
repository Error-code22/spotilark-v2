/// Transport seams for Connect.
///
/// Transports only move decoded JSON maps. Pairing, version checks and command
/// validation live in the domain layer, which is what makes the fakes below
/// usable for service tests without opening a socket.
library;

import 'dart:io';

import '../domain/connect_relay_models.dart';

/// Handler for incoming HTTP /media/ requests.
///
/// The handler receives the raw [HttpRequest] and is responsible for writing
/// the response. It must not throw; errors should be handled internally and
/// result in an appropriate HTTP status code.
typedef ConnectMediaRequestHandler = Future<void> Function(HttpRequest request);

/// Optional host-transport capability: serve GET/HEAD /media/...
abstract interface class ConnectMediaHostTransport {
  /// Sets the handler for /media/ requests.
  ///
  /// Pass `null` to clear the handler (the transport will 404 on /media/).
  void setMediaHandler(ConnectMediaRequestHandler? handler);
}

/// One client connected to a host.
abstract interface class ConnectPeer {
  /// Stable for the lifetime of this connection.
  String get id;

  /// Human-readable remote address, for logs and the host UI.
  String get label;

  /// Frames from the client. Errors mean the socket failed; `done` means the
  /// peer disconnected.
  Stream<Map<String, dynamic>> get messages;

  void send(Map<String, dynamic> message);

  Future<void> close();
}

/// A peer whose identity was already proved by the transport.
///
/// A relay phone is authorised by channel membership before its frames can
/// arrive, so the host must not ask it for a LAN pairing code. LAN peers do not
/// implement this and keep the normal token/code handshake.
abstract interface class ConnectTrustedPeer implements ConnectPeer {
  /// The member device id the database associated with this connection.
  String get trustedDeviceId;
}

/// Desktop-side WebSocket listener.
abstract interface class ConnectHostTransport {
  /// Peers that completed the WebSocket upgrade.
  Stream<ConnectPeer> get peers;

  /// Actual bound port, or 0 before [start].
  int get port;

  /// LAN IPv4 addresses the phone can type in. Usually excludes loopback.
  List<String> get addresses;

  /// Binds on all IPv4 interfaces. Throws on port-in-use/permission errors.
  Future<void> start({int port = 8787});

  /// Closes every peer and the listener. A stopped transport is not restartable;
  /// create a new instance instead.
  Future<void> stop();
}

/// Phone-side WebSocket connection.
abstract interface class ConnectClientTransport {
  Stream<Map<String, dynamic>> get messages;
  Stream<void> get closed;

  Future<void> connect(String host, int port);
  void send(Map<String, dynamic> message);
  Future<void> close();
}

/// Optional capability of a host transport that also offers the Supabase
/// relay. The controller only reads this to render the relay QR and status;
/// LAN-only transports simply do not implement it.
abstract interface class ConnectRelayHostInfo {
  /// The channel the host is currently reachable on, or null when the relay
  /// is off/failed.
  ConnectRelayChannel? get relayChannel;

  /// Human-readable reason the relay is unavailable, if any. LAN still works.
  String? get relayError;

  /// True while the relay is being established in the background.
  bool get relayStarting;

  /// Short-lived, single-use token for the QR. Null until the relay is ready.
  String? get pairingToken;

  /// Phones that redeemed the current token and are waiting for the PC.
  List<ConnectRelayMember> get pendingMembers;

  /// Fires when the channel, token, error or member list changes.
  Stream<void> get relayChanges;

  /// Mints a fresh QR token (called on code rotation and after approval).
  Future<void> refreshPairingToken();

  /// Approves a pending phone; its membership becomes active.
  Future<void> approveMember(String deviceId);

  /// Marks a pending phone blocked.
  Future<void> denyMember(String deviceId);

  /// Ends one phone's relay session immediately and broadcasts a kick.
  Future<void> kick(String deviceId);

  /// Kicks the phone, deletes its relay membership, and refreshes the list.
  /// The PC's local paired-device row is removed by the controller.
  Future<void> removeMember(String deviceId);

  /// Recreates the relay side after sign-in/sign-out. LAN stays untouched.
  Future<void> restartRelay();
}

typedef ConnectHostTransportFactory = ConnectHostTransport Function();
typedef ConnectClientTransportFactory = ConnectClientTransport Function();

/// Builds a phone-side relay transport for one channel.
typedef ConnectRelayClientTransportFactory =
    ConnectClientTransport Function(ConnectRelayChannel channel);

/// Quick reachability check before preferring LAN over the relay.
typedef ConnectLanProbe = Future<bool> Function(String host, int port);
