#!/bin/zsh
# Builds Nativity for the Mac.
#   scripts/release-mac.sh appstore   archive and upload to App Store Connect
#   scripts/release-mac.sh direct     Developer ID build and notarized DMG for Homebrew (local; CI does this on a version tag)
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:?usage: release-mac.sh appstore|direct}
xcodegen generate
case $mode in
  appstore)
    xcodebuild -project Nativity.xcodeproj -scheme Nativity -configuration Release -archivePath build-rel/Nativity.xcarchive archive
    xcodebuild -exportArchive -archivePath build-rel/Nativity.xcarchive -exportOptionsPlist config/ExportOptions-appstore.plist -exportPath build-rel/appstore
    ;;
  direct)
    # Local Developer ID build: SIGN_IDENTITY (your "Developer ID Application: ..." name) and NOTARY_PROFILE (`xcrun notarytool store-credentials`).
    scripts/build-dmg.sh
    echo "To publish, push a tag (git tag v<version> && git push origin v<version>): the Release workflow does the rest."
    ;;
  *) echo "usage: release-mac.sh appstore|direct"; exit 1 ;;
esac
