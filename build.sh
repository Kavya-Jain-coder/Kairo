#!/bin/zsh
# Builds Kairo.app. "./build.sh install" puts it in /Applications; "./build.sh" leaves it in build/.
# "./build.sh probe" makes a separate test app that plays scripted scenes (see Sources/Probe.swift).
# "./build.sh key" makes a signing identity that stays on this Mac, in signing/. With it, macOS keeps the app's
# permissions from one build to the next. Without it every build is a stranger to macOS and has to be allowed again.
# The price: anything running as you on this Mac could sign a look-alike with that key and get the same permissions.
set -euo pipefail
cd "${0:A:h}"
MODE=${1:-build}; OUT=build; FLAGS=(-O)
# Fetch only when requested. Verify before installing and never overwrite a local model.
if [[ $MODE == model ]]; then
  MODEL=Vendor/models/kokoro/model.onnx
  HASH=b40f62b166ac8164b0627ef48a0b358eda0985e272fb03ef5252e7206305da11
  verify_model() { echo "$HASH  $1" | shasum -a 256 -c -; }
  if [[ -e $MODEL ]]; then
    verify_model "$MODEL" || { echo "Different model found. Keeping your file."; exit 1; }
    exit 0
  fi
  PART=$(mktemp "$MODEL.XXXXXX")
  trap 'rm -f "$PART"' EXIT
  # Use the release asset ID so a repository rename won't break voice downloads.
  curl --disable --proto '=https' --proto-redir '=https' --fail --location --retry 2 --header 'Accept: application/octet-stream' --output "$PART" \
    https://api.github.com/repositories/1512504645/releases/assets/946382204
  verify_model "$PART"
  mv -n "$PART" "$MODEL"
  exit 0
fi
KC=$PWD/signing/kairo.keychain-db
if [[ $MODE == key ]]; then
  [[ -f $KC ]] && { echo "signing/ already holds a key."; exit 0 }
  [[ ! -e signing && ! -L signing ]] || { echo "Move the existing signing folder aside before creating a new Kairo key."; exit 1; }
  umask 077; mkdir signing; cd signing
  made() {
    printf '%s\n' '[req]' 'distinguished_name=dn' 'x509_extensions=v3' 'prompt=no' '[dn]' 'CN=Kairo Local Signing' '[v3]' 'keyUsage=critical,digitalSignature' 'extendedKeyUsage=critical,codeSigning' 'basicConstraints=critical,CA:false' > req.cnf &&
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -keyout k.pem -out c.pem -days 7300 -config req.cnf 2>/dev/null &&
    /usr/bin/openssl pkcs12 -export -inkey k.pem -in c.pem -out id.p12 -passout pass:x -name "Kairo Local Signing" 2>/dev/null &&
    /usr/bin/openssl rand -hex 24 > password &&
    security create-keychain -p "$(<password)" $KC && security set-keychain-settings $KC && security unlock-keychain -p "$(<password)" $KC &&
    security import id.p12 -k $KC -P x -T /usr/bin/codesign >/dev/null && security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$(<password)" $KC >/dev/null &&
    security find-identity -p codesigning $KC | grep -q "Kairo Local Signing"
  }
  if made; then
    rm -f k.pem c.pem id.p12 req.cnf # the key now lives only in that keychain, which is in nobody's search list
    echo "Made a signing key in $PWD. Builds from now on use it."; exit 0
  fi
  security delete-keychain $KC 2>/dev/null; cd ..; rm -rf signing; echo "Could not make a signing key. Nothing was changed."; exit 1
fi
SIGN=(-s -)
if [[ -f $KC && -f signing/password && $MODE != probe ]]; then
  security unlock-keychain -p "$(<signing/password)" $KC
  SIGN=(-s $(security find-certificate -c "Kairo Local Signing" -Z $KC | awk '/SHA-1/{print $NF}') --keychain $KC)
fi
if [[ $MODE == install && ( -e /Applications/Kairo.app || -L /Applications/Kairo.app ) ]]; then
  target=/Applications/Kairo.app
  identifier=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist" 2>/dev/null || true)
  if [[ -L "$target" || "$identifier" != local.kairo.assistant ]]; then
    echo "A different app already uses /Applications/Kairo.app. Nothing was replaced."
    exit 1
  fi
fi
[[ $MODE == install ]] && pgrep -fq '^/Applications/Kairo.app/' && { echo "Quit Kairo first, then run this again."; exit 1; }
[[ $MODE == probe ]] && { OUT=build/probe; FLAGS=(${OPT:--Onone} -D PROBE) }
if [[ ${KAIRO_STRICT_BUILD:-0} == 1 ]]; then FLAGS+=(-warnings-as-errors); fi
APP=$OUT/Kairo.app; C=$APP/Contents
rm -rf "$APP"; mkdir -p $C/{MacOS,Frameworks,Resources/models}
swiftc $FLAGS -swift-version 5 -target arm64-apple-macosx26.0 -module-name Kairo -import-objc-header Sources/Bridging.h \
  -I Vendor/include -L Vendor/lib -lsherpa-onnx-c-api -Xlinker -rpath -Xlinker @executable_path/../Frameworks Sources/*.swift -o $C/MacOS/Kairo
cp Info.plist $C/; [[ $MODE == probe ]] && /usr/libexec/PlistBuddy -c "Set CFBundleIdentifier local.kairo.test" $C/Info.plist
cp -R UI $C/Resources/; cp Vendor/lib/*.dylib $C/Frameworks/
cp -cR Vendor/models/ $C/Resources/models/ 2>/dev/null || cp -R Vendor/models/ $C/Resources/models/
[[ -f Kairo.icns ]] && cp Kairo.icns $C/Resources/
# Remove signing-incompatible Finder metadata only. Preserve quarantine and provenance.
for attr in com.apple.FinderInfo com.apple.ResourceFork; do
  xattr -dr "$attr" "$APP" 2>/dev/null || true
done
for f in $C/Frameworks/*.dylib; do codesign -f $SIGN "$f" 2>/dev/null; done
codesign -f $SIGN "$APP" 2>/dev/null; codesign --verify --deep --strict "$APP"
echo "Built $PWD/$APP"
if [[ $MODE == install ]]; then
  rm -rf /Applications/Kairo.app; mv "$APP" /Applications/ # moved, so Spotlight finds only one Kairo
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Kairo.app
  # Without a signing key, permissions belong to the exact build that was allowed: old ones would look switched on and do nothing.
  # With one they carry over, so they are cleared only once, when the key is first used.
  if [[ $SIGN[2] != - && -f signing/used ]]; then echo "Installed /Applications/Kairo.app (permissions kept)"; exit 0; fi
  [[ $SIGN[2] != - ]] && touch signing/used
  for s in Microphone Accessibility ScreenCapture AppleEvents Calendar Reminders; do tccutil reset $s local.kairo.assistant >/dev/null 2>&1 || { sleep 1; tccutil reset $s local.kairo.assistant >/dev/null; } || echo "Could not clear the old $s permission"; done
  echo "Installed /Applications/Kairo.app"
fi
