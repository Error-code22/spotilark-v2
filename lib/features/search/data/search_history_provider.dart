/// Search history — recent queries the user has searched for.
///
/// Stored as a JSON list under `search.history` in the `app_settings`
/// key-value table. Local only, no server, no schema change. Newest first,
/// capped at [_maxSearchHistory] entries.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_settings_store.dart';
import '../../../core/db/database_provider.dart';

/// Key in the `app_settings` key-value table.
const _searchHistoryKey = 'search.history';

/// Maximum number of recent searches to keep.
const _maxSearchHistory = 50;

/// Recent search queries, newest first.
final searchHistoryProvider =
    NotifierProvider<SearchHistoryNotifier, List<String>>(
  SearchHistoryNotifier.new,
);

class SearchHistoryNotifier extends Notifier<List<String>> {
  AppSettingsStore get _store =>
      AppSettingsStore(ref.read(databaseProvider));

  late final Future<void> _ready;

  /// Completes once the initial restore from `app_settings` has finished.
  /// Callers can await this before asserting on restored state.
  Future<void> get loaded => _ready;

  @override
  List<String> build() {
    _ready = _restore();
    return const <String>[];
  }

  Future<void> _restore() async {
    try {
      final raw = await _store.get(_searchHistoryKey);
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw) as List<dynamic>;
      final list = <String>[];
      for (final item in decoded) {
        if (item is String && item.trim().isNotEmpty) {
          list.add(item.trim());
        }
      }
      state = list;
    } catch (_) {
      state = const <String>[];
    }
  }

  /// Waits for the initial restore before mutating, so an early `add` can't
  /// clobber a just-loaded list.
  Future<void> _ensureRestored() async => await _ready;

  Future<void> _persist() async {
    await _store.set(_searchHistoryKey, jsonEncode(state));
  }

  /// Record that the user searched for [query].
  Future<void> add(String query) async {
    await _ensureRestored();
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    final next = <String>[
      trimmed,
      ...state.where((q) => q != trimmed),
    ];
    if (next.length > _maxSearchHistory) {
      next.length = _maxSearchHistory;
    }
    state = next;
    await _persist();
  }

  /// Remove [query] from history.
  Future<void> remove(String query) async {
    await _ensureRestored();
    state = state.where((q) => q != query).toList(growable: false);
    await _persist();
  }

  /// Clear all history.
  Future<void> clear() async {
    await _ensureRestored();
    state = const <String>[];
    await _store.delete(_searchHistoryKey);
  }
}
