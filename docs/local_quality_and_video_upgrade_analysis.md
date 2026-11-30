# ClipForge AI — Local Highlight Intelligence & Video Quality Deep-Dive Report

> **Scope:** Architectural & feasibility analysis for dramatically upgrading **Quick Scan (Mode A)**, **AI Deep Scan (Mode B / local GGUF SLM)**, and **9:16 Video Output Quality** (speaker tracking, podcast split-screen, streamer facecam, emojis, emotions, and background animations) while doing **all heavy processing 100% on-device**.

---

## 1. Current Codebase Audit (What Exists vs. What Is Left on the Table)

Inspecting the current implementation across `mode_a/`, `mode_b/`, `ingest/`, and `render/` reveals several high-impact gaps where infrastructure already exists but isn't connected, or where mobile-safe defaults are throttling output quality:

1. **Mode A (`SlidingWindowScorer`) is running text-only at runtime:**
   - [AudioAnalyzer](file:///d:/khushwant-projects/viral-clip/app/lib/features/highlights/mode_a/audio_analyzer.dart) and [SceneDetector](file:///d:/khushwant-projects/viral-clip/app/lib/features/highlights/mode_a/scene_detector.dart) are implemented and unit-tested, **but** [`HighlightsController.detectFromCurrentIngest()`](file:///d:/khushwant-projects/viral-clip/app/lib/features/highlights/highlights_controller.dart#L376-L442) leaves `audioRmsTimeline = const []` and `sceneChangeTimeline = const []` everywhere in `lib/`.
   - Result: Mode A ranks clips purely from [`HookWordScorer`](file:///d:/khushwant-projects/viral-clip/app/lib/features/highlights/mode_a/hook_word_scorer.dart) (~13 English phrases, ~17 trigger words, `?`/`!`/numbers, WPM) + timed YouTube comments when available. Laughter, applause, dramatic pauses, voice intensity, and visual cuts have **zero weight** in live scans today.
2. **Mode B (`SlmDetector`) cripples context and ignores Focus Topics in the LLM prompt:**
   - [`SlmDetector.detectWithOutcome()`](file:///d:/khushwant-projects/viral-clip/app/lib/features/highlights/mode_b/slm_detector.dart#L164-L243) caps chunks at `math.min(modelConfig.maxCharsPerChunk, 1000)` (~45–60s of speech), even though [`LlamaCppSlmRuntime`](file:///d:/khushwant-projects/viral-clip/app/lib/features/highlights/mode_b/llama_cpp_slm_runtime.dart#L13) runs with `contextSize = 1536` tokens (~4,500 chars) and `qwen2.5-1.5b` is configured for `maxCharsPerChunk: 3200`. Short chunks break multi-turn stories before the punchline!
   - `maxChunksForSlm = 4` combined with HookWord pre-filtering (`_selectTopChunks`) means on a 60–90 min video, **~90% of the video never reaches the SLM** if a great moment lacks a hardcoded trigger word like `"secret"` or `"mistake"`.
   - User-entered **Focus Topics** (`customHooksRaw` in `HighlightsController`) are used in Mode A / pre-ranking, **but are never injected into the SLM's system/user prompt** in `SlmDetector`.
   - No structured grammar constraint (GBNF / schema) is passed to `llamadart` yet; small 0.5B/1B models occasionally waste output tokens or fail JSON parsing.
3. **Video Rendering (`FfmpegCommandBuilder` + `AssSubtitleBuilder`) uses one static template:**
   - [`FfmpegCommandBuilder.buildArguments()`](file:///d:/khushwant-projects/viral-clip/app/lib/features/render/ffmpeg_command_builder.dart#L53-L58) always produces a static blurred 16:9 letterbox (`[bgblur][fgscaled]overlay=(W-w)/2:(H-h)/2,ass=...`).
   - There is no face detection, no podcast 2-person top/bottom split, no streamer facecam crop, no kinetic word bounce, no emoji stickers, and no audio-reactive or motion background layer.

---

## 2. Feasibility Matrix: What Is Reliably Possible On-Device vs. Not

| Capability | Reliably Possible On-Device? | Compute / RAM / APK Cost | Recommended? |
| --- | --- | --- | --- |
| **Audio loudness, silence, laughter/hype peaks via FFmpeg PCM pass** | **Yes** (very fast) | ~1–3s for a 20m video via FFmpeg `16kHz` mono extraction; 0 MB APK cost | **Yes (Must-do)** |
| **Visual scene cuts & luma motion spikes** | **Yes** | ~2–5s at `1 fps` scaled frames; 0 MB APK cost | **Yes (when video is local/cached)** |
| **Hybrid Mode A + Mode B Ensemble Scoring + Focus Topic prompt injection** | **Yes** | Pure Dart + existing `llama.cpp` | **Yes (Must-do)** |
| **GBNF grammar-constrained JSON output in `llamadart`** | **Yes** | Built into `llama.cpp` / `llamadart`; faster & near-0% parse errors | **Yes (Must-do)** |
| **Clip-only `whisper.cpp tiny` fallback when video has NO captions** | **Yes** *(short clips / selected windows only)* | ~40–75 MB optional model download (NOT in base APK) | **Yes (Phase 2 opt-in)** |
| **1–2 fps On-Device Face Detection (`google_mlkit_face_detection` / BlazeFace)** | **Yes** | +3–5 MB APK; runs ~0.5–1.5s per 30–60s clip | **Yes (Must-do)** |
| **Solo speaker smart 9:16 pan/crop** | **Yes** | Uses ML Kit boxes + FFmpeg piecewise/cut `crop` | **Yes** |
| **Podcast Top/Bottom 2-person split + active-speaker emphasis** | **Yes** | Uses 2-face clustering + mouth variance + FFmpeg `vstack` | **Yes** |
| **Streamer corner facecam + full gameplay layout** | **Yes** | Corner face detection + dual crop/rounded `overlay` | **Yes** |
| **Color Emojis via bundled PNG/WebP sticker overlays** | **Yes** *(avoid raw ASS emoji text on Android!)* | ~0.5–1 MB for 48 Twemoji PNGs; FFmpeg `overlay` | **Yes** |
| **Emotion/Energy detection (smile, vocal hype, sentiment)** | **Yes** | ML Kit smile/eye probabilities + RMS + SLM emotion tag | **Yes** |
| **Audio-reactive waveform (`showwaves`), punch-in zoom, headline banner, tiny loopable animated backdrops** | **Yes** | Pure FFmpeg filters + <2 MB bundled gradient/particle assets | **Yes** |
| **Real-time 60fps per-frame face tracking + green-screen hair matting** | **Marginal / Risky** | Heavy per-frame memory & MediaCodec thermal throttling on 3–4 GB phones | **No — use cut-snapped / eased keyframe crops instead** |
| **Full 90-minute Whisper Large transcription on phone** | **No** | 15–35 min CPU run, extreme battery drain & thermal throttling | **No — use YouTube captions or short-segment `whisper-tiny` only** |
| **On-device AI generative video B-roll (Diffusion/AnimateDiff)** | **No** | Minutes per second of video, OOMs <12 GB RAM devices | **No** |
| **Bundling offline stock B-roll video libraries inside APK** | **No** | Adds 200–500+ MB to APK | **No (if ever added, fetch CC0 stock online opt-in)** |

---

## 3. Upgrading Highlight Detection (Quick Scan + AI Deep Scan)

### A. Quick Scan (Mode A) — Making Algorithmic Detection Actually "Smart"

Right now Mode A ignores audio and video even when the video file is cached on device. Fixing that plus upgrading transcript heuristics transforms Quick Scan:

1. **Wire Real Local Audio & Scene Extraction (`LocalSignalExtractor` behind an interface):**
   - When `downloadedFilePath` (or local MP4) exists:
     - **Audio Pass:** Run FFmpeg `-vn -ac 1 -ar 16000 -f s16le` (or `-af astats=metadata=1:reset=1` / `ebur128`) into a scratch buffer or fast piped file and feed [`AudioAnalyzer.analyzePcm16`](file:///d:/khushwant-projects/viral-clip/app/lib/features/highlights/mode_a/audio_analyzer.dart#L61) -> populates `audioRmsTimeline` + `onsetDeltas`. Even on a 30-minute video, decoding audio-only to 16kHz PCM takes ~1–3 seconds!
     - **Silence Penalty (`silencedetect`):** Penalize windows containing >20% dead air, and use silence gaps to nudge clip **start** right after breathing/pauses and **end** right before dead air.
     - **Scene Cuts:** Extract `fps=1,scale=96:54,format=gray` raw luma frames and feed [`SceneDetector.analyzeLumaFrames`](file:///d:/khushwant-projects/viral-clip/app/lib/features/highlights/mode_a/scene_detector.dart#L50) -> boosts high-cut / B-roll-rich clips and ensures crop layout shifts happen *cleanly on scene boundaries*.
   - When YouTube video is **stream-first** (not downloaded yet before scan):
     - Check if low-bitrate audio-only stream range or YouTube chapter/heatmap signals exist, and keep fast caption+comment scoring as instant zero-download baseline, then re-rank/refine bounds once the source stream is cached on export or preview.

2. **Upgrade Text Scoring Beyond Simple Keyword Matching (`HookWordScorer` v2):**
   - **Curiosity Hook + Payoff Pair Bonus:** Score the *first 6 seconds* heavily for curiosity openers (`"why"`, `"wait"`, `"nobody"`, `"stop"`, `"here's how"`, `?`), **and** require a payoff signal (`"because"`, `"so what happened"`, `"the result"`, numbers, high density) inside the remaining window — prevents selecting setup-only clips that cut before the answer!
   - **Conversational / Debate Turn Density:** Rapid short speaker turns (frequent cue alternation / short sentences with `?` + `!`) strongly correlate with podcast & interview virality.
   - **Expanded Multilingual / Hinglish / Creator Lexicon:** Expand default remote-overridable hook phrases to cover Hindi/Hinglish (`kyunki`, `sach mein`, `galti`, `ek second`, `batao`, `sabse bada`), emotional storytelling (`cried`, `laughed`, `fired`, `broke`, `million`, `zero to`), and listicle counts (`3 things`, `step 1`, `rule number`).
   - **YouTube Engagement Priors:** Boost windows aligned with YouTube chapter boundaries (clean topic starts!) and `isHearted` / high-reply timed comments in `TimedCommentAnalyzer`.

---

### B. AI Deep Scan (Mode B / On-Device GGUF SLM) — Higher Recall & Sharper Judgment

1. **Fix Focus Topics & Context Window Bottlenecks Immediately:**
   - **Inject Focus Topics into the SLM Prompt:** Pass `customHooksRaw` directly into `SlmDetector`:
     > `"Prioritize moments matching these user focus topics: <topics>. Give them higher score if directly discussed."`
   - **Stop truncating chunks to 1,000 chars:** Use up to **2,200–2,600 chars** (~2–3 minutes of conversation per chunk, with 15–20% overlap) on `1B`/`1.5B` models within the existing 1536–2048 token context. Full conversational stories fit inside a single chunk instead of getting sliced mid-story.

2. **2-Stage Coarse-to-Fine Candidate Selection (Don't Miss 90% of Long Videos):**
   - Instead of only checking `maxChunksForSlm = 4` chunks ranked by simple English keywords:
     - **Stage 1 (Fast, <1s):** Score *every* 2-minute chunk across the entire video using **Audio RMS spikes + Timed Comments + Focus Topics + Upgraded Hook/Turn Density**, then select **top `6–8` diverse chunks** spaced across the whole timeline (not 4 chunks clustered in the first 10 minutes!).
     - **Stage 2 (SLM Deep Pass):** Let the SLM evaluate each diverse chunk and return **up to 2 non-overlapping clips** if multiple gems exist in that 3-minute block, returning richer metadata:
       ```json
       {
         "highlights": [
           {
             "start_sec": 142,
             "end_sec": 176,
             "score": 0.92,
             "title": "Why 90% Fail Their First Month",
             "hook_headline": "THE 1 MISTAKE KILLING YOUR GROWTH",
             "emotion": "intense",
             "emoji": "🔥",
             "reason": "Strong contrarian hook with clear payoff"
           }
         ]
       }
       ```

3. **Enforce Structured Output (GBNF Grammar) in `LlamaCppSlmRuntime`:**
   - Small models (`Qwen 2.5 0.5B`, `Llama 3.2 1B`) fail JSON formatting far less when decoding is schema/grammar-constrained via `llamadart` generation parameters rather than free-form JSON prompting. This cuts `chunkFailures` near zero and stops wasting tokens on markdown fences.

4. **Hybrid Final Reranker (Mode B + Mode A Signals):**
   - Final rank = `0.60 * SLM semantic score + 0.25 * Audio energy & comment peak + 0.15 * Hook/resolution completeness & silence cleanliness`.
   - Even if the SLM loves an understated insight, audio + boundary snapping cleans up the exact start/end frame so the clip starts on the first breath of the hook and ends cleanly after the punchline.

---

## 4. Upgrading 9:16 Video Quality 100% Locally

### A. Smart Auto-Framing Engine (`VideoLayoutAnalyzer`)

Before building the FFmpeg filter graph in `FfmpegCommandBuilder`, run a fast **1–2 fps analysis pass** on *only* the chosen clip window (`20–60s` = `25–90` tiny `320px`-wide frames, NOT the whole 1-hour video!):

- Extract frames via FFmpeg (`-ss <start> -t <dur> -vf fps=1.5,scale=320:-2`) to scratch folder -> run **`google_mlkit_face_detection`** (adds only ~3–5 MB to APK, runs hardware-accelerated on phone in ~0.5–1.5s for 60 frames).
- Classify the clip into one of **4 Automatic Vertical Layouts** (with manual override toggle in Studio Edit sheet: `Auto` / `Speaker Focus` / `Podcast Split` / `Streamer Cam` / `Classic Blur`):

| Detected Pattern | Visual Result in `9:16` (`1080x1920`) | How FFmpeg Executes It Reliably |
| --- | --- | --- |
| **1. Solo Speaker** (1 dominant face across most frames) | Full-bleed vertical **9:16 portrait fill** locked onto the speaker's face (no blurry side bars!) | Compute scene-cut-aligned `crop=ih*9/16:ih:x_center:0` (or piecewise `x` expressions across cuts/keyframes) -> `scale=1080:1920`. Keep head margin ~18% from top! |
| **2. Two-Person Podcast Split** (2 distinct faces in left & right regions, or alternating L/R close-ups) | **Top person (`1080x956`) + Glowing Accent Divider (`8px`) + Bottom person (`1080x956`)** | Dual crop centered on left face & right face -> `[top][bot]vstack` + thin divider bar. Add **Active Speaker Zoom (1.06x)** on whichever half has higher mouth-area frame diff or active smile/head turn! |
| **3. Streamer / Gaming Corner Cam** (1 small face box `<18%` width locked in top/bottom corner + wide content) | **Top rounded/framed Facecam (`1080x560`) + Bottom full-width vertical Gameplay (`1080x1360`)** (or floating rounded-corner cam top-right) | Crop detected corner rectangle `[cam]`, scale/crop main gameplay `[game]`, stack or `overlay` with subtle border! |
| **4. 0 Faces / Slides / Screen Tutorial** | **Animated Cinematic Canvas** | Instead of static dark blur, apply subtle Ken Burns punch-in (`1.0x -> 1.06x`), rounded shadow border on foreground, and a dynamic background layer. |

> **Critical Engineering Note on Smooth Cropping in FFmpeg:**
> Do **not** try to pass 600 complex `if(between(t,...))` branches into FFmpeg `crop=x=...` expressions — FFmpeg filter expression length/speed degrades on mobile. Instead:
> - **Group consecutive frames with similar face X-position (or between scene cuts) into 2–8 clean segments** (e.g. `trim`/`split`/`concat` or smooth linear ramps between 2–4 keyframes). That renders cleanly at hardware speed (`h264_mediacodec` / `h264_videotoolbox`)!

---

### B. Emojis, Emotion Tags & Kinetic Captions (Avoiding the Android `libass` Emoji Trap)

- **Why raw emojis inside `.ass` subtitles often break on Android:**
  `ffmpeg_kit_flutter_new_video` uses `libass` + `fontconfig`. On Android, `Arial` falls back inconsistently and color bitmap fonts (`NotoColorEmoji.ttf`) frequently render as empty boxes (`□`) or flat black-and-white outlines inside `libass`.
- **What DOES work 100% reliably across every Android & iOS phone:**
  1. **Pre-bundled Curated PNG Reaction Pack (~48 crisp Twemoji-style PNGs, 128×128, ~0.8 MB total in Flutter assets):**
     - Triggered automatically by SLM `emoji`/`emotion` metadata **plus** caption keyword rules (`money/cash/profit -> 💸`, `mistake/stop/wrong -> ❌`, `secret/shocking/crazy -> 🤯`, `laugh/funny -> 😂`, `fire/best/viral -> 🔥`, `warning/danger -> ⚠️`, `heart/love -> ❤️`).
     - Burned in via FFmpeg `-i sticker.png` + `overlay=x=(W-w)/2:y=H*0.62:enable='between(t,s,e)'` (only 2–5 peak moments per clip so filter graph stays tiny and clean!).
  2. **Kinetic Word-Pop Captions in `AssSubtitleBuilder`:**
     - Upgrade `.ass` word highlights beyond static color fill by adding fast pop scale transforms (`{\t(0,80,\fscx118\fscy118)\t(80,180,\fscx100\fscy100)}`), **2–3 word punchy chunks** (instead of 6-word walls of text), and **emotion color emphasis** (red/coral on warning/mistake words, gold/mint on money/win words).
  3. **Top Viral Hook Banner (`0s..3.5s`):**
     - Render the SLM's `hook_headline` (or Mode A's top opening phrase) as a clean high-contrast title card in the upper safe zone during the first 3.5 seconds (clear of the mandatory top-right source credit badge!).

---

### C. Emotions & Dynamic Background Animations (Zero Cloud, Fast Mobile Render)

1. **Live Audio-Reactive Waveform Bar (Pure FFmpeg, <5% render cost):**
   - Generate a sleek, thin audio visualizer strip (`[0:a]showwaves=s=720x84:mode=cline:rate=30:colors=0xA855F7|0x22D3EE[waves]`) and overlay it subtly above captions or along the podcast split divider!
   - Gives every clip immediate "high-production studio" energy — especially on talking-head podcasts and voice clips.
2. **Climax Zoom Punch-In:**
   - At the highest audio-RMS / SLM peak timestamp inside the clip, insert a subtle **1.0x -> 1.07x punch-in crop** for 2–4 seconds on the speaker's face (driven by `crop` scale factor on the climax segment).
3. **Emotion-Tinted Ambient Motion Backdrops (1.5–2 MB Total Bundle):**
   - Bundle 3–4 tiny 3-second seamless MP4/WebM ambient loops (e.g., *Deep Violet Grid*, *Warm Podcast Bokeh*, *Cyber Slate Pulse*) tinted by the clip's detected `emotion` (`intense`, `funny`, `inspirational`, `tech`), using `-stream_loop -1` behind letterboxed/split layouts instead of plain static grey blur.
4. **Mandatory Attribution Compliance:**
   - Keep `CreditTag` (top-right) and `CreditLowerThird` (opening 4s) non-removable and always positioned clear of any Hook Banner or Podcast Split divider.

---

## 5. What Else We Can Add to Make Videos & the App Go Viral (100% Local-First)

### A. Video Features That Drive Watch-Time, Rewatches & Shares

| Feature | How It Works Locally | Why It Makes Videos Go Viral | Feasibility |
| --- | --- | --- | --- |
| **1. Dead-Air Jump-Cut Compression ("Hormozi / MrBeast Pacing")** | FFmpeg `silencedetect` finds pauses `>0.35s` below `-32 dB`; slices & concats active speech segments with subtle `1.04x` alternating zoom cuts | Removes awkward "um/uh" breaths so viewers never swipe away in seconds 1–3 | **High (Pure FFmpeg, 0 MB APK)** |
| **2. Broadcast Audio Loudness (`loudnorm` / `dynaudnorm`)** | Add `-af dynaudnorm=f=150:g=15` (or single-pass `loudnorm`) to FFmpeg export | Podcasts are often `-24 LUFS` (too quiet); boosting to `-14 LUFS` stops instant scroll-past on mobile speakers | **High (Pure FFmpeg, 0 MB APK)** |
| **3. Micro Sound Effects (SFX) Accents** | Bundle 8–10 tiny `<50 KB` CC0 audio stings (*whoosh*, *pop*, *riser*, *ding*, *impact*) and mix at `-14 dB` (`adelay` + `amix`) on opening hook & emoji pops | Subconsciously signals high-effort human editing; boosts 3-second retention significantly | **High (~0.5 MB bundle, fast FFmpeg mix)** |
| **4. 3-Second "Scroll-Stopper" Hook Title + Retention Bar** | SLM writes a 5–7 word punchy `hook_headline` overlaid top-center for `0..3.5s` + a sleek animated progress bar (`drawbox`) showing clip completion | Gives silent scrollers immediate curiosity; progress bars trigger completion bias | **High (Pure ASS + `drawbox`)** |
| **5. Social Safe-Zone Overlay in Studio Edit** | Toggleable semi-transparent TikTok / Reels / Shorts UI guide overlay inside `ClipVideoPlayer` | Prevents creators from putting captions or faces behind the platform Like/Share buttons or description | **High (Pure Flutter UI)** |
| **6. One-Tap AI Social Post Pack** | Reuse the already-loaded GGUF SLM (`<1s` extra) to generate a **Viral Title (<60 chars)**, **Caption + 5 Hashtags**, and **Pinned Comment Prompt** | Creators get a complete upload-ready post instead of staring at a blank upload screen | **High (0 MB extra, uses loaded SLM)** |
| **7. Bilingual / Hinglish Caption Option** | `Qwen 2.5 1.5B` supports multilingual reasoning; offer a toggle to rewrite/summarize punchy captions in English or clean Hinglish | Massive differentiation in India/LATAM/global creator markets where local accents confuse stock captions | **High (Already supported by 1.5B GGUF)** |
| **8. Dual Audio-Reactive Style ("Podcast Debate Highlight")** | Combine `showwaves` bar + automatic accent color flip when speaker side switches (Speaker A = Cyan, Speaker B = Amber) | Visually signals back-and-forth debate in podcast clips, keeping viewers watching till the rebuttal | **High (ML Kit face/mouth + ASS colors)** |

---

### B. App Features That Make ClipForge AI Itself Go Viral (Growth Loops)

1. **Android Share-Sheet Receiver (`Share from YouTube App -> ClipForge AI`):**
   - Register `<intent-filter>` for `ACTION_SEND` (`text/plain` + `video/*`) in [`AndroidManifest.xml`](../app/android/app/src/main/AndroidManifest.xml).
   - **Why this is huge:** Whenever a user is watching a video inside the **YouTube app** and taps **Share -> ClipForge AI**, the app opens straight into Ingest with the URL already loaded and ready to scan — zero copy-pasting friction, turning daily YouTube watching into ClipForge opens!
2. **One-Tap "Publish Pack" Share Buttons (Shorts / Reels / Status) + Auto-Copied Hashtags:**
   - On export completion, show **Share to Reels**, **Share to Shorts**, and **Copy Title & Hashtags** buttons. Auto-copy the SLM-generated caption + hashtags to clipboard right as the share sheet opens.
3. **1-Tap Niche Studio Presets ("Templates"):**
   - Add preset cards on Highlights / Studio Edit:
     - **Podcast Debate** *(Top/Bottom 2-face split, Amber+Cyan captions, `35s`, waveform divider)*
     - **Streamer / Gaming Clutch** *(Top-right facecam, high-energy shake/pop captions, `25s`, emoji pack)*
     - **Story / Motivation** *(Solo face-lock, punch-in climax zoom, `45s`, hook banner)*
     - **Quick Explainer** *(Dead-air jump-cuts ON, minimal clean pill, `30s`)*
   - Creators share screenshots of presets ("Use the Podcast Debate preset in ClipForge AI").
4. **"Viral Score (0–100)" Breakdown Card:**
   - Display each candidate clip's **Viral Score** (*Hook Power*, *Pacing & Cuts*, *Audio Climax*, *Watch-Time Completeness*) so users understand *why* ClipForge picked a clip — and can share high-scoring clips on social media.
5. **Creator Referral Loop ("Give 3 Days Pro, Get 3 Days Pro"):**
   - Lightweight backend invite code tied to Supabase user ID; both inviter and friend unlock bonus 1080p Pro exports (or 3 days Pro trial) after the friend exports their first reel.
6. **Direct "Batch Queue -> Auto-Upload Ready Folder":**
   - Group exported batch reels into named episode folders with a ready-to-paste `captions.txt` alongside the `.mp4` files so serious clippers & VA teams adopt ClipForge AI as their daily workflow tool.

---

## 6. Recommended Phased Execution Plan

To keep the app fast, stable across 3–4 GB RAM phones, and APK size under **~40 MB (`arm64-v8a`)**:

1. **Phase 1 — Detection Quality Overhaul + Share-Sheet Entry (0 MB APK increase, highest viral impact):**
   - Wire real FFmpeg 16kHz PCM audio RMS + `silencedetect` + 1fps scene cuts into `HighlightsController` & Mode A.
   - Expand `HookWordScorer` with curiosity-payoff pairing, conversational turn density, and Hinglish/multilingual triggers.
   - Upgrade `SlmDetector`: inject user Focus Topics into prompt, raise chunk size to `2200–2600` chars, expand coarse-to-fine coverage to `6–8` diverse audio+hook chunks, enforce JSON grammar in `llamadart`, output `hook_headline`/`emotion`/`emoji`/viral score breakdown, and add Mode A+B hybrid reranker.
   - Add Android `ACTION_SEND` Share-Sheet receiver so users can share any YouTube link directly into ClipForge AI.
2. **Phase 2 — Kinetic Captions, Hook Banner, SFX, Loudness & Emoji Overlays (~1.5 MB APK increase):**
   - Add `dynaudnorm`/`loudnorm` audio mastering, optional dead-air jump-cut tightening, 2–3 word kinetic pop animations + safe-zone guide, opening `hook_headline` + retention progress bar, ~48 PNG emoji reaction overlays, optional `showwaves` + micro-SFX accents, and AI Social Post Pack (title + hashtags + pinned comment).
3. **Phase 3 — Smart Face Tracking, Podcast Split & Niche Presets (~3–5 MB APK increase):**
   - Add `google_mlkit_face_detection` behind an abstract `VideoLayoutAnalyzer` interface.
   - Sample ~1.5fps frames per selected clip -> auto-select **Solo Face-Lock (9:16)**, **Podcast 2-Person Top/Bottom Split + Active Speaker Zoom**, **Streamer Corner Facecam**, or **Cinematic Letterbox**, exposed via 1-tap **Niche Studio Presets**.
4. **Phase 4 — Opt-In Local ASR Fallback & Referral Loop (0 MB base APK; optional model download):**
   - Allow downloading a tiny `~40–75 MB` `whisper-tiny` model (gated just like existing GGUF downloads!) solely to transcribe *selected 30–60s clips* when a YouTube or local MP4 video has zero caption tracks, plus Supabase/backend referral bonus tickets.
