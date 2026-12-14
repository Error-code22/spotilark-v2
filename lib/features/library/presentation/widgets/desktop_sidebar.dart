import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/lark_theme.dart';
import '../../../../core/theme/lark_tokens.dart';
import '../../data/library_providers.dart';

/// Persistent left sidebar for desktop platforms (Windows/macOS/Linux).
///
/// Shows brand logo, vertical navigation items matching the tab order,
/// and a Queue card at the bottom. Only renders when the shortest side
/// is >= 900dp (desktop breakpoint).
///
/// Selection state follows `_MainScreenState._index` and updates on tap,
/// page swipe, or back-to-Music logic.
///
/// The sidebar is a floating pill that can be resized by dragging its right
/// edge. When collapsed to the minimum width, only icons are shown.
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

class _DesktopSidebarState extends State<DesktopSidebar> with SingleTickerProviderStateMixin {
  // Width constraints
  static const double _minWidth = 80; // icons-only collapsed
  static const double _maxWidth = 340; // fully expanded
  static const double _defaultExpandedWidth = 260;
  static const double _dragHandleWidth = 8;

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
    setState(() {
      _collapsed = !_collapsed;
      final targetWidth = _collapsed ? _minWidth : _defaultExpandedWidth;
      _widthAnimation = Tween<double>(begin: _width, end: targetWidth).animate(
        CurvedAnimation(parent: _animationController, curve: Curves.easeOutCubic),
      );
      _animationController.forward(from: 0).then((_) {
        _width = targetWidth;
      });
    });
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    setState(() {
      _width = (_width + details.delta.dx).clamp(_minWidth, _maxWidth);
      // Auto-collapse/expand based on width threshold
      final wasCollapsed = _collapsed;
      _collapsed = _width <= (_minWidth + _maxWidth) / 2;
      if (wasCollapsed != _collapsed) {
        // Width crossed threshold, no animation needed during drag
      }
    });
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    // Snap to min or max if close
    if (_width < _defaultExpandedWidth) {
      _animateToWidth(_minWidth);
      _collapsed = true;
    } else {
      _animateToWidth(_defaultExpandedWidth);
      _collapsed = false;
    }
  }

  void _animateToWidth(double targetWidth) {
    _widthAnimation = Tween<double>(begin: _width, end: targetWidth).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOutCubic),
    );
    _animationController.forward(from: 0).then((_) {
      if (mounted) {
        setState(() => _width = targetWidth);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final larkExt = Theme.of(context).extension<LarkThemeExtension>();
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = larkExt?.palette.brandMain ?? palette?.accent ?? Theme.of(context).colorScheme.primary;
    final surfaceColor = Theme.of(context).colorScheme.surface;
    final borderColor = Theme.of(context).colorScheme.outlineVariant;

    // Navigation items: label, icon, target LibraryTab
    // Home maps to LibraryTab.music (index 1), others map directly.
    final items = <_NavItem>[
      _NavItem('Home', Icons.home_outlined, Icons.home, LibraryTab.music),
      _NavItem('Playlists', Icons.queue_music_outlined, Icons.queue_music, LibraryTab.playlists),
      _NavItem('Folders', Icons.folder_outlined, Icons.folder, LibraryTab.folder),
      _NavItem('Upload', Icons.cloud_upload_outlined, Icons.cloud_upload, null), // no v2 feature yet
      _NavItem('Artists', Icons.person_outlined, Icons.person, LibraryTab.artists),
      _NavItem('Albums', Icons.album_outlined, Icons.album, LibraryTab.albums),
    ];

    return AnimatedBuilder(
      animation: _animationController,
      builder: (context, _) {
        final currentWidth = _animationController.isAnimating ? _widthAnimation.value : _width;
        return Container(
          width: currentWidth,
          margin: const EdgeInsets.all(LarkTokens.space4), // Floating pill margin
          decoration: BoxDecoration(
            color: surfaceColor,
            borderRadius: LarkTokens.pillRadius, // Fully rounded pill
            border: Border.all(color: borderColor, width: LarkTokens.strokeThin / 2),
            boxShadow: LarkTokens.shadowSoft,
          ),
          child: Stack(
            children: [
              Column(
                children: [
                  // Brand logo row at top
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      LarkTokens.space4,
                      LarkTokens.space5,
                      LarkTokens.space4,
                      LarkTokens.space6,
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.library_music, color: accent, size: 28),
                        if (!_collapsed) ...[
                          const SizedBox(width: LarkTokens.space2),
                          Flexible(
                            child: AnimatedOpacity(
                              opacity: _collapsed ? 0.0 : 1.0,
                              duration: const Duration(milliseconds: 150),
                              child: Text(
                                'Spotilark',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: Theme.of(context).colorScheme.onSurface,
                                    ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Vertical nav items
                  Expanded(
                    child: ListView.separated(
                      padding: EdgeInsets.symmetric(
                        horizontal: LarkTokens.space2,
                        vertical: LarkTokens.space1,
                      ),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: LarkTokens.space1),
                      itemBuilder: (context, i) {
                        final item = items[i];
                        final tabIndex = item.tab != null ? LibraryTab.values.indexOf(item.tab!) : -1;
                        final isSelected = tabIndex == widget.selectedIndex;
                        final isUpload = item.tab == null; // Upload has no tab

                        return _NavTile(
                          item: item,
                          isSelected: isSelected,
                          accent: accent,
                          isUpload: isUpload,
                          collapsed: _collapsed,
                          onTap: () {
                            if (isUpload) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Upload isn\'t available yet')),
                              );
                            } else {
                              widget.onSelect(tabIndex);
                            }
                          },
                        );
                      },
                    ),
                  ),

                  // Queue card at bottom
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      LarkTokens.space3,
                      LarkTokens.space2,
                      LarkTokens.space3,
                      LarkTokens.space4,
                    ),
                    child: _CollapsibleQueueCard(collapsed: _collapsed),
                  ),
                ],
              ),

              // Drag handle on right edge (only visible when not collapsed to min)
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
                    child: Container(
                      decoration: BoxDecoration(
                        color: borderColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.horizontal(
                          right: Radius.circular(LarkTokens.pillRadius.topRight.x),
                        ),
                      ),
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
                ),

              // Collapse/expand toggle button (top-right, inside the pill)
              Positioned(
                top: LarkTokens.space3,
                right: _collapsed ? LarkTokens.space2 : LarkTokens.space3,
                child: AnimatedRotation(
                  turns: _collapsed ? 0.5 : 0, // Rotate 180deg when collapsed
                  duration: const Duration(milliseconds: 200),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: _toggleCollapse,
                      borderRadius: BorderRadius.circular(20),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          Icons.chevron_left,
                          size: 20,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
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

class _NavItem {
  const _NavItem(this.label, this.icon, this.selectedIcon, this.tab);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final LibraryTab? tab; // null for Upload (no v2 feature)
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
            vertical: LarkTokens.space3,
          ),
          decoration: BoxDecoration(
            color: isSelected ? accent : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: collapsed
              ? Center(
                  child: Icon(icon, size: 24, color: iconColor),
                )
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

class _CollapsibleQueueCard extends StatelessWidget {
  const _CollapsibleQueueCard({required this.collapsed});

  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: EdgeInsets.all(collapsed ? LarkTokens.space2 : LarkTokens.space4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
      ),
      child: collapsed
          ? Center(
              child: Icon(
                Icons.queue_music_outlined,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                size: 24,
              ),
            )
          : Row(
              children: [
                Icon(
                  Icons.queue_music_outlined,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  size: 24,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Queue',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Nothing queued',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}