#!/bin/bash
set -euo pipefail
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
extra=()
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    extra+=('SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG CI_PHOTOS')
fi
xcodebuild -quiet -project Emulsion.xcodeproj -scheme "$scheme" -configuration Debug -derivedDataPath "$out" -destination "platform=iOS Simulator,id=$device" ${extra[@]+"${extra[@]}"} SWIFT_OPTIMIZATION_LEVEL=-O build
app=$(find "$out/Build/Products/Debug-iphonesimulator" -maxdepth 1 -name '*.app' -print -quit)
test -n "$app"
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
container=$(xcrun simctl get_app_container "$device" "$bundle" data)
for name in projects.png settings.png empty.png split.png preview-ready portrait-ready film-ready wide.png comparison.png curves.png mono.png finish.png stocks.png film.rgb print.rgb neutral.png; do
  rm -f "$container/tmp/$name"
done
diagnostics() {
  code=$?
  if [ "$code" -ne 0 ]; then
    xcrun simctl io "$device" screenshot failure.png || true
    for name in empty projects settings wide split comparison; do
      if test -s "$container/tmp/$name.png"; then cp "$container/tmp/$name.png" "$name.png"; fi
    done
    if test -s "$container/tmp/smoke-stage"; then cat "$container/tmp/smoke-stage"; fi
    if test -s "$RUNNER_TEMP/emulsion-console.log"; then tail -n 35 "$RUNNER_TEMP/emulsion-console.log"; fi
    xcrun simctl spawn "$device" log show --style compact --last 4m --predicate 'process == "Emulsion" AND (messageType == error OR messageType == fault)' | tail -n 15 || true
  fi
}
trap diagnostics EXIT
python3 tests/make_dng.py "$container/tmp/synthetic.dng"
python3 tests/sony_probe.py "$container/tmp"
cp tests/print-oracle.rgb print-oracle.rgb
echo "$device" > "$RUNNER_TEMP/ipad-udid"
xcrun simctl launch --console "$device" "$bundle" --smoke-test -preferences.interfaceLanguage simplified > "$RUNNER_TEMP/emulsion-console.log" 2>&1 &
app_process=$!
for i in {1..180}; do
  if ! kill -0 "$app_process" 2>/dev/null; then echo "Test app exited early"; exit 1; fi
  if test -s "$container/tmp/preview-ready"; then
    grep -F "History + pixel replay + JPEG + PNG verified." "$container/tmp/preview-ready"
    sleep 1
    xcrun simctl io "$device" screenshot preview.png
    touch "$container/tmp/portrait-ready"
    for n in {1..150}; do
      if test -s "$container/tmp/film-ready"; then break; fi
      if ! kill -0 "$app_process" 2>/dev/null; then echo "Editor exited early"; exit 1; fi
      sleep 1
    done
    grep -F "Stock selection, preserved edits and undo verified." "$container/tmp/film-ready"
    for item in empty projects settings split; do
      cp "$container/tmp/$item.png" "$item.png"
    done
    cp "$container/tmp/raw-check.txt" raw-check.txt
    cp "$container/tmp/sony-check.txt" sony-check.txt
    cat raw-check.txt sony-check.txt
    if [[ "${EMULSION_SONY_CHECK:-0}" == 1 ]]; then
      for mode in 9001 9002; do
        if ! grep -q "ILCE-7CM2 $mode ARW .*full JPEG verified" sony-check.txt; then
          echo "::warning::Sony ARW $mode not verified. See sony-check.txt and fixture download logs."
        fi
      done
    fi
    cp "$container/tmp/film.rgb" film.rgb
    cp "$container/tmp/print.rgb" print.rgb
    cp "$container/tmp/neutral.png" neutral.png
    python3 verify_swift.py film.rgb print.rgb | tee film-report.txt
    cp "$container/tmp/comparison.png" comparison.png
    cp "$container/tmp/curves.png" curves.png
    cp "$container/tmp/mono.png" mono.png
    cp "$container/tmp/stocks.png" stocks.png
    cp "$container/tmp/wide.png" landscape.png
    cp "$container/tmp/finish.png" finish.png
    echo "Editor apply, undo, redo and PNG replay passed"
    xcrun simctl terminate "$device" "$bundle" || true
    wait "$app_process" || true
    exit 0
  fi
  sleep 1
done
echo "Preview did not render" >&2
exit 1
