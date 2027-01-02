#!/bin/bash
# Run via ./release.sh. Works with macOS Bash 3.2.
set -euo pipefail
fail() { echo "$*" >&2; exit 1; }
mode=${1:-}
case "$mode" in source|setup|beta|draft|beta-draft) ;; *) fail "Choose source, setup, beta, draft or beta-draft." ;; esac
root=$(pwd -P)
[[ $(git rev-parse --show-toplevel) == "$root" ]] || fail "Run from the Kairo Git folder."
commit=$(git rev-parse HEAD)
changes=$(git status --porcelain --untracked-files=normal)
[[ -z "$changes" ]] || fail "Save changes before packaging. Only committed files are included."
if [[ $mode == setup ]]; then
  [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || fail "Creating a setup DMG requires an Apple silicon Mac."
fi
version=$(python3 -c 'import plistlib
with open("Info.plist","rb") as f:
    p=plistlib.load(f)
print(p["CFBundleShortVersionString"]+"-"+p["CFBundleVersion"])')
[[ $version =~ ^[0-9]+([.][0-9]+){1,2}-[0-9]+$ ]] || fail "Invalid version."
name="Kairo-$version-Source"
repo=Kavya-Jain-coder/Kairo
tag="v$version-source"
title="Kairo $version · Source setup"
beta=false
if [[ $mode == beta || $mode == beta-draft ]]; then
  beta=true
  name="Kairo-$version-Beta"
  tag="v$version-beta"
  title="Kairo $version · Mac beta"
fi
out="$root/build/distribution"
mkdir -p "$out"
stage=$(mktemp -d "$out/.source.XXXXXXXX")
mount="$stage/mount"
cleanup() {
  if [[ -d "$mount" ]]; then
    hdiutil detach -quiet "$mount" 2>/dev/null || rmdir "$mount" 2>/dev/null || {
      echo "Eject the setup disk before removing $stage." >&2
      return
    }
  fi
  rm -rf -- "$stage"
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
result="$stage/result"
mkdir "$result"
# Allow only the files needed for a local build, without Git metadata, account
# information, signing keys, logs, responses, add-on voice or app bundles.
zip="$result/$name.zip"
export TZ=UTC
git archive --format=zip --prefix=Kairo-Setup/ -o "$zip" "$commit" -- \
  setup.sh build.sh Info.plist Kairo.icns README.md Sources UI Vendor/include Vendor/lib \
  Vendor/models/silero_vad.onnx Distribution/dependencies.sha256 Distribution/Notices Distribution/replace.zsh
form=""
if [[ $beta == true ]]; then
  # Build the offline page from committed inputs only. Keep the host's reports out.
  mkdir "$stage/form"
  git archive "$commit" -- Info.plist Pilot/{pack.py,index.html,pilot.js,pilot.css,Start-Here.txt} | tar -xf - -C "$stage/form"
  [[ -z $(find "$stage/form" -type l -print) ]] || fail "Unexpected link in beta files."
  python3 -I "$stage/form/Pilot/pack.py" --revision "$commit" >/dev/null
  form="$stage/form/build/pilot/Kairo-Pilot.html"
  [[ -s "$form" ]] || fail "Missing beta form."
fi
python3 - "$zip" "$commit" "$form" <<'PY'
import subprocess
import sys
import zipfile
path, commit, form = sys.argv[1:]
with zipfile.ZipFile(path, "a") as archive:
    # Check committed files too. An ignored or untracked file is already excluded by Git.
    import re
    import stat
    prefix = "Kairo-Setup/"
    manifest = "Distribution/dependencies.sha256"
    allowed = {"setup.sh", "build.sh", "Info.plist", "Kairo.icns", "README.md", manifest,
               "Distribution/replace.zsh", "Sources/Bridging.h", "UI/app.js", "UI/library.js", "UI/practice.js", "UI/live.js", "UI/workflow.js", "UI/evidence.js", "UI/notes.js", "UI/writing.js", "UI/study.js", "UI/core.js", "UI/doc.js", "UI/style.css", "UI/index.html",
               "Distribution/Notices/Apache-2.0.txt", "Distribution/Notices/GPL-3.0.txt",
               "Distribution/Notices/Components.txt"}
    for line in archive.read(prefix + manifest).decode("ascii").splitlines():
        match = re.fullmatch(r"[a-f0-9]{64}  ((?:UI/vendor|Vendor/(?:include|lib|models))/[A-Za-z0-9_./-]+)", line)
        if not match or any(part in ("", ".", "..") for part in match[1].split("/")):
            sys.exit("Invalid dependency path in the source kit.")
        allowed.add(match[1])
    seen = set()
    for item in archive.infolist():
        name = item.filename[len(prefix):]
        if not item.filename.startswith(prefix) or stat.S_ISLNK(item.external_attr >> 16):
            sys.exit("Unsafe entry in source kit.")
        if name.casefold() in seen:
            sys.exit("Duplicate path in source kit.")
        seen.add(name.casefold())
        if item.is_dir():
            continue
        if name not in allowed and not re.fullmatch(r"Sources/[A-Za-z][A-Za-z0-9_]*\.swift", name):
            sys.exit("Unexpected file in source kit: " + name)
    stamp = archive.infolist()[0].date_time
    guide = subprocess.check_output(["git", "show", commit + ":Distribution/Free Setup.html"])
    # Each format shows just the command for its own location. Both guides
    # come from the same commit and keep the same hashed, script-free style.
    before, rest = guide.split(b"<!-- ZIP -->")
    folder, rest = rest.split(b"<!-- DMG -->")
    disk, after = rest.split(b"<!-- END -->")
    with open(path + ".guide", "wb") as mounted:
        mounted.write(before + disk + after)
    guide = before + folder + after
    extras = []
    if form:
        with open(form, "rb") as page:
            extras.append(("Kairo-Pilot.html", page.read()))
        callout = subprocess.check_output(["git", "show", commit + ":Distribution/Beta.html"])
        if guide.count(b"<!-- Beta -->") != 1:
            sys.exit("Beta guide placeholder missing.")
        guide = guide.replace(b"<!-- Beta -->", callout)
    extras.extend([("Start Here.html", guide), ("SOURCE.txt", (commit + "\n").encode())])
    for name, data in extras:
        item = zipfile.ZipInfo("Kairo-Setup/" + name, stamp)
        item.external_attr = 0o100644 << 16
        archive.writestr(item, data)
PY
unzip -q "$zip" -d "$stage"
kit="$stage/Kairo-Setup"
mv "$zip.guide" "$stage/disk-guide.html"
[[ -z $(find "$kit" -type l -print) ]] || fail "Links are not permitted inside the source kit."
(
  cd "$kit"
  shasum -a 256 -c Distribution/dependencies.sha256 >/dev/null
  bash -n setup.sh
  for file in build.sh Sources/main.swift UI/index.html UI/{app,core,doc,library,practice,live,workflow,evidence,notes,writing,study}.js UI/style.css Kairo.icns 'Start Here.html' Distribution/Notices/Components.txt; do
    [[ -s "$file" ]] || fail "Missing $file."
  done
  [[ $(cat SOURCE.txt) == "$commit" ]] || fail "Wrong source revision."
)
cp "$kit/SOURCE.txt" "$result/"
if [[ $beta == true ]]; then
  cmp "$form" "$kit/Kairo-Pilot.html"
  grep -Fq ">${commit:0:12}<" "$kit/Kairo-Pilot.html" || fail "Wrong beta revision."
  grep -Fq 'href="Kairo-Pilot.html"' "$kit/Start Here.html" || fail "Missing beta instructions."
fi
if [[ $mode == setup ]]; then
  mv "$stage/disk-guide.html" "$kit/Start Here.html"
  dmg="$result/$name.dmg"
  hdiutil create -quiet -volname "Kairo Setup" -srcfolder "$kit" -fs HFS+ -format UDZO "$dmg"
  hdiutil verify "$dmg"
  mkdir "$mount"
  hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mount" "$dmg"
  cmp "$mount/SOURCE.txt" "$kit/SOURCE.txt"
  cmp "$mount/Start Here.html" "$kit/Start Here.html"
  # Prove that the read-only disk builds without modifying Applications or starting Kairo.
  KAIRO_STRICT_BUILD=1 bash "$mount/setup.sh" check
  hdiutil detach -quiet "$mount"
  rmdir "$mount" 2>/dev/null || true
fi
(
  cd "$result"
  for file in "$name".zip "$name".dmg; do
    if [[ -f "$file" ]]; then
      shasum -a 256 "$file" > "$file.sha256"
      shasum -a 256 -c "$file.sha256"
    fi
  done
)
cat > "$result/Release.md" <<EOF
## Kairo $version for Apple silicon · macOS 26+

This is a **source build**. Your Mac compiles Kairo locally using Apple Command Line Tools.
The kit includes prebuilt speech libraries and uses the system voice. No paid Apple membership or AI key is needed for built-in commands.

1. Download **$name.zip**, extract it in Downloads and open **Start Here.html** inside **Kairo-Setup**.
2. Install Apple's Command Line Tools if needed. Follow the ZIP command in the guide.
3. Choose a language in **Quick start** and click the time question. The example reads your Mac clock without requesting permissions.

Wake listening and follow-ups start off for new users. Press **Control + Option + K** to try voice. Grant only the permissions you need.
AI requests can include screen content and files. Check the target before approving actions.
Try “Repeat that” or “Hindi mein samjhao” after an AI reply. Speech recognition varies by speaker and language.

[Source and update instructions](https://github.com/$repo/tree/$commit#install-kairo) · [Privacy](https://github.com/$repo/blob/$commit/docs/guide.md#privacy-and-controls)

SHA-256 for the source kit

    $(cat "$zip.sha256")
EOF
if [[ $beta == true ]]; then
  cat >> "$result/Release.md" <<EOF

### Optional beta check

This is a free, locally compiled test build. It is not notarized. Keep Gatekeeper enabled.
Use a separate test account without personal data. Open **Kairo-Pilot.html** from the extracted kit.
Run a solo check or ask the host for a private code. Voice is optional. No automatic upload.
Do not post JSON reports, recordings, transcripts or screenshots in public issues.
EOF
fi
if [[ $mode == draft || $mode == beta-draft ]]; then
  # Refuse stale or untested revisions. A draft leaves publication to its author.
  command -v gh >/dev/null || fail "Install GitHub CLI and sign in with gh auth login."
  export GH_HOST=github.com
  tip=$(gh api "repos/$repo/commits/main" --jq .sha)
  [[ $tip == "$commit" ]] || fail "Push this commit to main first."
  existing=$(gh api "repos/$repo/git/matching-refs/tags/$tag" --jq '.[].ref')
  [[ -z "$existing" ]] || fail "A tag with this prefix already exists. Check the release version."
  conclusion=$(gh run list --repo "$repo" --workflow check.yml --branch main --event push \
    --commit "$commit" --limit 1 --json conclusion --jq '.[0].conclusion')
  [[ $conclusion == success ]] || fail "Wait for the Kairo checks on this commit to pass."
  gh release create "$tag" --repo "$repo" --draft --prerelease --target "$commit" \
    --title "$title" --notes-file "$result/Release.md" \
    "$zip" "$zip.sha256" "$result/SOURCE.txt"
  echo "Review the draft in GitHub Releases. No public release was published."
fi
final="$out/$name-${stage##*.}"
[[ ! -e "$final" ]] || fail "Destination already exists."
mv "$result" "$final"
echo "Verified $name from $commit in $final"
