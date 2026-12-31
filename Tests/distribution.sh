#!/bin/bash
# Test packaging decisions without Apple credentials, network calls or real signing.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/kairo tests.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
export LOG="$work/calls" PATH="$work/bin:$PATH"
unset KAIRO_DEVELOPER_ID KAIRO_NOTARY_PROFILE
mkdir -p "$work/bin" "$work/repo/Vendor/models/kokoro"
cp -R release.sh Distribution Info.plist "$work/repo/"
cd "$work/repo"
mkdir Sources UI signing
echo test > Kairo.icns
echo test > Sources/sample
echo test > UI/index.html
echo test > Vendor/models/kokoro/voices.bin
echo private > signing/password
printf 'build/\nsigning/\nVendor/models/kokoro/model.onnx\n' > .gitignore
echo voice > Vendor/models/kokoro/model.onnx
cat > build.sh <<'BUILD'
#!/bin/bash
set -eu
[[ ! -e signing && ! -e UI/private && $(cat Vendor/models/kokoro/model.onnx) == voice ]] || exit 3
if [[ ${1:-} == model ]]; then exit 0; fi
c=build/Kairo.app/Contents
mkdir -p "$c"/{Frameworks,MacOS,Resources/models/kokoro/espeak-ng-data}
touch "$c"/Frameworks/{a,b}.dylib "$c/MacOS/Kairo"
cp -R UI Kairo.icns "$c/Resources/"
cd "$c/Resources/models"
for file in silero_vad.onnx kokoro/{voices.bin,tokens.txt,lexicon-gb-en.txt,espeak-ng-data/en_dict}; do echo x > "$file"; done
echo voice > kokoro/model.onnx
BUILD
chmod +x build.sh
git init -q
git add .
git -c user.name=Test -c user.email=test@example.org -c commit.gpgsign=false commit -qm fixture
echo 'UI/private' >> .git/info/exclude
echo private > UI/private
cat > "$work/bin/mock" <<'MOCK'
#!/bin/bash
set -eu
tool=${0##*/}
echo "$tool $*" >> "$LOG"
case "$tool" in
  uname) if [[ $1 == -s ]]; then echo Darwin; else echo arm64; fi ;;
  lipo)
    # Apple lipo consumes every argument following -verify_arch as an architecture.
    [[ $# == 3 && -f "$1" && $2 == -verify_arch && $3 == arm64 ]] || exit 2
    if [[ $CASE == wrong-arch && $1 == */Frameworks/b.dylib ]]; then exit 1; fi ;;
  security)
    echo '1) FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF "Apple Development: Test"'
    if [[ $CASE != missing ]]; then echo '2) AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA "Developer ID Application: Test (TEAM)"'; fi
    if [[ $CASE == many ]]; then echo '3) BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB "Developer ID Application: Test (TEAM)"'; fi ;;
  xcrun)
    case "$1 $2" in
      "--sdk macosx") echo 26.0 ;;
      "notarytool history") [[ $CASE != offline ]] ;;
      "notarytool submit") if [[ $CASE == rejected && $3 == *.dmg ]]; then echo Invalid; else echo Accepted; fi ;;
      "stapler staple") [[ $CASE != staple ]] ;;
    esac ;;
  plutil) case "$2" in
    CFBundleShortVersionString) echo 2.5 ;; CFBundleVersion) echo 23 ;;
    status) cat "$6" ;; id) echo 'test-id' ;; esac ;;
  ditto) if [[ $1 == -c ]]; then touch "$5"; else cp -R "$1" "$2"; fi ;;
  hdiutil)
    case "$1" in
      create) echo "test disk" > "${!#}" ;;
      attach) cp -R "$(dirname "$7")/../image/." "$6/" ;;
      detach) case "$3" in */.kairo.*/mount) rm -rf -- "$3" ;; *) exit 1 ;; esac ;;
    esac ;;
  codesign) if [[ $CASE == signature && $1 == --verify ]]; then exit 7; fi ;;
  spctl) if [[ $CASE == gatekeeper && $* == *"type open"* ]]; then exit 8; fi ;;
esac
MOCK
chmod +x "$work/bin/mock"
for tool in uname security xcrun plutil ditto hdiutil codesign lipo spctl; do ln -s mock "$work/bin/$tool"; done
run() {
  : > "$LOG"
  export CASE=$1
  status=0
  ./release.sh "$2" > "$work/output" 2>&1 || status=$?
  if [[ $3 == ok && $status != 0 || $3 == stop && $status == 0 ]]; then
    cat "$work/output"; echo "Unexpected result in $CASE"; exit 1
  fi
  if compgen -G 'build/distribution/.kairo.*' >/dev/null; then echo "Leaked staging directory"; exit 1; fi
  echo "Passed $CASE"
}
target=build/distribution/Kairo-2.5-23-arm64
run doctor doctor ok
if grep -q submit "$LOG"; then exit 1; fi
echo edit >> Sources/sample
run dirty preview stop
echo test > Sources/sample
run wrong-arch preview stop
if grep -q '^hdiutil create' "$LOG"; then exit 1; fi
run preview preview ok
for binary in MacOS/Kairo Frameworks/a.dylib Frameworks/b.dylib; do
  grep -Fq "/Contents/$binary -verify_arch arm64" "$LOG"
done
if grep -Eq 'security |notarytool|stapler|spctl' "$LOG"; then exit 1; fi
ls "$target"-Preview-*/*-Preview.dmg >/dev/null
echo wrong > Vendor/models/kokoro/model.onnx
run wrong-model release stop
echo voice > Vendor/models/kokoro/model.onnx
for scenario in missing many offline signature staple rejected gatekeeper; do
  run "$scenario" release stop
  [[ ! -e "$target" ]]
done
export KAIRO_DEVELOPER_ID=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
run signed release ok
[[ $(grep -c 'notarytool submit' "$LOG") == 2 && $(grep -c 'stapler staple' "$LOG") == 2 ]]
[[ $(grep -c 'codesign --force --options runtime --timestamp --sign A' "$LOG") == 3 ]]
[[ $(grep -c 'spctl --assess' "$LOG") == 3 ]]
[[ $(cat "$target/SOURCE.txt") == "$(git rev-parse HEAD)" ]]
(cd "$target" && shasum -a 256 -c *.sha256)
run duplicate release stop
if grep -q submit "$LOG"; then exit 1; fi
echo "Packaging simulations passed."
