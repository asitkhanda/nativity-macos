# Nativity for Mac

Native macOS app (SwiftUI, macOS 26+, Apple Silicon), at feature parity with Nativity-iOS. Forked from the iOS sources; platform differences live in `Sources/Core/Platform.swift` and `#if os()` blocks.

```bash
xcodegen generate
xcodebuild -project Nativity.xcodeproj -scheme Nativity -destination 'platform=macOS' -derivedDataPath build build
```

Debug launch flags work as on iOS (`-demo`, `-exp`, `-seed`, `-offline`, `-lang xx`, `-wav file -autostart`, `-snap`).

Releases: `scripts/release-mac.sh appstore` (Mac App Store) or `scripts/release-mac.sh direct` (notarized DMG for the Homebrew cask, `config/nativity.rb.template`). The `Direct` configuration defines `NATIVITY_DIRECT`, which hides the in-app tips (StoreKit works only in the App Store build).

Cactus (Lite) comes from the prebuilt macos-arm64 release in `Vendor/cactus`.
