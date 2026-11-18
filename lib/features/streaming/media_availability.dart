/// Where a playable item's bytes come from.
///
/// Availability is *data about an item*, never an app mode: a playlist or a
/// queue can mix local files and YouTube items freely, and the UI keeps the
/// same shape either way. Screens may decorate online rows, but they must not
/// become a different screen when the network is missing.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Stable prefix used by every YouTube-backed `MediaItem.id`.
const String onlineMediaIdPrefix = 'youtube:';

/// True when [mediaId] points at a remote (YouTube) item.
bool isOnlineMediaId(String mediaId) => mediaId.startsWith(onlineMediaIdPrefix);

/// The three origins this build understands.
///
/// [downloaded] items keep their `youtube:` id: they are the same catalogue
/// item as [online], only with bytes already on disk. Deciding which one
/// applies is a lookup in the download index, not a different id scheme.
enum MediaSourceKind { local, online, downloaded }

MediaSourceKind mediaSourceKindForId(
  String mediaId, {
  bool downloaded = false,
}) {
  if (downloaded) return MediaSourceKind.downloaded;
  return isOnlineMediaId(mediaId)
      ? MediaSourceKind.online
      : MediaSourceKind.local;
}

/// Last known reachability of the remote sources.
///
/// Learned from calls that actually talk to YouTube (search, resolution) —
/// never polled. The point is to let a screen explain a failure in place
/// instead of replacing the library with an error page.
enum OnlineStatus { unknown, available, unavailable }

class OnlineStatusController extends Notifier<OnlineStatus> {
  @override
  OnlineStatus build() => OnlineStatus.unknown;

  void markAvailable() {
    if (state != OnlineStatus.available) state = OnlineStatus.available;
  }

  void markUnavailable() {
    if (state != OnlineStatus.unavailable) state = OnlineStatus.unavailable;
  }

  void reset() {
    if (state != OnlineStatus.unknown) state = OnlineStatus.unknown;
  }
}

final onlineStatusProvider =
    NotifierProvider<OnlineStatusController, OnlineStatus>(
      OnlineStatusController.new,
    );
