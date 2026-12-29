#!/bin/bash
set -euo pipefail
cd Emulsion.swiftpm
xcodebuild -version
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
devices=json.load(sys.stdin)["devices"]
pads=[(tuple(map(int,k.split("iOS-")[1].split("-"))),d["udid"]) for k,v in devices.items() if "iOS-" in k for d in v if "iPad" in d["name"]]
if not pads: sys.exit("No available iPad simulator")
print(max(pads)[1])')
echo "iPad simulator $device"
xcrun simctl boot "$device" || xcrun simctl bootstatus "$device"
scheme=Emulsion
echo "Building $scheme"
out="$RUNNER_TEMP/Derived"
xcodebuild -quiet -scheme "$scheme" -configuration Debug -derivedDataPath "$out" -destination "platform=iOS Simulator,id=$device" build
app=$(find "$out/Build/Products/Debug-iphonesimulator" -maxdepth 1 -name '*.app' -print -quit)
test -n "$app"
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
container=$(xcrun simctl get_app_container "$device" "$bundle" data)
rm -f "$container/tmp/preview-ready" "$container/tmp/wide.png"
xcrun simctl launch "$device" "$bundle" --smoke-test
for i in {1..45}; do
  if test -f "$container/tmp/preview-ready"; then
    grep -F "History + pixel replay + JPEG + PNG verified." "$container/tmp/preview-ready"
    sleep 1
    xcrun simctl io "$device" screenshot ../preview.png
    for n in {1..20}; do
      if test -s "$container/tmp/wide.png"; then break; fi
      sleep 1
    done
    cp "$container/tmp/wide.png" ../landscape.png
    exit 0
  fi
  sleep 1
done
echo "Preview did not render" >&2
exit 1
