#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/tests
bash -n Benchmarks/run.sh
bash -n Benchmarks/profile.sh
swiftc -frontend -parse Benchmarks/*.swift
swiftc -frontend -parse Sources/*.swift
swiftc -frontend -parse -D PROBE Sources/*.swift
swiftc -swift-version 5 Sources/{ActionScope,AutoRoute,LocalChat,Commands,Endpoint,Routine,Service,Store,Text,Prompt}.swift Tests/Support.swift Tests/main.swift -o build/tests/core
./build/tests/core
for file in UI/{app,core,doc}.js; do node --check "$file"; done
