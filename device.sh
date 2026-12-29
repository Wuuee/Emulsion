#!/bin/bash
set -euo pipefail
root="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
work=$(mktemp -d "$root/emulsion.XXXXXX")
archive="$work/Emulsion.xcarchive"
xcodebuild -version | tee "$work/version"
grep -E '^Xcode 27([.]|$)' "$work/version"
xcodebuild -quiet -project Emulsion.xcodeproj -scheme Emulsion -configuration Release \
  -destination 'generic/platform=iOS' -sdk iphoneos -derivedDataPath "$work/Derived" \
  -archivePath "$archive" ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" archive
mkdir -p build
zip=build/Emulsion-iPadOS-arm64-Release-UNSIGNED.xcarchive.zip
ditto -c -k --keepParent "$archive" "$zip"
ditto -x -k "$zip" "$work/check"
app="$work/check/Emulsion.xcarchive/Products/Applications/Emulsion.app"
bin="$app/Emulsion"
test -x "$bin"
test ! -e "$app/embedded.mobileprovision"
test ! -e "$app/_CodeSignature"
if codesign -d "$app" 2>/dev/null; then echo "Unexpected signature"; exit 1; fi
{
  cat "$work/version"
  git rev-parse HEAD
  xcrun --sdk iphoneos --show-sdk-version
  python3 - "$app/Info.plist" <<'PY'
import plistlib,sys
with open(sys.argv[1],"rb") as f:
    p=plistlib.load(f)
for key,want in {"CFBundleSupportedPlatforms":["iPhoneOS"], "UIDeviceFamily":[2],
                 "CFBundleExecutable":"Emulsion", "CFBundlePackageType":"APPL",
                 "CFBundleIdentifier":"com.wuuee.emulsion.prototype",
                 "DTPlatformName":"iphoneos"}.items():
    print(key,p.get(key))
    if p.get(key)!=want: raise SystemExit("Unexpected "+key)
for key in ("MinimumOSVersion","CFBundleShortVersionString","CFBundleVersion"):
    print(key,p[key])
PY
  file "$bin"
  test "$(xcrun lipo -archs "$bin")" = arm64
  xcrun vtool -show-build "$bin" | tee "$work/platform"
  grep -Eq 'platform[[:space:]]+IOS[[:space:]]*$' "$work/platform"
  echo "Release device archive. No signature or provisioning profile. Not installable."
  shasum -a 256 "$zip"
} | tee build/verification.txt
