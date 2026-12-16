#!/bin/bash
# Makes 16 kHz mono clips with macOS's `say`: short.wav, numbers.wav and long.wav for the real-model Cohere tests, and
# long_pauses16.wav for running a long dictation through a debug build (see docs/branch-notes.md).
#   scripts/make-cohere-test-audio.sh <output folder>
set -euo pipefail
OUT="${1:?usage: make-cohere-test-audio.sh <output folder>}"
mkdir -p "$OUT"
FORMAT=(--file-format=WAVE --data-format=LEF32@16000)
say -o "$OUT/short.wav" "${FORMAT[@]}" "Hello, this is a test of the new speech model. Please schedule the meeting for Tuesday at three p m."
say -o "$OUT/numbers.wav" "${FORMAT[@]}" "I think we should order two hundred and fifty units, and then send the invoice to doctor Rao by Friday."
LONG="The quarterly report shows revenue growth of twelve percent across all regions. Our engineering team shipped three major features this month, including offline dictation. Please remember to book the conference room for the planning session on Wednesday morning. The new onboarding flow reduced drop off by almost a third in the first week. We still need to review the privacy policy before the public launch next month."
say -o "$OUT/long.wav" "${FORMAT[@]}" "$LONG $LONG $LONG"
# About two minutes with a second of silence between sentences and a spoken correction, 16-bit for the app's `-wav` flag.
P="[[slnc 1000]]"
PAUSED="The quarterly report shows revenue growth of twelve percent across all regions. $P Um, our engineering team shipped three major features this month, including offline dictation. $P Please remember to book the conference room for the planning session on Wednesday, no wait, Thursday morning. $P The new onboarding flow reduced drop off by almost a third in the first week. $P We still need to review the privacy policy before the public launch next month. $P"
say -o "$OUT/long_pauses16.wav" --file-format=WAVE --data-format=LEI16@16000 "$PAUSED $PAUSED $PAUSED $PAUSED"
echo "Wrote short.wav, numbers.wav, long.wav and long_pauses16.wav to $OUT"
