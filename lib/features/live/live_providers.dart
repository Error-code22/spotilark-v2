/// Riverpod wiring for the Live rooms UI slice.
///
/// The host side reuses [connectHostProvider] (its [ConnectHostState.liveRoom]
/// exposes the open live room). The guest side gets its own provider here
/// because [LiveRoomGuestController] lives in the connect domain layer.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../connect/domain/live_room_guest_controller.dart';

/// Guest-side live room controller: join/leave a LAN live room.
///
/// The controller opens its own WebSocket to `ws://<host>:<port>/connect`,
/// sends `roomJoin`, and follows the host's `roomState` snapshots.
final liveRoomGuestProvider =
    NotifierProvider<LiveRoomGuestController, LiveRoomGuestState>(
  LiveRoomGuestController.new,
);
