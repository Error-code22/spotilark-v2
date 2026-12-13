import 'package:flutter/material.dart';

/// Measured layout, stroke, shadow and motion values for the UI pass.
///
/// These numbers come from a read of the MIT-licensed ZYX player
/// (github.com/henrywizzrd/zyx) — reference only, no code copied. The palette
/// stays Spotilark's own (`LarkThemeExtension`); this file only centralises the
/// geometry/motion values that used to be literals scattered per screen.
///
/// Rule of thumb: a new screen reads from here first, and only falls back to a
/// literal when the value is genuinely one-off.
class LarkTokens {
  LarkTokens._();

  // ---------------------------------------------------------------- spacing

  /// Vertical rhythm steps. Cards use [space3] (12) inside and [space4] (16)
  /// between grid items; list rows use [space2] (8) between cover and text.
  static const double space1 = 4;
  static const double space2 = 8;
  static const double space3 = 12;
  static const double space4 = 16;
  static const double space5 = 20;
  static const double space6 = 24;
  static const double space7 = 32;

  /// Horizontal page padding used by every full-screen scroll view.
  static const double pagePadding = 16;

  /// Gap between a stacked dock/mini-player and the content above it.
  static const double stackGap = 8;

  // ----------------------------------------------------------------- radii

  /// Chips and small buttons (ZYX `borderRadius: 14`).
  static const BorderRadius chipRadius = BorderRadius.all(Radius.circular(14));

  /// Sticker cards: album / playlist / folder tiles.
  static const BorderRadius cardRadius = BorderRadius.all(Radius.circular(18));

  /// Cover art inside a row (ZYX `popThumb(radius: 9)`).
  static const BorderRadius thumbRadius = BorderRadius.all(Radius.circular(9));

  /// Bottom sheets and dialogs.
  static const BorderRadius sheetRadius = BorderRadius.all(Radius.circular(28));

  /// Fully rounded pills and pills-shaped avatars.
  static const BorderRadius pillRadius = BorderRadius.all(Radius.circular(999));

  /// Height of the pill mini-player itself (the strip around it is 68).
  static const double pillHeight = 52;

  // ---------------------------------------------------------------- strokes

  /// Hairline dividers and subtle outlines.
  static const double strokeHairline = 1;

  /// Standard outline on sticker cards.
  static const double strokeThin = 1.5;

  /// Bold outline for the "sticker" look (ZYX `line: bold`).
  static const double strokeBold = 2.5;

  // ---------------------------------------------------------------- shadows

  /// Soft elevation for normal cards (opaque, no blur tricks).
  static const List<BoxShadow> shadowSoft = <BoxShadow>[
    BoxShadow(offset: Offset(0, 1.75), blurRadius: 3.5, color: Color(0x73000000)),
    BoxShadow(offset: Offset(0, 11.2), blurRadius: 29.4, color: Color(0x52000000)),
  ];

  /// Lighter variant for surfaces that already sit on a tinted background.
  static const List<BoxShadow> shadowSoftLight = <BoxShadow>[
    BoxShadow(offset: Offset(0, 0.96), blurRadius: 1.93, color: Color(0x40000000)),
    BoxShadow(offset: Offset(0, 6.16), blurRadius: 16.17, color: Color(0x2E000000)),
  ];

  /// Hard offset shadow, no blur — the sticker card look. Pair with
  /// [strokeBold] in the same colour.
  static List<BoxShadow> shadowHard(double offset, Color color) => <BoxShadow>[
    BoxShadow(offset: Offset(offset, offset), color: color),
  ];

  /// Inset-style rim highlight, approximated with a 1px inner border.
  static BorderSide rim(Color color) =>
      BorderSide(color: color, width: strokeHairline);

  // ----------------------------------------------------------------- motion

  /// Press feedback: shrink fast, release slower (ZYX 90ms / 160ms).
  static const Duration pressIn = Duration(milliseconds: 90);
  static const Duration pressOut = Duration(milliseconds: 160);
  static const double pressScale = 0.93;

  /// Mini-player emerging from the dock, and sheets sliding up.
  static const Duration emerge = Duration(milliseconds: 320);
  static const Curve emergeCurve = Curves.easeOutCubic;

  /// Cross-fades: lyric line change, artwork swap.
  static const Duration crossfade = Duration(milliseconds: 300);
  static const Curve crossfadeCurve = Curves.easeOutQuad;

  /// Small icon morphs (play ↔ pause).
  static const Duration iconMorph = Duration(milliseconds: 220);

  /// Seek bar while dragging (ZYX `SEEK_GLIDE`).
  static const Duration seekGlide = Duration(milliseconds: 260);
  static const Cubic seekGlideCurve = Cubic(0.23, 1, 0.32, 1);

  // ----------------------------------------------------------------- lyrics

  /// Active lyric line. ZYX uses 30/38 at w800 with a white glow.
  static const double lyricSize = 30;
  static const double lyricLineHeight = 38;
  static const FontWeight lyricWeight = FontWeight.w800;
  static const double lyricGlowBlur = 12;
  static const double lyricGlowAlpha = 0.55;

  /// Capsule drawn behind the active line in the "marker" style.
  static const BorderRadius lyricCapsuleRadius =
      BorderRadius.all(Radius.circular(12));
  static const double lyricCapsuleOffset = 4;

  /// Poll interval for synced lyrics, and how early a line lights up.
  static const Duration lyricTick = Duration(milliseconds: 80);
  static const Duration lyricLead = Duration(milliseconds: 200);

  // ------------------------------------------------------------------- vinyl

  /// Record speed in revolutions per minute (ZYX `RPM = 3`).
  static const double vinylRpm = 3;

  /// Seconds per full turn, for an [AnimationController] duration.
  static const Duration vinylTurn = Duration(seconds: 20);

  /// Cover label diameter as a fraction of the disc diameter.
  static const double vinylLabelRatio = 0.84;

  /// Seek arc sits this far outside the disc rim; timestamps this far outside
  /// the arc.
  static const double vinylArcGap = 18;
  static const double vinylTimeGap = 14;

  /// The arc is a 3/4 circle, trimmed by 1/8 at each end.
  static const double vinylArcTrim = 0.125;
}
