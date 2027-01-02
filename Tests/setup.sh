#!/bin/bash
# Stand-ins for Apple tools and GitHub. Never run install against /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/kairo source.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/bin" "$work/repo"
export LOG="$work/log" PATH="$work/bin:$PATH"
cp -R setup.sh release.sh Info.plist Distribution README.md "$work/repo/"
mkdir "$work/repo/Pilot"
cp Pilot/{pack.py,index.html,pilot.js,pilot.css,Start-Here.txt} "$work/repo/Pilot/"
cd "$work/repo"
mkdir -p UI/vendor Sources Vendor/{lib,include,models} signing
echo content > Kairo.icns
echo test > Sources/main.swift
for file in UI/{app.js,core.js,doc.js,library.js,practice.js,live.js,workflow.js,evidence.js,notes.js,writing.js,study.js,index.html,style.css} UI/vendor/test.js Vendor/lib/test.dylib Vendor/include/test.h Vendor/models/silero_vad.onnx; do echo test > "$file"; done
shasum -a 256 UI/vendor/test.js Vendor/lib/test.dylib Vendor/include/test.h Vendor/models/silero_vad.onnx > Distribution/dependencies.sha256
cat > build.sh <<'BUILD'
#!/bin/zsh
set -eu
[[ ! -e signing && ! -e UI/private && ! -e Vendor/models/kokoro && ! -e Vendor/lib/extra.dylib ]]
[[ -s UI/vendor/test.js && -s Vendor/lib/test.dylib && -s Sources/main.swift && -s Info.plist ]]
echo compile >> "$LOG"
mkdir -p build/Kairo.app/Contents/MacOS
echo fake > build/Kairo.app/Contents/MacOS/Kairo
BUILD
echo ignored > signing/password
printf 'build/\nsigning/\nUI/private\nVendor/lib/extra.dylib\n' > .gitignore
echo ignored > UI/private
echo ignored > Vendor/lib/extra.dylib
git init -q
git add .
git -c user.name=Test -c user.email=test@example.org -c commit.gpgsign=false commit -qm fixture
cat > "$work/bin/mock" <<'MOCK'
#!/bin/bash
set -eu
tool=${0##*/}
echo "$tool $*" >> "$LOG"
case "$tool" in
  uname) if [[ $1 == -s ]]; then echo Darwin; elif [[ $CASE == intel ]]; then echo x86_64; else echo arm64; fi ;;
  sw_vers) if [[ $CASE == old ]]; then echo 15.0; else echo 26.0; fi ;;
  xcode-select) [[ $CASE != missing-tools ]] ;;
  xcrun) if [[ $CASE == old-sdk ]]; then echo 15.0; else echo 26.0; fi ;;
  lipo) [[ -s "$1" && $2 == -verify_arch && $3 == arm64 ]] ;;
  codesign) [[ $CASE != bad-signature && $1 == --verify ]] ;;
  hdiutil)
    case "$1" in
      create)
        grep -Fq '/Volumes/Kairo Setup' "$6/Start Here.html"
        if grep -Fq 'Downloads/Kairo-Setup' "$6/Start Here.html"; then exit 1; fi
        echo "fake" > "${!#}"; echo "$6" > "$LOG.image" ;;
      verify) [[ $CASE != bad-image ]] ;;
      attach) cp -R "$(cat "$LOG.image")/." "$6/"; if [[ $CASE == tamper ]]; then echo edit > "$6"/Vendor/lib/test.dylib; fi ;;
      detach) case "$3" in */.source.*/mount) rm -rf -- "$3" ;; *) exit 1 ;; esac ;;
    esac ;;
  gh)
    case "$1" in
      api)
        if [[ $2 == */git/matching-refs/* ]]; then
          if [[ $CASE == tag ]]; then echo occupied; fi
        elif [[ $CASE == stale ]]; then echo stale; else git rev-parse HEAD; fi ;;
      run) if [[ $CASE == red ]]; then echo failure; else echo success; fi ;;
      release) [[ $2 == create && " $* " == *" --draft "* && " $* " == *" --target $(git rev-parse HEAD) "* ]] ;;
      *) exit 1 ;;
    esac ;;
  open|ditto|security|spctl) exit 1 ;;
esac
MOCK
chmod +x "$work/bin/mock"
for tool in uname sw_vers xcode-select xcrun lipo codesign hdiutil gh open ditto security spctl; do ln -s mock "$work/bin/$tool"; done
run() {
  : > "$LOG"
  export CASE=$1
  status=0
  bash release.sh "$2" > "$work/output" 2>&1 || status=$?
  if [[ $3 == ok && $status != 0 || $3 == stop && $status == 0 ]]; then
    cat "$work/output"; echo "Unexpected result in $CASE"; exit 1
  fi
  if [[ "$2" != draft && "$2" != beta-draft ]] && grep -q '^gh ' "$LOG"; then exit 1; fi
  if [[ "$CASE" != draft-ok ]] && grep -q '^gh release' "$LOG"; then exit 1; fi
  if grep -Eq '^(open |security |ditto |spctl )|notarytool' "$LOG"; then exit 1; fi
  if compgen -G 'build/distribution/.source.*' >/dev/null; then exit 1; fi
}
run source source ok
unzip -q build/distribution/*/*.zip -d "$work"
kit="$work/Kairo-Setup"
[[ ! -e "$kit/signing" && ! -e "$kit/UI/private" && ! -e "$kit/Vendor/lib/extra.dylib" ]]
[[ $(cat "$kit/SOURCE.txt") == "$(git rev-parse HEAD)" && -s "$kit/Start Here.html" ]]
grep -Fq 'Downloads/Kairo-Setup' "$kit/Start Here.html"
if grep -Fq '/Volumes/Kairo Setup' "$kit/Start Here.html"; then exit 1; fi
[[ -s "$kit/UI/notes.js" && -s "$kit/UI/writing.js" && -s "$kit/UI/study.js" && -s "$kit/UI/evidence.js" && -s "$kit/UI/workflow.js" && -s "$kit/UI/practice.js" && -s "$kit/UI/live.js" && -s "$kit/UI/library.js" && ! -e "$kit/Kairo-Pilot.html" ]]
run beta beta ok
unzip -q build/distribution/*/*-Beta.zip -d "$work/beta"
beta="$work/beta/Kairo-Setup"
grep -Fq 'href="Kairo-Pilot.html"' "$beta/Start Here.html"
grep -Fq 'Run solo check' "$beta/Kairo-Pilot.html"
commit=$(git rev-parse HEAD)
grep -Fq ">${commit:0:12}<" "$beta/Kairo-Pilot.html"
[[ ! -e "$beta/Pilot" && ! -e "$beta/signing" ]]
cmp "$kit/SOURCE.txt" "$beta/SOURCE.txt"
cmp "$kit/setup.sh" "$beta/setup.sh"
echo dirty >> Sources/main.swift
run dirty source stop
run dirty beta stop
echo test > Sources/main.swift
for scenario in intel old old-sdk missing-tools bad-signature bad-image tamper; do run "$scenario" setup stop; done
run setup setup ok
grep -q '^compile' "$LOG"
run stale draft stop
run tag draft stop
run red draft stop
run draft-ok draft ok
grep -q '^gh release create' "$LOG"
run stale beta-draft stop
run tag beta-draft stop
run red beta-draft stop
run draft-ok beta-draft ok
grep -q '^gh release create .*beta .*--draft .*--prerelease .*Beta.zip' "$LOG"
# Files can be tracked accidentally even when a project's ignore rules look safe.
for extra in UI/secret.key Vendor/lib/extra.dylib; do
  echo fixture > "$extra"
  git add -f "$extra"
done
git -c user.name=Test -c user.email=test@example.org -c commit.gpgsign=false commit -qm extras
run tracked-secret source stop
grep -q 'Unexpected file in source kit: UI/secret.key' "$work/output"
git rm -q --cached UI/secret.key
mv UI/secret.key "$work/secret.key"
git -c user.name=Test -c user.email=test@example.org -c commit.gpgsign=false commit -qm library
run tracked-library source stop
grep -q 'Unexpected file in source kit: Vendor/lib/extra.dylib' "$work/output"
echo "Passed free source and beta kits, installer, read-only DMG and GitHub draft simulations."
