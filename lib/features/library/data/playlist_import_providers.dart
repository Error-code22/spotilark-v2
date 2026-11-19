/// The seam between the M3U import sheet and the filesystem.
///
/// A widget test cannot wait for real file I/O (fakeAsync never completes it),
/// so the sheet reads this provider instead of calling [discoverPlaylists]
/// directly. Production uses the real scan; tests inject a list.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'm3u_import.dart';

typedef PlaylistDiscovery =
    Future<List<DiscoveredPlaylist>> Function(List<String> roots);

final playlistDiscoveryProvider = Provider<PlaylistDiscovery>(
  (ref) => discoverPlaylists,
);
