# Logo sources

Raw design files for the Spotilark v2 mark, kept for provenance. The build does
**not** read this folder — the shipped assets are generated from these files and
committed separately.

## Shipped master

- `final-logo-1.png` — 1024×1024, 24-bit RGB, no alpha, near-black background.
  This is the master used for the launcher icon, the no-cover placeholder and
  the About page logo.

Derived, committed assets:

| Output | Path |
|---|---|
| Branding master | `assets/branding/spotilark_icon_1024.png` |
| No-cover placeholder | `assets/images/cover_placeholder.png` (512×512) |
| Adaptive foreground | `android/app/src/main/res/drawable-nodpi/ic_launcher_foreground.png` (432×432) |
| Legacy icons | `android/app/src/main/res/mipmap-*/ic_launcher.png` (48–192 px) |
| Windows icon | `windows/runner/resources/app_icon.ico` (16–256 px, mark cropped/scaled to ~78% width) |

The adaptive-icon background is `#000000` (`android/app/src/main/res/values/colors.xml`).
The Windows icon uses tighter framing than the 1024 master: the dark padding is
removed and the mark is scaled up so it reads at taskbar sizes next to other apps.

## Other files

- `final-logo-1.svg` — a VTracer auto-trace of the PNG. It is **not** a clean
  designer vector: the first path is a full-canvas black rectangle and the
  curves carry trace noise. Do not edit it as the source of truth.
- `final-logo.jpg` — lossy duplicate of `final-logo-1.png`; redundant.
- `Gemini_Generated_Image_*.jpg`, `spotilark logo v2*.jpg` — earlier
  exploration, not used in the build.
- `Screenshot 2026-10-20 153806.png` — the reference image for the About page
  "The mark" copy.

## If the logo changes

1. Replace `final-logo-1.png` (keep it square, 1024×1024).
2. Regenerate the four outputs above from it.
3. Keep the mark inside the adaptive-icon safe zone (the current mark is about
   59% of the canvas).
4. A future white or transparent variant must be exported separately — the
   current PNG has the black background baked in, and thresholding it produces
   blobs rather than a clean outline.
