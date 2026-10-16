# Plan 8 — Groq AI Lyrics Sync (research spike)

**Status:** RESEARCH ONLY — no app code was changed.
**As-of / sources checked:** 2026-10-04 (all URLs fetched or searched on this date unless noted).
**Goal:** Use Groq Whisper to fix lyric *timing* (long intros, missing songs, wrong-version matches) that LRCLIB/Genius cannot fix.

Existing hooks this must plug into (read 2026-10-04, read-only):

| Piece | Location | Relevant detail |
|---|---|---|
| Fetch pipeline | `lib/services/lyrics_service.dart:265` | LRCLIB synced → Genius plain → `autoSync()` → Lyrics.ovh |
| Duration gate | `lib/services/lyrics_service.dart:279` | synced LRCLIB rejected if `duration diff > 4.0s` (wrong-version guard) |
| File cache | `lib/services/lyrics_service.dart:713` | `getApplicationDocumentsDirectory()/lyrics/<trackId>.lrc` (`cacheLyrics`/`getCachedLyrics`) |
| Manual nudge | `lib/services/lyrics_service.dart:735` | per-track `sync_offset_<trackId>` in SharedPreferences, seconds, +ve = later |
| LRC codec | `lib/services/lyrics_service.dart:643,689` | `parseLrc()` / `serializeLrc()` — reuse verbatim |
| Normalization | `lib/services/lyrics_service.dart:153` | `normalizeForMatch()` — reuse for alignment |
| Local audio file | `audio_handler.dart:102` (local path/`file://`), `audio_cache_service.dart:63` (`cachedPath` for cloud), `yt_dlp_spawner.dart:78` (downloaded YT) | AI Sync must gate on "we have a real local file" |

---

## 1. Groq API: endpoints, models, request shape, timestamps

**Endpoints (OpenAI-compatible):**
- Transcription: `https://api.groq.com/openai/v1/audio/transcriptions`
- Translation: `https://api.groq.com/openai/v1/audio/translations` (not useful for us)
- Source: https://console.groq.com/docs/speech-to-text (checked 2026-10-04)

**Models (2026):**

| Model ID | Cost/hour | Speed factor | WER | Notes |
|---|---|---|---|---|
| `whisper-large-v3-turbo` | $0.04 | 216× | 12% | best price/perf; **no** translation support |
| `whisper-large-v3` | $0.111 | 189× | 10.3% | recommended when accuracy matters (our case) |
| `distil-whisper-large-v3-en` | $0.02 | ~250× | ~13% | English only; **not listed** in the current rate-limit table — treat as unavailable unless it appears in your console's model list |

Sources: https://console.groq.com/docs/speech-to-text, https://console.groq.com/docs/model/whisper-large-v3-turbo, https://groq.humain.ai/GroqDocs/Groq%20ASR%20Model%20Guide.pdf (2025-01-20 figures).

**Request shape:** `multipart/form-data` (or `url` instead of `file`):

| Field | Type | Notes |
|---|---|---|
| `file` | file | `flac, mp3, mp4, mpeg, mpga, m4a, ogg, wav, webm` — covers our MP3/M4A |
| `url` | string | alternative to `file`; supports **base64URL** (useful for a JSON proxy) |
| `model` | string | required |
| `response_format` | `json` \| `verbose_json` \| `text` | **must be `verbose_json` for timestamps** |
| `timestamp_granularities[]` | `segment`, `word`, or both | **only honored with `verbose_json`**; `segment` = default, adds full segment metadata (`avg_logprob`, `compression_ratio`, `no_speech_prob`); `word` = only `{word,start,end}`; both = include both arrays |
| `language` | ISO-639-1 | e.g. `en` — improves accuracy + latency |
| `temperature` | float | keep `0` |
| `prompt` | string | max **224 tokens**; use for spelling/lyric context |

So yes: **word-level timestamps and segment ("sentence") timestamps are both supported on Groq in 2026**, same as OpenAI's `timestamp_granularities`. Verbose segments are the "sentence timestamps" equivalent — there is no separate sentence API.

Response (verbose_json) contains `text`, `duration`, `segments[]` (with `start/end/text/no_speech_prob/avg_logprob/compression_ratio`) and `words[]` when word granularity requested.

Sources: https://console.groq.com/docs/speech-to-text (checked 2026-10-04), https://github.com/groq/groq-python/blob/main/src/groq/resources/audio/transcriptions.py, https://groq.com/blog/build-fast-with-word-level-timestamping.

**Quirks worth knowing:**
- Minimum billed length **10 s per request** (still billed if shorter). Source: speech-to-text docs + Humain ASR guide.
- Groq downsamples to 16 kHz mono server-side; recommended ffmpeg pre-step for big files (`-ar 16000 -ac 1 -c:a flac`) — we don't need it under 25 MB. Source: speech-to-text docs.
- Official docs say min file length 0.01 s; the Humain ASR PDF says "whisper requires a minimum of 30 s (padded)". Not a practical issue for full songs.

---

## 2. Limits: file size, free tier, pricing

**Max file size:** **25 MB on the free tier**, **100 MB on the Developer (paid) tier** — this is the headline constraint for our "MP3/M4A up to ~50 MB" files. Over-limit → use the `url` param or chunk. Source: https://console.groq.com/docs/speech-to-text (checked 2026-10-04).

**Free tier (Whisper, as of 2026-10-04):**

| Metric | Free limit | Meaning for us |
|---|---|---|
| Max upload size | **25 MB** | ~50 MB library files must be downsampled or the track skipped (or use `url`) |
| RPM (requests/min) | **20** | serial one-at-a-time use is fine |
| RPD (requests/day) | **2,000** | never the binding constraint |
| ASH (audio seconds/hour) | **7,200 s (2 h/hour)** | ~30 songs/hour sustained |
| **ASD (audio seconds/day)** | **28,800 s (8 h/day)** | **≈ 120 four-minute songs per day** ← the real daily cap |
| Min billed length | 10 s/request | irrelevant for full songs |

Notes/verification: `console.groq.com/docs/rate-limits` shows the whisper rows as `20 RPM / 2K RPD / 7.2K ASH / 28.8K ASD` (fetched 2026-10-04). The page text says the table is "the base limits for the Developer plan" — the same whisper numbers are reported by third parties as the **Free Plan Limits** too (https://klymentiev.com/blog/groq-pricing 2026-09-11; https://www.grizzlypeaksoftware.com/articles/p/groq-api-free-tier-limits-in-2026; https://apio.sh/apis/groq-speech-to-text). Authoritative value for *your* org: https://console.groq.com/settings/limits. Limits are **per organization**, not per key (so a second key does not help).

**Pricing (paid):**
- `whisper-large-v3-turbo`: **$0.04 / audio-hour** → a 4-min song = **$0.0027**
- `whisper-large-v3`: **$0.111 / audio-hour** → a 4-min song = **$0.0074**
- 10-second minimum billing per request. Sources: speech-to-text docs, https://www.usagepricing.com/blueprint/groq (2026-08-27), https://console.groq.com/docs/models.
- Developer plan = credit card on file, no minimum spend, ~10× rate limits + 25% token discount. Source: https://www.cloudzero.com/blog/groq-pricing/ (2026-05-04).

**Bottom line:** free tier ≈ 120 songs/day — more than enough for a manual/opt-in feature; paid is only needed if we ever auto-sync an entire library in the background (>120 tracks/day).

---

## 3. Latency

- Groq publishes **189×–216× real-time speed factor** → a 4-minute (240 s) track is ~**1.1–1.5 s of server compute**; Artificial Analysis measured 164× (10-min file in 3.7 s) and later 299× for large-v3. Sources: https://groq.com/blog/groq-runs-whisper-large-v3-at-a-164x-speed-factor..., https://groq.humain.ai/largest-most-capable-asr-model-now-faster-on-groqcloud (2025-01-24), https://console.groq.com/docs/speech-to-text.
- Independent round-trip measurements: 60 s clip ≈ **380 ms**, median 637 ms across runs (https://dev.to/howmindswork/groq-vs-openai-whisper-real-benchmarks-for-voice-transcription-2026-46lk, 2026-05-07; https://github.com/charlesnchr/stt-benchmark).
- Word-level granularity adds a little latency (Groq docs: "generating word timestamps incurs additional latency").
- **Practical expectation for a 4-min MP3 on mobile: ~2–8 s end-to-end**, dominated by *uploading* a 3–10 MB file, not by inference. Use a progress spinner, timeout ~60 s.

---

## 4. Key placement options

### (a) Key entered by the user in the phone app → direct Groq calls from Flutter
- **Simplest**: one settings field, `http.MultipartRequest` to Groq, no new infra. Works offline-agnostic, no LAN dependency, no per-request proxy latency.
- **Leak risk: real.** A key stored in SharedPreferences (or compiled into `app_config.dart` like the existing Genius token) is trivially extractable from an APK/IPA or a decompiled binary; Groq keys are org-scoped with **no per-key scopes**, so whoever extracts it burns *your* org's RPM/RPD/ASH/ASD until revoked. Limits are org-level → an attacker can DoS your own feature. Mitigations if chosen: user brings *their own* key (their quota, their risk — the same model as many BYOK apps), store in a keystore, never ship our own key in the binary, ship a revoke/rotate path.
- Best for: v1 spike / BYOK.

### (b) Desktop/laptop proxy (key stays in laptop `.env`, via planned "Spotilark Connect" LAN bridge) — **recommended long-term**
- PLAN.md:36 already says "Groq AI lyrics sync rides on this (laptop transcribes, key stays in laptop .env)" (Plan 7, status DESIGN).
- Key never leaves the laptop; phone posts either the audio bytes or a path/URL over LAN; the laptop calls Groq and returns the transcript JSON. Also gives a place to do ffmpeg pre-processing (downsample to 16 kHz FLAC → fixes the 25 MB limit *and* shrinks upload ~5–10×) and to add retry/backoff for 429s centrally.
- Downside: only works when the laptop is on the same LAN and Connect is running; must degrade gracefully to option (a) or to "not available".

### (c) Supabase edge function proxy — **confirm the suspicion: it will fail for our audio sizes**
- **Wall clock 150 s (free plan) / 400 s (paid)** and **2 s CPU per request** — https://supabase.com/docs/guides/functions/limits, https://supabase.com/docs/guides/troubleshooting/edge-function-cpu-limits (checked 2026-10-04). The 150 s wall clock is *not* the killer (Groq answers in seconds), and the 2 s CPU is only a risk because of body parsing.
- **Request body: ~10 MB practical ceiling.** There is still no official documented number (open issue: https://github.com/supabase/supabase/issues/28053), but the evidence is consistent: official multipart example sets `maxSize: 10 * MB` because files are parsed **into memory** (https://github.com/supabase/supabase/blob/master/examples/edge-functions/supabase/functions/file-upload-storage/index.ts); `functions-js` issue #71 reports working ≤5 MB and failing at 9–10+ MB with `CPU time limit reached` (https://github.com/supabase/functions-js/issues/71); a Supabase staff reply states "we currently do have a max limit for Edge Functions of 10MB" (https://github.com/orgs/supabase/discussions/20864).
- **Conclusion:** our MP3/M4A files up to ~50 MB (and even a typical 6–10 MB 4-min MP3, which sits right at the ceiling and must be multipart-parsed within the 2 s CPU budget) will be rejected or will kill the isolate. Passing audio through an edge function is therefore **not viable**. (Workaround if we ever want a Supabase proxy: upload audio to Supabase Storage and hand Groq the `url` param — but that pushes the 50 MB upload to Storage instead, which is a different design, and the signed URL must be fetchable by Groq.)

**Recommendation:** start with (a) as a *user-supplied* key for the spike (zero infra, unblocks testing), make the call site pluggable so (b) swaps in as `POST <connect-host>/groq/transcribe` when Plan 7 lands. Do not build (c).

---

## 5. Alignment technique for variant B (~200 lines of Dart)

Prior art (all confirm the same shape of solution):

- **syncalong** — Needleman–Wunsch-style DP mapping lyric words onto transcript words, O(N·M), "<600 words each → a few milliseconds", fuzzy match threshold 0–100 (default 55). https://github.com/wickeddoc/syncalong, https://syncalong.readthedocs.io/en/latest/reference/align
- **lyric-align** — character-level fuzzy *anchor* on first lines + drift handling, emits LRC; reports median error 0.36 s, ≤0.5 s for 14/20 lines. https://github.com/ijuinryukichi/lyric-align
- **lyric-sync (PyPI)** — sliding-window fuzzy match with an exclusion pool (no word reuse), interpolate unmatched lines, detect instrumental gaps. https://pypi.org/project/lyric-sync
- **WhisperX** — phoneme forced-alignment (torch, not portable to Dart). https://github.com/m-bain/whisperx/blob/main/whisperx/alignment.py

**Recommended algorithm (fits ~200 lines incl. Levenshtein):**

1. **Prep lyric lines** — split Genius/LRCLIB plain text on `\n`; drop non-lyrical lines: `^\[[^\]]*\]$` (`[Chorus]`, `[Verse 2]`), `instrumental`, `♪`/`♫`, `(x2)`/`(Instrumental break)`, and blank lines. Keep `lineIndex → original text` map (section headers can be kept as untimed markers in the LRC if desired — LRCLIB-style).
2. **Normalize + tokenize** — reuse `LyricsService.normalizeForMatch()`; per lyric line → `List<String>` words; flatten to `lyricWords[]` with back-pointer to `lineIndex`. Same for `words[]` from Groq → `transcriptWords[]` with `start`.
3. **Sanity gate / anchor (variant A reuse)** — take lyric line with the rarest word (or just line 1), slide it across `transcriptWords` in a ±30 s search window, compute best fuzzy score. If **best score < 0.55 → abort**: this is a wrong-version/live/remix track, keep existing lyrics. This single number is also variant A's offset source.
4. **Monotonic alignment — two acceptable implementations:**
   - **4a. Greedy window (default, ~80 lines):** walk lyric lines in order; for each, search transcript words from `lastMatchedIdx` forward up to a window (e.g. 25 s / 40 words), take the best-scoring start position with score ≥ 0.55, record that word's `start` as the line time. Repeat chorus lines are handled by monotonic forward search; if a line scores below threshold anywhere in the window → mark unmatched.
   - **4b. Needleman–Wunsch (upgrade, ~120 lines):** DP over `lyricWords × transcriptWords` (≈600 × 700 = 420 k cells), `score(a,b) = LevenshteinRatio(a,b)` (≥0.6 → match reward, else gap penalty ≈ −0.4). Backtrack → word-level mapping → line time = first matched word's `start`. Handles long-range drift and repeated choruses better than greedy; still trivial in Dart (~27 M short-string ops ≈ tens of ms).
   - Start with 4a; 4b only if 4a shows drift on real tracks.
5. **Unmatched lines** — linear interpolation between nearest matched neighbours (keeps `autoSync` behaviour for gaps); if *no* neighbours, place at 0 or previous line + 1.5 s.
6. **Quality gate before writing** — accept only if `matchedWords / totalLyricWords ≥ 0.6` **and** `matchedLines ≥ 0.7` **and** resulting line times are monotonically non-decreasing (clamp inversions). Otherwise **reject** and keep the existing LRCLIB/auto-synced lyrics — a confidently wrong LRC is worse than none.
7. **Emit** — `LyricsService.serializeLrc(lines)` → `LyricsService.cacheLyrics(trackId, lrc)` → the existing read path picks it up on next fetch with no other changes.

Word-level vs segment-level: **word granularity is required** for step 4. Segment-only (variant A) is not enough for line-accurate LRC.

Known failure modes to accept: Whisper's WER on *sung* vocals is materially worse than the published 10.3–12% speech WER (melisma, harmonies, ad-libs, doubled vocals) — that is exactly why the matcher must be fuzzy, monotonic, and gated.

---

## 6. Alternatives worth knowing (short)

**MusicBrainz / AcoustID** (`https://musicbrainz.org/doc/AcoustID`, `https://acoustid.org/webservice`, checked 2026-10-04) lets you fingerprint an audio file with Chromaprint (`fpcalc`) and look up the exact MusicBrainz *recording* — i.e. version detection (live/radio-edit/remaster) rather than lyric timing. It is free for non-commercial use, but fingerprinting must run somewhere (phone via a Dart Chromaprint port is unlikely; laptop/Connect side is plausible) and the docs explicitly list false-positive classes: karaoke/instrumental versions, radio edits, recordings that diverge after the fingerprint window (~2 min), and short tracks. **LRCLIB's `api/get` exact match** (already implemented at `lyrics_service.dart:15-56`, added per Plan 5/6) already solves the common "right song, right duration" case with zero cost — it should stay the *first* line of defence, and Groq should only be reached for tracks where `api/get` 404s or the duration gate (`>4.0 s` diff, `lyrics_service.dart:279`) rejects the match. A cheap third option not worth building now: `prompt`-ing Whisper with the first lyric lines (224-token budget) to improve first-line recall.

---

## 7. Recommended design

**Ship variant A first, gate variant B behind the same button — one manual "AI Sync" action, not automatic.**

Rationale: variant A is ~1 code path (one transcription → one number → reuse the *existing* `sync_offset_` pref, zero risk of overwriting cached LRC, fully reversible with a "reset" tap), and it already fixes the #1 complaint (long intros / global drift). Variant B adds ~200 lines of alignment + a quality gate on top of the *same* transcription call, so the incremental cost is code, not API calls. Both are **one-time per song** (result is cached), so a manual trigger keeps us far under 120 songs/day even for heavy users.

**Trigger:** a manual **"AI Sync"** button in the lyrics sheet (next to the existing nudge controls). Explicit, discoverable, quota-safe. *Not* automatic on the Nth play in v1 — if we ever auto-trigger, it must be: only when (a) no LRC cache hit, (b) LRCLIB `api/get` exact match failed / duration-gated, (c) local file present, (d) per-track `ai_sync_attempted` flag not set, (e) daily ASH budget check — i.e. at most once per track, ever.

### Step-by-step flow (variant A → then B)

1. **Gate:** user taps **AI Sync** on a track.
2. **Resolve local file:** `storageType == local` → `sourceUrl` (strip `file://`, `audio_handler.dart:102`); `cloud` → `AudioCacheService.cachedPath(track)`; `stream` → yt_dlp download exists (`yt_dlp_spawner.dart:78`). If none → toast "Download the track first", stop.
3. **Size check:** `file.length() > 25 MB` (free tier) → either skip with a clear message, or (Connect path) transcode to 16 kHz mono FLAC first. Never silently upload >25 MB.
4. **Transcribe once:** `POST /openai/v1/audio/transcriptions`, `model=whisper-large-v3` (accuracy) or `whisper-large-v3-turbo` (cost), `response_format=verbose_json`, `timestamp_granularities[]=word` + `segment`, `language` from track/app, `temperature=0`, `prompt` = first lyric line(s) for spelling.
5. **Variant A — global offset (always run, it's the sanity check):**
   - Take existing lyrics: cached LRC if present, else run the normal `fetchSyncedLyrics` pipeline.
   - First vocal time `F` = first segment with `no_speech_prob < 0.5` **and** fuzzy-similar to lyric line 1 (fallback: first segment with non-empty text).
   - Existing first-line time `T1` (from parsed LRC / autoSync).
   - `offset = F - T1`. Reject if `|offset| > 45 s` or fuzzy score < 0.55 (wrong version → stop here, show "couldn't sync").
   - Apply via the **existing** `LyricsService.setLyricsOffset(trackId, offset)` — no file rewritten, user can clear it.
6. **Variant B — only if the user picked "Full sync" (or A's offset alone isn't enough and lyrics came from plain text):**
   - Reuse the same `words[]` response (no second API call).
   - Run the alignment in §5; on accept → `serializeLrc` → `cacheLyrics(trackId, lrc)` → **also clear the manual `sync_offset_`** (the baked-in times now include the offset).
   - On reject → keep step 5's offset only, show "partial sync".
7. **UI:** show `Matched 27/30 lines · 0.4 s avg` style feedback + a Reset button; persist `ai_sync_<trackId>` metadata so the button shows "Synced ✓".
8. **Transport:** `callSite` abstraction — `GroqDirectTransport` (BYOK, v1) or `ConnectTransport` (Plan 7, key in laptop `.env`). Same request/response contract for both.

---

## 8. Example API request

**curl (word + segment timestamps):**
```bash
curl --silent --request POST \
  --url https://api.groq.com/openai/v1/audio/transcriptions \
  --header "Authorization: Bearer $GROQ_API_KEY" \
  --header "Content-Type: multipart/form-data" \
  --form "file=@song.mp3" \
  --form "model=whisper-large-v3" \
  --form "response_format=verbose_json" \
  --form "timestamp_granularities[]=word" \
  --form "timestamp_granularities[]=segment" \
  --form "language=en" \
  --form "temperature=0" \
  --form "prompt=Transcribe the sung lyrics of this song. First line: I walk a lonely road"
```

**Dart (`package:http`):**
```dart
final req = http.MultipartRequest('POST',
    Uri.parse('https://api.groq.com/openai/v1/audio/transcriptions'))
  ..headers['Authorization'] = 'Bearer $apiKey'
  ..fields['model'] = 'whisper-large-v3'
  ..fields['response_format'] = 'verbose_json'
  ..fields['language'] = 'en'
  ..fields['temperature'] = '0'
  ..fields['prompt'] = 'Transcribe the sung lyrics. First line: $firstLyricLine'
  ..files.add(await http.MultipartFile.fromPath('file', audioFilePath));
// repeated-array fields must keep the [] suffix:
req.files.add(http.MultipartFile.fromBytes(
  'timestamp_granularities[]', utf8.encode('word')));
req.files.add(http.MultipartFile.fromBytes(
  'timestamp_granularities[]', utf8.encode('segment')));

final streamed = await req.send().timeout(const Duration(seconds: 60));
final resp = await http.Response.fromStream(streamed);
if (resp.statusCode == 429) { /* read retry-after, back off */ }
final json = jsonDecode(resp.body) as Map<String, dynamic>;
final words   = (json['words']   as List? ?? const []);   // [{word,start,end}]
final segs    = (json['segments'] as List? ?? const []);  // start/end/text/no_speech_prob
```

---

## 9. Limits summary table (free tier, as of 2026-10-04)

| Item | Free tier | Paid (Developer) |
|---|---|---|
| Max upload per request | **25 MB** | 100 MB |
| Requests / minute | 20 | higher (base ×~10) |
| Requests / day | 2,000 | higher |
| Audio seconds / hour | 7,200 (2 h) | higher |
| **Audio seconds / day** | **28,800 (8 h) → ≈120 × 4-min songs** | higher |
| Min billed duration | 10 s | 10 s |
| Cost if over free tier | — | turbo $0.04/hr · large-v3 $0.111/hr |
| Credits / card | none required | card on file, no minimum spend |

Sources: https://console.groq.com/docs/rate-limits, https://console.groq.com/docs/speech-to-text (both fetched 2026-10-04); cross-check https://klymentiev.com/blog/groq-pricing (2026-09-11). Verify your org at https://console.groq.com/settings/limits.

---

## 10. Risks

1. **Uploading user audio to a third party (ToS / privacy / copyright).** Groq does **not** retain inference inputs by default and offers **Zero Data Retention** in Data Controls; `/openai/v1/audio/transcriptions` is ZDR-eligible, with only "system reliability / abuse" logging up to 30 days (opt-out available). Sources: https://console.groq.com/docs/your-data (2026-10-04), Groq terms + Acceptable Use & Responsible AI Policy. We found **no clause forbidding transcribing music**, but we are sending copyrighted recordings of *someone else's* song, and users must be told audio leaves the device (make it an explicit opt-in toggle; enable ZDR on the org; only transcribe on user action, never silently in the background).
2. **Key leak (if key lives in the phone).** Org-scoped key in an APK is extractable; limits are org-level, so a leaked key = quota exhaustion for *our* feature (20 RPM / 2K RPD / 8 h audio per day) until manually revoked, plus potential bill if a card is attached. Mitigate: BYOK in v1 or key on the laptop (Plan 7 Connect) as the long-term answer; never embed our own key in a shipped binary.
3. **Alignment failures on live/remix/version-mismatched tracks.** Whisper on singing has much worse WER than the published speech figures; repeated choruses, ad-libs, and instrumentals break naive matching. A confidently wrong LRC is worse than the current `autoSync`. Mitigate: the §5 quality gates (anchor score ≥0.55, ≥60% word / ≥70% line match, monotonicity check), reject → fall back to variant A offset only → fall back to existing LRCLIB/Genius behaviour. Note the existing `duration diff > 4.0 s` gate (`lyrics_service.dart:279`) must stay in front of this.
4. **Rate limits / quota exhaustion.** 20 RPM and 8 h audio/day are org-wide; a runaway auto-sync loop or a leaked key hits 429 fast. Mitigate: manual trigger v1, one attempt per track, serial requests with `retry-after` backoff, daily ASH counter (28,800 s) enforced client-side.
5. **25 MB upload ceiling vs our ~50 MB files.** Free-tier requests over 25 MB hard-fail. Mitigate: skip + message, or transcode to 16 kHz mono FLAC (Groq's own recommended ffmpeg recipe) — best done on the Connect laptop where ffmpeg exists.
6. **Latency perception.** 2–8 s per song on mobile; show progress and don't block playback.
7. **Legal/ToS of the audio source itself** (many tracks are YouTube-sourced) — separate from Groq, but worth an explicit "we transcribe files you already have locally" statement in the UI copy.
