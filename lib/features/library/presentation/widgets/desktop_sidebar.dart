import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/lark_theme.dart';
import '../../data/library_providers.dart';

/// Persistent left sidebar for desktop platforms (Windows/macOS/Linux).
///
/// Shows brand logo, vertical navigation items matching the tab order,
/// and a Queue card at the bottom. Only renders when the shortest side
/// is >= 900dp (desktop breakpoint).
///
/// Selection state follows `_MainScreenState._index` and updates on tap,
/// page swipe, or back-to-Music logic.
class DesktopSidebar extends StatelessWidget {
  const DesktopSidebar({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;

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

    return Container(
      width: 240,
      decoration: BoxDecoration(
        color: surfaceColor,
        border: Border(
          right: BorderSide(color: borderColor, width: 0.5),
        ),
      ),
      child: Column(
        children: [
          // Brand logo row at top
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
            child: Row(
              children: [
                Icon(Icons.library_music, color: accent, size: 28),
                const SizedBox(width: 10),
                Text(
                  'Spotilark',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                ),
              ],
            ),
          ),

          // Vertical nav items
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 4),
              itemBuilder: (context, i) {
                final item = items[i];
                final tabIndex = item.tab != null ? LibraryTab.values.indexOf(item.tab!) : -1;
                final isSelected = tabIndex == selectedIndex;
                final isUpload = item.tab == null; // Upload has no tab

                return _NavTile(
                  item: item,
                  isSelected: isSelected,
                  accent: accent,
                  isUpload: isUpload,
                  onTap: () {
                    if (isUpload) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Upload isn\'t available yet')),
                      );
                    } else {
                      onSelect(tabIndex);
                    }
                  },
                );
              },
            ),
          ),

          // Queue card at bottom
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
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
            ),
          ),
        ],
      ),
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
    required this.onTap,
  });

  final _NavItem item;
  final bool isSelected;
  final Color accent;
  final bool isUpload;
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
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: isSelected ? accent : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(icon, size: 22, color: iconColor),
              const SizedBox(width: 14),
              Text(
                item.label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: labelColor,
                      fontWeight: labelWeight,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}