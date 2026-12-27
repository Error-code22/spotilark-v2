import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/app_toast.dart';
import '../../../../core/theme/lark_theme.dart';
import '../../../../core/theme/lark_tokens.dart';
import '../../data/library_providers.dart';

/// Persistent left sidebar for desktop platforms (Windows/macOS/Linux).
///
/// The brand lives at the top-left corner, OUTSIDE the floating navigation
/// pill. The pill itself starts at "Home" and can be resized by dragging its
/// right edge; when collapsed to the minimum width only icons remain.
///
/// Selection state follows `_MainScreenState._index` and updates on tap,
/// page swipe, or back-to-Music logic.
class DesktopSidebar extends StatefulWidget {
  const DesktopSidebar({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  State<DesktopSidebar> createState() => _DesktopSidebarState();
}

class _DesktopSidebarState extends State<DesktopSidebar>
    with SingleTickerProviderStateMixin {
  // Width constraints
  static const double _minWidth = 80; // icons-only collapsed
  static const double _maxWidth = 340; // fully expanded
  static const double _defaultExpandedWidth = 220;
  static const double _dragHandleWidth = 8;
  // Labels hide below this width so text never gets cramped.
  static const double _collapseThreshold = 200;

  late double _width;
  bool _collapsed = false;
  late AnimationController _animationController;
  late Animation<double> _widthAnimation;

  @override
  void initState() {
    super.initState();
    _width = _defaultExpandedWidth;
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _widthAnimation = Tween<double>(begin: _width, end: _width).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOutCubic),
    );
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  void _toggleCollapse() {
    final targetWidth = _collapsed ? _defaultExpandedWidth : _minWidth;
    setState(() => _collapsed = !_collapsed);
    _animateToWidth(targetWidth);
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    setState(() {
      _width = (_width + details.delta.dx).clamp(_minWidth, _maxWidth);
      _collapsed = _width < _collapseThreshold;
    });
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    // Snap to whichever end is closer, so a small nudge does not flip the
    // whole sidebar to icons-only.
    final target = _width < _collapseThreshold
        ? _minWidth
        : _defaultExpandedWidth;
    _collapsed = target == _minWidth;
    _animateToWidth(target);
  }

  void _animateToWidth(double targetWidth) {
    _widthAnimation = Tween<double>(begin: _width, end: targetWidth).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOutCubic),
    );
    _animationController.forward(from: 0).then((_) {
      if (mounted) setState(() => _width = targetWidth);
    });
  }

  @override
  Widget build(BuildContext context) {
    final larkExt = Theme.of(context).extension<LarkThemeExtension>();
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent =
        larkExt?.palette.brandMain ??
        palette?.accent ??
        Theme.of(context).colorScheme.primary;
    final surfaceColor = Theme.of(context).colorScheme.surface;
    final borderColor = Theme.of(context).colorScheme.outlineVariant;
    final currentPath =
        GoRouter.maybeOf(context)?.routerDelegate.currentConfiguration.uri.path;

    // Navigation items: label, icon, target LibraryTab
    // Home maps to LibraryTab.music (index 1), others map directly.
    final items = <_NavItem>[
      _NavItem('Home', Icons.home_outlined, Icons.home, LibraryTab.music),
      // Video lived on the phone chip strip, which desktop no longer shows —
      // keep it reachable from the sidebar.
      _NavItem(
        'Videos',
        Icons.videocam_outlined,
        Icons.videocam,
        LibraryTab.video,
      ),
      _NavItem(
        'Playlists',
        Icons.queue_music_outlined,
        Icons.queue_music,
        LibraryTab.playlists,
      ),
      _NavItem(
        'Folders',
        Icons.folder_outlined,
        Icons.folder,
        LibraryTab.folder,
      ),
      _NavItem('Upload', Icons.cloud_upload_outlined, Icons.cloud_upload, null),
      _NavItem(
        'Artists',
        Icons.person_outlined,
        Icons.person,
        LibraryTab.artists,
      ),
      _NavItem('Albums', Icons.album_outlined, Icons.album, LibraryTab.albums),
      _NavItem('Live', Icons.live_tv_outlined, Icons.live_tv, null,
          route: '/live'),
    ];

    return AnimatedBuilder(
      animation: _animationController,
      builder: (context, _) {
        final currentWidth = _animationController.isAnimating
            ? _widthAnimation.value
            : _width;
        return SizedBox(
          // Pill margins are 16 on each side, so the column is that much
          // wider. Because the column now follows the pill exactly, the song
          // list slides left as the sidebar collapses (no dead gap), and the
          // brand is painted separately by MainScreen so it never moves.
          width: currentWidth + LarkTokens.space4 * 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Brand is an overlay in MainScreen's Stack; only its height is
              // reserved here so the pill starts below it.
              const SizedBox(height: DesktopBrand.height),

              // ── Floating navigation pill, starting at Home ─────────────
              // The pill wraps its content vertically — it grows only as
              // buttons are added, and never fills the whole screen height.
              Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: currentWidth,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      LarkTokens.space4,
                      0,
                      LarkTokens.space4,
                      LarkTokens.space4,
                    ),
                    child: Container(
                      key: const ValueKey('desktop-sidebar-nav-pill'),
                      decoration: BoxDecoration(
                        color: surfaceColor,
                        // Squircle corners, same radius as the app's cards and
                        // chips — a fully rounded pill looked too curved here.
                        borderRadius: LarkTokens.cardRadius,
                        border: Border.all(
                          color: borderColor,
                          width: LarkTokens.strokeThin / 2,
                        ),
                        boxShadow: LarkTokens.shadowSoft,
                      ),
                      child: Stack(
                        children: [
                          Column(
                            children: [
                              // Slim control strip holding only the collapse
                              // chevron, so Home sits right at the top of the pill.
                              SizedBox(
                                height: 34,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: Padding(
                                    padding: const EdgeInsets.only(
                                      right: LarkTokens.space2,
                                    ),
                                    child: AnimatedRotation(
                                      turns: _collapsed ? 0.5 : 0,
                                      duration: const Duration(
                                        milliseconds: 200,
                                      ),
                                      child: Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          onTap: _toggleCollapse,
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                          child: const Padding(
                                            padding: EdgeInsets.all(6),
                                            child: Icon(
                                              Icons.chevron_left,
                                              size: 20,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                              // Vertical nav items — wrap content so the pill
                              // grows only as buttons are added. A ListView here
                              // would need a bounded height, which the wrapping
                              // Column deliberately does not give it.
                              Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: LarkTokens.space2,
                                  vertical: LarkTokens.space1,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (var i = 0; i < items.length; i++) ...[
                                      if (i > 0)
                                        const SizedBox(
                                          height: LarkTokens.space1,
                                        ),
                                      Builder(
                                        builder: (context) {
                                          final item = items[i];
                                          final tabIndex = item.tab != null
                                              ? LibraryTab.values.indexOf(
                                                  item.tab!,
                                                )
                                              : -1;
                                          final isUpload =
                                              item.tab == null &&
                                              item.route == null;
                                          final isRouted = item.route != null;
                                          final isSelected = isRouted
                                              ? currentPath == item.route
                                              : tabIndex ==
                                                    widget.selectedIndex;

                                          return _NavTile(
                                            item: item,
                                            isSelected: isSelected,
                                            accent: accent,
                                            isUpload: isUpload,
                                            collapsed: _collapsed,
                                            onTap: () {
                                              if (isUpload) {
                                                showPillToast(
                                                  context,
                                                  "Upload isn't available yet",
                                                );
                                              } else if (item.route != null) {
                                                context.push(item.route!);
                                              } else {
                                                widget.onSelect(tabIndex);
                                              }
                                            },
                                          );
                                        },
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),

                          // Drag handle on the right edge (resize).
                          if (!_collapsed || _width > _minWidth + 10)
                            Positioned(
                              right: 0,
                              top: 0,
                              bottom: 0,
                              width: _dragHandleWidth,
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onHorizontalDragUpdate: _onHorizontalDragUpdate,
                                onHorizontalDragEnd: _onHorizontalDragEnd,
                                child: Center(
                                  child: Container(
                                    width: 2,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      color: borderColor.withValues(alpha: 0.3),
                                      borderRadius: BorderRadius.circular(1),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // ── Floating library stats card, directly below the pill ──
              // The pill's bottom margin already leaves the 16px gap; this
              // card matches its horizontal span, surface, corners, stroke
              // and shadow. Flexible + scrolling keeps short windows from
              // overflowing while the nav pill stays fixed above it.
              Flexible(
                child: SingleChildScrollView(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: currentWidth,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          LarkTokens.space4,
                          0,
                          LarkTokens.space4,
                          LarkTokens.space4,
                        ),
                        child: _LibraryCard(
                          collapsed:
                              _collapsed || currentWidth < _collapseThreshold,
                          accent: accent,
                          surfaceColor: surfaceColor,
                          borderColor: borderColor,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The Spotilark wordmark, painted by `MainScreen` in a `Stack` above the
/// sidebar and the content.
///
/// It intentionally does NOT live inside [DesktopSidebar]: the sidebar's
/// column shrinks with the pill, and a child cannot paint outside its own
/// box (the content would cover it). As an overlay it keeps its exact
/// position and size in every sidebar state, and it reserves no horizontal
/// space, so the song list still slides left when the sidebar collapses.
class DesktopBrand extends StatelessWidget {
  const DesktopBrand({super.key});

  /// Height reserved at the top of the sidebar column so the pill starts
  /// below the wordmark.
  static const double height = 56;

  @override
  Widget build(BuildContext context) {
    final larkExt = Theme.of(context).extension<LarkThemeExtension>();
    final accent =
        larkExt?.palette.brandMain ??
        Theme.of(context).extension<SpotilarkPalette>()?.accent ??
        Theme.of(context).colorScheme.primary;
    final onSurface = Theme.of(context).colorScheme.onSurface;

    return SizedBox(
      height: height,
      width: 260,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          LarkTokens.space4 * 2,
          LarkTokens.space4,
          LarkTokens.space4,
          0,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.library_music, color: accent, size: 26),
            const SizedBox(width: LarkTokens.space2),
            Text(
              'Spotilark',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavItem {
  const _NavItem(this.label, this.icon, this.selectedIcon, this.tab,
      {this.route});
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final LibraryTab? tab; // null for Upload/Live (no LibraryTab)
  final String? route; // named route to push instead of selecting a tab
}

/// Compact "Library" stats card sitting beneath the navigation pill.
///
/// Uses the same surface/border/radius/shadow language as the pill. Collapsed
/// to icons only when the sidebar narrows past the label threshold.
class _LibraryCard extends ConsumerWidget {
  const _LibraryCard({
    required this.collapsed,
    required this.accent,
    required this.surfaceColor,
    required this.borderColor,
  });

  static const ValueKey<String> cardKey = ValueKey(
    'desktop-sidebar-library-card',
  );

  final bool collapsed;
  final Color accent;
  final Color surfaceColor;
  final Color borderColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(tracksProvider);
    final albums = ref.watch(albumsProvider);
    final artists = ref.watch(artistsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryText = isDark ? Colors.white : Colors.black87;
    final mutedText = isDark ? Colors.white70 : Colors.black87;
    final textTheme = Theme.of(context).textTheme;

    String countText(int? count) => count == null ? '\u2014' : '$count';

    final stats = <({IconData icon, String label, String count})>[
      (
        icon: Icons.music_note,
        label: 'Songs',
        count: countText(tracks.value?.length),
      ),
      (
        icon: Icons.album_outlined,
        label: 'Albums',
        count: countText(albums.value?.length),
      ),
      (
        icon: Icons.person_outlined,
        label: 'Artists',
        count: countText(artists.value?.length),
      ),
    ];

    return Container(
      key: cardKey,
      clipBehavior: Clip.antiAlias,
      padding: collapsed
          ? const EdgeInsets.symmetric(vertical: LarkTokens.space2)
          : const EdgeInsets.all(LarkTokens.space3),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: LarkTokens.cardRadius,
        border: Border.all(
          color: borderColor,
          width: LarkTokens.strokeThin / 2,
        ),
        boxShadow: LarkTokens.shadowSoft,
      ),
      child: collapsed
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: 'Library',
                  child: Icon(
                    Icons.library_music_outlined,
                    size: 18,
                    color: accent,
                  ),
                ),
                const SizedBox(height: LarkTokens.space2),
                for (var i = 0; i < stats.length; i++) ...[
                  if (i > 0) const SizedBox(height: LarkTokens.space1),
                  Tooltip(
                    message: stats[i].label,
                    child: Semantics(
                      label: stats[i].label,
                      child: SizedBox(
                        height: 32,
                        child: Center(
                          child: Icon(stats[i].icon, size: 20, color: accent),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.library_music_outlined, size: 18, color: accent),
                    const SizedBox(width: LarkTokens.space2),
                    Expanded(
                      child: Text(
                        'Library',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall?.copyWith(
                          color: primaryText,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: LarkTokens.space2),
                for (var i = 0; i < stats.length; i++) ...[
                  if (i > 0) const SizedBox(height: LarkTokens.space1),
                  Row(
                    children: [
                      Icon(stats[i].icon, size: 18, color: accent),
                      const SizedBox(width: LarkTokens.space2),
                      Expanded(
                        child: Text(
                          stats[i].label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelLarge?.copyWith(
                            color: mutedText,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: LarkTokens.space1),
                      Text(
                        stats[i].count,
                        maxLines: 1,
                        style: textTheme.labelLarge?.copyWith(
                          color: primaryText,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.item,
    required this.isSelected,
    required this.accent,
    required this.isUpload,
    required this.collapsed,
    required this.onTap,
  });

  final _NavItem item;
  final bool isSelected;
  final Color accent;
  final bool isUpload;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Selected: filled pill in accent color with black text (matching _TabStrip)
    // Unselected: transparent with normal icon/label colors
    final icon = isSelected ? item.selectedIcon : item.icon;
    final iconColor = isSelected
        ? Colors.black
        : isDark
        ? Colors.white70
        : Colors.black87;
    final labelColor = isSelected
        ? Colors.black
        : isDark
        ? Colors.white70
        : Colors.black87;
    final labelWeight = isSelected ? FontWeight.w700 : FontWeight.w500;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: EdgeInsets.symmetric(
            horizontal: collapsed ? 0 : LarkTokens.space4,
            vertical: LarkTokens.space2,
          ),
          decoration: BoxDecoration(
            color: isSelected ? accent : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: collapsed
              ? Center(child: Icon(icon, size: 24, color: iconColor))
              : Row(
                  children: [
                    Icon(icon, size: 22, color: iconColor),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: labelColor,
                          fontWeight: labelWeight,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
