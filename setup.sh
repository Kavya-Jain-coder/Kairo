#!/bin/bash
# First install from a clone, an extracted source ZIP or the read-only setup DMG.
set -euo pipefail
cd "$(dirname "$0")"
mode=${1:-install}
case "$mode" in install|check) ;; *) echo "Usage: bash setup.sh [check|install]" >&2; exit 2 ;; esac
fail() { echo "$*" >&2; exit 1; }
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] ||
  fail "Use an Apple silicon Mac and a native Terminal window."
os=$(sw_vers -productVersion)
[[ ${os%%.*} -ge 26 ]] || fail "Kairo requires macOS 26 or later."
xcode-select -p >/dev/null 2>&1 || fail "Run xcode-select --install, finish the installer, then retry."
sdk=$(xcrun --sdk macosx --show-sdk-version)
[[ ${sdk%%.*} -ge 26 ]] || fail "Update Command Line Tools in System Settings → General → Software Update."
target=/Applications/Kairo.app
if [[ $mode == install ]]; then
  for app in "$target" "$HOME/Applications/Kairo.app"; do
    [[ ! -e "$app" && ! -L "$app" ]] || fail "Found $app. Nothing replaced. See Update Kairo in the README."
  done
  [[ -w /Applications ]] || fail "This account cannot install in Applications. Ask the Mac owner for help."
fi
echo "1/3  Checking bundled speech and interface dependencies..."
[[ -z $(find Sources UI Vendor -type l -print) ]] || fail "Unexpected linked source file."
shasum -a 256 -c Distribution/dependencies.sha256 > /dev/null || fail "Dependency verification failed. Get a fresh copy."
stage=$(mktemp -d "${TMPDIR:-/tmp}/kairo-setup.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
echo "2/3  Building Kairo on this Mac with the system voice..."
# Never import local signing credentials, unlisted libraries, optional model or build artifacts.
mkdir -p "$stage/Vendor" "$stage/UI"
cp -R Sources Info.plist Kairo.icns build.sh "$stage/"
cp UI/*.js UI/*.css UI/*.html "$stage/UI/"
while IFS= read -r line; do
  file=${line:66}
  case "$file" in Vendor/*|UI/vendor/*) ;; *) fail "Unexpected dependency path." ;; esac
  [[ "$file" != *../* ]] || fail "Invalid dependency path."
  mkdir -p "$stage/${file%/*}"
  cp "$file" "$stage/$file"
done < Distribution/dependencies.sha256
(
  cd "$stage"
  /bin/zsh ./build.sh
)
built="$stage/build/Kairo.app"
echo "3/3  Verifying the local app..."
codesign --verify --deep --strict "$built"
lipo "$built/Contents/MacOS/Kairo" -verify_arch arm64
if [[ $mode == check ]]; then
  echo "Build verified. No app installed or launched."
  exit 0
fi
# mkdir reserves a new destination. A competing install cannot be overwritten.
mkdir "$target" || fail "Could not reserve $target. No existing app was changed."
if ! ditto "$built" "$target" || ! codesign --verify --deep --strict "$target"; then
  fail "Copy failed. Move the incomplete $target to the Trash before retrying."
fi
echo "Installed $target. Choose a language in Quick start and click the clock question."
echo "New installs start with wake listening and follow-ups off. Press Control + Option + K to try voice."
open "$target"
