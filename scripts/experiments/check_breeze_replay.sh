#!/bin/bash
# Run in the checkout with a built helper and installed short and full Breeze models.
set -euo pipefail
wav="${1:?Pass a spoken WAV with a pause followed by speech}"
helper="${2:-build/Breeze-Preview/TypelessCoreAI.app/Contents/MacOS/typeless-coreai}"
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
src=TypelessMLX/Sources
cp "$helper" "$d/typeless-coreai"
swiftc "$src/CohereAudioScheduler.swift" "$src/BreezePreview.swift" "$src/CoreAITranscriber.swift" \
    "$src/CoreAIModelDownload.swift" scripts/experiments/check_breeze_pauses.swift scripts/experiments/check_breeze_replay.swift -o "$d/replay"
"$d/replay" "$wav"
