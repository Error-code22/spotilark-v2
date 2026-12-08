// Lark Player color token system — 12 palettes (Day/Night × 6 hues)
// Ported from spotilark-app v1 — ADD DON'T DELETE

import 'package:flutter/material.dart';

/// Immutable data class holding all 7 Lark Player color tokens for one palette.
@immutable
class LarkPalette {
  final Color bgMain;
  final Color bgOverlay;
  final Color bgOverlayTop;
  final Color brandMain;
  final Color contentMain;
  final Color contentSoft;
  final Color contentWeak;
  final Color miniPlayerBg;

  const LarkPalette({
    required this.bgMain,
    required this.bgOverlay,
    required this.bgOverlayTop,
    required this.brandMain,
    required this.contentMain,
    required this.contentSoft,
    required this.contentWeak,
    this.miniPlayerBg = const Color(0xFF191919),
  });
}

// ─── DAY PALETTES ─────────────────────────────────────────────────────────────

const larkDayDefault = LarkPalette(
  bgMain:       Color(0xFFF2F4F5),
  bgOverlay:    Color(0xFFFFFFFF),
  bgOverlayTop: Color(0xFFE8ECEE),
  brandMain:    Color(0xFF2596FF),
  contentMain:  Color(0xFF0A0A0A),
  contentSoft:  Color(0x800A0A0A),
  contentWeak:  Color(0x4D0A0A0A),
);

const larkDayBlue = LarkPalette(
  bgMain:       Color(0xFFE2EEFA),
  bgOverlay:    Color(0xFFFFFFFF),
  bgOverlayTop: Color(0xFFCCDFF5),
  brandMain:    Color(0xFF2596FF),
  contentMain:  Color(0xFF041525),
  contentSoft:  Color(0x80041525),
  contentWeak:  Color(0x4D041525),
);

const larkDayGreen = LarkPalette(
  bgMain:       Color(0xFFE2F8EE),
  bgOverlay:    Color(0xFFFFFFFF),
  bgOverlayTop: Color(0xFFCCF0DC),
  brandMain:    Color(0xFF14EA86),
  contentMain:  Color(0xFF042516),
  contentSoft:  Color(0x80042516),
  contentWeak:  Color(0x4D042516),
);

const larkDayOrange = LarkPalette(
  bgMain:       Color(0xFFFAE8E2),
  bgOverlay:    Color(0xFFFFFFFF),
  bgOverlayTop: Color(0xFFF5D0C5),
  brandMain:    Color(0xFFFB7746),
  contentMain:  Color(0xFF250D04),
  contentSoft:  Color(0x80250D04),
  contentWeak:  Color(0x4D250D04),
);

const larkDayPink = LarkPalette(
  bgMain:       Color(0xFFFAE2EE),
  bgOverlay:    Color(0xFFFFFFFF),
  bgOverlayTop: Color(0xFFF5C5DC),
  brandMain:    Color(0xFFFF4D8B),
  contentMain:  Color(0xFF250412),
  contentSoft:  Color(0x80250412),
  contentWeak:  Color(0x4D250412),
);

const larkDayPurple = LarkPalette(
  bgMain:       Color(0xFFEEE2FA),
  bgOverlay:    Color(0xFFFFFFFF),
  bgOverlayTop: Color(0xFFDCC5F5),
  brandMain:    Color(0xFF8B46FF),
  contentMain:  Color(0xFF150425),
  contentSoft:  Color(0x80150425),
  contentWeak:  Color(0x4D150425),
);

// ─── NIGHT PALETTES ───────────────────────────────────────────────────────────

const larkNightDefault = LarkPalette(
  bgMain:       Color(0xFF0A0A0A),
  bgOverlay:    Color(0xFF191919),
  bgOverlayTop: Color(0xFF222324),
  brandMain:    Color(0xFF2596FF),
  contentMain:  Color(0xFFF3F6F8),
  contentSoft:  Color(0x99F3F6F8),
  contentWeak:  Color(0x5CF3F6F8),
);

const larkNightBlue = LarkPalette(
  bgMain:       Color(0xFF12202E),
  bgOverlay:    Color(0xFF1A2D3E),
  bgOverlayTop: Color(0xFF223040),
  brandMain:    Color(0xFF2596FF),
  contentMain:  Color(0xFFF3F6F8),
  contentSoft:  Color(0x99F3F6F8),
  contentWeak:  Color(0x5CF3F6F8),
);

const larkNightGreen = LarkPalette(
  bgMain:       Color(0xFF16271F),
  bgOverlay:    Color(0xFF1E3329),
  bgOverlayTop: Color(0xFF243D30),
  brandMain:    Color(0xFF12C371),
  contentMain:  Color(0xFFF0FBF6),
  contentSoft:  Color(0x99F0FBF6),
  contentWeak:  Color(0x5CF0FBF6),
);

const larkNightOrange = LarkPalette(
  bgMain:       Color(0xFF2A1810),
  bgOverlay:    Color(0xFF3A2218),
  bgOverlayTop: Color(0xFF442A1E),
  brandMain:    Color(0xFFFF6B35),
  contentMain:  Color(0xFFFBF0EC),
  contentSoft:  Color(0x99FBF0EC),
  contentWeak:  Color(0x5CFBF0EC),
);

const larkNightPink = LarkPalette(
  bgMain:       Color(0xFF2A1020),
  bgOverlay:    Color(0xFF3A1A2E),
  bgOverlayTop: Color(0xFF44203A),
  brandMain:    Color(0xFFFF4D8B),
  contentMain:  Color(0xFFFBECF4),
  contentSoft:  Color(0x99FBECf4),
  contentWeak:  Color(0x5CFBECf4),
);

const larkNightPurple = LarkPalette(
  bgMain:       Color(0xFF1E1028),
  bgOverlay:    Color(0xFF2A1A38),
  bgOverlayTop: Color(0xFF342044),
  brandMain:    Color(0xFF9B5FFF),
  contentMain:  Color(0xFFF4ECfB),
  contentSoft:  Color(0x99F4ECfB),
  contentWeak:  Color(0x5CF4ECfB),
);

// ─── STITCH "SONIC DARK" PALETTE ─────────────────────────────────────────────
// Material3-derived from Stitch design system. OLED-optimized "Lights Out" aesthetic.

const larkNightSonic = LarkPalette(
  bgMain:       Color(0xFF0A0A0A),
  bgOverlay:    Color(0xFF131313),
  bgOverlayTop: Color(0xFF1E1E1E),
  brandMain:    Color(0xFF2596FF),
  contentMain:  Color(0xFFE5E2E1),
  contentSoft:  Color(0x80E5E2E1),
  contentWeak:  Color(0x4DE5E2E1),
  miniPlayerBg: Color(0xFF1A2E1A),
);

// ─── PALETTE LOOKUP HELPERS ───────────────────────────────────────────────────

/// Returns the [LarkPalette] for the given [palette] name and [isNight] flag.
LarkPalette larkPaletteFor(String palette, bool isNight) {
  if (isNight) {
    return switch (palette) {
      'blue'   => larkNightBlue,
      'green'  => larkNightGreen,
      'orange' => larkNightOrange,
      'pink'   => larkNightPink,
      'purple' => larkNightPurple,
      'sonic'  => larkNightSonic,
      _        => larkNightDefault,
    };
  } else {
    return switch (palette) {
      'blue'   => larkDayBlue,
      'green'  => larkDayGreen,
      'orange' => larkDayOrange,
      'pink'   => larkDayPink,
      'purple' => larkDayPurple,
      _        => larkDayDefault,
    };
  }
}

/// All 12 palettes as an ordered list: [day, night] pairs for each hue.
const List<({String name, bool isNight, LarkPalette palette})> kAllLarkPalettes = [
  (name: 'default', isNight: false, palette: larkDayDefault),
  (name: 'default', isNight: true,  palette: larkNightDefault),
  (name: 'blue',    isNight: false, palette: larkDayBlue),
  (name: 'blue',    isNight: true,  palette: larkNightBlue),
  (name: 'green',   isNight: false, palette: larkDayGreen),
  (name: 'green',   isNight: true,  palette: larkNightGreen),
  (name: 'orange',  isNight: false, palette: larkDayOrange),
  (name: 'orange',  isNight: true,  palette: larkNightOrange),
  (name: 'pink',    isNight: false, palette: larkDayPink),
  (name: 'pink',    isNight: true,  palette: larkNightPink),
  (name: 'purple',  isNight: false, palette: larkDayPurple),
  (name: 'purple',  isNight: true,  palette: larkNightPurple),
  (name: 'sonic',   isNight: true,  palette: larkNightSonic),
];
