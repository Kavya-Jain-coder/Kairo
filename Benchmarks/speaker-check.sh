#!/bin/bash
# Manual only. Each launch requires a listener to rate the audio.
set -euo pipefail
app=/Applications/Kairo.app/Contents/MacOS/Kairo
rounds=${1:-1}
mode=${2:-normal}
if ! [[ $rounds =~ ^([1-9]|[1-9][0-9]|100)$ && ( $mode == normal || $mode == switch ) ]]; then
  echo "Use bash Benchmarks/speaker-check.sh [1-100] [normal|switch]" >&2
  exit 2
fi
if [[ $(uname -s) != Darwin || ! -x $app ]]; then echo "Install Kairo on this Mac first." >&2; exit 2; fi
if pgrep -x Kairo >/dev/null; then echo "Quit Kairo before starting the speaker check."; exit 2; fi
echo "This plays two spoken replies for each of $rounds fresh Kairo processes."
echo "Set a safe volume. No microphone, recording, AI service or Mac automation."
flags=(--check-voice)
if [[ $mode == switch ]]; then
  echo "Start with headphones. Disconnect them while the first sentence is playing."
  flags+=(--switch-output)
fi
read -r -p "Type yes to play, or Return to cancel. " choice || exit 0
[[ $choice == yes ]] || exit 0
tried=0; passed=0; heard=0; first=0; second=0
for ((i=1; i<=rounds; i++)); do
  echo "Launch $i of $rounds"
  tried=$((tried+1))
  if "$app" "${flags[@]}"; then
    passed=$((passed+1))
  else
    echo "Playback process failed. Stop and check the audio device."
    break
  fi
  while true; do
    read -r -p "Heard clearly? b both, 1 first, 2 second, n neither, q quit. " reply || reply=q
    case $reply in
      b) first=$((first+1)); second=$((second+1));;
      1) first=$((first+1));;
      2) second=$((second+1));;
      n) ;;
      q) break 2 ;;
      *) continue ;;
    esac
    heard=$((heard+1))
    break
  done
  if [[ $mode == switch && $i -lt $rounds ]]; then
    read -r -p "Reconnect the headset, then press Return. " choice || break
  fi
done
echo "Process completions $passed / $tried. Listener ratings $heard. First audible $first. Second audible $second."
