import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/connect_providers.dart';
import '../domain/connect_protocol.dart';

/// State for the remote library browser.
class RemoteLibraryState {
  const RemoteLibraryState({
    this.items = const <ConnectLibraryItem>[],
    this.total = 0,
    this.nextCursor,
    this.loading = false,
    this.loadingMore = false,
    this.error,
    this.query = '',
  });

  final List<ConnectLibraryItem> items;
  final int total;
  final String? nextCursor;
  final bool loading;
  final bool loadingMore;
  final String? error;
  final String query;

  bool get hasItems => items.isNotEmpty;
  bool get hasMore => nextCursor != null;
  bool get isLoading => loading || loadingMore;

  RemoteLibraryState copyWith({
    List<ConnectLibraryItem>? items,
    int? total,
    String? nextCursor,
    bool clearNextCursor = false,
    bool? loading,
    bool? loadingMore,
    String? error,
    bool clearError = false,
    String? query,
  }) {
    return RemoteLibraryState(
      items: items ?? this.items,
      total: total ?? this.total,
      nextCursor: clearNextCursor ? null : nextCursor ?? this.nextCursor,
      loading: loading ?? this.loading,
      loadingMore: loadingMore ?? this.loadingMore,
      error: clearError ? null : error ?? this.error,
      query: query ?? this.query,
    );
  }
}

/// Notifier for browsing a paired host's library.
class RemoteLibraryNotifier extends Notifier<RemoteLibraryState> {
  Timer? _debounceTimer;

  @override
  RemoteLibraryState build() {
    ref.onDispose(() => _debounceTimer?.cancel());
    return const RemoteLibraryState();
  }

  /// Loads the first page of the library (or a fresh search).
  Future<void> loadFirst() async {
    _debounceTimer?.cancel();
    _debounceTimer = null;

    state = state.copyWith(loading: true, clearError: true);

    try {
      final result = await ref
          .read(connectClientProvider.notifier)
          .fetchLibraryPage(cursor: null, query: state.query);
      if (!ref.mounted) return;
      state = state.copyWith(
        items: result.items,
        total: result.total,
        nextCursor: result.nextCursor,
        clearNextCursor: result.nextCursor == null,
        loading: false,
        loadingMore: false,
      );
    } on TimeoutException {
      if (!ref.mounted) return;
      state = state.copyWith(
        loading: false,
        loadingMore: false,
        error: 'The host took too long to answer.',
      );
    } on ConnectProtocolException catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        loading: false,
        loadingMore: false,
        error: _mapError(e.message),
      );
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        loading: false,
        loadingMore: false,
        error: 'Couldn\'t load the library.',
      );
    }
  }

  /// Loads the next page using the stored cursor.
  Future<void> loadMore() async {
    if (state.loadingMore || state.nextCursor == null) return;

    state = state.copyWith(loadingMore: true, clearError: true);

    try {
      final result = await ref
          .read(connectClientProvider.notifier)
          .fetchLibraryPage(cursor: state.nextCursor, query: state.query);
      if (!ref.mounted) return;
      state = state.copyWith(
        items: [...state.items, ...result.items],
        nextCursor: result.nextCursor,
        clearNextCursor: result.nextCursor == null,
        loadingMore: false,
      );
    } on TimeoutException {
      if (!ref.mounted) return;
      state = state.copyWith(
        loadingMore: false,
        error: 'The host took too long to answer.',
      );
    } on ConnectProtocolException catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(loadingMore: false, error: _mapError(e.message));
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        loadingMore: false,
        error: 'Couldn\'t load the library.',
      );
    }
  }

  /// Updates the search query. Debounced 300 ms; resets cursor on change.
  void setQuery(String query) {
    _debounceTimer?.cancel();
    final trimmed = query.trim();
    if (trimmed == state.query) return;
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (!ref.mounted) return;
      state = state.copyWith(query: trimmed);
      loadFirst();
    });
  }

  /// Retries the last failed operation.
  Future<void> retry() async {
    if (state.loading || state.loadingMore) return;
    if (state.nextCursor == null) {
      await loadFirst();
    } else {
      await loadMore();
    }
  }

  String _mapError(String message) {
    final lower = message.toLowerCase();
    if (lower.contains('connect to a pc first') ||
        lower.contains('no host paired') ||
        lower.contains('pair with your pc') ||
        lower.contains('pair a host')) {
      return 'Pair a device to browse its library.';
    }
    if (lower.contains('does not offer library browsing') ||
        lower.contains('does not offer stream resolution') ||
        lower.contains('capability')) {
      return 'Update Spotilark on the host to browse its library.';
    }
    if (lower.contains('relay') || lower.contains('internet')) {
      return 'Browsing only works on the same Wi-Fi.';
    }
    if (lower.contains('took too long') || lower.contains('timeout')) {
      return 'The host took too long to answer.';
    }
    if (lower.contains('connection') ||
        lower.contains('closed') ||
        lower.contains('lost')) {
      return 'Lost the connection.';
    }
    return 'Couldn\'t load the library.';
  }
}

final remoteLibraryProvider =
    NotifierProvider<RemoteLibraryNotifier, RemoteLibraryState>(
      RemoteLibraryNotifier.new,
    );
