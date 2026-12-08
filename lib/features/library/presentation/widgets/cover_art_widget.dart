// Cover art widget — network, local file, embedded ID3 art, or placeholder
// Ported from spotilark-app v1 — ADD DON'T DELETE
//
// Handles Windows absolute paths (D:\...) and extracts embedded ID3v2 cover art
// from local audio files — works fully offline, no network needed.

import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../core/theme/lark_colors.dart';
import '../../../../core/theme/lark_theme.dart';

/// In-memory cache for extracted ID3 cover art to avoid re-reading from disk.
final LinkedHashMap<String, Uint8List?> _coverCache = LinkedHashMap();

void _evictCoverCache() {
  while (_coverCache.length > 100) {
    _coverCache.remove(_coverCache.keys.first);
  }
}

/// Check if a file path is a video file.
bool _isVideoFile(String path) {
  final ext = path.split('.').last.toLowerCase();
  return [
    'mp4', 'mkv', 'avi', 'mov', 'wmv', 'flv', 'webm', 'm4v', '3gp'
  ].contains(ext);
}

/// Parse the ID3v2 APIC (Attached Picture) frame from an MP3/audio file.
/// Returns raw image bytes (JPEG/PNG) or null if not found.
/// Reads only the first 2 MB — cover art is always near the start of the tag.
Future<Uint8List?> extractEmbeddedCover(String filePath) async {
  // Return cached result if available
  if (_coverCache.containsKey(filePath)) {
    return _coverCache[filePath];
  }

  try {
    final file = File(filePath);
    if (!await file.exists()) {
      _coverCache[filePath] = null;
      return null;
    }

    const maxReadBytes = 2 * 1024 * 1024;
    final raf = await file.open();
    final headerBytes = Uint8List(10);
    await raf.readInto(headerBytes);

    // Check ID3v2 magic: "ID3"
    if (headerBytes[0] != 0x49 ||
        headerBytes[1] != 0x44 ||
        headerBytes[2] != 0x33) {
      await raf.close();
      _coverCache[filePath] = null;
      _evictCoverCache();
      return null;
    }

    // Parse ID3v2 tag size (syncsafe int, 4 bytes at offset 6)
    final tagSize = _readSyncsafeInt(headerBytes, 6);

    if (tagSize <= 0) {
      await raf.close();
      _coverCache[filePath] = null;
      _evictCoverCache();
      return null;
    }

    // Read the full ID3 tag (capped — no cover needs more than this)
    final readSize = tagSize > maxReadBytes ? maxReadBytes : tagSize;
    final tagData = Uint8List(readSize);
    await raf.readInto(tagData);
    await raf.close();

    final version = headerBytes[3]; // ID3v2.x version
    final result = _findApicFrame(tagData, version);
    _coverCache[filePath] = result;
    _evictCoverCache();
    return result;
  } catch (_) {
    _coverCache[filePath] = null;
    _evictCoverCache();
    return null;
  }
}

int _readSyncsafeInt(Uint8List data, int offset) {
  return ((data[offset] & 0x7F) << 21) |
      ((data[offset + 1] & 0x7F) << 14) |
      ((data[offset + 2] & 0x7F) << 7) |
      (data[offset + 3] & 0x7F);
}

Uint8List? _findApicFrame(Uint8List data, int version) {
  int offset = 0;
  final frameIdLen = version >= 3 ? 4 : 3;
  final frameSizeLen = version >= 3 ? 4 : 3;
  final frameHeaderLen = frameIdLen + frameSizeLen + (version >= 3 ? 2 : 0);

  while (offset + frameHeaderLen < data.length) {
    // Frame ID
    final frameId = String.fromCharCodes(
      data.sublist(offset, offset + frameIdLen),
    );
    if (frameId[0] == '\x00') break; // padding

    // Frame size
    int frameSize;
    if (version >= 4) {
      // Syncsafe int
      frameSize = _readSyncsafeInt(data, offset + frameIdLen);
    } else if (version == 3) {
      // Regular big-endian int
      frameSize = (data[offset + 4] << 24) |
          (data[offset + 5] << 16) |
          (data[offset + 6] << 8) |
          data[offset + 7];
    } else {
      // ID3v2.2: 3-byte size
      frameSize = (data[offset + 3] << 16) |
          (data[offset + 4] << 8) |
          data[offset + 5];
    }

    if (frameSize <= 0 ||
        offset + frameHeaderLen + frameSize > data.length) break;

    final isApic = (version >= 3 && frameId == 'APIC') ||
        (version < 3 && frameId == 'PIC');

    if (isApic) {
      final frameData = data.sublist(
        offset + frameHeaderLen,
        offset + frameHeaderLen + frameSize,
      );
      return _parseApicData(frameData, version);
    }

    offset += frameHeaderLen + frameSize;
  }
  return null;
}

/// Parse raw APIC frame data → image bytes
Uint8List? _parseApicData(Uint8List data, int version) {
  try {
    int pos = 1; // skip text encoding byte

    if (version >= 3) {
      // Skip MIME type (null-terminated ASCII)
      while (pos < data.length && data[pos] != 0) pos++;
      pos++; // skip null
      pos++; // skip picture type byte
      // Skip description (null-terminated)
      while (pos < data.length && data[pos] != 0) pos++;
      pos++; // skip null
    } else {
      // ID3v2.2 PIC: 3-char format + 1 picture type + null-terminated description
      pos += 3; // image format (JPG/PNG)
      pos++; // picture type
      while (pos < data.length && data[pos] != 0) pos++;
      pos++;
    }

    if (pos >= data.length) return null;
    return data.sublist(pos);
  } catch (_) {
    return null;
  }
}

/// Album cover with embedded-ID3 extraction, network, local file, or placeholder.
///
/// Decode is capped at display size ×2 (retina) — decoding a 4000px album art
/// for a 40px tile is the #1 scroll-jank cause.
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    this.url,
    this.size = 48,
    this.borderRadius = 8,
    this.coverHint,
    /// Local file path for extracting embedded cover art (e.g. an .mp3 path)
    this.localFilePath,
    this.noDecorations = false,
    this.fit = BoxFit.cover,
    this.icon = Icons.music_note,
    this.brandedPlaceholder = true,
  });

  /// Network / cloud URL.
  final String? url;

  final double size;
  final double borderRadius;
  final String? coverHint;
  final String? localFilePath;
  final bool noDecorations;
  final BoxFit fit;
  final IconData icon;
  final bool brandedPlaceholder;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<LarkThemeExtension>()?.palette;
    final defaultHint =
        palette?.brandMain.withValues(alpha: 0.12) ??
        Theme.of(context).colorScheme.primary.withValues(alpha: 0.12);
    final hint = coverHint != null && coverHint!.isNotEmpty
        ? _parseCoverHint(coverHint!, defaultHint)
        : defaultHint;

    final isVideo = localFilePath != null && _isVideoFile(localFilePath!);
    final placeholder = _Placeholder(
      color: hint,
      isVideo: isVideo,
      icon: icon,
      brandedPlaceholder: brandedPlaceholder,
    );

    // Decode at display size ×2 (retina), clamped.
    final int? decodeWidth = size > 0
        ? ((size * 2).round()).clamp(16, 512)
        : null;
    final int? decodeHeight = size > 0
        ? ((size * 2).round()).clamp(16, 512)
        : null;

    // ── Network / cloud URL ────────────────────────────────────────────────
    if (url != null && url!.isNotEmpty) {
      final isWindowsPath = url!.length > 2 && url![1] == ':';
      final isUnixPath = url!.startsWith('/');

      if (isWindowsPath || isUnixPath) {
        return _withDecoration(
          context: context,
          child: Image.file(
            File(url!),
            width: noDecorations ? null : size,
            height: noDecorations ? null : size,
            fit: fit,
            cacheWidth: decodeWidth,
            cacheHeight: decodeHeight,
            errorBuilder: (_, __, ___) => _EmbeddedCoverArt(
              filePath: localFilePath,
              size: size,
              placeholder: placeholder,
              fit: fit,
              noDecorations: noDecorations,
              hintColor: hint,
              icon: icon,
            ),
          ),
          hintColor: hint,
        );
      }

      // Regular network URL
      return _withDecoration(
        context: context,
        child: Image.network(
          url!,
          width: noDecorations ? null : size,
          height: noDecorations ? null : size,
          fit: fit,
          errorBuilder: (_, __, ___) => _EmbeddedCoverArt(
            filePath: localFilePath,
            size: size,
            placeholder: placeholder,
            fit: fit,
            noDecorations: noDecorations,
            hintColor: hint,
            icon: icon,
          ),
        ),
        hintColor: hint,
      );
    }

    // ── No URL — try embedded cover art from the local file ────────────────
    if (localFilePath != null && localFilePath!.isNotEmpty) {
      return _EmbeddedCoverArt(
        filePath: localFilePath,
        size: size,
        placeholder: placeholder,
        fit: fit,
        noDecorations: noDecorations,
        hintColor: hint,
        icon: icon,
      );
    }

    return _withDecoration(
      context: context,
      child: placeholder,
      hintColor: hint,
    );
  }

  Color _parseCoverHint(String hint, Color fallback) {
    final hex = hint.replaceFirst('#', '');
    final padded = hex.length == 6 ? 'FF$hex' : hex.padLeft(8, '0');
    final value = int.tryParse(padded, radix: 16);
    if (value == null) return fallback;
    return Color(value);
  }

  Widget _withDecoration({
    required BuildContext context,
    required Widget child,
    required Color hintColor,
  }) {
    if (noDecorations) return child;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        color: hintColor,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: child,
      ),
    );
  }
}

// ─── EMBEDDED COVER ART (ID3v2 APIC parser) ───────────────────────────────────

class _EmbeddedCoverArt extends StatefulWidget {
  final String? filePath;
  final double size;
  final Widget placeholder;
  final BoxFit fit;
  final bool noDecorations;
  final Color hintColor;
  final IconData icon;

  const _EmbeddedCoverArt({
    required this.filePath,
    required this.size,
    required this.placeholder,
    required this.fit,
    required this.noDecorations,
    required this.hintColor,
    required this.icon,
  });

  @override
  State<_EmbeddedCoverArt> createState() => _EmbeddedCoverArtState();
}

class _EmbeddedCoverArtState extends State<_EmbeddedCoverArt> {
  Uint8List? _imageBytes;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _extract();
  }

  @override
  void didUpdateWidget(_EmbeddedCoverArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      _imageBytes = null;
      _loaded = false;
      _extract();
    }
  }

  Future<void> _extract() async {
    if (widget.filePath == null || widget.filePath!.isEmpty) {
      if (mounted) setState(() => _loaded = true);
      return;
    }

    try {
      final bytes = await extractEmbeddedCover(widget.filePath!);
      if (mounted) {
        setState(() {
          _imageBytes = bytes;
          _loaded = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return widget.placeholder;
    if (_imageBytes == null) return widget.placeholder;
    return Image.memory(
      _imageBytes!,
      width: widget.noDecorations ? null : widget.size,
      height: widget.noDecorations ? null : widget.size,
      fit: widget.fit,
      errorBuilder: (_, __, ___) => widget.placeholder,
    );
  }
}

// ─── PLACEHOLDER ──────────────────────────────────────────────────────────────

class _Placeholder extends StatelessWidget {
  final Color color;
  final bool isVideo;
  final IconData icon;
  final bool brandedPlaceholder;

  const _Placeholder({
    required this.color,
    this.isVideo = false,
    this.icon = Icons.music_note,
    this.brandedPlaceholder = true,
  });

  @override
  Widget build(BuildContext context) {
    if (isVideo) {
      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              color,
              color.withOpacity(0.7),
              const Color(0xFF1A1A2E),
            ],
          ),
        ),
        child: const Center(
          child: Icon(
            Icons.play_circle_fill,
            size: 24,
            color: Colors.white,
          ),
        ),
      );
    }
    return Container(
      color: color,
      child: Center(
        child: Icon(
          icon,
          size: 16,
          color: Colors.white.withValues(alpha: 0.6),
        ),
      ),
    );
  }
}
