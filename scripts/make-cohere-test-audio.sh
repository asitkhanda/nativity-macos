#!/bin/bash
# Makes the three 16 kHz mono clips the real-model Cohere tests read (short.wav, numbers.wav, long.wav) with macOS's `say`.
#   scripts/make-cohere-test-audio.sh <output folder>
set -euo pipefail
OUT="${1:?usage: make-cohere-test-audio.sh <output folder>}"
mkdir -p "$OUT"
FORMAT=(--file-format=WAVE --data-format=LEF32@16000)
say -o "$OUT/short.wav" "${FORMAT[@]}" "Hello, this is a test of the new speech model. Please schedule the meeting for Tuesday at three p m."
say -o "$OUT/numbers.wav" "${FORMAT[@]}" "I think we should order two hundred and fifty units, and then send the invoice to doctor Rao by Friday."
LONG="The quarterly report shows revenue growth of twelve percent across all regions. Our engineering team shipped three major features this month, including offline dictation. Please remember to book the conference room for the planning session on Wednesday morning. The new onboarding flow reduced drop off by almost a third in the first week. We still need to review the privacy policy before the public launch next month."
say -o "$OUT/long.wav" "${FORMAT[@]}" "$LONG $LONG $LONG"
echo "Wrote short.wav, numbers.wav and long.wav to $OUT"
