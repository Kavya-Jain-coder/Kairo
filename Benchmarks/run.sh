#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
mkdir -p build/bench
extra=()
if [[ $(uname -s) == Darwin ]]; then
  extra+=(-target arm64-apple-macosx26.0 Sources/Hearing.swift -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker Benchmarks/Info.plist)
fi
swiftc -swift-version 5 -O -parse-as-library Sources/{Text,PermissionReply,Dictation,FileQuery,FinderRequest,SearchIntent,Commands,PersonalMemory,PersonalIntent,WorkspaceIntent,AutoRoute,Routine}.swift Benchmarks/{Score,Field,Audio,Report,Session,Runner}.swift \
  "${extra[@]}" -o build/bench/kairo-bench
if [[ $(uname -s) == Darwin ]]; then codesign -s - -f build/bench/kairo-bench; fi
if [[ ( ${1:-} == voice || ${1:-} == pair ) && $(uname -s) == Darwin ]] && pgrep -x Kairo >/dev/null; then
  echo "Quit Kairo from the menu bar before the voice test." >&2
  exit 2
fi
exec build/bench/kairo-bench "$@"
