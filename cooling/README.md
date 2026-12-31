# Blood fan-control engine

The packaged helper links Blood 0.0.28 statically. Blood owns the control
curves, PID and telemetry, input validation, heartbeat, override lifecycle,
acquisition, target verification and automatic recovery. Swift owns XPC,
peer authentication, the cancellation lock, clock, SMC key access and encoding,
marker file I/O, and translation to the existing JSON protocol. The [menu](../menu/README.md) uses Blood with AppKit bindings. The history database and installation tools remain Swift. The standalone SwiftPM build retains the Swift reference engine.
The packaged app and DMG use the Blood helper.

## Local checks

From the repository root on Apple Silicon, put Blood 0.0.28 on PATH or extract
the toolchain into `.build/blood-tool`. Use the macOS Swift toolchain.

```sh
tools/test-blood.sh
tools/test-blood.sh --bench
tools/test-blood.sh path/to/samples.ndjson
tools/build-blood-helper.sh
```

The tests link a dynamic Blood library to Swift and run the two controllers
with identical simulated inputs. No SMC driver is linked into the comparison
program. The optional file contains one JSON snapshot per line from the app's
read-only `--probe` command, in order, at intervals of six seconds or less.
Both controllers replay Performance from a cold start.

The benchmark reports the median of seven runs after warmup, alternating
execution order. It measures target calculation for two fans and one sensor,
including the C call. Blood reuses a fixed buffer. Swift constructs target
dictionaries and telemetry. This excludes hardware, XPC and the UI.

The build script creates and checks `.build/blood-helper/mfc-helper`. It does
not install, register or launch it. The development build passed a live Performance and release check on M2 Pro. An installed app needs a matched, signed
bundle and a fresh helper registration.

## Session contract

The host serializes calls. A zeroed session starts idle. Seed both ownership
and recovery from the durable marker on startup. Use one ordered array of
fans per session. Each action returned by `mfc_session` must be acknowledged
with that same code, fresh monotonic time, and the I/O result. See the constants
in `session.blood` and the matching Action enum in `BloodSession.swift`.
A zero return or foreign-call trap never authorizes a write. Only TARGET
requests an RPM write, with the effective target after fresh sensor checks.

A disconnect, invalid sample or expired heartbeat initiates restoration when
the session owns control. Restore writes automatic mode to every fan, then
the engine requires 1.5 seconds of stable readback before requesting marker
removal. A failed restore or marker removal stays pending for subsequent ticks.
Missing unlock is represented as -1. The separate read-only `mfc_verify`
function checks mode, target and unlock for maintenance. The installed
maintenance CLI still uses its Swift verifier.
