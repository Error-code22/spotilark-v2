import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/art_cache.dart';
import '../../data/library_providers.dart';

/// Physical pixel extent to decode an image at for a [logical] dp box.
///
/// Flutter otherwise decodes covers at the file's full resolution (a 1400px
/// JPEG is ~7.8 MB of RGBA) even for a 40dp row thumbnail, which is a major
/// memory driver when browsing a large library. Render at display density
/// (capped so huge player covers still stay crisp on high-DPI screens).
int _decodeExtent(double logical, double devicePixelRatio) =>
    (logical * devicePixelRatio).round().clamp(16, 2048);

/// Album cover with a branded placeholder until bytes arrive.
///
/// Songs without artwork use the Spotilark cover mark (`assets/images/
/// cover_placeholder.png`); group tiles (artists, albums, folders) can keep
/// the accent-tinted icon tile instead by passing [brandedPlaceholder] false.
/// `albumId == null` or a cached miss keeps the placeholder forever — one
/// channel call at most.
///
/// Shape: the library's "Cover shape" setting (circle by default, squircle by
/// choice). Callers that need a fixed shape — the player's morphing rounded
/// square — pass [borderRadius] explicitly and are not affected.
class AlbumArt extends ConsumerWidget {
  const AlbumArt({
    super.key,
    required this.albumId,
    this.size = 48,
    this.icon = Icons.music_note,
    this.borderRadius,
    this.brandedPlaceholder = true,
    this.imageUrl,
    this.imageFallbackUrl,
  });

  final int? albumId;
  final double size;
  final IconData icon;

  /// Explicit corner radius (the player's morph square). Null follows the
  /// user's [coverShapeProvider] setting.
  final BorderRadius? borderRadius;

  /// Use the Spotilark cover mark for songs without artwork. Group rows pass
  /// false so artist/folder icons keep their own identity.
  final bool brandedPlaceholder;

  /// Remote artwork for online tracks (YouTube thumbnails). Local rows leave
  /// this null and keep using [albumId].
  final String? imageUrl;

  /// Second remote candidate, tried only if [imageUrl] fails (e.g. YouTube
  /// maxres stills do not exist for every video).
  final String? imageFallbackUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<SpotilarkPalette>();
    final accent = palette?.accent ?? SpotilarkPalette.defaultAccent;
    final decode = _decodeExtent(size, MediaQuery.devicePixelRatioOf(context));

    // `??` short-circuits: the player's explicit radius never subscribes this
    // widget to the library setting (or its DB restore) — a trap for bare
    // player tests and a needless rebuild source.
    final radius =
        borderRadius ??
        BorderRadius.circular(size * ref.watch(coverShapeProvider).cornerRatio);

    final iconTile = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.15),
        borderRadius: radius,
      ),
      child: Icon(icon, size: size * 0.5, color: accent),
    );

    final placeholder = brandedPlaceholder
        ? ClipRRect(
            borderRadius: radius,
            child: Image.asset(
              'assets/images/cover_placeholder.png',
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: decode,
              filterQuality: FilterQuality.medium,
              excludeFromSemantics: true,
              // A missing/broken asset must not produce a red error tile.
              errorBuilder: (_, _, _) => iconTile,
            ),
          )
        : iconTile;

    if (imageUrl != null && imageUrl!.isNotEmpty) {
      final uri = Uri.tryParse(imageUrl!);
      if (uri != null && uri.scheme == 'file') {
        return ClipRRect(
          borderRadius: radius,
          child: Image.file(
            File(uri.path),
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: decode,
            errorBuilder: (_, _, _) => placeholder,
          ),
        );
      }
      return ClipRRect(
        borderRadius: radius,
        child: _RemoteArt(
          primaryUrl: imageUrl!,
          fallbackUrl: imageFallbackUrl,
          size: size,
          placeholder: placeholder,
        ),
      );
    }

    if (albumId == null || albumId! <= 0) return placeholder;
    final art = ref.watch(albumArtProvider(albumId!)).value;
    if (art == null) return placeholder;

    return ClipRRect(
      borderRadius: radius,
      child: Image.memory(
        art,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: decode,
        // Decode errors (corrupt embedded art) fall back to the placeholder
        // rather than a red screen.
        errorBuilder: (_, _, _) => placeholder,
      ),
    );
  }
}

/// Network artwork with one retry: if the primary URL fails (YouTube maxres
/// stills are not published for every video), swap to [fallbackUrl] before
/// giving up on the placeholder.
class _RemoteArt extends StatefulWidget {
  const _RemoteArt({
    required this.primaryUrl,
    required this.fallbackUrl,
    required this.size,
    required this.placeholder,
  });

  final String primaryUrl;
  final String? fallbackUrl;
  final double size;
  final Widget placeholder;

  @override
  State<_RemoteArt> createState() => _RemoteArtState();
}

class _RemoteArtState extends State<_RemoteArt> {
  var _triedFallback = false;

  @override
  void didUpdateWidget(covariant _RemoteArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.primaryUrl != widget.primaryUrl) {
      _triedFallback = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = _triedFallback ? widget.fallbackUrl : widget.primaryUrl;
    if (url == null || url.isEmpty) return widget.placeholder;

    final decode = _decodeExtent(
      widget.size,
      MediaQuery.devicePixelRatioOf(context),
    );
    return Image.network(
      url,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.cover,
      cacheWidth: decode,
      loadingBuilder: (_, child, progress) =>
          progress == null ? child : widget.placeholder,
      errorBuilder: (_, _, _) {
        if (!_triedFallback && widget.fallbackUrl != null) {
          // Defer: errorBuilder runs during the build/layout phase.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _triedFallback = true);
          });
        }
        return widget.placeholder;
      },
    );
  }
}

/// Rounded thumbnail for a video card; placeholder = muted surface + video glyph.
class VideoThumb extends ConsumerWidget {
  const VideoThumb({
    super.key,
    required this.videoId,
    this.width = double.infinity,
    this.height = 120,
  });

  final int videoId;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final placeholder = Container(
      width: width,
      height: height,
      color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
      child: Center(
        child: Icon(
          Icons.videocam,
          color: cs.onSurfaceVariant.withValues(alpha: 0.6),
          size: height * 0.35,
        ),
      ),
    );

    final thumb = ref.watch(videoThumbProvider(videoId)).value;
    if (thumb == null) return placeholder;

    final decodeHeight = _decodeExtent(
      height,
      MediaQuery.devicePixelRatioOf(context),
    );
    return Image.memory(
      thumb,
      width: width,
      height: height,
      fit: BoxFit.cover,
      cacheHeight: decodeHeight,
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}
