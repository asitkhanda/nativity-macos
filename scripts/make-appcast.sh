#!/usr/bin/env bash
# Writes Sparkle's appcast.xml for one release: the newest version, its EdDSA-signed DMG, and the feed itself signed too.
# The app reads it from SUFeedURL (config/Info.plist), the copy attached to the newest GitHub release.
#
# Usage: make-appcast.sh <dmg> <version> <build> <dmg-url> <out.xml>
# Key:   the Sparkle EdDSA private key on standard input (CI: echo "$SPARKLE_PRIVATE_KEY" | make-appcast.sh ...),
#        or, with SPARKLE_KEY_FROM_KEYCHAIN=1, the key `generate_keys` stored in this Mac's login Keychain (local runs).
# Needs: SPARKLE_BIN, the folder with Sparkle's sign_update (default: the one Xcode fetched into build-rel/dd).
set -euo pipefail
cd "$(dirname "$0")/.."

DMG="${1:?Usage: make-appcast.sh <dmg> <version> <build> <dmg-url> <out.xml>}"
VERSION="${2:?version}"
BUILD="${3:?build}"
URL="${4:?dmg url}"
OUT="${5:?out.xml}"
SPARKLE_BIN="${SPARKLE_BIN:-build-rel/dd/SourcePackages/artifacts/sparkle/Sparkle/bin}"
MIN_MACOS="$(sed -n 's/^ *macOS: "\(.*\)"/\1/p' project.yml | head -1)"

KEY_ARGS=(--ed-key-file -)
KEY=""
if [[ "${SPARKLE_KEY_FROM_KEYCHAIN:-0}" == "1" ]]; then
  KEY_ARGS=()
else
  KEY="$(cat)"
  [[ -n "$KEY" ]] || { echo "No Sparkle private key on standard input."; exit 1; }
fi
sign() { if [[ -n "$KEY" ]]; then printf '%s\n' "$KEY" | "$SPARKLE_BIN/sign_update" "${KEY_ARGS[@]}" "$@"; else "$SPARKLE_BIN/sign_update" "$@"; fi; }

SIG="$(sign -p "$DMG")"
LENGTH="$(stat -f%z "$DMG")"
DATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"
NOTES="https://github.com/asitkhanda/nativity-macos-releases/releases/tag/v$VERSION"
# What's new, from CHANGELOG.md, goes into the update window itself. A release with no changelog entry stops here, so it never ships
# with empty notes (bump-version.sh writes the entry from [Unreleased]).
NOTES_HTML="$(python3 scripts/changelog-section.py "$VERSION" --html)" || { echo "Write the changelog entry for $VERSION first."; exit 1; }

cat > "$OUT" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>Nativity</title>
    <link>https://speaknativity.com/</link>
    <description>Nativity for Mac updates</description>
    <language>en</language>
    <item>
      <title>Nativity $VERSION</title>
      <pubDate>$DATE</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_MACOS</sparkle:minimumSystemVersion>
      <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
      <sparkle:fullReleaseNotesLink>$NOTES</sparkle:fullReleaseNotesLink>
      <description><![CDATA[<h2>What's new in Nativity $VERSION</h2>
$NOTES_HTML
<p><a href="$NOTES">Release page</a></p>]]></description>
      <enclosure url="$URL" length="$LENGTH" type="application/octet-stream" sparkle:edSignature="$SIG"/>
    </item>
  </channel>
</rss>
XML

# Signs the feed itself (embedded in the file), so the app can require a signed feed.
sign "$OUT"
echo "Wrote $OUT for Nativity $VERSION ($BUILD)"
