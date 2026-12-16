# Cohere Nano (the default English model)

Cohere Transcribe 2 Nano, converted to Core ML by Whisper Notes ([model](https://huggingface.co/whispernotes/cohere-transcribe-2-nano-coreml), [code](https://github.com/WhisperNotesHQ/cohere-transcribe-2-nano-coreml), [write-up](https://whispernotes.app/research/cohere-transcribe-2-nano-core-ml)). Apache-2.0. Needs macOS 15 or later.

## Install on a Mac

The app downloads it by itself (a signed pack, `FeaturePack.cohere`, fetched in the background on an unmetered connection). The script below is for development, and for building the files that are published to the mirror (`model-mirror/stage-packs.py`).

```bash
scripts/install-cohere-nano.sh
```

It downloads the pinned archive (519 MB, revision `212777cb`), checks its SHA-256 and every file in it, compiles the three Core ML models the app uses, and puts the result in `~/Library/Application Support/Offline/english-cohere-nano` (about 465 MB). Pass a path to an already-downloaded zip as the first argument to skip the download. It needs Xcode's command line tools.

Restart Nativity, then pick **Cohere Nano (experimental)** under Settings › Voice typing › More settings › Speech and microphone. The option only appears once the files are there. Delete the folder to remove the model; the app falls back to Parakeet.

The first load after installing takes about 30 s while Core ML prepares the model for the Neural Engine; later loads take about 2 s. With the model selected, Nativity loads it at launch so the first key press does not wait.

## How it works

`Sources/Core/Offline/CohereNano.swift` (no app dependencies, so it is unit-tested on its own) holds the mel features, the tokenizer, the four-step Core ML read and the pause-aware splitting of recordings longer than 35 s. `CohereSession.swift` is the dictation session, shaped like `EnglishSession` (the audio is kept while the key is held and read whole when it is let go; live words re-read the last ten seconds each second). Word timestamps and draft verification from the reference code are not used. Once a recording is longer than 8 s, a pause of 0.7 s makes the session read what came before it, so the words are already there when the key is let go and the clean-up of the earlier sentences can start (`Sources/Mac/PolishPipeline.swift`).

## Testing

Unit tests run without the model. The real-model tests run when pointed at an installed folder and some 16 kHz mono wav files:

```bash
TEST_RUNNER_NV_COHERE_DIR="$HOME/Library/Application Support/Offline/english-cohere-nano" \
TEST_RUNNER_NV_COHERE_AUDIO=/path/to/folder/with/the/wavs \
xcodebuild test -project Nativity.xcodeproj -scheme NativityTests -destination 'platform=macOS' -skipMacroValidation
```

`scripts/make-cohere-test-audio.sh <folder>` makes the three clips with `say`.

To try it in a debug build of the app with a recorded clip instead of the microphone: `NV_NO_INSERT=1 NV_RESULT_FILE=/tmp/out.txt Nativity -scratch -demo -offline -cohere -nokey -wav clip16.wav -dictate 9` (16-bit PCM wav; `NV_COHERE_DIR` overrides where the model is looked for).

## Known limits

- The numbers on the model page are the publisher's own, on read speech; compare it with Parakeet and Apple on your own voice before relying on it.
- Hosted on the mirror as the `cohere` pack once `model-mirror/PUBLISH-2026-12-17.md` has been followed; until then only the install script puts it on a Mac.
- A recording is read in stretches of up to 33 s, cut at the quietest moment near the end of each.
- The model supports 14 languages; only English is wired up. No Indian language is among them.
