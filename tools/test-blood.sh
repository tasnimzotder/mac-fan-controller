#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v blood >/dev/null; then
  export PATH="$PWD/.build/blood-tool:$PATH"
fi
out="$PWD/.build/blood-parity"
mkdir -p "$out"
(
  cd cooling
  blood check
  blood lint
  blood test
  blood build --release --opt 3 --emit cdylib --emit-header "$out/cooling.h" -o "$out/libcooling.dylib"
)
swiftc -O -warnings-as-errors -import-objc-header "$out/cooling.h" \
  Sources/FanCore/{Models,Controller,ThermalPID,ControlSession}.swift cooling/Parity.swift cooling/Benchmark.swift cooling/BloodSession.swift cooling/SessionTests.swift \
  -L "$out" -lcooling -Xlinker -rpath -Xlinker "$out" -o "$out/parity"
"$out/parity"
if [[ $# == 1 ]]; then "$out/parity" "$1"; fi
