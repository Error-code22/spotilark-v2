// Lark Player theme model and ThemeExtension
// Ported from spotilark-app v1 — ADD DON'T DELETE

import 'package:flutter/material.dart';
import 'lark_colors.dart';

/// Snapshot of a resolved Lark Player theme (palette + mode).
@immutable
class LarkTheme {
  final String id;          // e.g. 'default-day'
  final String palette;     // default | blue | green | orange | pink | purple | custom
  final bool isNight;
  final Color bgMain;
  final Color bgOverlay;
  final Color bgOverlayTop;
  final Color brandMain;
  final Color contentMain;
  final Color contentSoft;
  final Color contentWeak;
  final Color miniPlayerBg;

  const LarkTheme({
    required this.id,
    required this.palette,
    required this.isNight,
    required this.bgMain,
    required this.bgOverlay,
    required this.bgOverlayTop,
    required this.brandMain,
    required this.contentMain,
    required this.contentSoft,
    required this.contentWeak,
    this.miniPlayerBg = const Color(0xFF191919),
  });

  factory LarkTheme.fromPalette(LarkPalette p, String paletteName, bool isNight) {
    return LarkTheme(
      id: '$paletteName-${isNight ? 'night' : 'day'}',
      palette: paletteName,
      isNight: isNight,
      bgMain: p.bgMain,
      bgOverlay: p.bgOverlay,
      bgOverlayTop: p.bgOverlayTop,
      brandMain: p.brandMain,
      contentMain: p.contentMain,
      contentSoft: p.contentSoft,
      contentWeak: p.contentWeak,
      miniPlayerBg: p.miniPlayerBg,
    );
  }
}

/// Flutter ThemeExtension that carries the active [LarkPalette] into the
/// widget tree so any widget can access it via
/// `Theme.of(context).extension<LarkThemeExtension>()!.palette`.
class LarkThemeExtension extends ThemeExtension<LarkThemeExtension> {
  final LarkPalette palette;

  const LarkThemeExtension({required this.palette});

  Color get miniPlayerBg => palette.miniPlayerBg;

  @override
  LarkThemeExtension copyWith({LarkPalette? palette}) {
    return LarkThemeExtension(palette: palette ?? this.palette);
  }

  @override
  LarkThemeExtension lerp(LarkThemeExtension? other, double t) {
    if (other == null) return this;
    return LarkThemeExtension(
      palette: LarkPalette(
        bgMain:       Color.lerp(palette.bgMain,       other.palette.bgMain,       t)!,
        bgOverlay:    Color.lerp(palette.bgOverlay,    other.palette.bgOverlay,    t)!,
        bgOverlayTop: Color.lerp(palette.bgOverlayTop, other.palette.bgOverlayTop, t)!,
        brandMain:    Color.lerp(palette.brandMain,    other.palette.brandMain,    t)!,
        contentMain:  Color.lerp(palette.contentMain,  other.palette.contentMain,  t)!,
        contentSoft:  Color.lerp(palette.contentSoft,  other.palette.contentSoft,  t)!,
        contentWeak:  Color.lerp(palette.contentWeak,  other.palette.contentWeak,  t)!,
        miniPlayerBg: Color.lerp(palette.miniPlayerBg, other.palette.miniPlayerBg, t)!,
      ),
    );
  }
}
