/// Sort keys for the library lists (M4).
///
/// Lives in `core/db` (not the library feature) because the drift layer needs
/// it to build ORDER BY clauses, and `core` must never import `features`.
/// Ids in comments mirror Lark's `SortBottomSheetFragment` sort ids
/// (Screen-Spec §3.7) for traceability.
enum LibrarySort {
  /// id 1
  aToZ,

  /// id 3
  newest,

  /// id 8
  mostPlayed,

  /// id 5 — songs only
  artist,

  /// id 9 — folders / artists / albums
  mostCount,

  /// id 2 — songs / videos
  longestDuration,
}

extension LibrarySortLabel on LibrarySort {
  /// Sheet label, exactly Lark's string values.
  String get label => switch (this) {
        LibrarySort.aToZ => 'A to Z',
        LibrarySort.newest => 'Newest',
        LibrarySort.mostPlayed => 'Most played',
        LibrarySort.artist => 'Artist',
        LibrarySort.mostCount => 'Most count',
        LibrarySort.longestDuration => 'Longest duration',
      };
}

/// Row density — Lark's "view style" (small / medium / big), a SEPARATE
/// switch from sort (tabs_settings_behaviour §3.2).
enum ListDensity {
  small,
  medium,
  big;

  String get label => switch (this) {
        ListDensity.small => 'Small',
        ListDensity.medium => 'Medium',
        ListDensity.big => 'Big',
      };

  /// Song-row art size in logical pixels (Lark's *_small / *_medium rows).
  double get artSize => switch (this) {
        ListDensity.small => 40,
        ListDensity.medium => 48,
        ListDensity.big => 56,
      };

  /// Columns for the Videos grid (3 / 2 / 1 — big becomes a wide list row).
  int get videoColumns => switch (this) {
        ListDensity.small => 3,
        ListDensity.medium => 2,
        ListDensity.big => 1,
      };
}

/// Cover-art shape for list rows (the sort sheet's "Cover shape" switch).
///
/// Deliberately Flutter-free (this file backs drift ORDER BY clauses): the
/// radius is a ratio and the widgets turn it into a `BorderRadius`. Lark's
/// default is the circle; the squircle is the rounded-square alternative.
enum CoverShape {
  circle,
  squircle;

  String get label => switch (this) {
        CoverShape.circle => 'Circle',
        CoverShape.squircle => 'Squircle',
      };

  /// Corner radius as a fraction of the square's side (0.5 = a circle).
  double get cornerRatio => switch (this) {
        CoverShape.circle => 0.5,
        CoverShape.squircle => 0.28,
      };
}
