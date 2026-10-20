import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Multi-select state (Lark §17.3), shared by the head toolbar in
/// `MainScreen` and the list that owns the rows (`SongsTab`).
///
/// An EMPTY set means selection mode is off. Long-press starts it with one
/// id; deselecting the last row exits it. That mirrors Lark's flow — the
/// "N selected" toolbar only exists while something is selected — and keeps
/// the UI free of a second `active` flag that could desync.
class SelectionController extends Notifier<Set<int>> {
  @override
  Set<int> build() => const <int>{};

  void start(int id) => state = {id};

  void toggle(int id) {
    final next = {...state};
    if (!next.remove(id)) next.add(id);
    state = next;
  }

  /// Select-all from the head toolbar. The caller supplies the visible list,
  /// so hidden/deleted rows can never be selected.
  void replaceAll(Iterable<int> ids) => state = ids.toSet();

  void clear() => state = const <int>{};
}

final selectionProvider = NotifierProvider<SelectionController, Set<int>>(
  SelectionController.new,
);
