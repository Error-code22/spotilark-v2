import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// Section header for the local "In your library" search results with a
/// compact collapse/expand arrow. Tapping the header or arrow toggles the
/// local list so online results can move up on small screens.
class SearchSectionHeader extends StatelessWidget {
  const SearchSectionHeader({
    super.key,
    required this.title,
    required this.collapsed,
    required this.onToggle,
    this.count,
  });

  final String title;
  final int? count;
  final bool collapsed;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final weak = Theme.of(context).extension<SpotilarkPalette>()?.contentWeak;
    final style = Theme.of(context).textTheme.labelLarge?.copyWith(color: weak);
    final label = count == null ? title : '$title ($count)';

    return InkWell(
      onTap: onToggle,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          children: [
            Flexible(
              child: Text(label, style: style, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 2),
            Icon(
              collapsed ? Icons.expand_more : Icons.expand_less,
              size: 18,
              color: weak,
            ),
          ],
        ),
      ),
    );
  }
}
