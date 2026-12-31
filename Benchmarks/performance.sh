#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/bench
if [[ $(uname -s) == Darwin ]]; then export MACOSX_DEPLOYMENT_TARGET=26.0; fi
swiftc -swift-version 5 -O -parse-as-library Sources/{Performance,Text,Dictation,FileQuery,FinderRequest,SearchIntent,Commands}.swift Benchmarks/PerformanceCheck.swift -o build/bench/performance
build/bench/performance
