import 'package:flutter/material.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

/// A–Z sections (Lark's `IndexRecyclerView` / `RecyclerViewScrollBar`,
/// Screen-Spec L1660): letter headers + a fast-scroll rail with a bubble.
///
/// Grouping is client-side on the already-sorted stream. Only callers whose
/// sort key IS the label (A to Z) may use this — grouping a "Most played"
/// list by title letter would produce sections that lie about the order.

/// One letter group, items in the incoming order.
class AlphaSection<T> {
  const AlphaSection({required this.letter, required this.items});

  final String letter;
  final List<T> items;
}

final _letterPattern = RegExp('[A-Z]');

/// Groups [items] by the first letter of [label]. Non-Latin / digit / symbol
/// starts land under `#`, which sorts AFTER Z (standard contacts behaviour).
List<AlphaSection<T>> groupByLetter<T>(
  List<T> items,
  String Function(T) label,
) {
  final buckets = <String, List<T>>{};
  for (final item in items) {
    final text = label(item).trim();
    final first = text.isEmpty ? '#' : text.substring(0, 1).toUpperCase();
    final letter = _letterPattern.hasMatch(first) ? first : '#';
    buckets.putIfAbsent(letter, () => <T>[]).add(item);
  }
  final letters = buckets.keys.toList()
    ..sort((a, b) {
      if (a == '#') return 1;
      if (b == '#') return -1;
      return a.compareTo(b);
    });
  return [
    for (final letter in letters)
      AlphaSection(letter: letter, items: buckets[letter]!),
  ];
}

/// A vertical list with letter headers and a draggable A–Z rail on the right.
///
/// Built on `scrollable_positioned_list` because the rail must jump to
/// sections that are far outside the viewport — a keyed `ListView` can't do
/// that for lazy rows, and estimating offsets breaks with variable row
/// heights (density + text scale).
class AlphabetList<T> extends StatefulWidget {
  const AlphabetList({
    super.key,
    required this.items,
    required this.labelOf,
    required this.rowBuilder,
    this.padding = EdgeInsets.zero,
    this.headerBuilder,
    this.physics = const AlwaysScrollableScrollPhysics(),
  });

  final List<T> items;
  final String Function(T item) labelOf;
  final Widget Function(BuildContext context, T item) rowBuilder;
  final EdgeInsets padding;
  final Widget Function(BuildContext context, String letter)? headerBuilder;
  final ScrollPhysics? physics;

  @override
  State<AlphabetList<T>> createState() => _AlphabetListState<T>();
}

class _AlphabetListState<T> extends State<AlphabetList<T>> {
  final ItemScrollController _scroll = ItemScrollController();

  late List<AlphaSection<T>> _sections;
  late List<String> _letters;
  late List<_Entry<T>> _entries;
  late Map<String, int> _flatIndex;
  String? _bubble;

  @override
  void initState() {
    super.initState();
    _rebuildIndex();
  }

  @override
  void didUpdateWidget(covariant AlphabetList<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The drift stream hands over a NEW list after every change; an identity
    // check keeps unrelated rebuilds (theme, selection ticks) cheap.
    if (!identical(oldWidget.items, widget.items)) _rebuildIndex();
  }

  void _rebuildIndex() {
    _sections = groupByLetter(widget.items, widget.labelOf);
    _letters = [for (final section in _sections) section.letter];
    _entries = [];
    _flatIndex = {};
    for (final section in _sections) {
      _flatIndex[section.letter] = _entries.length;
      _entries.add(_Entry<T>.header(section.letter));
      for (final item in section.items) {
        _entries.add(_Entry<T>.item(item));
      }
    }
  }

  void _jumpTo(String letter, {required bool animate}) {
    final index = _flatIndex[letter];
    if (index == null || !_scroll.isAttached) return;
    _scroll.scrollTo(
      index: index,
      duration: animate ? const Duration(milliseconds: 180) : Duration.zero,
      curve: Curves.easeOutCubic,
    );
  }

  void _touch(Offset local, double height, {required bool animate}) {
    if (_letters.isEmpty) return;
    final ratio = (local.dy / height).clamp(0.0, 0.999);
    final letter = _letters[(ratio * _letters.length).floor()];
    if (_bubble != letter) setState(() => _bubble = letter);
    _jumpTo(letter, animate: animate);
  }

  void _endTouch() {
    if (_bubble != null) setState(() => _bubble = null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final list = ScrollablePositionedList.builder(
      itemCount: _entries.length,
      itemScrollController: _scroll,
      physics: widget.physics,
      padding: widget.padding,
      itemBuilder: (context, index) {
        final entry = _entries[index];
        if (entry.letter != null) {
          return widget.headerBuilder?.call(context, entry.letter!) ??
              _defaultHeader(context, entry.letter!);
        }
        return widget.rowBuilder(context, entry.item as T);
      },
    );

    if (_letters.isEmpty) return list;

    return Stack(
      children: [
        list,
        Positioned(
          right: 0,
          top: 8,
          bottom: 8,
          width: 28,
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Drag = continuous scrub, tap = one jump. Both always end the
              // bubble on release, so no timers leak into widget tests.
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _touch(
                  d.localPosition,
                  constraints.maxHeight,
                  animate: true,
                ),
                onTapUp: (_) => _endTouch(),
                onTapCancel: _endTouch,
                onVerticalDragStart: (d) => _touch(
                  d.localPosition,
                  constraints.maxHeight,
                  animate: false,
                ),
                onVerticalDragUpdate: (d) => _touch(
                  d.localPosition,
                  constraints.maxHeight,
                  animate: false,
                ),
                onVerticalDragEnd: (_) => _endTouch(),
                onVerticalDragCancel: _endTouch,
                child: Column(
                  children: [
                    for (final letter in _letters)
                      Expanded(
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              letter,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: theme.hintColor,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        if (_bubble != null)
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.inverseSurface.withValues(
                      alpha: 0.92,
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    _bubble!,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: theme.colorScheme.onInverseSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _defaultHeader(BuildContext context, String letter) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
      child: Text(
        letter,
        style: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.hintColor,
        ),
      ),
    );
  }
}

/// Either a letter header or a row — flattened so the scroll controller can
/// jump directly to a section's first entry.
class _Entry<T> {
  _Entry.header(String this.letter) : item = null;
  _Entry.item(T this.item) : letter = null;

  final String? letter;
  final T? item;
}
