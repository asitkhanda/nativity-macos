# Nativity for Mac

Voice typing for the Mac, in English and 22 Indian languages. Hold a key in any app, speak, and clean text appears at the cursor. Every speech and clean-up model runs on your Mac: no account, no cloud speech service, and nothing you say leaves the machine.

[Website](https://speaknativity.com) · [Download](https://github.com/asitkhanda/nativity-macos-releases/releases/latest) · [Changelog](CHANGELOG.md)

Requires macOS 15 or later on Apple Silicon. Apple Intelligence and Liquid Glass features light up on macOS 26.

> **Working branch.** If you are on `improvements/tests-and-structure` (person or AI agent), read [docs/branch-notes.md](docs/branch-notes.md) first:
> what is done, what is not tested, what is left, and what not to build. Remove this note before merging.

## Install

```bash
brew tap asitkhanda/nativity-tap
brew install --cask nativity
```

Or download the notarized DMG from [Releases](https://github.com/asitkhanda/nativity-macos-releases/releases).

> **Releases live in a separate repository.** This repository holds the source code only. The built, notarized DMGs, the update feed (`appcast.xml`) and the build-dependency archives are published to [asitkhanda/nativity-macos-releases](https://github.com/asitkhanda/nativity-macos-releases), so this repository's Releases page is empty by design.

The app updates itself (Sparkle, signed feed read from that repository).

Nativity is not sandboxed and is not in the Mac App Store: typing into other apps needs Accessibility and Input Monitoring, which the sandbox cannot grant.

## What it does

- **Hold to talk, anywhere.** Press and hold the fn key (or right ⌥/⌘/⌃) in any app, speak, release. Esc cancels. A double-tap locks hands-free mode.
- **Offline speech models.** English runs on NVIDIA Parakeet TDT 0.6B v2 through transcribe.cpp, the open speech engine from the Handy project, on Apple's on-device speech model, or (experimental, installed with `scripts/install-cohere-nano.sh`) on Cohere Transcribe 2 Nano through Core ML. Indian languages run on on-device models (ONNX Runtime and Cactus) chosen per language.
- **Smart clean-up (English).** Removes fillers, stutters and false starts, fixes spoken corrections, and knows which app you are typing in and your dictionary words. It uses Apple Intelligence where available, or a small Qwen3.5-0.8B fine-tune on the Mac's GPU through MLX. A safety check throws away any output that uses words you did not say.
- **Personal dictionary.** Learns the names and technical words you use, stored on your Mac as words only (no sentences, no audio). Export and import it between Macs.
- **Menu bar app.** Closing the window keeps voice typing running from the menu bar; use **Quit Nativity** there to exit.
- **Insights.** Words, time saved, speaking pace and a 28-day heatmap, computed on-device.

## Privacy

Audio and text stay on your Mac. The one network feature is an anonymous daily usage count through [TelemetryDeck](https://telemetrydeck.com) (app version, macOS version, Mac model, and an untraceable code), plus a crash-signal count. Turn it off in Settings › About › **Share anonymous usage counts**. Model downloads and update checks fetch files from Hugging Face, our model mirror and GitHub; they send no personal data.

## Build from source

You need Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate
xcodebuild -project Nativity.xcodeproj -scheme Nativity -destination 'platform=macOS' -derivedDataPath build build
```

Debug launch flags: `-demo`, `-exp`, `-seed`, `-offline`, `-lang xx`, `-wav file -autostart`, `-snap`. Run the tests with `xcodebuild test -scheme NativityTests -destination 'platform=macOS' -skipMacroValidation`; see [CONTRIBUTING.md](CONTRIBUTING.md).

Layout:

| Path | What is in it |
|---|---|
| `Sources/Mac` | Dictation, hotkey, text insertion, pill, menu bar, settings |
| `Sources/Core` | Speech engines, language catalog, offline model store, themes |
| `Sources/Resources` | Fonts, the model catalog, and the Roman-spelling word lists (`Roman/*.tsv`) |
| `Sources/Debug` | Debug-only benchmarks and screenshot helpers, never in a release build |
| `Tests/` | Unit tests for the clean-up, safety check, shortcut rules, key gestures, history and romanisation |
| `Packages/` | `BeamKit`, `TranscribeCpp`, and a vendored `onnxruntime-swift-package-manager` |
| `Vendor/cactus` | Prebuilt Cactus (Lite) runtime for macOS arm64 |
| `scripts/` | Version bump, DMG build, notarization, appcast and cask scripts |
| `docs/` | Dictation spec, the on-device LLM benchmark for clean-up models, and the Swift 6 migration notes |

`scripts/build-deps.py` keeps a self-hosted copy of every dependency the build downloads, so the app can still be built if an upstream disappears.

## Releasing

Releases are cut by maintainers; the workflow needs signing and notarization secrets, so it will not run in a fork.

`scripts/bump-version.sh 1.0.1` updates the version in `project.yml`, turns the **Unreleased** changelog section into that version's entry, commits, tags `v1.0.1` and pushes. `.github/workflows/release.yml` then signs with Developer ID, notarizes, builds the DMG, publishes it with a signed Sparkle appcast to [nativity-macos-releases](https://github.com/asitkhanda/nativity-macos-releases), and bumps the cask in [homebrew-nativity-tap](https://github.com/asitkhanda/homebrew-nativity-tap). `scripts/release-mac.sh direct` does the same build locally.

Required repository secrets (names only): `APPLE_CERTIFICATE_P12`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_API_KEY`, `APPLE_API_KEY_ID`, `APPLE_API_ISSUER_ID`, `SPARKLE_PRIVATE_KEY`, `NATIVITY_PUBLISH_TOKEN`, and optionally `APPLE_SIGN_IDENTITY`.

## Contributing

Issues and pull requests are welcome; start with [CONTRIBUTING.md](CONTRIBUTING.md). Add a line under **Unreleased** in `CHANGELOG.md` for every user-visible change (Added, Changed, Fixed, Removed). Please never commit keys, certificates, tokens or `.env` files.

## License

Nativity for Mac is licensed under the [Apache License 2.0](LICENSE). Third-party components keep their own licenses: transcribe.cpp and ggml (MIT, see `Packages/TranscribeCpp/THIRD-PARTY-LICENSES.md`), BeamKit (MIT), Cactus and ONNX Runtime (Apache-2.0 and MIT), Apfel Grotezk font (SIL OFL 1.1), and Hugeicons / kubai icons (see `config/`). The Parakeet model is CC BY 4.0 by NVIDIA. The optional Cohere Transcribe 2 Nano model and its Core ML reader are Apache-2.0 (Cohere Labs; Core ML conversion and example code by Whisper Notes, see `Sources/Core/Offline/CohereNano.swift`). The Nativity name and icon are not covered by the license.
