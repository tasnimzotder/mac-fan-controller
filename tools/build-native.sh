#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PWD/.build/blood-tool:$PATH"
out="$PWD/.build/native"
mkdir -p "$out"
(cd app && blood build --release --opt 3 --emit staticlib --emit-header "$out/mfc.h" -o "$out/libmfc.a")
flags=(-target arm64-apple-macos15.0 -O2 -Wall -Werror -I "$out" -I Sources/CSMC/include)
clang "${flags[@]}" -c Sources/CSMC/smc.c -o "$out/smc.o"
common=("${flags[@]}" -fobjc-arc "-Wl,-dead_strip" native/Platform.m "$out/smc.o" "$out/libmfc.a" -framework Foundation -framework Security -framework IOKit)
clang "${common[@]}" native/Daemon.m -o "$out/mfc-helper"
clang "${common[@]}" native/{App,Panel,Store,Service}.m -framework Cocoa -framework ServiceManagement -lsqlite3 -o "$out/mac-fan-controller"
