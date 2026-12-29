#!/bin/bash
set -euo pipefail
device=$(cat "$RUNNER_TEMP/ipad-udid")
bundle="$RUNNER_TEMP/Interactions.xcresult"
report() {
    if [ -d "$bundle" ]; then
        xcrun xcresulttool export attachments --path "$bundle" --output-path interactions || true
    fi
}
trap report EXIT
extra=()
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    extra+=('SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG CI_PHOTOS')
fi
xcodebuild -project Emulsion.xcodeproj -scheme Emulsion -configuration Debug \
    -derivedDataPath "$RUNNER_TEMP/Derived" -destination "platform=iOS Simulator,id=$device" \
    -resultBundlePath "$bundle" -parallel-testing-enabled NO -only-testing:EmulsionUITests \
    ${extra[@]+"${extra[@]}"} SWIFT_COMPILATION_MODE=wholemodule SWIFT_OPTIMIZATION_LEVEL=-O test | tee "$RUNNER_TEMP/tests.log" | \
    grep -E 'Test Case|Test Suite|error:|warning:|Executed |\*\* TEST|Pinch zoom|Gesture|\.swift:[0-9]+|Testing failed|Test session|\.xcresult' 
