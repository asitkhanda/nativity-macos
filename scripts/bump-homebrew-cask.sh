#!/usr/bin/env bash
# Bump version and sha256 in the nativity Homebrew cask.
# Usage: bump-homebrew-cask.sh <version> <dmg-sha256> [cask-file]
# AUTO_UPDATES=1 also adds `auto_updates true` (the app updates itself with Sparkle, so brew should not fight it). Only do that once
# the installed copies already have Sparkle: brew upgrade skips auto_updates casks, so older copies would stay behind.
set -euo pipefail

VERSION="${1:?Usage: bump-homebrew-cask.sh <version> <dmg-sha256> [cask-file]}"
DMG_SHA="${2:?Usage: bump-homebrew-cask.sh <version> <dmg-sha256> [cask-file]}"
CASK_FILE="${3:-Casks/nativity.rb}"

if [[ ! -f "$CASK_FILE" ]]; then
  echo "Cask file not found: $CASK_FILE"
  exit 1
fi

if [[ ! "$DMG_SHA" =~ ^[a-f0-9]{64}$ ]]; then
  echo "Invalid SHA256: $DMG_SHA"
  exit 1
fi

ruby - "$CASK_FILE" "$VERSION" "$DMG_SHA" "${AUTO_UPDATES:-0}" <<'RUBY'
path, version, sha, auto = ARGV
contents = File.read(path)
contents.sub!(/version "[^"]*"/, %(version "#{version}"))
contents.sub!(/sha256 "[^"]*"/, %(sha256 "#{sha}"))
if auto == "1" && contents !~ /^\s*auto_updates true/
  # Homebrew's stanza order puts auto_updates before depends_on (or before the app, if there is none).
  contents.sub!(/^( *)(depends_on|app) /) { "#{$1}auto_updates true\n#{$1}#{$2} " }
end
File.write(path, contents)
RUBY

echo "Updated $CASK_FILE to version $VERSION"
