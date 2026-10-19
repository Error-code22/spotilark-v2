import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../data/library_providers.dart';
import 'sort_sheet.dart';
import 'tabs/albums_tab.dart';
import 'tabs/artists_tab.dart';
import 'tabs/folders_tab.dart';
import 'tabs/playlists_tab.dart';
import 'tabs/songs_tab.dart';
import 'tabs/videos_tab.dart';
import 'widgets/playlist_dialogs.dart';

/// The six-tab host (Lark's `MainFragment` + `MainHeadView`).
///
/// Lark structure, 1:1 (Screen-Spec §2.4/§2.5/§3.7):
///   head (logo · sort · search · settings)
///   scrollable chip strip — NO bottom nav anywhere; the minibar owns the
///   bottom edge
///   pager: Video · Music · Playlists · Folder · Artists · Albums
///
/// Back behaviour (tabs_settings_behaviour Q5): back at any non-Music tab
/// returns to Music first. This PopScope is INSIDE a route (unlike the
/// player shell, which sits above the Navigator) — ModalRoute.of is non-null
/// here, so the scope actually registers.
class MainScreen extends ConsumerStatefulWidget {
  const MainScreen({super.key});

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen> {
  /// Lark's order; Music (index 1) is the default tab.
  static const _tabs = LibraryTab.values;

  late final PageController _pager = PageController(initialPage: _musicIndex);
  int _index = _musicIndex;

  static final int _musicIndex = LibraryTab.values.indexOf(LibraryTab.music);

  @override
  void initState() {
    super.initState();
    // Kick off the first scan after the first frame, so we don't request
    // permission during build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(libraryControllerProvider.notifier).rescan();
    });
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  void _select(int index) {
    setState(() => _index = index);
    _pager.animateToPage(
      index,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _index == _musicIndex,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _select(_musicIndex);
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _MainHeadView(
                onSort: () => showSortSheet(context, _tabs[_index]),
                // Lark's playlists tab adds a `+` to the shared head
                // (Screen-Spec §3.3) → the §17.2 create dialog.
                onAdd: _tabs[_index] == LibraryTab.playlists
                    ? () => showCreatePlaylistDialog(context)
                    : null,
              ),
              _TabStrip(selected: _index, onSelect: _select, tabs: _tabs),
              Expanded(
                child: PageView(
                  controller: _pager,
                  physics: const NeverScrollableScrollPhysics(),
                  onPageChanged: (i) => setState(() => _index = i),
                  children: const [
                    VideosTab(),
                    SongsTab(),
                    PlaylistsTab(),
                    FoldersTab(),
                    ArtistsTab(),
                    AlbumsTab(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `main_head.xml`: logo + wordmark on the left, sort/search/settings on the
/// right. (The feedback badge of Lark's head has no v1 equivalent.)
/// [onAdd] is the Playlists-tab `+` (Lark shows it only there).
class _MainHeadView extends StatelessWidget {
  const _MainHeadView({required this.onSort, this.onAdd});

  final VoidCallback onSort;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 4),
      child: Row(
        children: [
          Icon(Icons.library_music, color: accent, size: 28),
          const SizedBox(width: 8),
          // Flexible: the wordmark must yield before the action buttons do —
          // at ~393dp (a real phone) with the Playlists `+` the head Row
          // overflowed by 46px in tests (Ahem renders 9 glyphs × titleLarge).
          Flexible(
            child: Text(
              'Spotilark',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort),
            onPressed: onSort,
          ),
          if (onAdd != null)
            IconButton(
              tooltip: 'New playlist',
              icon: const Icon(Icons.add),
              onPressed: onAdd,
            ),
          IconButton(
            tooltip: 'Search',
            icon: const Icon(Icons.search),
            // Local search lands with the M8 polish pass.
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                behavior: SnackBarBehavior.floating,
                backgroundColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHigh,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(1000),
                ),
                content: const Center(child: Text('Search arrives in M8')),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.go('/settings'),
          ),
        ],
      ),
    );
  }
}

/// Scrollable chip strip (Lark TabLayout `tabMode=0`, custom chips
/// `o.fk6`): selected = accent fill, unselected = surface. Video is the
/// only chip with an icon (CONFIRMED).
class _TabStrip extends StatelessWidget {
  const _TabStrip({
    required this.selected,
    required this.onSelect,
    required this.tabs,
  });

  final int selected;
  final ValueChanged<int> onSelect;
  final List<LibraryTab> tabs;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        itemCount: tabs.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final isSelected = i == selected;
          final label = switch (tabs[i]) {
            LibraryTab.video => 'Video',
            LibraryTab.music => 'Music',
            LibraryTab.playlists => 'Playlists',
            LibraryTab.folder => 'Folder',
            LibraryTab.artists => 'Artists',
            LibraryTab.albums => 'Albums',
          };

          return GestureDetector(
            onTap: () => onSelect(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: isSelected
                    ? accent
                    : Theme.of(context).colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (tabs[i] == LibraryTab.video) ...[
                    Icon(
                      Icons.videocam,
                      size: 16,
                      // Black on yellow in both themes (the accent is the
                      // same brand yellow); white text would be unreadable —
                      // documented deviation from Lark's chip colours.
                      color: isSelected
                          ? Colors.black
                          : Theme.of(
                              context,
                            ).colorScheme.onSurface.withValues(alpha: 0.6),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: isSelected
                          ? Colors.black
                          : isDark
                          ? Colors.white70
                          : Colors.black87,
                      fontWeight: isSelected
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
