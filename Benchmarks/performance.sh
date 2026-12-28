#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/bench
swiftc -swift-version 5 -O -parse-as-library Sources/{Performance,Text,Commands}.swift Benchmarks/PerformanceCheck.swift -o build/bench/performance
build/bench/performance
