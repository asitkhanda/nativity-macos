# Nativity for Mac

Native macOS app (SwiftUI, macOS 15+, Apple Silicon; Liquid Glass and Apple Intelligence features light up on macOS 26), at feature parity with Nativity-iOS. Forked from the iOS sources; platform differences live in `Sources/Core/Platform.swift` and `#if os()` blocks.

```bash
xcodegen generate
xcodebuild -project Nativity.xcodeproj -scheme Nativity -destination 'platform=macOS' -derivedDataPath build build
```

Debug launch flags work as on iOS (`-demo`, `-exp`, `-seed`, `-offline`, `-lang xx`, `-wav file -autostart`, `-snap`).

## Releases

Nativity for Mac is not sandboxed and is not in the Mac App Store: dictating into other apps needs Accessibility and Input Monitoring, which the sandbox cannot grant. It ships as a notarized, Developer ID signed DMG.

- **Homebrew:** run `scripts/bump-version.sh 1.0.1` (it updates `MARKETING_VERSION` and the build number in `project.yml`, commits, tags `v1.0.1` and pushes). `.github/workflows/release.yml` signs with Developer ID, notarizes, builds the DMG, publishes it to the public [nativity-macos-releases](https://github.com/asitkhanda/nativity-macos-releases) repo and bumps the cask in [homebrew-nativity-tap](https://github.com/asitkhanda/homebrew-nativity-tap). `scripts/release-mac.sh direct` does the same build locally.

Repository secrets the workflow needs: `APPLE_CERTIFICATE_P12`, `APPLE_CERTIFICATE_PASSWORD` (Developer ID Application certificate), `APPLE_API_KEY`, `APPLE_API_KEY_ID`, `APPLE_API_ISSUER_ID` (notarization), `NATIVITY_PUBLISH_TOKEN` (a token with contents write on the releases and tap repos), and optionally `APPLE_SIGN_IDENTITY`.

The `Direct` configuration defines `NATIVITY_DIRECT`, which hides the in-app tips (StoreKit works only in the App Store build).

Cactus (Lite) comes from the prebuilt macos-arm64 release in `Vendor/cactus`.
