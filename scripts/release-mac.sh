#!/bin/zsh
# Builds Nativity for the Mac.
#   scripts/release-mac.sh appstore [--export-only]   archive and upload to App Store Connect (or only export the .pkg)
#   scripts/release-mac.sh direct     Developer ID build and notarized DMG for Homebrew (local; CI does this on a version tag)
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:?usage: release-mac.sh appstore|direct}
xcodegen generate
case $mode in
  appstore)
    # APP_VERSION / APP_BUILD override the version and build number from project.yml (for example the first App Store release as
    # APP_VERSION=1.0.0 while Homebrew is already past it).
    # Mac App Store: archives with automatic signing (your Xcode account makes the Apple Distribution and installer certificates)
    # and uploads to App Store Connect. `--export-only` stops after making build-rel/appstore/Nativity.pkg, which uploads nothing.
    rm -rf build-rel/Nativity.xcarchive build-rel/appstore
    xcodebuild -project Nativity.xcodeproj -scheme Nativity -configuration Release -destination 'generic/platform=macOS' \
      -archivePath build-rel/Nativity.xcarchive -allowProvisioningUpdates \
      ${APP_VERSION:+MARKETING_VERSION="$APP_VERSION"} ${APP_BUILD:+CURRENT_PROJECT_VERSION="$APP_BUILD"} archive
    if [[ "${2:-}" == "--export-only" ]]; then
      xcodebuild -exportArchive -archivePath build-rel/Nativity.xcarchive -exportOptionsPlist config/ExportOptions-appstore-export.plist \
        -exportPath build-rel/appstore -allowProvisioningUpdates
      echo "Exported build-rel/appstore/Nativity.pkg (not uploaded)."
    else
      xcodebuild -exportArchive -archivePath build-rel/Nativity.xcarchive -exportOptionsPlist config/ExportOptions-appstore.plist \
        -exportPath build-rel/appstore -allowProvisioningUpdates
      echo "Uploaded to App Store Connect. The build appears under TestFlight and the app's Mac version after processing."
    fi
    ;;
  direct)
    # Local Developer ID build: SIGN_IDENTITY (your "Developer ID Application: ..." name) and NOTARY_PROFILE (`xcrun notarytool store-credentials`).
    scripts/build-dmg.sh
    echo "To publish, push a tag (git tag v<version> && git push origin v<version>): the Release workflow does the rest."
    ;;
  *) echo "usage: release-mac.sh appstore|direct"; exit 1 ;;
esac
