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
  python3 verify_swift.py --assets
  for resource in Emulsion.swiftpm/FilmData/*; do
    asset=$(basename "$resource")
    cmp "Emulsion.swiftpm/FilmData/$asset" "$app/FilmData/$asset"
    echo "Verified FilmData/$asset"
  done
  plutil -lint "$app/PrivacyInfo.xcprivacy"
  test -s "$app/en.lproj/InfoPlist.strings"
  test -s "$app/zh-Hans.lproj/InfoPlist.strings"
  if find "$app" -type f \( -iname '*.jpg' -o -iname '*.heic' -o -iname '*.dng' -o -iname '*.arw' -o -iname '*.jpeg' -o -iname '*.png' \) | grep -q .; then
    echo "Unexpected bundled photo in app" >&2
    exit 1
  fi
  echo "English, Simplified Chinese and a photo-free device bundle verified."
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
                 "DTPlatformName":"iphoneos","CFBundleShortVersionString":"1.4","CFBundleVersion":"20","UIStatusBarHidden":True}.items():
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

# Wrap the already checked device app, never the simulator product.
ipa=Emulsion-iPadOS-arm64-Release-UNSIGNED.ipa
mkdir -p "$work/stage/Payload"
ditto --norsrc --noextattr "$app" "$work/stage/Payload/Emulsion.app"
(cd "$work/stage" && /usr/bin/zip -q -r -y "$work/$ipa" Payload)
cp "$work/$ipa" "build/$ipa"
(
  cd build
  shasum -a 256 "$ipa" > "$ipa.sha256"
  shasum -a 256 -c "$ipa.sha256"
)
{
  git rev-parse HEAD
  python3 - "build/$ipa" "$app" <<'PY'
import pathlib, plistlib, sys, zipfile
root = pathlib.Path(sys.argv[2])
prefix = "Payload/Emulsion.app/"
with zipfile.ZipFile(sys.argv[1]) as z:
    names = z.namelist()
    if z.testzip() or len(set(names)) != len(names):
        sys.exit("Corrupt or duplicate IPA entries")
    for name in names:
        if name != "Payload/" and (not name.startswith(prefix) or ".." in name.split("/")):
            sys.exit("Unexpected IPA path: " + name)
    info = plistlib.loads(z.read(prefix + "Info.plist"))
    privacy = plistlib.loads(z.read(prefix + "PrivacyInfo.xcprivacy"))
    expected = {
        "NSPrivacyTracking": False, "NSPrivacyTrackingDomains": [], "NSPrivacyCollectedDataTypes": [],
        "NSPrivacyAccessedAPITypes": [{
            "NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUserDefaults",
            "NSPrivacyAccessedAPITypeReasons": ["CA92.1"]
        }]
    }
    if privacy != expected or privacy != plistlib.loads(pathlib.Path("Emulsion.swiftpm/PrivacyInfo.xcprivacy").read_bytes()):
        sys.exit("Check actual data use and bundled privacy manifest")
    print("Verified PrivacyInfo.xcprivacy at app root: local UserDefaults CA92.1")
    for key in ("CFBundleIdentifier","CFBundleExecutable","CFBundleVersion","CFBundleShortVersionString",
                "MinimumOSVersion","CFBundleSupportedPlatforms","UIDeviceFamily","DTPlatformName"):
        print(key,info[key])
    executable = prefix + info["CFBundleExecutable"]
    if not ((z.getinfo(executable).external_attr >> 16) & 0o111):
        sys.exit("Missing execute permissions")
    if info.get("CFBundleSupportedPlatforms") != ["iPhoneOS"] or info.get("UIDeviceFamily") != [2]:
        sys.exit("Expected iPad device build")
    print("Info.plist and layout verified:", executable)
    print("Extra capabilities to review:", [n for n in names if n.endswith((".appex/","mobileprovision",".entitlements",".framework/"))])
PY
  ditto -x -k "build/$ipa" "$work/unpacked"
  checked="$work/unpacked/Payload/Emulsion.app"
  diff -qr "$app" "$checked"
  test -x "$checked/Emulsion"
  test ! -e "$checked/embedded.mobileprovision"
  test ! -e "$checked/_CodeSignature"
  if codesign -d "$checked" 2>/dev/null; then echo "Unexpected IPA signature"; exit 1; fi
  test "$(xcrun lipo -archs "$checked/Emulsion")" = arm64
  file "$checked/Emulsion"
  xcrun vtool -show-build "$checked/Emulsion" | tee "$work/ipa-platform"
  grep -Eq 'platform[[:space:]]+IOS[[:space:]]*$' "$work/ipa-platform"
  echo "Verified against the unpacked device archive. UNSIGNED. Sign before installation."
  cat "build/$ipa.sha256"
} | tee build/ipa-verification.txt
