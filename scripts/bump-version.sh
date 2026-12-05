#!/usr/bin/env bash
# Bumps the app version, commits it, tags it and pushes, which starts the Homebrew release (.github/workflows/release.yml).
#   scripts/bump-version.sh 1.0.1            bump, commit, tag v1.0.1, push the commit and the tag
#   scripts/bump-version.sh 1.0.1 --no-push  do everything except the push
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?usage: bump-version.sh <version, e.g. 1.0.1> [--no-push]}"
PUSH=1; [[ "${2:-}" == "--no-push" ]] && PUSH=0
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Version must look like 1.2.3"; exit 1; }
[[ "$(git rev-parse --abbrev-ref HEAD)" == "main" ]] || { echo "Switch to main first."; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "Commit or stash your changes first."; exit 1; }
git fetch -q origin
[[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || { echo "main is not up to date with origin; pull or push first."; exit 1; }
git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null && { echo "Tag v$VERSION already exists."; exit 1; }

# Turn the changelog's Unreleased section into this version's entry, and open a new empty one.
python3 - "$VERSION" <<'PY'
import datetime, re, sys
version = sys.argv[1]
text = open("CHANGELOG.md").read()
m = re.search(r"## \[Unreleased\]\n(.*?)(?=\n## \[)", text, re.S)
if not m or not m.group(1).strip():
    sys.exit("CHANGELOG.md has nothing under [Unreleased]. Describe the changes first, then run this again.")
today = datetime.date.today().isoformat()
text = text.replace("## [Unreleased]\n", f"## [Unreleased]\n\n## [{version}] - {today}\n", 1)
prev = re.search(r"\n## \[(\d+\.\d+\.\d+)\]", text[text.index(f"## [{version}]") + 5:])
text = re.sub(r"\[Unreleased\]: .*", f"[Unreleased]: https://github.com/asitkhanda/nativity-macos/compare/v{version}...HEAD", text, count=1)
if prev:
    text = re.sub(r"(\[Unreleased\]: .*\n)", rf"\1[{version}]: https://github.com/asitkhanda/nativity-macos/compare/v{prev.group(1)}...v{version}\n", text, count=1)
open("CHANGELOG.md", "w").write(text)
PY


BUILD=$(sed -n 's/.*CURRENT_PROJECT_VERSION: "\(.*\)"/\1/p' project.yml | head -1)
sed -i '' "s/MARKETING_VERSION: \".*\"/MARKETING_VERSION: \"$VERSION\"/; s/CURRENT_PROJECT_VERSION: \".*\"/CURRENT_PROJECT_VERSION: \"$((BUILD + 1))\"/" project.yml
xcodegen generate >/dev/null
git add -A
git commit -q -m "Bump version to $VERSION (build $((BUILD + 1)))"
git tag "v$VERSION"
echo "Committed and tagged v$VERSION (build $((BUILD + 1)))."
if [[ $PUSH == 1 ]]; then
  git push origin main "v$VERSION"
  echo "Pushed. Watch the release: gh run watch --repo asitkhanda/nativity-macos"
else
  echo "Not pushed. When ready: git push origin main v$VERSION"
fi
