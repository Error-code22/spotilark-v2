import 'package:flutter/material.dart';

import 'lark_colors.dart';
import 'lark_theme.dart';

/// Runtime-swappable accent + semantic colour tokens.
///
/// Lark lesson (PLAN.md decision 11): the accent is a runtime value, not a hex
/// literal. It is carried in this [ThemeExtension] so any widget can read the
/// current accent via `Theme.of(context).extension<SpotilarkPalette>()` and a
/// theme picker can swap it live.
class SpotilarkPalette extends ThemeExtension<SpotilarkPalette> {
  const SpotilarkPalette({
    required this.accent,
    required this.background,
    required this.surface,
    required this.contentMain,
    required this.contentWeak,
  });

  /// Brand accent — factory default is Lark's yellow, but swappable at runtime.
  final Color accent;
  final Color background;
  final Color surface;
  final Color contentMain;
  final Color contentWeak;

  /// Factory default (PLAN.md §1.1b): Lark's brand yellow.
  static const Color defaultAccent = Color(0xFFFFCD22);

  @override
  SpotilarkPalette copyWith({
    Color? accent,
    Color? background,
    Color? surface,
    Color? contentMain,
    Color? contentWeak,
  }) {
    return SpotilarkPalette(
      accent: accent ?? this.accent,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      contentMain: contentMain ?? this.contentMain,
      contentWeak: contentWeak ?? this.contentWeak,
    );
  }

  @override
  SpotilarkPalette lerp(SpotilarkPalette? other, double t) {
    if (other == null) return this;
    return SpotilarkPalette(
      accent: Color.lerp(accent, other.accent, t)!,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      contentMain: Color.lerp(contentMain, other.contentMain, t)!,
      contentWeak: Color.lerp(contentWeak, other.contentWeak, t)!,
    );
  }
}

/// Builds [ThemeData] for light and dark.
///
/// v2 keeps [SpotilarkPalette] for the accent/surface tokens, and now also
/// carries a [LarkThemeExtension] so any widget can read the full 12-palette
/// Lark system via `Theme.of(context).extension<LarkThemeExtension>()`.
class AppTheme {
  AppTheme._();

  static ThemeData light({Color accent = SpotilarkPalette.defaultAccent}) =>
      _base(
        brightness: Brightness.light,
        palette: SpotilarkPalette(
          accent: accent,
          background: const Color(0xFFFFFFFF),
          surface: const Color(0xFFF5F5F5),
          contentMain: const Color(0xDE000000),
          contentWeak: const Color(0x8A000000),
        ),
        larkPalette: larkDayDefault,
        isNight: false,
      );

  static ThemeData dark({Color accent = SpotilarkPalette.defaultAccent}) =>
      _base(
        brightness: Brightness.dark,
        palette: SpotilarkPalette(
          accent: accent,
          background: const Color(0xFF121212),
          surface: const Color(0xFF1E1E1E),
          contentMain: const Color(0xFFFFFFFF),
          contentWeak: const Color(0xB3FFFFFF),
        ),
        larkPalette: larkNightDefault,
        isNight: true,
      );

  /// Builds a full [ThemeData] from a [LarkPalette] using the Lark token
  /// system (bgMain, bgOverlay, brandMain, contentMain/Soft/Weak).
  static ThemeData fromLarkPalette(LarkPalette palette, bool isNight) {
    final brightness = isNight ? Brightness.dark : Brightness.light;
    return _base(
      brightness: brightness,
      palette: SpotilarkPalette(
        accent: palette.brandMain,
        background: palette.bgMain,
        surface: palette.bgOverlay,
        contentMain: palette.contentMain,
        contentWeak: palette.contentWeak,
      ),
      larkPalette: palette,
      isNight: isNight,
    );
  }

  static ThemeData _base({
    required Brightness brightness,
    required SpotilarkPalette palette,
    required LarkPalette larkPalette,
    required bool isNight,
  }) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: palette.accent,
      brightness: brightness,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: palette.background,
      extensions: [
        palette,
        LarkThemeExtension(palette: larkPalette),
      ],
    );
  }

  /// All 12 Lark palettes (day/night pairs) for a theme picker.
  static List<({String name, bool isNight, LarkPalette palette})> get allLarkPalettes =>
      kAllLarkPalettes;
}
