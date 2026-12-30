#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v blood >/dev/null; then export PATH="$PWD/.build/blood-tool:$PATH"; fi
out="$PWD/.build/blood-helper"
mkdir -p "$out"
(cd cooling && blood build --release --opt 3 --emit staticlib \
  --emit-header "$out/cooling.h" -o "$out/libcooling.a")
cp Sources/CSMC/include/CSMC.h "$out/"
cat > "$out/module.modulemap" <<'MAP'
module CSMC { header "CSMC.h" export * }
module BloodCooling { header "cooling.h" export * }
MAP
clang -target arm64-apple-macos15.0 -O2 -I "$out" -c Sources/CSMC/smc.c -o "$out/smc.o"
swiftc -target arm64-apple-macos15.0 -O -warnings-as-errors -D BLOOD_ENGINE -I "$out" \
  Sources/FanCore/{Models,SMC,Signing,ControlCancellation}.swift \
  cooling/{BloodSession,Hardware}.swift Sources/FanHelper/main.swift \
  "$out/smc.o" "$out/libcooling.a" -framework IOKit -o "$out/mfc-helper"
codesign --verify --strict "$out/mfc-helper"
echo "Built $out/mfc-helper (not installed)"
