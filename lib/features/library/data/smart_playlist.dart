/// Smart playlist definition — a rule-based playlist that auto-populates
/// from the live library.
///
/// Rules are ANDed together: every rule must match for a track to appear.
/// Each rule compares one track field against one value with one operator.
///
/// Stored as JSON under `settings.smartPlaylist.<id>` — one JSON string per
/// playlist, keyed by id. The provider watches `tracksProvider` so results
/// refresh whenever the library changes (new scan, deleted track, play count
/// bump).
library;

import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/database_provider.dart';


/// One comparison rule: [field] [op] [value].
///
/// `field` names match [Tracks] columns: title, artist, album, albumArtist,
/// durationMs, playCount, isFavorite (0/1), isVideo (0/1), trackNumber, year,
/// genre.
///
/// `op` is one of: equals, notEquals, contains, notContains, startsWith,
/// greaterThan, lessThan, greaterThanOrEqual, lessThanOrEqual, isTrue,
/// isFalse.
///
/// `value` is always stored as a string and compared against the track field
/// as a string — except for numeric fields (durationMs, playCount,
/// trackNumber, year) which are compared numerically, and boolean fields
/// (isFavorite, isVideo) which are compared as "0"/"1".
class SmartPlaylistRule {
  const SmartPlaylistRule({
    required this.field,
    required this.op,
    required this.value,
  });

  final String field;
  final String op;
  final String value;

  Map<String, dynamic> toJson() => {
    'field': field,
    'op': op,
    'value': value,
  };

  factory SmartPlaylistRule.fromJson(Map<String, dynamic> json) =>
      SmartPlaylistRule(
        field: json['field'] as String,
        op: json['op'] as String,
        value: json['value'] as String,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SmartPlaylistRule &&
          runtimeType == other.runtimeType &&
          field == other.field &&
          op == other.op &&
          value == other.value;

  @override
  int get hashCode => Object.hash(field, op, value);
}

/// One smart playlist: a name plus [rules]. Evaluated against the live
/// library — results refresh automatically when tracks change.
class SmartPlaylist {
  const SmartPlaylist({
    required this.id,
    required this.name,
    required this.rules,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  final String id;
  final String name;
  final List<SmartPlaylistRule> rules;
  final int createdAtMs;
  final int updatedAtMs;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'rules': rules.map((r) => r.toJson()).toList(),
    'createdAtMs': createdAtMs,
    'updatedAtMs': updatedAtMs,
  };

  factory SmartPlaylist.fromJson(Map<String, dynamic> json) =>
      SmartPlaylist(
        id: json['id'] as String,
        name: json['name'] as String,
        rules: (json['rules'] as List)
            .map((r) => SmartPlaylistRule.fromJson(r as Map<String, dynamic>))
            .toList(),
        createdAtMs: json['createdAtMs'] as int,
        updatedAtMs: json['updatedAtMs'] as int,
      );

  SmartPlaylist copyWith({
    String? id,
    String? name,
    List<SmartPlaylistRule>? rules,
    int? createdAtMs,
    int? updatedAtMs,
  }) {
    return SmartPlaylist(
      id: id ?? this.id,
      name: name ?? this.name,
      rules: rules ?? this.rules,
      createdAtMs: createdAtMs ?? this.createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SmartPlaylist &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          rules.length == other.rules.length &&
          rules.asMap().entries.every((e) =>
              other.rules.length > e.key && other.rules[e.key] == e.value);

  @override
  int get hashCode => Object.hash(id, name, rules);
}

/// Evaluates [SmartPlaylistRule]s against a [Track].
///
/// Returns true when [track] matches every rule in [rules] (AND logic).
bool trackMatchesRules(Track track, List<SmartPlaylistRule> rules) {
  for (final rule in rules) {
    if (!_ruleMatches(track, rule)) return false;
  }
  return true;
}

bool _ruleMatches(Track track, SmartPlaylistRule rule) {
  final field = rule.field;
  final op = rule.op;
  final value = rule.value;

  // Numeric fields are compared numerically.
  if (_numericFields.contains(field)) {
    final trackNum = _numField(track, field);
    final ruleNum = int.tryParse(value);
    if (trackNum == null || ruleNum == null) return false;
    return _numCompare(trackNum, ruleNum, op);
  }

  // Boolean fields are compared as "0"/"1".
  if (_boolFields.contains(field)) {
    final trackVal = _boolField(track, field) ? '1' : '0';
    return _strCompare(trackVal, value, op);
  }

  // Text fields are compared as strings.
  final trackVal = _textField(track, field);
  if (trackVal == null) return false;
  return _strCompare(trackVal, value, op);
}

final Set<String> _numericFields = {
  'durationMs',
  'playCount',
  'trackNumber',
  'year',
};

final Set<String> _boolFields = {
  'isFavorite',
  'isVideo',
  'isDeleted',
  'isUserHidden',
};

int? _numField(Track t, String field) {
  switch (field) {
    case 'durationMs': return t.durationMs;
    case 'playCount': return t.playCount;
    case 'trackNumber': return t.trackNumber;
    case 'year': return t.year;
    default: return null;
  }
}

String? _textField(Track t, String field) {
  switch (field) {
    case 'title': return t.title;
    case 'artist': return t.artist;
    case 'album': return t.album;
    case 'albumArtist': return t.albumArtist;
    case 'genre': return t.genre;
    case 'folderPath': return t.folderPath;
    case 'fileName': return t.fileName;
    case 'mimeType': return t.mimeType;
    default: return null;
  }
}

bool _boolField(Track t, String field) {
  switch (field) {
    case 'isFavorite': return t.isFavorite;
    case 'isVideo': return t.isVideo;
    case 'isDeleted': return t.isDeleted;
    case 'isUserHidden': return t.isUserHidden;
    default: return false;
  }
}

bool _numCompare(int a, int b, String op) {
  switch (op) {
    case 'equals': return a == b;
    case 'notEquals': return a != b;
    case 'greaterThan': return a > b;
    case 'lessThan': return a < b;
    case 'greaterThanOrEqual': return a >= b;
    case 'lessThanOrEqual': return a <= b;
    default: return false;
  }
}

bool _strCompare(String a, String b, String op) {
  final aLower = a.toLowerCase();
  final bLower = b.toLowerCase();
  switch (op) {
    case 'equals': return aLower == bLower;
    case 'notEquals': return aLower != bLower;
    case 'contains': return aLower.contains(bLower);
    case 'notContains': return !aLower.contains(bLower);
    case 'startsWith': return aLower.startsWith(bLower);
    case 'isTrue': return aLower == '1';
    case 'isFalse': return aLower == '0';
    default: return false;
  }
}

/// Reads all smart playlists from app_settings. One JSON string per playlist,
/// keyed by id.
Future<List<SmartPlaylist>> _readAllPlaylists(AppDatabase db) async {
  // Read all app_settings entries whose key starts with settings.smartPlaylist.
  // Drift doesn't support prefix queries, so we read all settings and filter.
  // app_settings is small (dozens of rows), so this is cheap.
  final rows = await db.customSelect(
    'SELECT key, value FROM app_settings WHERE key LIKE ?',
    variables: [
      Variable.withString('settings.smartPlaylist.%'),
    ],
    readsFrom: {db.appSettings},
  ).get();

  final playlists = <SmartPlaylist>[];
  for (final row in rows) {
    final key = row.read<String>('key');
    final json = row.read<String>('value');
    // Only our keys match: settings.smartPlaylist.<id>
    final suffix = key.substring('settings.smartPlaylist.'.length);
    if (suffix.isEmpty) continue;
    try {
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      final playlist = SmartPlaylist.fromJson(decoded);
      // Sanity check: the stored id must match the key suffix.
      if (playlist.id == suffix) playlists.add(playlist);
    } catch (_) {
      // Corrupt entry — skip.
    }
  }
  return playlists..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
}

/// Writes one smart playlist, creating or updating.
Future<void> _writePlaylist(AppDatabase db, SmartPlaylist playlist) async {
  await db.customUpdate(
    '''
    INSERT INTO app_settings (key, value) VALUES (?, ?)
    ON CONFLICT(key) DO UPDATE SET value = excluded.value
    ''',
    variables: [
      Variable.withString('settings.smartPlaylist.${playlist.id}'),
      Variable.withString(jsonEncode(playlist.toJson())),
    ],
    updates: {db.appSettings},
  );
}

/// Deletes one smart playlist by id.
Future<void> _deletePlaylist(AppDatabase db, String id) async {
  await db.customUpdate(
    'DELETE FROM app_settings WHERE key = ?',
    variables: [
      Variable.withString('settings.smartPlaylist.$id'),
    ],
  );
}

/// Creates a new smart playlist with a fresh id. Returns the new playlist.
SmartPlaylist createSmartPlaylist(AppDatabase db, String name) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final id = 'smart_$now';
  return SmartPlaylist(
    id: id,
    name: name,
    rules: const [],
    createdAtMs: now,
    updatedAtMs: now,
  );
}

/// Adds a rule to [playlist]. Returns the updated playlist.
SmartPlaylist addRule(SmartPlaylist playlist, SmartPlaylistRule rule) {
  return playlist.copyWith(
    rules: [...playlist.rules, rule],
    updatedAtMs: DateTime.now().millisecondsSinceEpoch,
  );
}

/// Removes the rule at [index]. Returns the updated playlist.
SmartPlaylist removeRule(SmartPlaylist playlist, int index) {
  final rules = List<SmartPlaylistRule>.from(playlist.rules)..removeAt(index);
  return playlist.copyWith(
    rules: rules,
    updatedAtMs: DateTime.now().millisecondsSinceEpoch,
  );
}

/// Reorders rules. Returns the updated playlist.
SmartPlaylist reorderRules(SmartPlaylist playlist, int oldIndex, int newIndex) {
  final rules = List<SmartPlaylistRule>.from(playlist.rules);
  final item = rules.removeAt(oldIndex);
  rules.insert(newIndex, item);
  return playlist.copyWith(
    rules: rules,
    updatedAtMs: DateTime.now().millisecondsSinceEpoch,
  );
}

/// Renames the playlist. Returns the updated playlist.
SmartPlaylist renamePlaylist(SmartPlaylist playlist, String name) {
  return playlist.copyWith(
    name: name.trim(),
    updatedAtMs: DateTime.now().millisecondsSinceEpoch,
  );
}

/// Evaluates [playlist] against [tracks] and returns the matching tracks.
List<Track> evaluateSmartPlaylist(SmartPlaylist playlist, List<Track> tracks) {
  return tracks
      .where((t) => trackMatchesRules(t, playlist.rules))
      .toList(growable: false);
}

/// Manages smart playlist CRUD operations. Listens to [smartPlaylistsProvider]
/// so CRUD operations ripple through to all consumers.
class SmartPlaylistController extends Notifier<List<SmartPlaylist>> {
  bool _restored = false;
  final _restoreCompleter = Completer<void>();

  @override
  List<SmartPlaylist> build() {
    _restore();
    return const [];
  }

  /// Completes when the initial restore has finished.
  Future<void> get restored => _restoreCompleter.future;

  Future<void> _restore() async {
    final db = ref.read(databaseProvider);
    final playlists = await _readAllPlaylists(db);
    if (ref.mounted && !_restored) {
      _restored = true;
      state = playlists;
    }
    if (!_restoreCompleter.isCompleted) {
      _restoreCompleter.complete();
    }
  }

  /// Creates a new playlist with [name] and persists it.
  Future<void> create(String name) async {
    final db = ref.read(databaseProvider);
    final playlist = createSmartPlaylist(db, name);
    await _writePlaylist(db, playlist);
    state = [...state, playlist];
  }

  /// Renames [playlist] and persists.
  Future<void> rename(SmartPlaylist playlist, String name) async {
    final updated = playlist.copyWith(
      name: name.trim(),
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final db = ref.read(databaseProvider);
    await _writePlaylist(db, updated);
    state = state.map((p) => p.id == updated.id ? updated : p).toList();
  }

  /// Adds [rule] to [playlist] and persists.
  Future<void> addRule(SmartPlaylist playlist, SmartPlaylistRule rule) async {
    final updated = playlist.copyWith(
      rules: [...playlist.rules, rule],
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final db = ref.read(databaseProvider);
    await _writePlaylist(db, updated);
    state = state.map((p) => p.id == updated.id ? updated : p).toList();
  }

  /// Removes the rule at [index] from [playlist] and persists.
  Future<void> removeRule(SmartPlaylist playlist, int index) async {
    final rules = List<SmartPlaylistRule>.from(playlist.rules)..removeAt(index);
    final updated = playlist.copyWith(
      rules: rules,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final db = ref.read(databaseProvider);
    await _writePlaylist(db, updated);
    state = state.map((p) => p.id == updated.id ? updated : p).toList();
  }

  /// Reorders rules in [playlist] and persists.
  Future<void> reorderRules(
    SmartPlaylist playlist,
    int oldIndex,
    int newIndex,
  ) async {
    final rules = List<SmartPlaylistRule>.from(playlist.rules);
    final item = rules.removeAt(oldIndex);
    rules.insert(newIndex, item);
    final updated = playlist.copyWith(
      rules: rules,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final db = ref.read(databaseProvider);
    await _writePlaylist(db, updated);
    state = state.map((p) => p.id == updated.id ? updated : p).toList();
  }

  /// Deletes [playlist] and persists.
  Future<void> delete(SmartPlaylist playlist) async {
    final db = ref.read(databaseProvider);
    await _deletePlaylist(db, playlist.id);
    state = state.where((p) => p.id != playlist.id).toList();
  }

  /// Creates a new playlist with [name] and [rules] and persists it.
  Future<void> createPlaylist(String name, List<SmartPlaylistRule> rules) async {
    final db = ref.read(databaseProvider);
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = 'smart_$now';
    final playlist = SmartPlaylist(
      id: id,
      name: name,
      rules: rules,
      createdAtMs: now,
      updatedAtMs: now,
    );
    await _writePlaylist(db, playlist);
    state = [...state, playlist];
  }

  /// Updates [playlist] with new [name] and [rules] and persists.
  Future<void> updatePlaylist(
    SmartPlaylist playlist,
    String name,
    List<SmartPlaylistRule> rules,
  ) async {
    final updated = playlist.copyWith(
      name: name,
      rules: rules,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    final db = ref.read(databaseProvider);
    await _writePlaylist(db, updated);
    state = state.map((p) => p.id == updated.id ? updated : p).toList();
  }
}

/// Provider for the SmartPlaylistController. Use
/// `ref.watch(smartPlaylistControllerProvider.notifier)` to mutate.
final smartPlaylistControllerProvider =
    NotifierProvider<SmartPlaylistController, List<SmartPlaylist>>(
  SmartPlaylistController.new,
);

