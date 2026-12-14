#!/bin/bash
# Installs the experimental Cohere Transcribe 2 Nano English model for Nativity (Core ML, Apache-2.0).
#
# Downloads the pinned archive from Hugging Face (519 MB), checks its SHA-256 and every file in it, compiles the three Core ML models
# the app uses, and puts them where Nativity looks. Needs Xcode's command line tools (for coremlcompiler). The app lists "Cohere Nano"
# under Settings > Voice typing > Speech and microphone > English speech once the files are there.
#
#   scripts/install-cohere-nano.sh [path/to/cohere-transcribe-2-nano-coreml.zip] [destination folder]
set -euo pipefail

REVISION="212777cb7025541cf20a715c95cfd022e6ad11d1"
URL="https://huggingface.co/whispernotes/cohere-transcribe-2-nano-coreml/resolve/$REVISION/cohere-transcribe-2-nano-coreml.zip"
ZIP_SHA256="978146f4df1c52f6ea76775f37abbeb07a6067a3c899604d73b495ec64ad60cd"
DEST="${2:-$HOME/Library/Application Support/Offline/english-cohere-nano}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [ -n "${1:-}" ]; then
  ZIP="$1"
else
  ZIP="$WORK/model.zip"
  echo "Downloading the model (519 MB)..."
  curl -fL --progress-bar -o "$ZIP" "$URL"
fi

echo "Checking the archive..."
ACTUAL="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
if [ "$ACTUAL" != "$ZIP_SHA256" ]; then
  echo "The archive's checksum does not match ($ACTUAL). Nothing was installed." >&2
  exit 1
fi

unzip -q "$ZIP" -d "$WORK/unzipped"
ROOT="$(find "$WORK/unzipped" -maxdepth 1 -mindepth 1 -type d | head -1)"
(cd "$ROOT" && shasum -a 256 -c SHA256SUMS >/dev/null) || { echo "A file in the archive failed its checksum. Nothing was installed." >&2; exit 1; }

echo "Compiling the Core ML models..."
STAGE="$WORK/stage"
mkdir -p "$STAGE"
for name in CohereEncoder NanoCrossKV NanoDecoderStep; do
  xcrun coremlcompiler compile "$ROOT/model/$name.mlpackage" "$STAGE" >/dev/null
done
cp "$ROOT/model/tokenizer.json" "$ROOT/model/cohere_v2.json" "$ROOT/model/mel_filters.bin" "$STAGE/"
cp "$ROOT/LICENSE" "$ROOT/NOTICE" "$STAGE/"

mkdir -p "$(dirname "$DEST")"
rm -rf "$DEST.partial" "$DEST"
mv "$STAGE" "$DEST.partial"
mv "$DEST.partial" "$DEST"
echo "Installed to: $DEST"
echo "Restart Nativity, then choose Cohere Nano under Settings > Voice typing > Speech and microphone."
