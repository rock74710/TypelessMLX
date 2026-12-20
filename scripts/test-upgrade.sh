#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
bin_dir="$(swift build -c release --show-bin-path)"
for target in TypelessCoreAIAudioTapFormatTests TypelessCoreAIAudioInputAvailabilityTests TypelessCoreAIHotkeySupportTests TypelessCoreAISpeechBackendPolicyTests TypelessCoreAIWorkflowTests TypelessCoreAIGainAndTextTests TypelessCoreAITranslationTests; do
    "$bin_dir/$target"
done
