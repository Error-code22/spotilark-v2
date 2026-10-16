import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/db/app_database.dart';
import '../../../../core/db/database_provider.dart';
import 'library_repository.dart';
import 'media_store_channel.dart';

/// The one place the platform channel is constructed.
final mediaStoreChannelProvider = Provider<MediaStoreChannel>((ref) {
  return MediaStoreChannel();
});

/// Repository = DB + channel, both injected from providers so tests can
/// override either one.
final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  return LibraryRepository(
    ref.watch(databaseProvider),
    ref.watch(mediaStoreChannelProvider),
  );
});

/// What the library screen is currently doing — scan in progress, needs
/// permission, etc. Kept separate from the track stream so a scan never
/// blanks the list the user is already reading.
enum LibraryStatus { idle, scanning, permissionDenied, empty, error }

class LibraryController extends Notifier<LibraryStatus> {
  @override
  LibraryStatus build() => LibraryStatus.idle;

  /// Kicks off a rescan. Never throws — failures land in [state] so the UI
  /// can show a retry instead of a red screen.
  Future<void> rescan() async {
    if (state == LibraryStatus.scanning) return; // one scan at a time
    state = LibraryStatus.scanning;

    final repo = ref.read(libraryRepositoryProvider);
    try {
      final outcome = await repo.rescan();
      state = switch (outcome) {
        ScanOutcome.success => LibraryStatus.idle,
        ScanOutcome.empty => LibraryStatus.empty,
        ScanOutcome.permissionDenied => LibraryStatus.permissionDenied,
        ScanOutcome.error => LibraryStatus.error,
      };
    } catch (_) {
      state = LibraryStatus.error;
    }
  }
}

final libraryControllerProvider =
    NotifierProvider<LibraryController, LibraryStatus>(LibraryController.new);

/// Live library feed. Emits after every rescan because the underlying drift
/// table changes — the screen just rebuilds from this, no manual refresh.
final tracksProvider = StreamProvider<List<Track>>((ref) {
  return ref.watch(libraryRepositoryProvider).watchTracks();
});
