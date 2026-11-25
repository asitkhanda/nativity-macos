#!/usr/bin/env bash
# Builds, signs (Developer ID), notarizes and staples Nativity for the Mac, then packs it into a notarized DMG.
#
# Needs:  SIGN_IDENTITY   the "Developer ID Application: ..." identity
#         notarization    either NOTARY_PROFILE (a `notarytool store-credentials` profile, for local runs)
#                         or APPLE_API_KEY_PATH + APPLE_API_KEY_ID + APPLE_API_ISSUER_ID (CI)
# Optional: VERSION, BUILD (default: MARKETING_VERSION and CURRENT_PROJECT_VERSION from project.yml), APPLE_TEAM_ID
# Result: build-rel/Nativity-<version>.dmg, and its sha256 printed (and written to $GITHUB_OUTPUT when set).
set -euo pipefail
cd "$(dirname "$0")/.."

: "${SIGN_IDENTITY:?set SIGN_IDENTITY to your Developer ID Application identity}"
TEAM="${APPLE_TEAM_ID:-D253L2SX65}"
VERSION="${VERSION:-$(sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml | head -1)}"
BUILD="${BUILD:-$(sed -n 's/.*CURRENT_PROJECT_VERSION: "\(.*\)"/\1/p' project.yml | head -1)}"

SKIP_NOTARIZE="${SKIP_NOTARIZE:-0}"   # 1: build, sign and pack only, to test the pipeline without Apple's notarization
if [[ "$SKIP_NOTARIZE" == "1" ]]; then
  NOTARY=()
elif [[ -n "${NOTARY_PROFILE:-}" ]]; then
  NOTARY=(--keychain-profile "$NOTARY_PROFILE")
elif [[ -n "${APPLE_API_KEY_PATH:-}" && -n "${APPLE_API_KEY_ID:-}" && -n "${APPLE_API_ISSUER_ID:-}" ]]; then
  NOTARY=(--key "$APPLE_API_KEY_PATH" --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER_ID")
else
  echo "Set NOTARY_PROFILE, or APPLE_API_KEY_PATH, APPLE_API_KEY_ID and APPLE_API_ISSUER_ID."; exit 1
fi

# Submits a file to Apple and waits. If Apple does not accept it, prints Apple's log of what was wrong and stops.
notarize() {
  local out id
  out="$(xcrun notarytool submit "$1" "${NOTARY[@]}" --wait 2>&1 | tee /dev/stderr)"
  if ! grep -q "status: Accepted" <<<"$out"; then
    id="$(awk '/^ *id:/ {print $2; exit}' <<<"$out")"
    echo "Notarization was not accepted. Apple's log:"
    xcrun notarytool log "$id" "${NOTARY[@]}" || true
    exit 1
  fi
}

OUT=build-rel
rm -rf "$OUT/dd" "$OUT/stage" "$OUT/Nativity.zip" "$OUT/Nativity-$VERSION.dmg"
mkdir -p "$OUT"

echo "Building Nativity $VERSION ($BUILD)..."
xcodebuild -project Nativity.xcodeproj -scheme Nativity -configuration Direct -destination 'platform=macOS' \
  -derivedDataPath "$OUT/dd" -skipMacroValidation -skipPackagePluginValidation build \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$SIGN_IDENTITY" DEVELOPMENT_TEAM="$TEAM" \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" OTHER_CODE_SIGN_FLAGS="--timestamp" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO
APP="$OUT/dd/Build/Products/Direct/Nativity.app"
scripts/sign-sparkle.sh "$APP" "$SIGN_IDENTITY"   # also verifies the whole app's signature

if [[ "$SKIP_NOTARIZE" != "1" ]]; then
  echo "Notarizing the app..."
  ditto -c -k --keepParent "$APP" "$OUT/Nativity.zip"
  notarize "$OUT/Nativity.zip"
  xcrun stapler staple "$APP"
fi

echo "Creating the DMG..."
mkdir -p "$OUT/stage"
cp -R "$APP" "$OUT/stage/"
ln -s /Applications "$OUT/stage/Applications"
DMG="$OUT/Nativity-$VERSION.dmg"
hdiutil create -volname Nativity -srcfolder "$OUT/stage" -ov -format UDZO "$DMG"
codesign --force --sign "$SIGN_IDENTITY" --timestamp "$DMG"
if [[ "$SKIP_NOTARIZE" != "1" ]]; then
  notarize "$DMG"
  xcrun stapler staple "$DMG"
  spctl -a -t open --context context:primary-signature -vv "$DMG"
fi

SHA="$(shasum -a 256 "$DMG" | awk '{print $1}')"
echo "DMG: $DMG"
echo "sha256: $SHA"
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  { echo "dmg=$DMG"; echo "sha=$SHA"; echo "version=$VERSION"; echo "build=$BUILD"; } >> "$GITHUB_OUTPUT"
fi
