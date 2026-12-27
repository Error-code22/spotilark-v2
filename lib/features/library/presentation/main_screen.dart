import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/lark_tokens.dart';
import '../../../core/db/app_database.dart';
import '../../../core/platform/desktop_layout.dart';
import '../../../core/ui/app_toast.dart';
import '../../onboarding/data/onboarding_providers.dart';
import '../../onboarding/presentation/onboarding_overlay.dart';
import '../../player/presentation/player_shell.dart';
import '../data/library_providers.dart';
import '../data/selection_providers.dart';
import '../../playback/data/playback_notice.dart';
import 'sort_sheet.dart';
import 'tabs/albums_tab.dart';
import 'tabs/artists_tab.dart';
import 'tabs/folders_tab.dart';
import 'tabs/playlists_tab.dart';
import 'tabs/songs_tab.dart';
import 'tabs/videos_tab.dart';
import 'widgets/desktop_sidebar.dart';
import 'widgets/playlist_import.dart';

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
    // Present playback skip notices as a top pill toast from this
    // always-mounted host. MainScreen stays alive when playlist detail is
    // pushed, so the toast shows over the current route. Each notice is
    // dismissed synchronously by id, so showing the same notice twice cannot
    // happen.
    ref.listen<PlaybackNotice?>(playbackNoticeProvider, (previous, next) {
      if (next == null) return;
      ref.read(toastProvider.notifier).show(next.message);
      ref.read(playbackNoticeProvider.notifier).dismiss(next.id);
    });

    // M8c: selection mode replaces the head and hides the tab strip (Lark's
    // §17.3 screen is modal). Back exits selection before anything else.
    final selection = ref.watch(selectionProvider);
    final selecting = selection.isNotEmpty;
    final onboardingSeen = ref.watch(onboardingSeenProvider);
    // Android predictive back asks THIS scope first (the shell's observer
    // never sees a press the root route already claimed). When the shell has
    // anything to close — full player or a sub-page — keep the press in
    // Flutter and hand it to the shell.
    final playerBack = PlayerShellBackScope.maybeOf(context);
    final canCollapsePlayer = playerBack?.canGoBack ?? false;

    return PopScope(
      canPop:
          onboardingSeen &&
          !selecting &&
          _index == _musicIndex &&
          !canCollapsePlayer,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (!onboardingSeen) return;
        if (playerBack != null && playerBack.onBack()) return;
        if (selecting) {
          ref.read(selectionProvider.notifier).clear();
        } else {
          _select(_musicIndex);
        }
      },
      child: Stack(
        children: [
          Scaffold(
            // The shell already injects the mini-bar clearance into the
            // route MediaQuery (scrollables read it for their bottom padding).
            // Letting SafeArea consume bottom padding here used to shrink the
            // body above the pill, exposing the scaffold background as a solid
            // strip behind it; keeping the body full-height lets list rows
            // show through behind the floating transparent pill.
            body: SafeArea(
              bottom: false,
              child: LayoutBuilder(
                builder: (context, _) {
                  // Desktop-only sidebar: platform gate matters because a
                  // phone in landscape can exceed 900dp in width and must
                  // keep the original layout.
                  final isDesktop = isDesktopLayout(context);
                  final content = Column(
                    children: [
                      if (selecting)
                        _SelectionHead(
                          count: selection.length,
                          onClose: () =>
                              ref.read(selectionProvider.notifier).clear(),
                          onSelectAll: () {
                            final tracks =
                                ref.read(sortedTracksProvider).value ??
                                const [];
                            final ids = <int>[];
                            for (final t in tracks.whereType<Track>()) {
                              ids.add(t.id);
                            }
                            ref
                                .read(selectionProvider.notifier)
                                .replaceAll(ids);
                          },
                        )
                      else
                        _MainHeadView(
                          onSort: () => showSortSheet(context, _tabs[_index]),
                          onSearch: () => context.push('/search'),
                          onConnect: () =>
                              context.pushNamed('settings-connect'),
                          // Desktop: the brand is above the sidebar, so the
                          // content header shows only the action pills.
                          showBrand: !isDesktop,
                          // Lark's playlists tab adds a `+` to the shared head
                          // (Screen-Spec §3.3) → New playlist / Import sheet.
                          onAdd: _tabs[_index] == LibraryTab.playlists
                              ? () => showPlaylistAddSheet(context)
                              : null,
                          // M12 — Memories tab accessible from any library tab.
                          onMemories: () => context.push('/memories'),
                        ),
                      // Desktop navigates from the sidebar, so the phone chip
                      // strip is mobile-only.
                      if (!selecting && !isDesktop)
                        _TabStrip(
                          selected: _index,
                          onSelect: _select,
                          tabs: _tabs,
                        ),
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
                  );

                  if (isDesktop) {
                    return Stack(
                      children: [
                        Row(
                          children: [
                            // DesktopSidebar now manages its own width
                            // (resizable pill).
                            DesktopSidebar(
                              selectedIndex: _index,
                              onSelect: _select,
                            ),
                            Expanded(child: content),
                          ],
                        ),
                        // Brand overlay: painted above the content so a
                        // collapsing sidebar never moves or hides it, and it
                        // reserves no width (the list slides left instead).
                        // Hidden only during multi-select, whose close button
                        // would otherwise sit under the wordmark.
                        if (!selecting)
                          const Positioned(
                            left: 0,
                            top: 0,
                            child: IgnorePointer(child: DesktopBrand()),
                          ),
                      ],
                    );
                  }

                  return content;
                },
              ),
            ),
          ),
          if (!onboardingSeen)
            const Positioned.fill(child: OnboardingOverlay()),
        ],
      ),
    );
  }
}

/// Header action buttons as squircle pills, matching the app's card/chip
/// corners (the header will gain more of these over time).
ButtonStyle _headPillStyle(BuildContext context) {
  final cs = Theme.of(context).colorScheme;
  return IconButton.styleFrom(
    backgroundColor: cs.surfaceContainerHigh,
    foregroundColor: cs.onSurfaceVariant,
    minimumSize: const Size(38, 38),
    padding: EdgeInsets.zero,
    shape: const RoundedRectangleBorder(borderRadius: LarkTokens.chipRadius),
  );
}

/// §17.3 selection toolbar: close (exit), "N selected", select-all.
/// Replaces the whole head — sort/search/settings have no meaning here, and
/// the tab strip is hidden at the same time.
class _SelectionHead extends StatelessWidget {
  const _SelectionHead({
    required this.count,
    required this.onClose,
    required this.onSelectAll,
  });

  final int count;
  final VoidCallback onClose;
  final VoidCallback onSelectAll;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Exit selection',
            icon: const Icon(Icons.close),
            onPressed: onClose,
          ),
          const SizedBox(width: 4),
          Text(
            '$count selected',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Select all',
            icon: const Icon(Icons.select_all),
            onPressed: onSelectAll,
          ),
        ],
      ),
    );
  }
}

/// `main_head.xml`: logo + wordmark on the left, sort/search/settings on the
/// right. (The feedback badge of Lark's head has no v1 equivalent.)
/// [onAdd] is the Playlists-tab `+` (Lark shows it only there).
/// [onMemories] opens the "On this day" Memories screen.
///
/// [showBrand] is false on desktop: the brand already sits above the sidebar,
/// so the content header keeps only the action pills (room for more later).
class _MainHeadView extends StatelessWidget {
  const _MainHeadView({
    required this.onSort,
    required this.onSearch,
    required this.onConnect,
    this.onAdd,
    this.onMemories,
    this.showBrand = true,
  });

  final VoidCallback onSort;
  final VoidCallback onSearch;
  final VoidCallback onConnect;
  final VoidCallback? onAdd;
  final VoidCallback? onMemories;
  final bool showBrand;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
      child: Row(
        children: [
          if (showBrand) ...[
            Icon(Icons.library_music, color: accent, size: 28),
            const SizedBox(width: 8),
            // Brand must never shrink/ellipsize: fixed-width row child with
            // softWrap=false so it takes its natural width. Trailing actions
            // are wrapped in Flexible so they yield first on narrow screens.
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Spotilark',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.clip,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ],
          const SizedBox(width: 8),
          // Trailing actions yield first on narrow widths (e.g. large text
          // scale or the wide Ahem test font): the brand keeps its natural
          // width, while the action cluster scales down as one unit.
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Sort',
                      style: _headPillStyle(context),
                      iconSize: 20,
                      icon: const Icon(Icons.sort),
                      onPressed: onSort,
                    ),
                    const SizedBox(width: 6),
                    if (onAdd != null) ...[
                      IconButton(
                        tooltip: 'Add playlist',
                        style: _headPillStyle(context),
                        iconSize: 20,
                        icon: const Icon(Icons.add),
                        onPressed: onAdd,
                      ),
                      const SizedBox(width: 6),
                    ],
                    IconButton(
                      tooltip: 'Search',
                      style: _headPillStyle(context),
                      iconSize: 20,
                      icon: const Icon(Icons.search),
                      onPressed: onSearch,
                    ),
                    const SizedBox(width: 6),
                    PopupMenuButton<String>(
                      tooltip: 'More options',
                      icon: const Icon(Icons.menu),
                      iconSize: 20,
                      padding: EdgeInsets.zero,
                      style: _headPillStyle(context),
                      onSelected: (value) {
                        switch (value) {
                          case 'live':
                            context.push('/live');
                            break;
                          case 'settings':
                            context.push('/settings');
                            break;
                          case 'connect':
                            onConnect();
                            break;
                          case 'server':
                            context.push('/server-library');
                            break;
                          case 'history':
                            // No confirmed '/recent' route; Memories is the closest existing screen.
                            if (onMemories != null) {
                              onMemories!();
                            } else {
                              context.push('/memories');
                            }
                            break;
                        }
                      },
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: 'live',
                          child: ListTile(
                            leading: Icon(Icons.live_tv),
                            title: Text('Live rooms'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'settings',
                          child: ListTile(
                            leading: Icon(Icons.settings_outlined),
                            title: Text('Settings'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'connect',
                          child: ListTile(
                            leading: Icon(Icons.cast),
                            title: Text('Connect'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'server',
                          child: ListTile(
                            leading: Icon(Icons.router_outlined),
                            title: Text('Server library'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'history',
                          child: ListTile(
                            leading: Icon(Icons.history),
                            title: Text('History'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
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
