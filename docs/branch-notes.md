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
