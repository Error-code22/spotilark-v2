import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/art_cache.dart';
import '../../data/remote_image_cache.dart';

/// Physical pixel extent to decode playlist covers at for a logical dp box.
int _decodeExtent(double logical, double devicePixelRatio) =>
    (logical * devicePixelRatio).round().clamp(16, 2048);

/// Playlist artwork: the user's chosen cover when present, otherwise the
/// first song's cover (remote thumbnail or local album art), falling back to
/// Lark's neutral queue-music tile. Keeping the fallback in one widget
/// guarantees the tab and the detail header can never disagree.
class PlaylistCover extends ConsumerWidget {
  const PlaylistCover({
    super.key,
    required this.coverPath,
    required this.size,
    this.borderRadius = 10,
    /// Remote thumbnail URL for the first song (online entries). Rendered
    /// through the remote image cache when [coverPath] is absent.
    this.fallbackThumbnailUrl,
    /// Local album id for the first song (local entries). Rendered via
    /// [AlbumArt] when [coverPath] and [fallbackThumbnailUrl] are absent.
    this.fallbackAlbumId,
  });

  final String? coverPath;
  final double size;
  final double borderRadius;

  /// Remote thumbnail URL for the first song (online entries).
  final String? fallbackThumbnailUrl;

  /// Local album id for the first song (local entries).
  final int? fallbackAlbumId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = Theme.of(context).extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final decode = _decodeExtent(size, MediaQuery.devicePixelRatioOf(context));

    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Icon(
        Icons.queue_music,
        size: size * 0.5,
        color: accent,
      ),
    );

    final path = coverPath;
    if (path != null && path.isNotEmpty) {
      final file = File(path);
      if (file.existsSync()) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: Image.file(
            file,
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: decode,
            errorBuilder: (_, _, _) => _fallbackOrPlaceholder(
              context, ref, fallback,
            ),
          ),
        );
      }
    }

    return _fallbackOrPlaceholder(context, ref, fallback);
  }

  Widget _fallbackOrPlaceholder(
      BuildContext context, WidgetRef ref, Widget fallback) {
    // Online first-song thumbnail → remote image (cached across restarts).
    if (fallbackThumbnailUrl != null && fallbackThumbnailUrl!.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: _RemotePlaylistArt(
          url: fallbackThumbnailUrl!,
          size: size,
          fallback: fallback,
        ),
      );
    }

    // Local first-song album art.
    if (fallbackAlbumId != null && fallbackAlbumId! > 0) {
      final art = ref.watch(albumArtProvider(fallbackAlbumId!)).value;
      if (art != null) {
        final decode = _decodeExtent(
          size,
          MediaQuery.devicePixelRatioOf(context),
        );
        return ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: Image.memory(
            art,
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: decode,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      }
    }

    return fallback;
  }
}

/// Remote playlist thumbnail with a disk-backed cache so it survives
/// restarts. Falls back to [fallback] on any failure.
class _RemotePlaylistArt extends ConsumerWidget {
  const _RemotePlaylistArt({
    required this.url,
    required this.size,
    required this.fallback,
  });

  final String url;
  final double size;
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cache = ref.watch(remoteImageCacheProvider(url));
    return cache.when(
      data: (localPath) {
        if (localPath == null) return fallback;
        final file = File(localPath);
        if (!file.existsSync()) return fallback;
        final decode = _decodeExtent(
          size,
          MediaQuery.devicePixelRatioOf(context),
        );
        return ClipRRect(
          borderRadius: BorderRadius.circular(size / 2),
          child: Image.file(
            file,
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: decode,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      },
      loading: () => fallback,
      error: (_, __) => fallback,
    );
  }
}
