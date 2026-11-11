#!/bin/zsh
# Builds Nativity for the Mac.
#   scripts/release-mac.sh appstore   archive and upload to App Store Connect
#   scripts/release-mac.sh direct     Developer ID build, notarized DMG for Homebrew (needs NOTARY_PROFILE: `xcrun notarytool store-credentials`)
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
    : "${NOTARY_PROFILE:?set NOTARY_PROFILE to a notarytool keychain profile}"
    xcodebuild -project Nativity.xcodeproj -scheme Nativity -configuration Direct -archivePath build-rel/Nativity-direct.xcarchive archive
    xcodebuild -exportArchive -archivePath build-rel/Nativity-direct.xcarchive -exportOptionsPlist config/ExportOptions-developerid.plist -exportPath build-rel/direct
    version=$(defaults read "$PWD/build-rel/direct/Nativity.app/Contents/Info" CFBundleShortVersionString)
    dmg="build-rel/Nativity-$version.dmg"
    rm -f "$dmg"
    hdiutil create -volname Nativity -srcfolder build-rel/direct/Nativity.app -ov -format UDZO "$dmg"
    xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$dmg"
    spctl -a -t open --context context:primary-signature -vv "$dmg"
    echo "sha256: $(shasum -a 256 "$dmg" | cut -d' ' -f1)"
    echo "Upload $dmg to a GitHub release, then update the cask (config/nativity.rb.template) with the version and sha256."
    ;;
  *) echo "usage: release-mac.sh appstore|direct"; exit 1 ;;
esac
