#!/bin/zsh
# Simulate a staged install in a private folder. No real apps or Apple services are used.
set -euo pipefail
source Distribution/replace.zsh
work=$(mktemp -d "${TMPDIR:-/tmp}/kairo update.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
is_kairo_app() { [[ -f "$1/owned" ]] }
pgrep() { [[ $scenario == running ]] }
codesign() {
  if [[ $scenario == invalid ]]; then return 1; fi
  if [[ $scenario == corrupted && $4 == "$destination" ]]; then return 1; fi
  return 0
}
mv() {
  if [[ $scenario == move-failed && $1 == */.kairo-install.*/Kairo.app && $2 == "$destination" ]]; then return 1; fi
  command mv "$@"
}
for scenario in first regular invalid running foreign linked move-failed corrupted; do
  folder=$work/$scenario
  destination=$folder/Kairo.app
  mkdir -p "$folder/incoming"
  echo new > "$folder/incoming/version"
  if [[ $scenario != first ]]; then
    mkdir -p "$destination"
    echo old > "$destination/version"
    if [[ $scenario != foreign ]]; then touch "$destination/owned"; fi
    if [[ $scenario == linked ]]; then
      mv "$destination" "$folder/other"
      ln -s "$folder/other" "$destination"
    fi
  fi
  # Start a subshell with normal errexit behavior even for expected failures.
  set +e
  replace_kairo_bundle "$folder/incoming" "$destination" > "$folder/result" 2>&1
  rc=$?
  set -e
  if [[ $scenario == first || $scenario == regular ]]; then
    [[ $rc == 0 && $(<"$destination/version") == new ]] || { cat "$folder/result"; exit 1; }
  else
    [[ $rc != 0 && $(<"$destination/version") == old ]] || { cat "$folder/result"; exit 1; }
  fi
  if [[ $scenario == move-failed || $scenario == corrupted ]]; then
    grep -q 'Restored the previous Kairo' "$folder/result"
  fi
  [[ -z $(find "$folder" -name '.kairo-install.*' -print) ]]
done
echo "Passed staged install, refusal and rollback simulations."
