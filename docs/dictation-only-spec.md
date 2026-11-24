# Nativity for Mac: dictation-only spec

Status: draft v1, 24 Nov 2026. A working spec, meant to be edited as we build.
Design: the Nativity Paper file, artboards "Mac · Dictation in context", "Mac · Pill states and polish", "Mac · Languages", "Mac · Hold and hands-free", "Mac · Setup and menu bar".

## 1. Product

Nativity for Mac becomes a dictation app and nothing else: hold a key anywhere on the Mac, speak, and clean text appears at the cursor. It works offline, in all 22 official Indian languages at least, and tidies what was said the way Granola and Wispr Flow do. The strength is that every model runs on the Mac.

**Not in this product:** conversation mode, the transcriber screen, meeting notes (Granola's job), any cloud speech service.

**Distribution:** notarized, Developer ID signed DMG plus a Homebrew cask. Not the Mac App Store (Accessibility and Input Monitoring cannot be granted in the sandbox). The release pipeline, tap and `Direct` configuration already exist (see `README.md`).

## 2. What already exists in `Sources/Mac`

This is a lot of the work. The spec is mostly about trimming, three behaviour changes and a visual rebuild.

| Area | Where | State |
|---|---|---|
| Key watching (fn, right ⌥/⌘/⌃), Esc cancels, chord with another key cancels | `HotkeyMonitor.swift`, `DictationController.swift` | Built |
| Hold to talk | `DictationController.triggerDown/Up` | Built |
| Hands-free lock | same | Built, but a single quick tap (under 0.35 s) locks. Needs to become a double-tap, see 4.1 |
| Typing into the front app, clipboard restore, Return, trailing space | `TextInserter.swift` | Built |
| Tidy (spacing, capitals, "new line", personal dictionary) | `DictationCleanup.tidy` | Built, all languages; filler removal is English only |
| Polish (ums, false starts, spoken corrections) | `DictationPolish`, `EnglishWriter` | English only: Apple Intelligence, or the Qwen3.5 writer pack (about 3 GB, loaded on demand, freed after 10 idle minutes). Output is rejected unless it uses only words that were said |
| History, words-today counter | `DictationController` | Built |
| Floating pill | `DictationPill.swift`, `FloatingPanel.swift` | Built, but bars not beam, and click-through |
| Permissions flow | `MacPermissions.swift` | Built |
| Offline speech models | `Core/Offline/*`, `OfflineModelStore` | Built (Lite, Quick, Accurate tiers; SraVaani covers the 22 plus 45 more) |

## 3. Scope changes

### 3.1 Transcribe and Meetings become Experimental (decided 24 Nov)
- Both stay in the code but are off by default. Two new switches in `Experimental` (`AppSettings.swift`), shown in Settings, Experimental: "Transcribe" and "Meeting notes". Dictation is the home screen.
- Sidebar `MacShell.Tab` shows `.transcribe` and `.meetings` only when their switch is on. The menu bar's meeting rows follow the meeting switch. The call-detected prompt (`MeetingDetector`) is off unless Meeting notes is on.
- Permissions: Screen Recording / System Audio are requested only when Meeting notes is turned on, not at first run. First-run asks for three permissions only: Microphone, Accessibility, Input Monitoring.
- Keep the guards in `DictationController.begin` that stop dictation while the main transcriber or a meeting is recording.
- First-run onboarding does not mention either feature.

### 3.2 Offline only
- Remove Sarvam and Chariot from the Mac provider choice. `Provider.offline` is the only path, so no API keys, no account, no paid service (goal from the maturity plan).
- Onboarding: language pick, model download, permissions, "hold fn and try it". Cut provider choice and key entry.

## 4. Behaviour

### 4.1 Hold and hands-free
| Gesture | Result |
|---|---|
| Hold fn | Pill appears, recording starts. Release: finish, polish, insert |
| Quick single tap (under 0.35 s) | Nothing is inserted. Recording is discarded silently. This avoids accidental starts |
| Double-tap fn | Hands-free. Pill stays and shows the ✕ button and "Press fn to finish" |
| fn again while hands-free | Finish, polish, insert |
| ✕ or Esc while hands-free or holding | Cancel and discard. Nothing is typed |
| fn pressed with another key | Cancel (existing chord rule) |

Implementation notes:
- Today `triggerUp` treats one quick tap as "lock". Change it to: first quick tap arms a 0.3 s window, a second down inside the window locks (`.listening(locked: true)`), no second down discards. The recording already started on the first press, so keep audio from the first press for a double-tap so no first words are lost.
- `ignoreNextUp` and `ignoreNextLockTap` need checking so the second tap's release does not finish the recording.
- Keep the existing `DictationMode.toggle` setting as an alternative ("press once to start, press again to finish"). Settings "Behaviour" offers: Hold or double-tap (default) and Press to toggle.
- Open decision: does ✕ discard (as drawn) or insert what was heard so far? Spec says discard. Esc already discards.

### 4.2 The pill
Phases map one to one to `DictationController.Phase`:

| Phase | Pill |
|---|---|
| `.starting` | "Getting ready…", no beam, orb dimmed |
| `.listening(locked: false)` | Dithered blue glow on, "Release fn to type" |
| `.listening(locked: true)` | Dithered blue glow on, "Press fn to finish", ✕ button |
| `.finishing` | "Writing…", beam rests |
| `.done` | Check, "Inserted" (or the clipboard message), fades after 0.9 s |
| `.failed` | Red orb and red text, fades after 2.8 s |

Build:
- 52 pt tall capsule, 36 pt orb with a vertical gradient of the theme base (`#0652DD` to `#1E3799` for Blue), mic glyph, 13 pt semibold label at 92% white. Layout is the existing `capsule()` function.
- Surface is the existing black Liquid Glass: `.glassEffect(.regular.tint(black 0.6), in: .capsule)` over a 0.42 black fill, shadow black 0.22, radius 14, y 6.
- Voice visual (decided 24 Nov, replaces the beam): Voice Glow (`VoiceGlowKit`, already a dependency) with `type: .pill`, drawn inside the pill in the **Dither** look. The glow is run through our own Metal shader (`Sources/Mac/DitherEffect.metal`, 4×4 ordered dither, 2 px squares), so it shows as hard squares, thicker where the voice is stronger. The Dither look on libraries.dev is web-only, so the shader is ours. The glow is blue only (Nativity Blue set, no band fringes, no hue drift). Mac has this one look; the colour sets and other looks stay on iOS and Android. The pill orb is a fixed blue on Mac, not the theme colour. Reduce Motion is handled by Voice Glow itself. Checked with synthetic levels only; not yet with a real voice.
- No full-width visualizer and no waveform. The pill is the only thing on screen.
- ✕ button: 36 pt glass circle, shown only when locked. This needs the panel to take clicks. `FloatingPanel` is created with `clickThrough: true`; switch `ignoresMouseEvents` to false only while locked, and keep the panel non-activating so focus never leaves the app being typed into.
- Panel size is 460×220 anchored bottom centre at an 8 pt inset. Keep the pill clear of the Dock and respect the active screen (existing `activeScreen()`).
- Live text bubble above the pill stays an option (`liveText`), off by default, because Granola and Wispr show the text all at once.
- Reduce Motion: replace the travelling beam with a steady rim whose brightness follows the voice.

### 4.3 Menu bar
Menu bar item shows the current language code. The menu has: language switch with ⌃⌥ + number shortcuts, Polish level, shortcut, history (last items), Settings, Quit. Remove the meeting rows.

## 5. Languages

- All 22 official languages plus English, from `Languages.all` filtered to the offline set, with "Ready" or "Get" per language, using the existing model store and download states.
- Models are downloaded per language, on demand. Show size and progress in the row. The mockup shows state only, no quality claim.
- Switching: menu bar list and a shortcut. Auto-detect is a later item (see 8).
- Fonts: Santali (Ol Chiki) and Manipuri (Meetei Mayek) rendered with fallback glyphs in Paper. Check they render properly in the real app.

### 5.1 English (added 24 Nov)

- English is the Mac default and first in the list. Model: NVIDIA Parakeet TDT 0.6B v2 (CC BY 4.0), Q5_K_M GGUF (539 MB, LibriSpeech test-clean WER 1.70%), pinned to Hugging Face commit `58239cf` with its SHA-256 in `OfflineCatalog.json`. Source: the Handy project's open transcribe.cpp (MIT) and its `handy-computer/parakeet-tdt-0.6b-v2-gguf` repo.
- Engine: `Packages/TranscribeCpp` (wrapper copied unchanged from transcribe.cpp v0.4.2; the native xcframework is pinned by SHA-256 in `Package.swift`). Code: `Core/Offline/EnglishSession.swift`. Hold-to-talk reads the whole recording on release (batch). Model is loaded ahead of the first dictation, freed after 10 idle minutes or on memory pressure.
- Not done: Silero VAD to trim silence (Handy does this), streaming English (the Nemotron/Moonshine streaming models in transcribe.cpp), Parakeet v3 for European languages. Not yet run on real audio.
- The mirror (`nativity-models.asit.space/<sha256>`) does not hold this file yet; it downloads from Hugging Face until it does.

## 6. Polish ("make the sentences coherent")

Goal: what you said becomes what you meant, in the language you spoke, with no invented content.

- Levels in Settings: Off (verbatim), Light (default), Rewrite (one-off with fn + shift, see 8).
- Today's safeguards stay: the output is discarded unless it only uses words that were said, it has a time limit, and tidy runs first.
- English: works now (Apple Intelligence or the Qwen3.5 writer pack). Mac pick from the English benchmark is Qwen3.5-4B (`docs/llm-benchmark`).
- Other 21 official languages: **not built, and not yet measured.** `EnglishWriter.canWrite` returns true for `"en"` only because it was tested on nothing else. Before promising it:
  1. Run the benchmark harness (`docs/llm-benchmark`) per language on real dictation samples: filler removal, false starts, self-correction, meaning preserved.
  2. Decide per language: LLM polish, rule-based tidy only, or off. Ship the per-language result in the language list, not a blanket claim.
  3. Until measured, non-English runs tidy only and the Polish control says why it is unavailable (existing `unavailableReason`).
- Pill shows "Writing…" during polish. Target is about one second for a typical sentence; anything past the existing timeout falls back to the tidied text so insertion is never blocked.

## 7. Settings

Pages: General, Languages, Polish, Shortcut, Models, Permissions. Mostly the current `DictationSettingsPage` split into sections. New or changed:
- Shortcut: key choice, Behaviour (Hold or double-tap / Press to toggle), key conflict notice (existing `KeyConflictNotice`).
- Models: per-language downloads, disk use, delete, and the writer pack (3 GB) with its idle unload.
- Existing options kept: sounds, show pill, history, personal dictionary, trailing space, Press Return, restore clipboard.
- New features go under Settings, Experimental, off by default (project rule). Rewrite and auto-detect start there.

## 8. Open items and risks

| Item | Notes |
|---|---|
| Dither look | Done with synthetic levels (set `NV_PILL_LEVEL=0.7` in the debug launch). Tune square size and gain with a real voice. The densest part of the glow fills solid; decide if that is wanted |
| Double-tap timing | 0.3 s window is a guess. Test on external keyboards and the fn/Globe key, which macOS may also use for emoji or Dictation. `KeyConflicts.swift` covers this |
| ✕ semantics | Discard versus insert-so-far. Spec says discard |
| Rewrite (fn + shift) | Drawn in the mockup, not in code. Experimental |
| Auto-detect language | Shown "off" in the menu mockup. Needs a research spike, not promised |
| Accuracy per language | No per-language dictation accuracy is claimed anywhere in the design. Pull it from `research_notes` and `reports` before it goes on a website |
| Odia sample text | The before/after in the mockup was written without native review. Replace with a native speaker's sample |
| Apple Intelligence | Polish on English prefers it when present. Confirm it behaves the same as the writer pack on the benchmark set |
| Memory | Offline speech model plus the 3 GB writer can sit in memory together. Measure on an 8 GB Mac |
| Updates | Homebrew cask bumps on tag. In-app update check is not specified here |
| Name | The product is still "Nativity". Rename is out of scope |

## 9. Build order

1. Pill: new look (glass plus beam, six states), clickable ✕ while locked. Check on the debug launch with `debugShow(_:)`.
2. Input: double-tap latch, discard-on-single-tap, ✕ and Esc. Unit-test the key state machine with synthetic down/up times.
3. Gate: Transcribe and Meetings behind Experimental switches; cloud providers hidden on Mac; new onboarding.
4. Shell and settings: sidebar, pages, menu bar, language list with download states.
5. Polish for other languages: benchmark first, then enable per language.
6. Release: DMG and Homebrew through the existing workflow, then iterate.

## 10. Acceptance checks

- Hold fn in Notes, speak a sentence, release: text appears once, pill goes Listening, Writing, Inserted, then gone.
- Single quick tap: nothing typed, pill gone.
- Double-tap, speak for 30 s, press fn: all words typed, nothing lost from the start.
- Double-tap, tap ✕: nothing typed. Esc does the same.
- The pill never takes keyboard focus, and it still shows over full-screen apps (the panel already allows this).
- Works with Wi-Fi off, in Odia and Hindi at least, before any other language is called done.
- With Reduce Motion on, there is no travelling beam.
- No Screen Recording permission is requested.
