/// Visual pieces of the online-track action sheet, kept separate so the
/// sheet file stays focused on behaviour.
library;

import 'package:flutter/material.dart';

class OnlineActionThumbnail extends StatelessWidget {
  const OnlineActionThumbnail({
    super.key,
    required this.url,
    required this.accent,
  });

  final String? url;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 48,
      height: 48,
      color: accent.withValues(alpha: 0.15),
      child: Icon(Icons.music_video_outlined, color: accent, size: 22),
    );
    final source = url;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: source == null || source.isEmpty
          ? fallback
          : Image.network(
              source,
              width: 48,
              height: 48,
              fit: BoxFit.cover,
              loadingBuilder: (_, child, progress) =>
                  progress == null ? child : fallback,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}

class OnlineActionTile extends StatelessWidget {
  const OnlineActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final color = destructive
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.onSurface;
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(label, style: TextStyle(color: color)),
      onTap: onTap,
    );
  }
}
