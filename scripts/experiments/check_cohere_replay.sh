#!/bin/bash
# Run from project root on a Mac with the Cohere runtime and weights installed.
set -euo pipefail
wav="${1:?Pass a short spoken WAV file}"
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
src=TypelessMLX/Sources
# Compile the actual worker and readiness checks without launching the menu bar app.
{ echo 'import Foundation'
  sed -n '/^final class SpeechWorker/,$p' "$src/CoreAITranscriber.swift"
  sed -n '/^enum CoreAIModelAssets/,/^}/p' "$src/CoreAIModelDownload.swift"
} > "$d/Support.swift"
cp scripts/cohere_worker.py "$d/"
swiftc "$src/CohereAudioScheduler.swift" "$src/CohereStream.swift" "$src/CohereTranscriber.swift" \
    "$d/Support.swift" scripts/experiments/check_cohere_replay.swift -o "$d/replay"
"$d/replay" "$wav"
