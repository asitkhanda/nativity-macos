# Nativity for Mac

Native macOS app (SwiftUI, macOS 15+, Apple Silicon; Liquid Glass and Apple Intelligence features light up on macOS 26), built as a dictation-first Mac companion alongside Transcribe and Meetings. Forked from the iOS sources; platform differences live in `Sources/Core/Platform.swift` and `#if os()` blocks.

## Highlights

- **Dictation-first & Menu Bar lifecycle:** Closing or quitting from the Dock (`Cmd+Q` / Dock Quit) hides the window and removes Nativity from the Dock while keeping Voice Typing and the template B&W Menu Bar icon active in the background (use **Quit Nativity** in the Menu Bar to exit completely).
- **English Voice Typing clean-up & gating:** `DictationCleanup` normalizes punctuation, contractions, standalone `i`, and sentence casing, paired with `DictationPolish` (Apple Intelligence or local writer model) and 100 ms RMS `VoiceGate` + 300 ms pre-roll in `LiteSession`.
- **Feature parity:** On-device `UsageStats` powering the **Insights** page (words, time saved, WPM, 28-day heatmap & streaks, mode & language breakdowns), background model prefetching on unmetered networks, **ElevenLabs** (`scribe_v2_realtime`) support, and centered live speech with soft edge fade in **Transcribe**.

```bash
xcodegen generate
xcodebuild -project Nativity.xcodeproj -scheme Nativity -destination 'platform=macOS' -derivedDataPath build build
```

Debug launch flags work as on iOS (`-demo`, `-exp`, `-seed`, `-offline`, `-lang xx`, `-wav file -autostart`, `-snap`).

## Changelog

`CHANGELOG.md` records what changed in each version. Add a line under **Unreleased** with every user-visible change (Added, Changed, Fixed, Removed). `scripts/bump-version.sh` refuses to release while **Unreleased** is empty, and turns it into the new version's entry, dated, when it bumps.

## Releases

Nativity for Mac is not sandboxed and is not in the Mac App Store: dictating into other apps needs Accessibility and Input Monitoring, which the sandbox cannot grant. It ships as a notarized, Developer ID signed DMG.

- **Homebrew:** run `scripts/bump-version.sh 1.0.1` (it updates `MARKETING_VERSION` and the build number in `project.yml`, commits, tags `v1.0.1` and pushes). `.github/workflows/release.yml` signs with Developer ID, notarizes, builds the DMG, publishes it to the public [nativity-macos-releases](https://github.com/asitkhanda/nativity-macos-releases) repo and bumps the cask in [homebrew-nativity-tap](https://github.com/asitkhanda/homebrew-nativity-tap). `scripts/release-mac.sh direct` does the same build locally.

Repository secrets the workflow needs: `APPLE_CERTIFICATE_P12`, `APPLE_CERTIFICATE_PASSWORD` (Developer ID Application certificate), `APPLE_API_KEY`, `APPLE_API_KEY_ID`, `APPLE_API_ISSUER_ID` (notarization), `NATIVITY_PUBLISH_TOKEN` (a token with contents write on the releases and tap repos), and optionally `APPLE_SIGN_IDENTITY`.

The `Direct` configuration defines `NATIVITY_DIRECT`, which hides the in-app tips (StoreKit works only in the App Store build).

Cactus (Lite) comes from the prebuilt macos-arm64 release in `Vendor/cactus`.
