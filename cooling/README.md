# Blood cooling engine

Experimental port of the RPM decision logic in FanController and ThermalPID.
The installed app still uses Swift. This package has no hardware access.

Run `tools/test-blood.sh` from the repository root with Blood 0.0.28 on PATH
and the macOS Swift toolchain. The script also recognizes a toolchain extracted
under `.build/blood-tool`. It tests the package, builds a dynamic library and
C header, then compiles a Swift comparison program against the original sources.

For Performance replay, pass a file containing one JSON snapshot per line from
the app's read-only `--probe` command. Use consecutive readings at intervals
of six seconds or less. Both engines start fresh, so the comparison checks
their decisions against each other, independent of the running helper's history.

## Integration contract

- Initialize a zeroed controller and keep a stable, ordered fan array. Refresh
  limits, current RPM and manual fractions each sample. Preserve target and
  cooling fields between calls. Reset on topology changes or sensor loss.
- Supply the hottest valid CPU/GPU temperature, thermal pressure and sample
  time in seconds. The host must verify freshness and sensor completeness.
- Mode IDs 0 through 5 correspond to automatic, performance, balanced, quiet,
  turbo and manual. Only use targets on return value 1 with zero trap code.
  Otherwise discard all outputs, reset state and return to Apple automatic.
- XPC, hardware validation, watchdog, restore, PID telemetry, storage and
  SwiftUI remain outside this library. No production build links it.
