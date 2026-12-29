#!/bin/zsh
# Developer installs only. Keep the previous bundle until the replacement passes verification.
replace_kairo_bundle() (
  set -euo pipefail
  setopt POSIX_TRAPS
  local incoming=$1 target=$2 stage old next
  [[ -d "$incoming" && ! -L "$incoming" && ${target:t} == Kairo.app ]] || exit 1
  stage=$(mktemp -d "${target:h}/.kairo-install.XXXXXXXX")
  old="$stage/previous"
  next="$stage/Kairo.app"
  local complete=no
  cleanup_replacement() {
    if [[ $complete == no && -e "$old" ]]; then
      if [[ ! -e "$target" && ! -L "$target" ]] && mv "$old" "$target"; then
        echo "Restored the previous Kairo." >&2
      else
        echo "The previous app is safe at $old. Check the destination before restoring it." >&2
        return
      fi
    fi
    rm -rf -- "$stage"
  }
  trap cleanup_replacement EXIT
  trap 'exit 1' INT TERM HUP

  # Stage the incoming app on the same volume before moving the installed copy.
  mv "$incoming" "$next"
  codesign --verify --deep --strict "$next"
  if [[ -e "$target" || -L "$target" ]]; then
    if [[ -L "$target" || ! -d "$target" ]] || ! is_kairo_app "$target"; then
      echo "The destination changed. No installed app was replaced." >&2
      exit 1
    fi
    if pgrep -fq '^/Applications/Kairo[.]app/'; then
      echo "Quit Kairo and try again." >&2
      exit 1
    fi
    mv "$target" "$old"
  fi
  [[ ! -e "$target" && ! -L "$target" ]] || exit 1
  mv "$next" "$target"
  if ! codesign --verify --deep --strict "$target"; then
    mv "$target" "$next"
    exit 1
  fi
  complete=yes
)
