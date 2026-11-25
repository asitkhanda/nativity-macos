#!/usr/bin/env bash
# Re-signs Sparkle's helpers inside a built Nativity.app with the Developer ID identity, then the app itself.
# Xcode signs Sparkle.framework but leaves the helpers inside it (Autoupdate, Updater.app, the XPC services) ad-hoc signed,
# which notarization refuses. Inside-out, as Sparkle's documentation describes, with the hardened runtime and a timestamp.
# Usage: sign-sparkle.sh <Nativity.app> <signing identity>
set -euo pipefail
APP="${1:?Usage: sign-sparkle.sh <Nativity.app> <identity>}"
ID="${2:?identity}"
F="$APP/Contents/Frameworks/Sparkle.framework"
[[ -d "$F" ]] || { echo "No Sparkle.framework in $APP"; exit 1; }
sign() { codesign --force --sign "$ID" --options runtime --timestamp "$@"; }
sign "$F/Versions/B/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$F/Versions/B/XPCServices/Downloader.xpc"
sign "$F/Versions/B/Autoupdate"
sign "$F/Versions/B/Updater.app"
sign "$F"
# The app's own signature covers the framework's, so it is signed again, keeping its entitlements.
sign --preserve-metadata=entitlements,requirements,flags "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
