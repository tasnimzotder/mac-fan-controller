<p align="center"><img src="assets/AppIcon.iconset/icon_128x128.png" width="96" alt="Mac Fan Controller"></p>
<h1 align="center">Mac Fan Controller</h1>
<p align="center">Native cooling controls, right in your Mac's menu bar.</p>

Blood defines the [menu screens, application state, charts and fan controller](app/README.md). AppKit renders the native popover without a Dock icon. The default is Apple automatic. Optional performance, balanced, quiet, turbo, and manual modes use a separate privileged helper. Settings and temperature/RPM history live in a local SQLite database.

- Configurable temperature and fan RPM in the menu bar, including both fans.
- Independent manual sliders or synchronized control relative to each fan's range.
- Live PID diagnostics with filtered temperature, setpoint, temperature rate, P/I/D contributions, demand, and per-fan targets.
- Performance cooling with temperature curves, filtered PID feedback with anti-windup, hysteresis, quick ramp-up, and gradual ramp-down.
- Thermal-pressure/high-temperature override, helper heartbeat, and crash-recovery marker.
- Temperature and fan-speed charts; 1, 7, or 30 days of history.
- Launch at login through macOS Service Management.
- App/DMG build tooling, Homebrew cask template, CI, and release workflow.

## Status

**Development alpha.** Allows fan control on Apple Silicon Macs with detected, controllable hardware fans and valid CPU/GPU temperature readings. Live read-only sensors were verified on a fanless M2 MacBook Air running macOS 27. Native controls and charts were exercised using explicitly simulated fans; core tests cover the controller, helper session recovery, and SQLite.

SMC access is undocumented and can change with firmware/macOS. There is no chip-model allowlist; fanless Macs remain monitoring-only, and missing sensors or invalid fan limits prevent manual control. A helper successfully registering does not establish working hardware control. See [control design and hardware validation](docs/CONTROL.md) and [open-source research](docs/SOURCE_RESEARCH.md).

## Build and run

Build on Apple Silicon with macOS 15 or newer, Xcode Command Line Tools and Blood 0.0.28. Both executables link the same Blood package. Objective-C and C connect it to AppKit, Service Management, XPC, SQLite and AppleSMC. For macOS 13 and 14 use [v0.1.8-alpha](https://github.com/tasnimzotder/mac-fan-controller/releases/tag/v0.1.8-alpha).

```sh
tools/setup-blood.sh  # download and verify the pinned compiler
make test
make build
make dev       # real read-only monitoring; control remains Apple automatic
make demo      # simulated fans, separate demo database, no privileged writes
make probe     # JSON snapshot, no fan writes
make dmg
```

`dist/Mac Fan Controller.app` is the built app. Copy it to `/Applications` before enabling the helper or launch at login. In Settings, choose **Enable helper** and approve it in macOS Login Items & Extensions if prompted. Monitoring does not require an administrator. Normal launches and wake default to Apple automatic. Starting the installed app with `--performance` explicitly requests Performance for that session through the same checks as the menu.

Builds are ad-hoc signed and not notarized. For a Developer ID build, set `MFC_SIGN_IDENTITY` to your signing identity; public distribution should also notarize the DMG.

## Homebrew

The release workflow verifies a tag on `main`, tests and builds the app/DMG, publishes a GitHub release, then updates `tasnimzotder/homebrew-tap`. The tap update downloads the published DMG and verifies its checksum before committing the cask. Alpha/beta/rc versions are marked as prereleases. Configure `TAP_TOKEN` with Contents read/write permission on the tap repository before releasing. Once the first release succeeds, install with:

```sh
brew install --cask tasnimzotder/tap/mac-fan-controller
```

The cask removes only `com.apple.quarantine` from the installed app bundle, preserving other extended attributes. This avoids the download-quarantine warning for Homebrew installs; it does not provide Apple verification. Direct DMG installs may require **Privacy & Security → Open Anyway**.

The template is [.github/homebrew/mac-fan-controller.rb.template](.github/homebrew/mac-fan-controller.rb.template). Generate a local cask and checksum manifest after `make dmg` using `python3 tools/release-metadata.py`. See [release setup and recovery](docs/RELEASING.md). Its uninstall hook quits the app, verifies Apple restoration, then unregisters the helper; failure aborts cleanup. Remove the helper before upgrading this alpha: exact peer-signature pinning requires the UI and running helper to be from the same build.

For manual removal: select Apple automatic, then **Remove helper** in Settings, quit the app, and remove its bundle. The read-only monitoring database remains unless you remove it explicitly.

If the helper is unreachable during cleanup, complete hardware readbacks can independently confirm automatic ownership before unregistration. The check rejects manual mode, a held unlock, and missing/invalid readings. macOS may populate its own nonzero target RPMs after release; valid automatic targets do not block removal.

## Local data

Real data: `~/Library/Application Support/Mac Fan Controller/fan-controller.sqlite3`.
Demo data: `demo.sqlite3` in the same directory. `MFC_DATA_DIR=/temporary/path` isolates development data. Readings are saved every 10 seconds and aggregated in SQLite into at most about 720 chart buckets. Control mode is not persisted. The privileged helper stores only a recovery marker under `/Library/Application Support/Mac Fan Controller/`; it never opens the user's SQLite database.

`--qa-window` opens the same screens in a development window to allow UI automation; normal launches are always accessory/menu-bar apps. `--unregister-helper` is the Homebrew cleanup entry point and requires the running GUI to be closed first.

## Verification

```sh
python3 -m venv .build/format
.build/format/bin/pip install -r tools/format-requirements.txt
brew install shellcheck  # if missing
make format              # apply Google clang-format, shfmt, Ruff and Blood lint fixes
make lint                # check without rewriting source
make test
make dmg
python3 tools/verify-bundle.py
hdiutil verify "dist/MacFanController_v$(cat VERSION)_aarch64.dmg"
```

Hardware fan writes, helper authorization, crash recovery on actual fans, and launch-at-login behavior still require device-level validation. CI and tests cannot replace it.

Quit Macs Fan Control before using a preset; concurrent controllers can overwrite the same firmware keys. For a bounded hardware check, quit the GUI and run the installed executable with `--verify-performance`. This actively controls the fans for twenty seconds, checks their modes and targets, then verifies Apple automatic mode and unlock release.

Local rebuilds can set `MFC_BUILD_NUMBER` to a distinct numeric bundle version when macOS retains a previous helper registration. With the GUI closed and fans already automatic, `--repair-helper` refreshes that registration; macOS may require background-item approval again.

`--verify-presets` performs a bounded live check of Quiet, Balanced, Performance, and Turbo, then restores Apple automatic. History range buttons change only the displayed period; Keep history controls retention. Charts label units, preserve sampling gaps, and show exact readings on hover.

## License

MIT. Existing implementations were consulted for protocol behavior and architecture, as recorded in the research note; their code is not bundled.

### Safe local app updates

If fan control stops working after an upgrade, use **Settings → Reset helper…**, or `--repair-helper` with the GUI closed. macOS can keep the previous build's launch constraint on the helper; the reset unregisters the helper and registers it again. macOS may request administrator authorization if the old launchd job remains.

Quit the GUI and run the **installed** app with `--prepare-update` before replacing its bundle. This verifies Apple automatic state and awaits helper unregistration. After installing, run the installed app with `--repair-helper` as the logged-in user; approve macOS background-item prompts if required. Development and backup bundles cannot manage helper/login-item registration, preventing them from replacing the installed app's BTM association.
