# SPOTILARK — Progress Log

> ### 🔒 APPEND-ONLY RULE
> **ADD, NEVER DELETE.**
> Entries are permanent. New entries go at the **bottom**, oldest at the top.
> If something turned out to be wrong, **strike it** (`~~like this~~`) and add a correction below —
> you do not remove it. The record of what we tried and why is the whole point of this file.
> Companion: **`PLAN.md`** (the decisions) — also never deleted.

### How to add an entry

```
## YYYY-MM-DD — Session N: <one-line title>
**Built:**        what now exists that didn't before
**Decisions:**    any new decision, with a reason (link to PLAN.md § if it changes foundation)
**Learned:**      anything surprising / any correction to a previous belief
**Blocked on:**   what's stopping the next step (or "nothing")
**Next:**         the very next action, concrete enough to start without thinking
```

---

# LOG

---

## 2026-10-16 — Session 1: Foundation locked, project created

**Built:**
- This project folder `C:\src\spotilark` created from scratch (clean slate — the old
  `C:\src\spotilark-app` is kept untouched as reference only, with its git history).
- `PLAN.md` — full project plan with locked foundation decisions, architecture rules,
  feature scope (v1/v2/v3) and a 10-milestone build order.
- This `PROGRESS.md` — append-only log.
- Lark Player fully reverse-engineered beforehand; its spec, assets, palettes and decoded
  player animation graph are all extracted and referenced from `PLAN.md` §6.

**Decisions:**
| # | Decision | Reason |
|---|---|---|
| 1 | **Local-first storage**, cloud is a background sync layer | Old Spotilark was cloud-first and the UI waited on network — that was the #1 cause of it feeling slow. Lark Player is local-first and instant. Cloud stays "not optional, later" to keep the door open for a future Spotify-library importer. |
| 2 | **Keep Supabase + Railway as-is** | Already built and working. Zero backend work in v1; focus everything on the app. |
| 3 | **Music = `just_audio` + `audio_service`** | Best cross-platform support (Android/iOS/Windows/Linux/Web), proper lock-screen/notification, and it exposes the audio session id the EQ needs. |
| 4 | **Video = `media_kit`** | libmpv backend = best format coverage, and it supports Web via WASM so nothing needs re-architecting later. |
| 5 | **Only ONE audio engine** | The old app shipped both `just_audio` *and* `media_kit` as audio engines, both initialising. Banned here. |
| 6 | **`just_audio_background` is banned** | It fights `audio_service` over the MediaSession → duplicated notifications, broken lock screen. |
| 7 | **State management = Riverpod** | Old app had 151 `notifyListeners()` calls across 7 `ChangeNotifier`s → rebuild storms at 4×/second on the position stream. Riverpod scopes rebuilds to the exact widget that needs the value. |
| 8 | **EQ is wired for real on Android in v1** | `android.media.audiofx.Equalizer` via Kotlin platform channel, bound to just_audio's audio session id. iOS/desktop/web designed but v2/v3. **Never ship a decorative slider** — the old app's 10-band EQ did nothing, which was its worst sin. |
| 9 | **v1 scope = offline core only** | Local library, playback, playlists, synced LRC lyrics, wired EQ, video, search, settings, sleep timer, multi-select. No cloud, no auth, no YouTube, no Connect, no social. |
| 10 | **Connect protocol deferred to v2** | ~4,400 lines of custom RPC/sync (`connect_server` / `connect_client` / `connect_protocol` / `connect_provider`). Self-contained and worth discussing properly before committing to a design. |
| 11 | **Accent colour is a runtime value, never a hex literal** | Lark lesson from live-device testing: the UI shipped blue while the spec said `#FFCD22`, because a theme picker swaps the accent at runtime. |

**Learned:**
- The old Spotilark carried **two audio engines** and a per-track `palette_generator` call (GPU→CPU
  pixel readback on the main isolate, on every track change) — both real, measurable jank sources.
- `home_screen.dart` had grown to **2,560 lines with 10+ classes** in it, and `now_playing_screen.dart`
  to 2,413. A 400-line hard cap is now an architecture rule (PLAN.md §3.4).
- The old repo carried **4.76 GB** in `build/` and **609 MB** in `dist/`, plus a nested duplicate
  project folder. None of that is carried over.
- Spotilark's Connect layer is genuinely a startup's worth of work — worth preserving and
  redesigning properly rather than losing.

**Blocked on:** nothing.

**Next:** `M0 — Foundation`. Scaffold the Flutter project (`flutter create`), wire Riverpod +
go_router + theme + SQLite (drift) skeleton, boot a placeholder screen on the phone over ADB.

---

## 2026-10-16 — Session 2: Floor facts, the tablet, and legal safety

**Built:**
- `PLAN.md` §2.7 corrected/expanded: **Min Android = API 24 (Flutter 3.38 hard floor)**.
- `PLAN.md` §4.4 added: old **Android 4.0 tablet → remote-control web page**, phone plays, tab controls.
- `PLAN.md` §4b added: **asset & identity policy** (Lark design knowledge ✅ / Lark literal assets + name ❌).
- `PLAN.md` §6b added: **9 known risks** (battery kill, scoped storage, desktop EQ gap, leaked
  secrets, big libraries, notification permission, dual audio engines, palette extraction, asset slip).

**Decisions:**
| # | Decision | Reason |
|---|---|---|
| 12 | **No Android 4.x support** (floor stays API 24) | Flutter 3.38 engine minimum is API 24; older Flutter bottoms at API 21. Android 4.x = API 14/15. Not configurable — no `build.gradle` workaround exists. Recorded honestly instead of pretending. |
| 13 | **Old tablet = remote control via Connect, not a playback client** | It can't run Flutter anyway, and a table-side controller is exactly what the Connect protocol (~4,400 lines) was built for. Phone hosts, tablet browses a deliberately old-school HTML page (Android 4.0 browser = no ES6). |
| 14 | **Lark-derived literal assets are placeholders-only, never shipped** | Layout/motion/colour-system are ideas & methods (safe); icons, fonts, Lottie JSONs, logo, name are protected expression (not safe). Build is safe-by-default: publishing later = swap assets + name, no rewrite. |
| 15 | **`LarkPlayer-Rebuild\assets\` is reference-only** | Prevents accidental copy into `spotilark\assets\`. The extracted assets stay where they are, for study. |
| 16 | **Battery-optimization / "prevent music stop" screen is mandatory (M8)** | #1 thing new music apps get wrong; Lark ships a whole screen for it (`bg_opt` / `playback_protect`). Music *will* stop randomly without it. |

**Learned:**
- Flutter 3.38 also requires **Java 17**, AGP 8.11.1, Gradle 8.14 — relevant when the machine's
  JDK-24 needs checking against Gradle (OpenCode may need a restart for heap caps anyway).
- Only one device is currently on ADB: `SM-A207F` (Android 11). **The old tab is not connected** —
  getting its exact Android version is an open item that could supersede decision 13.
- The legal answer is more reassuring than feared: 95% of "what makes Lark feel like Lark"
  (structure, navigation, motion, interaction) is functional/utilitarian and not protected.
  The actual risk was self-inflicted: we *extracted* Lark's real icons/fonts/Lotties — now quarantined.
- The user's four questions this session were: explain Riverpod, Android 4.0+?, what am I missing,
  and "will it be a 1:1 UI/UX clone?" — all answered and recorded above.

**Blocked on:** nothing.

**Next:** `M0 — Foundation` (unchanged). Plus two small user actions when convenient:
1. Plug the old tablet into ADB so I can read its exact Android version.
2. Rotate the leaked Supabase + Genius secrets from the old repo's git history.

---
