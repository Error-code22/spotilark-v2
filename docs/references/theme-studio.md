# Theme studio idea (M3 Expressive)

_Status: idea only, not scheduled. Captured 2026-10-24 from Riff's onboarding
step "Choose your look" (<https://github.com/rootscripts/riff>, MIT, analyzed at
commit `ff5e41a`). This is a post-online/v2 design candidate, not part of M9 or
the offline v1 ship. The reference clone is kept outside the app repo; see
`C:\src\references\README.md`._

## What the screen does

- Four preset cards: Dark, Light, Discord, Light Purple.
- **Color Accent** — a 0–360° hue slider with a live label ("Purple (260°)").
- **Theme Brightness** — 0–100% light/dark tone preference.
- **Color Intensity** — 0–100% chroma/saturation.
- Each preset is previewed by a tiny app mockup, not a real screenshot.

## How it maps to Flutter

Flutter already exposes the M3 machinery this screen is built on:

- Presets and the live scrub = `ColorScheme.fromSeed(seedColor: ..., brightness:
  ..., dynamicSchemeVariant: ..., contrastLevel: ...)`.
- **Hue** = rotate the seed's hue in HCT. `material_color_utilities` (shipped
  with Flutter's `material` library) has `Hct`/`Hct.from(hue, chroma, tone)`.
  Rebuild the scheme from the new seed.
- **Intensity** = the seed's chroma and/or the scheme variant. Low chroma maps
  to `DynamicSchemeVariant.neutral`/`monochrome`; high maps to `vibrant` or
  `fidelity` for a seed-accurate vivid palette; `tonalSpot` is the default.
- **Brightness** = `Brightness.light`/`dark` plus `contrastLevel` (−1…1) for a
  softer or stronger tonal curve.
- The preview cards are just small widgets wrapped in their own `Theme`.

`DynamicSchemeVariant` in the current SDK includes `tonalSpot`, `fidelity`,
`monochrome`, `neutral`, `vibrant`, `expressive`, `content`, `rainbow` and
`fruitSalad`, so the whole preset row can be generated without a custom colour
engine.

## Fit with Spotilark today

- `lib/core/theme/app_theme.dart` already calls
  `ColorScheme.fromSeed(seedColor: palette.accent, brightness: ...)`, and
  `accentProvider` makes the accent runtime-swappable.
- Gap: `SpotilarkPalette` hardcodes `background`, `surface`, `contentMain` and
  `contentWeak` per brightness. A theme studio needs those derived from the same
  seed/tonal palette so intensity and brightness move the whole surface stack,
  not just `primary`.
- The existing Theme page (mode, accent, font size, cover shape, wallpaper) is
  the natural home; this extends it rather than replacing it.
- No new package is required for a basic version; `material_color_utilities` is
  already a Flutter dependency.

## Scope note

Do not build this during the offline v1 / M9 window. It belongs after the online
features, and it should stay a Theme-page addition — not a redesign of the
player, library, or the Lark-derived layout.
