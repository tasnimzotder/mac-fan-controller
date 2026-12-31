#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PWD/.build/blood-tool:$PATH"
(cd app && blood check && blood lint && blood test)
tools/build-native.sh
out=.build/native
clang -target arm64-apple-macos15.0 -Wall -Werror -Wl,-dead_strip -I "$out" \
  Tests/firmware.c "$out/libmfc.a" -o "$out/sim"
"$out/sim"
data=$(mktemp -d .build/ui-check.XXXXXX)
trap 'rm -rf "$data"' EXIT
MFC_DATA_DIR="$PWD/$data" "$out/mac-fan-controller" --demo --check-menu
