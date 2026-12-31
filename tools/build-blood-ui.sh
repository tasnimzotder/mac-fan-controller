#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v blood >/dev/null; then export PATH="$PWD/.build/blood-tool:$PATH"; fi
out="$PWD/.build/blood-ui"
mkdir -p "$out"
(cd menu && blood check && blood test && blood lint && blood build --release --opt 3 --emit staticlib \
  --emit-header "$out/menu.h" -o "$out/libmenu.a")
echo 'module BloodMenu { header "menu.h" export * }' > "$out/module.modulemap"
swift build --product mac-fan-controller -c "${MFC_BUILD_CONFIGURATION:-release}" --arch arm64 \
  -Xswiftc -warnings-as-errors -Xswiftc -DBLOOD_UI -Xswiftc -I -Xswiftc "$out" -Xlinker "$out/libmenu.a"
