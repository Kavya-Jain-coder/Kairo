#!/bin/bash
# macOS Bash 3.2. Only the explicit release command sends artifacts to Apple.
set -euo pipefail
umask 022
cd "$(dirname "$0")"
root=$(pwd -P)
mode=${1:-help}
profile=${KAIRO_NOTARY_PROFILE:-Kairo-Notary}
fail() { echo "$*" >&2; exit 1; }
case "$mode" in
  source|setup|beta|draft|beta-draft) exec bash Distribution/source.sh "$mode" ;;
  doctor|preview|release) ;;
  *) echo "Usage: ./release.sh source | setup | beta | draft | beta-draft | doctor | preview | release"
     echo "Only draft and beta-draft upload a GitHub draft. Source, setup and beta stay local."
     echo "Only release submits the signed app and disk image to Apple."
     exit 2 ;;
esac
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || fail "Run this in a native Terminal on an Apple silicon Mac."
sdk=$(xcrun --sdk macosx --show-sdk-version)
[[ ${sdk%%.*} -ge 26 ]] || fail "Install the macOS 26 SDK or later."
[[ $(git rev-parse --show-toplevel) == "$root" ]] || fail "Use the Kairo Git checkout."

# Never choose a development or locally generated certificate by default.
if [[ $mode != preview ]]; then
  xcrun --find notarytool >/dev/null
  xcrun --find stapler >/dev/null
  identities=$(security find-identity -v -p codesigning |
    awk -v pick="${KAIRO_DEVELOPER_ID:-}" '
      $3 == "\"Developer" && $4 == "ID" && $5 == "Application:" &&
      length($2)==40 && $2 ~ /^[A-Fa-f0-9]+$/ &&
      (pick=="" || toupper(pick)==toupper($2)) {print $2}')
  [[ -n "$identities" ]] || fail "No matching Developer ID Application identity with a private key. See docs/release.md."
  [[ "$identities" != *$'\n'* ]] || fail "Multiple Developer ID Application identities. Set KAIRO_DEVELOPER_ID to one certificate fingerprint."
  echo "Developer ID Application identity found. Checking the Keychain profile with Apple..."
  xcrun notarytool history --keychain-profile "$profile" >/dev/null ||
    fail "Check the network and the $profile Keychain profile. See docs/release.md."
  if [[ $mode == doctor ]]; then
    echo "macOS SDK $sdk, signing identity and notarization profile found. No build submitted."
    exit 0
  fi
fi

commit=$(git rev-parse HEAD)
[[ -z $(git status --porcelain --untracked-files=normal) ]] || fail "Save your changes in Git first. The DMG is built from HEAD."
out="$root/build/distribution"
mkdir -p "$out"
stage=$(mktemp -d "$out/.kairo.XXXXXXXX")
mount="$stage/mount"
cleanup() {
  if [[ -d "$mount" ]]; then
    hdiutil detach "$mount" -quiet 2>/dev/null || rmdir "$mount" 2>/dev/null || {
      echo "Eject the disk image and remove the temporary folder $stage." >&2
      return
    }
  fi
  rm -rf -- "$stage"
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
project="$stage/source"
mkdir "$project"
# Use only committed app inputs plus the exact Kokoro model verified by build.sh.
git archive "$commit" -- build.sh Sources Info.plist Kairo.icns UI Vendor Distribution | tar -xf - -C "$project"
cd "$project"
model=Vendor/models/kokoro/model.onnx
if [[ -f "$root/$model" ]]; then cp "$root/$model" "$model"; fi
./build.sh model
chmod 644 "$model"
plutil -lint Distribution/Kairo.entitlements
field() { plutil -extract "$1" raw -o - Info.plist; }
version=$(field CFBundleShortVersionString)
number=$(field CFBundleVersion)
[[ $version =~ ^[0-9]+([.][0-9]+){1,2}$ && $number =~ ^[0-9]+$ ]] || fail "Invalid bundle version."
name="Kairo-$version-$number-arm64"
if [[ $mode == preview ]]; then name="$name-Preview"; fi
final="$out/$name"
if [[ $mode == release && -e "$final" ]]; then fail "Release already exists. Check the build number."; fi
echo "Building $name from $commit"
KAIRO_STRICT_BUILD=1 ./build.sh
app="$project/build/Kairo.app"
resources="$app/Contents/Resources"
[[ -s "$resources/UI/index.html" && -s "$resources/Kairo.icns" ]] || fail "Missing interface or icon."
for asset in silero_vad.onnx kokoro/voices.bin kokoro/tokens.txt kokoro/lexicon-gb-en.txt kokoro/espeak-ng-data/en_dict; do
  [[ -s "$resources/models/$asset" ]] || fail "Missing voice asset $asset."
done
cmp "$model" "$resources/models/kokoro/model.onnx"
lipo "$app/Contents/MacOS/Kairo" -verify_arch arm64
# Sign nested code first. The local signing folder never enters this build.
sign=(--force --options runtime --sign -)
if [[ $mode == release ]]; then sign=(--force --options runtime --timestamp --sign "$identities"); fi
for lib in "$app"/Contents/Frameworks/*.dylib; do
  lipo "$lib" -verify_arch arm64
  codesign "${sign[@]}" "$lib"
done
codesign "${sign[@]}" --entitlements Distribution/Kairo.entitlements "$app"
codesign --verify --deep --strict --verbose=2 "$app"

notarize() {
  local report="$stage/report.plist" status request
  echo "Submitting $(basename "$1") to Apple. Waiting for notarization..."
  xcrun notarytool submit "$1" --keychain-profile "$profile" --wait --output-format plist > "$report"
  status=$(plutil -extract status raw -o - "$report")
  request=$(plutil -extract id raw -o - "$report")
  echo "Apple submission $request — $status"
  [[ "$status" == Accepted ]] || fail "No release created. Check the submission with notarytool log."
  xcrun stapler staple "$2"
  xcrun stapler validate "$2"
}
if [[ $mode == release ]]; then
  ditto -c -k --keepParent "$app" "$stage/Kairo.zip"
  notarize "$stage/Kairo.zip" "$app"
  spctl --assess --type execute --verbose=4 "$app"
fi

image="$stage/image"
result="$stage/result"
mkdir "$image" "$result"
ditto "$app" "$image/Kairo.app"
ln -s /Applications "$image/Applications"
cp "Distribution/Start Here.html" "$image/"
cp -R Distribution/Notices "$image/"
volume=Kairo
if [[ $mode == preview ]]; then
  volume="Kairo Preview"
  echo "Local packaging test only. Do not distribute or replace your installed Kairo." > "$image/PREVIEW ONLY.txt"
fi
dmg="$result/$name.dmg"
hdiutil create -quiet -volname "$volume" -srcfolder "$image" -fs HFS+ -format UDZO "$dmg"
if [[ $mode == release ]]; then
  codesign --timestamp --sign "$identities" "$dmg"
  notarize "$dmg" "$dmg"
  codesign --verify --strict "$dmg"
  spctl --assess --type open --context context:primary-signature --verbose=4 "$dmg"
fi
hdiutil verify "$dmg"
mkdir "$mount"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mount" "$dmg"
[[ $(readlink "$mount/Applications") == /Applications && -s "$mount/Start Here.html" ]] || fail "Invalid disk layout."
codesign --verify --deep --strict "$mount/Kairo.app"
cmp "$model" "$mount/Kairo.app/Contents/Resources/models/kokoro/model.onnx"
if [[ $mode == release ]]; then
  xcrun stapler validate "$mount/Kairo.app"
  spctl --assess --type execute --verbose=4 "$mount/Kairo.app"
fi
hdiutil detach -quiet "$mount"
rmdir "$mount" 2>/dev/null || true
cd "$result"
shasum -a 256 "$name.dmg" > "$name.dmg.sha256"
shasum -a 256 -c "$name.dmg.sha256"
printf '%s\n' "$commit" > SOURCE.txt
cd "$root"
if [[ $mode == preview ]]; then
  final="$out/$name-${stage##*.}"
  echo "Preview only. Do not share this disk image."
fi
[[ ! -e "$final" ]] || fail "The output folder already exists."
mv "$result" "$final"
echo "Verified $final/$name.dmg"
echo "No files were published."
