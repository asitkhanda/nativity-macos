# Nativity for Mac

Native macOS app (SwiftUI, macOS 26+, Apple Silicon), at feature parity with Nativity-iOS. Forked from the iOS sources; platform differences live in `Sources/Core/Platform.swift` and `#if os()` blocks.

```bash
xcodegen generate
xcodebuild -project Nativity.xcodeproj -scheme Nativity -destination 'platform=macOS' -derivedDataPath build build
```

Debug launch flags work as on iOS (`-demo`, `-exp`, `-seed`, `-offline`, `-lang xx`, `-wav file -autostart`, `-snap`).

## Releases

- **Mac App Store:** `scripts/release-mac.sh appstore` archives with automatic signing and uploads to App Store Connect (`--export-only` just makes `build-rel/appstore/Nativity.pkg`). It uses the same app record and bundle ID as the iOS app (Universal Purchase), so the macOS platform must be added to that record in App Store Connect first. Raise `CURRENT_PROJECT_VERSION` before each upload (`scripts/bump-version.sh` does it).
- **Homebrew:** run `scripts/bump-version.sh 1.0.1` (it updates `MARKETING_VERSION` and the build number in `project.yml`, commits, tags `v1.0.1` and pushes). `.github/workflows/release.yml` signs with Developer ID, notarizes, builds the DMG, publishes it to the public [nativity-macos-releases](https://github.com/asitkhanda/nativity-macos-releases) repo and bumps the cask in [homebrew-nativity-tap](https://github.com/asitkhanda/homebrew-nativity-tap). `scripts/release-mac.sh direct` does the same build locally.

Repository secrets the workflow needs: `APPLE_CERTIFICATE_P12`, `APPLE_CERTIFICATE_PASSWORD` (Developer ID Application certificate), `APPLE_API_KEY`, `APPLE_API_KEY_ID`, `APPLE_API_ISSUER_ID` (notarization), `NATIVITY_PUBLISH_TOKEN` (a token with contents write on the releases and tap repos), and optionally `APPLE_SIGN_IDENTITY`.

The `Direct` configuration defines `NATIVITY_DIRECT`, which hides the in-app tips (StoreKit works only in the App Store build).

Cactus (Lite) comes from the prebuilt macos-arm64 release in `Vendor/cactus`.
