/// Where a playback session came from, as stored with each play in history.
///
/// History rows answer "what did I listen to" (the track), and the context
/// answers "where was I listening from": a playlist, an album, the songs tab,
/// a search. One nullable context is enough — a queue has one origin — and it
/// travels through [PlayContextHolder] because the audio service callback only
/// receives a track id, not the screen that started it.
library;

import '../../../core/db/app_database.dart';

/// One playback origin. All fields are plain strings so the row can be written
/// to SQLite without another table.
class PlayContext {
  const PlayContext({
    required this.kind,
    this.id = '',
    this.title = '',
    this.thumb = '',
  });

  /// Origin kind: `playlist`, `album`, `artist`, `folder`, `songs`, `search`,
  /// `history`, `smart`, `stats`. Free-form so an old build can add one
  /// without a migration.
  final String kind;

  /// Identifier inside [kind]: playlist id, album/artist name, folder path,
  /// search query.
  final String id;

  /// Human-readable origin for the Stats page.
  final String title;

  /// Artwork for the origin (playlist cover path or album art URL), if any.
  final String thumb;

  @override
  String toString() => 'PlayContext($kind, $id, $title, $thumb)';
}

/// Process-wide holder for the context of the play in progress.
///
/// The UI sets it immediately before replacing the queue; the audio handler's
/// `onTrackStarted` callback reads it when the first item actually starts.
/// Auto-advance inside the same queue keeps the value — correct, because the
/// whole queue shares one origin — and every explicit play overwrites it (or
/// clears it when played from a place with no context, e.g. the action sheet).
class PlayContextHolder {
  PlayContextHolder._();

  static PlayContext? _current;

  /// The origin of the most recent explicit play, or null when unknown.
  static PlayContext? get current => _current;

  /// Sets (or clears) the origin. Called from the play entry points only.
  static void set(PlayContext? context) => _current = context;

  /// Clears the holder. For tests.
  static void reset() => _current = null;
}

/// Writes one play row, carrying the current [PlayContextHolder] origin.
///
/// This is the callback `main()` hands to the audio service: the handler only
/// passes a track id, so the screen-provided origin is read here. Kept out of
/// `main.dart` so the attribution logic is directly testable.
Future<void> recordPlayWithContext(AppDatabase db, int trackId) {
  final context = PlayContextHolder.current;
  return db.recordPlay(
    trackId,
    ctxKind: context?.kind ?? '',
    ctxId: context?.id ?? '',
    ctxTitle: context?.title ?? '',
    ctxThumb: context?.thumb ?? '',
  );
}
