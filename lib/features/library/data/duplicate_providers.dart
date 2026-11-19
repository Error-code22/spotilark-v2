/// Riverpod wiring for the duplicate finder.
///
/// The finder is a pure function over the library list, so there is no query
/// and no schema change to maintain: every library change re-derives the
/// groups, and hiding a copy makes its group disappear on the next frame.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'duplicate_finder.dart';
import 'library_providers.dart';

final duplicatesProvider = Provider<List<DuplicateGroup>>((ref) {
  final tracks = ref.watch(tracksProvider).value;
  if (tracks == null) return const [];
  return findDuplicates(tracks);
});
