# Branch notes: `improvements/tests-and-structure`

Read this before working on this branch. It is written for whoever (person or AI agent) picks the work up on another Mac.
Delete this file and its pointer in the README before the branch is merged into `main`.

## Where things stand

The app was compiled on the first Mac with code signing off (`CODE_SIGNING_ALLOWED=NO`); that Mac has no keys to produce a signed
build. **A signed build has not been made or tried.** Do that, and the testing below, on a Mac that has the signing keys
(`DEVELOPMENT_TEAM` is set in `project.yml`).

Do not push, merge or release without being asked.

| Commit | What |
|---|---|
| `0c1a41d` | Unit tests and CI, lexicons moved to resources, large files split, crash paths removed |
| `d47f252` | Cohere Transcribe 2 Nano, an experimental English speech model ([cohere-nano.md](cohere-nano.md)) |
| `7576284` | Clean-up happens a sentence at a time while you speak (`Sources/Mac/PolishPipeline.swift`) |
| `4787fcf` | "Clean-up model" setting; the English dictation model is preferred when downloaded |

## Defaults and models (decided 2026-12-17)

- English speech: **Cohere Nano** by default, downloaded by the app as a pack. Until it arrives Apple's model reads (macOS 26) or Parakeet. Apple's model and Parakeet remain choices, and are fetched only when chosen.
- English clean-up: the **English dictation model** (writer v2) is downloaded for everyone. Apple Intelligence stays as the "Clean-up model" option.
- Other languages: **IndicConformer** for the language in use. Shruti, IndicConformer XL and SraVaani are never downloaded unasked. When a language is switched (menu bar), `LanguageSwitch` says what is downloading and, where a model read the language 4+ points better in our tests, offers it with its size (`ModelAdvice.suggestion`). A language only XL or SraVaani reads gets that model.
- The Mac now checks the signature on `packs.json`, as iOS does (`PackManifest.swift`).
- Not touched: iOS and Android. R2: see `model-mirror/PUBLISH-2026-12-17.md` (nothing has been run against R2).
- Debug-only switches added: `-cleanup`, `-parakeet`, `-langswitch <id>`, `NV_SKIP`, `NV_INSTR`, `NV_SUPPORT_DIR`, `NV_PACKS_KEY`, and the `NVIO` / `NVAPPLE` / `NVPIPE` / `NVSKIP` / `NVLANG` prints. Strip the experiment ones before merging.

## Build and test

```bash
xcodegen generate
xcodebuild test -project Nativity.xcodeproj -scheme NativityTests -destination 'platform=macOS' -derivedDataPath build-test -skipMacroValidation
xcodebuild build -project Nativity.xcodeproj -scheme Nativity -destination 'platform=macOS' -derivedDataPath build-test -skipMacroValidation
python3 scripts/check-debug-isolation.py
```

- `-skipMacroValidation` is needed for the mlx-swift-lm macros.
- Do not pass `SWIFT_STRICT_CONCURRENCY` on the command line; it breaks a package's macro target.
- Quit the installed Nativity before running a debug build, or both answer the dictation key.

Models:

- Cohere Nano: `scripts/install-cohere-nano.sh` (519 MB download), then pick it under Settings › Voice typing › More settings › Speech and microphone.
- English dictation (clean-up) model: the download button under Settings › Voice typing › Clean-up (about 820 MB).

A long recorded dictation can be run through a debug build without a microphone:

```bash
scripts/make-cohere-test-audio.sh /tmp/clips
NV_NO_INSERT=1 NV_RESULT_FILE=/tmp/out.txt build-test/Build/Products/Debug/Nativity.app/Contents/MacOS/Nativity \
  -scratch -demo -offline -cohere -nokey -wav /tmp/clips/long_pauses16.wav -dictate 140
```

The app prints a `NVTIMING` line with the time taken after the key is let go, and the raw text. `/tmp/out.txt` gets what would have been typed.

## Not tested yet

- A signed build, and anything on a second Mac.
- The English dictation model as the default, running inside the app (its timings and whether spoken corrections are applied to the long clip).
  It was only compared on its own, before the setting existed.
- Accuracy of Cohere Nano and of either clean-up model on a real voice; every clip so far was a synthetic `say` voice.
- Whether reading Cohere at pauses changes any words compared with reading the whole recording at once.

## Measured so far (first Mac, synthetic speech)

- Wait after the key is let go, 128 s / 283-word clip: 12.2 s before the sentence-by-sentence pipeline, 0.7 s after. Apple's model was
  doing the clean-up and mostly did **not** apply it: all four "no wait" corrections stayed in.
- Apple's model took about 5 s per piece while recording, and its first call gets slower after the Mac has been idle
  (12.5 s cold, 5.1 s straight after, 9.1 s after 2 min, 14.6 s after 5 min).
- Clean-up model alone against Apple (seconds): 13-25 words 0.5-1.0 vs 1.4-3.8; 100 words 2.3 vs a 5 s timeout; 200+ words 5.0-6.2 vs a timeout.

## Agreed, not built

The owner approved five ways to speed up clean-up with Apple's model, and asked to leave out the riskier one (typing raw text first and
swapping in the cleaned text afterwards). Do not build that.

| # | Idea | State |
|---|---|---|
| 1 | Clean finished sentences while the person is still speaking | Built |
| 2 | Clean long text in pieces, each with its own time limit | Built |
| 3 | Send the model only the sentences that need it (`DictationPolish.needsPolish` already has the cues) | **Not built** |
| 4 | Trim the instructions and dictionary words Apple's model is given, and measure the difference | **Not built** |
| 5 | Keep Apple's model warm after idle | **Not built**; the app already prewarms at key press, so measure the gain first |

Notes for 3: with Smart clean-up on, `polish` currently sends every piece of five words or more. Skipping loses fixes of misheard words
in otherwise clean sentences, so make it a setting or say so in Settings.

Proposed, **not yet approved**: shorten the wait after the key is let go to about 2 s (`budget: 10` in `DictationController`), and then
type the tidied text.

## Ideas discussed, not approved

**Switching language by itself**, as [Utter](https://github.com/AshmikRagesh/Utter) does: cut at pauses, read each piece with
Parakeet (English) and with IndicConformer for the chosen Indian languages, and keep the most confident result, with a handicap for the
Indian models on short clips and a small bonus for the last language heard. Nativity already has both engines (`english-parakeet`, and
IndicConformer XL in `OnnxASR.swift`, one shared encoder with a mask per language). Missing: per-language confidence from the Indian
decoder, comparing it with `transcribe_token::p` from transcribe.cpp, an "Auto" language setting, and English-only clean-up per piece.
First step would be a small accuracy and timing test before any UI.

## Planned feature: ignore other speakers (not built)

Goal: dictation keeps only the voice of the person using the Mac. The owner asked for the plan to be recorded, not built. Nativity has no
speaker recognition today (`SpeechCheck` only tells speech from other sound).

**Do this first.** Record real clips of the situation that matters (someone at the next desk, a TV): your voice alone, the other alone,
taking turns, and talking over each other. Try two cheap options on them before adding a model: a headset or close microphone, and Apple's
voice processing (`AVAudioInputNode.setVoiceProcessingEnabled`; note it can lower other audio). If neither is good enough, those clips are
the test set for stage 1.

| Stage | What it handles | Needs |
|---|---|---|
| 1. Voiceprint check on each stretch between pauses; drop stretches that are not the enrolled voice before transcription | Others speaking between your sentences | A small speaker-embedding model (WeSpeaker, ECAPA or CAM++ are candidates, none tried) on the ONNX Runtime already in the app |
| 2. Add speaker tracking (diarisation) | Turns with no pause between them | A second model |
| 3. Target-speaker transcription or voice extraction | Overlapping speech | Heavy; may replace the speech engine. No small, proven on-device model has been identified |

A voiceprint-aware speech detector ("personal VAD") would be a better form of stage 1 if a good small model exists; not searched for yet.

Stage 1 design:

- Enrolment: 20-30 s of natural speech on the microphone that will be used. Keep the voiceprint on the Mac only, say what it is, and give
  "delete my voice". It is biometric data.
- Cut at pauses as the Cohere session does (`commitAtPause` in `CohereSession.swift`) and filter samples before `transcribe`. Cohere and
  Parakeet read recorded audio, so this is direct; Apple's speech model is fed live and would need about a second of buffering.
- Score only stretches of at least 1 s. Keep a very short one ("yes", "no") when it sits next to your own speech.
- Start lenient and offer a strict setting: dropping the user's own words is worse than letting a few of someone else's through.
- Update the voiceprint only from dictations with a single voice.
- The setting must not promise "only you": stage 1 does not remove a voice that overlaps yours.
- Tune the threshold on the real recordings above, never on `say` voices. Measure own words lost and other people's words leaked.

Reference: [Dibs](https://github.com/lookastraybug/dibs) (Apache-2.0) enrols a voiceprint from a read script, labels speakers with LS-EEND,
checks each against the voiceprint on the parts where they talk alone, and uses a Whisper-based target-speaker model (DiCoW, up to 3.57 GB)
for overlap. Its author reports 0.4-6% of own words wrong and about 1% or less of others' leaking in most tests, and that Apple's voice
isolation did not work well. Not verified here; its matching code and thresholds were not read.
