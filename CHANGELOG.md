# Changelog

All notable changes to this project are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and
this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
Before 1.0 the public API may change in a minor release.

## [Unreleased]

### Added

- A manual, Linux-only GitHub Actions trial against Godot 4.9-dev1. It is
  started with `workflow_dispatch`, does not run on pull requests, and does
  not change the required 4.7.2 and 4.8 CI pins. The editor is taken from
  `godotengine/godot-builds` and checked against that release's
  `SHA512-SUMS.txt`. The job reuses the existing Linux test scripts and adds
  a headless editor open, GDExtension reload and quit check for the early-init
  fix in Godot PR #125122.

### Fixed

- Keep the last known Linux or native refresh rate when a display read fails,
  so a transient failure does not change the recommended frame cap.

## [0.5.1] - 2026-12-23

### Fixed

- Sanitize frame-rate votes, filter out-of-range refresh rates, clamp pacing and
  power caps, and preserve the active backend on reassignment.
- Handle missing Android plugin methods without script errors and isolate cached
  refresh rates in the Android fallback backend.
- Distinguish unknown and offline Linux adapter state, preserve rounded thermal
  pacing caps after division, match nearby refresh rates independent of
  reporting order, and withdraw frame-rate votes when detaching the backend.
- Read complete ZIP listings when verifying packages and harden helper scripts
  with TLS 1.2 enforcement and temp-dir cleanup traps.

## [0.5.0] - 2026-12-18

### Added

- The frame-rate vote works on Android 11 (API 30), in the plugin and the
  `JavaClassWrapper` fallback. Android 11 has `Surface.setFrameRate(rate,
  compatibility)` but not the Android 12 overload with a change strategy, so
  it gets the two-argument call with `FRAME_RATE_COMPATIBILITY_DEFAULT`. Its
  SurfaceFlinger keeps a vote within the current mode's config group, so the
  switch is seamless, as `CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS` asks for on
  Android 12 and later, where nothing changes. Until now the vote started at
  Android 12, so on an Android 11 phone with a 90 or 120 Hz panel a game
  could not ask for its rate or let the panel drop on a menu.
- `can_vote_frame_rate()` is false below Android 11 on both Android
  backends (the plugin backend reads the plugin's `getSdkInt()` once), so the
  facade no longer sends a vote that cannot be made, retries it every poll,
  or logs it as not made. If the plugin backend cannot read the API level it
  leaves the vote on, and the plugin refuses a vote it cannot make. The
  fallback, which reads the level itself, does not vote without it.

### Fixed

- The Linux backend took only an `online` of `1` as a plugged-in adapter. The
  kernel also reports `2` (online, programmable voltage: a USB PD PPS source
  under tcpm), and its own `power_supply_is_system_supplied()` takes any
  value above 0, so a laptop charging that way read as on battery and was
  capped. Any positive `online` is now external power.
- A game cap above the panel's peak (some games set a huge
  `Engine.max_fps` to mean uncapped) is now voted as the peak. The Android
  plugin refuses a vote above 1000 and keeps the one it last made, so after a
  menu's 30, a `max_fps` above 1000 left the panel held at 30.
- A game cap between the panel's rates is now voted rounded up to a rate the
  panel shows evenly, as `paced_cap()` rounds the recommended cap:
  `frame_rate_vote()` takes the refresh rates as an optional third argument.
  On a Pixel 10 (60/120 Hz, Android 17), a vote of 72, 90 or 100 made
  SurfaceFlinger draw at 60, so a game capped at 90 ran at 60. It now votes
  120 and runs at its 90. A cap of 45 or 50 votes 60 (the panel drew at 120
  before); 30, 40, 60 and 120 are voted as before.

- The Linux backend reads sysfs and `platform_profile` files as ASCII. A file
  holding bytes that are not UTF-8 made Godot print a Unicode parsing error on
  every poll; it now reads as an unknown value without printing anything.

### Documentation

- README: which JDK an Android export uses on Godot 4.8 and 4.7.2 (the editor's
  Java SDK Path setting, not `JAVA_HOME`), checked with headless exports.
- README: the Godot 4.8 device checks, run on an arm64 phone (Galaxy A16 5G)
  with the Gradle and the non-Gradle export of the demo.

## [0.4.0] - 2026-12-11

### Added

- A `Native Windows` workflow builds the `DevicePowerNative` extension with
  MSVC on Windows runners (x86_64 and arm64), checks each DLL's machine type,
  entry point and that it needs no MSVC runtime, loads it in Godot 4.7.2 and
  4.8, and reads the power status, then runs the suite. Until now the Windows
  read was only cross-compiled. Like `Native macOS`, it runs only when the
  native code changes and is not a required check. The runners have no
  battery, so unplugging and battery saver are not exercised.
- `scripts/build_native.sh` builds the Windows library with MSVC when run
  from Git Bash on Windows (`NATIVE_ARCH` picks x86_64 or arm64), and the
  mapping test falls back to `clang++` when there is no `g++`.
- iOS power source and battery saver from the `DevicePowerNative`
  GDExtension, not yet tested on a device. The power source is
  `UIDevice.batteryState`, with battery monitoring turned on by the first
  read: Charging and Full are external, Unplugged is the battery, Unknown is
  unknown. Battery saver is Low Power Mode. A read off the main thread is a
  failed read. `NATIVE_PLATFORM=ios scripts/build_native.sh` builds it on a
  Mac, for devices and the Simulator, as one xcframework per build type. The native
  workflow, now `Native macOS and iOS`, builds it and checks each slice's
  architectures, platform, entry point and that it links UIKit and not
  IOKit. It does not load it.
- Thermal status on macOS and iOS from the `DevicePowerNative` GDExtension:
  `NSProcessInfo.thermalState`, polled with the power source. Nominal is
  `NONE`, fair is `LIGHT` (not capped), serious is `SEVERE` and critical is
  `CRITICAL` (both capped to `battery_mode_fps`), so a hot Mac or iPhone
  backs off like a hot Android device. `read_power_status()` gains a
  `thermal` entry (-1 on Windows and Linux), and a failed read keeps the last
  good status. The native workflow checks the macOS runner's read is a mapped
  status; the iOS read is built, not run.

### Changed

- CI runs Godot 4.8 stable (10 December 2026, `4.8-stable`) as a required
  engine beside 4.7.2. The GDScript suite and the editor-load check run on
  both and fail the workflow if either fails. The macOS and Windows native
  workflows load the extension in 4.8 as well as 4.7.2. The macOS workflow
  uses setup-godot v2.5.0 so it can download the per-architecture 4.8 editor
  (4.7.2 stays the universal build). Device checks for 4.8 have not been run.
- The Android plugin is built and shipped against
  `org.godotengine:godot:4.8.0.stable` instead of `4.7.2.stable`. 4.7.2 is
  still supported: the plugin's classes are byte-identical when compiled
  against either AAR, Kotlin stays 2.1.21 so a 4.7.2 export can dex it, and
  `scripts/check_godot_lib.sh` (a non-blocking CI job) now compiles it
  against `4.7.2.stable` from Maven Central, with that AAR's SHA-512 pinned.
  Gradle fetches `org.godotengine` from Google's Maven Central mirror, since
  GitHub runners are often rate-limited by repo1.maven.org.
- The Android plugin is built with Gradle 8.14.9 and Android Gradle Plugin
  8.13.2. Kotlin stays 2.1.21, the compiler in Godot 4.7.2's export. Gradle 9
  and AGP 9 need a newer Kotlin than that export's R8 can dex.
- Performance game mode with an unknown peak refresh rate is uncapped
  (`fps_cap()` returns 0), as external power is in Standard mode. Before, it
  fell back to `battery_fps` (60) even on a charger, so Performance capped
  harder than Standard. Performance now never caps harder than Standard in
  the same power and thermal state; a test checks every combination, on
  unknown peaks and panels from 30 to 1000 Hz. Heat still caps it as before.
- Performance game mode no longer limits a known peak to 240 fps: it runs at
  the panel's peak refresh rate. On a 480 Hz panel on a charger it capped at
  240 while Standard was uncapped. Up to 360 Hz nothing changes after
  pacing (360 Hz already rounded up to 360); above it, 480, 500 and 540 Hz
  panels run at their peak. A peak too large to be a real rate is treated
  as unknown (uncapped).

### Fixed

- The `JavaClassWrapper` fallback counts the display's current mode even
  when `Display.getSupportedModes()` leaves it out, as the plugin already
  did. Before, a list without it dropped that rate, and an empty list read
  as no rates at all: the peak fell to 0 and an uncapped game withdrew its
  frame-rate vote.

## [0.3.0] - 2026-11-29

### Added

- Linux reports battery saver from the firmware's platform profile
  (`/sys/firmware/acpi/platform_profile`). GNOME's and KDE's Power Saver set
  it through power-profiles-daemon or tuned, and so does the automatic one at
  low battery. `low-power` is on, and so is `quiet` where the firmware offers
  no `low-power`. `balanced` and the performance profiles are off. Anything
  else, or no file (a desktop, a Steam Deck, a sandbox), stays unknown. An
  unreadable file keeps the last answer. `DevicePowerLinuxBackend` takes the
  profile directory as an optional third constructor argument, for tests.

- macOS power source and battery saver from the `DevicePowerNative`
  GDExtension. The power source comes from IOKit's providing power source:
  AC Power is external, also at a charge limit or on a Mac with no battery;
  Battery Power is the battery; UPS Power is unknown. Battery saver is Low
  Power Mode, macOS 12 and later. `scripts/build_native.sh` builds a
  universal (x86_64 + arm64) library on a Mac. A new `Native macOS` workflow
  builds it, checks that it is universal and links IOKit, loads it in Godot
  4.7.2 on a macOS runner and reads. It runs only when the native code
  changes, because macOS minutes are expensive. The runner has no battery, so
  unplugging and Low Power Mode are not exercised. iOS is still not built.
- `tests/smoke_native.gd` checks a supported build as well as the Linux one:
  a successful read, values in range, and the facade selecting the native
  backend. Set `DEVICE_POWER_EXPECT_SOURCE` to check the value too.

## [0.2.0] - 2026-11-29

### Added

- CI uploads `godot-device-power-<version>.zip` and the Asset Library zip
  (`scripts/package.sh`) as a build artifact. That job does not publish a
  release. The zip entry order and timestamps are pinned so the same commit
  and toolchain produce the same archives.
- A square Asset Library icon at `.github/store/icon.png`, also shipped as
  `addons/device_power/icon.png`.
- Linux, including Steam Deck, reports its power source from
  `/sys/class/power_supply` (`DevicePowerLinuxBackend`). Plugged in wins over
  the battery's status, so a charge limit stays external power. Battery
  saver, game mode and thermal status stay unknown, and the frame-rate vote
  is not made. Only the current refresh rate is known, and caps are paced as
  if the panel were fixed at that rate. The web stays on the null backend.
  Windows, macOS and iOS use the GDExtension when it is loaded and otherwise
  stay on the null backend.
- Releases carry signed SLSA build provenance for every archive (a
  `.sigstore.json` bundle; check with `gh attestation verify`).
- CodeQL scans the workflows and the Kotlin plugin on every pull request.
- Windows power source and battery saver from `GetSystemPowerStatus`, via an
  optional GDExtension (`DevicePowerNative`). The library is single precision,
  matching the official Godot 4.7 editor. If it is missing, or `is_supported`
  is false, Windows stays on the null backend. macOS (IOKit and Low Power
  Mode) and iOS (`UIDevice`, Low Power Mode) are scaffolded in
  `native/src/apple_power.mm` and are not compiled; Apple thermal states are
  not mapped onto Android's thermal enum. CI builds the Linux and Windows
  libraries and loads the Linux one in Godot.

### Changed

- Turning `vote_frame_rate` off at runtime withdraws the vote already made
  (a vote of 0), so the display goes back to the platform's defaults as the
  docs said; it used to keep the last rate. A rate that was tried but reported
  failure is withdrawn too, because the Android plugin keeps a requested rate
  and applies it when the surface appears. Turning it back on votes the current
  rate at once (#22).
- A read that fails after a good one keeps the last good value (#32). The
  Android plugin, the `JavaClassWrapper` fallback and Linux used to report
  a failed re-read of the power source, battery saver, game mode or thermal
  status as unknown, which could lift a battery or heat cap mid-session.
  This is the rule #30 set for Android refresh rates, now for every value.
  A read that has never succeeded is still unknown, a value the platform did
  return (even one out of range) still replaces it, and a real change, such
  as a battery that is gone, is read as one. There is no staleness bound.
  On Linux a failed read is a supply file that exists but cannot be opened
  or read, or a `power_supply` directory that cannot be listed; a
  peripheral's does not count.
- The Windows extension keeps the last good power source and battery saver
  when `GetSystemPowerStatus` fails (#36), under the same rule. A failed
  call used to read as unknown, the same `-1` as a good read of an unknown
  AC line. `DevicePowerNative` has a new `read_power_status()`, a
  `Dictionary` with `valid`, `source` and `saver`, and the native backend
  uses it; a good read that reports unknown still replaces the last value.
  `get_power_source()` and `is_power_saver_enabled()` are unchanged. The
  addon needs an extension with `read_power_status()`; one built without it
  is not used, and Windows stays on the null backend.

### Fixed

- Linux ignores power supplies whose `scope` is `Device`. A wireless mouse,
  headset or controller battery was treated as the computer's: a desktop
  with only that supply was held to the battery cap, and a peripheral
  reporting `Charging` could leave a laptop on battery uncapped.
- Linux also ignores a peripheral supply with no `scope` file, which some
  drivers leave unset. Its parent device on the `hid`, `bluetooth` or `usb`
  bus, or a HID battery driver's name (`hidpp_battery_*`, `hid-*-battery`
  and the like), marks it. A `scope` of `System` still counts as the
  computer's.
- A failed Android refresh-rate read keeps the previous list. Resume, a
  battery-saver broadcast and `refresh()` published an empty list when the
  display was not ready or the read threw, which dropped the peak to 0 and
  made an uncapped game withdraw its frame-rate vote.
- The `JavaClassWrapper` fallback also keeps its last refresh-rate list
  when a read fails (#37). A Java call that threw or returned null partway
  through, or a missing activity or display (as while the app is paused),
  returned an empty list, which dropped the peak to 0 and made the facade
  emit `changed` for a list that had not changed. A read that has never
  succeeded is still empty, a good read replaces the list, even with an
  empty one, and below Android 11 (API 30) the list is always empty.
- Shutting down or freeing `DevicePower` releases the backend first. The
  Android plugin backend disconnects the engine singleton's signals in
  `release()`, and the native backend drops the GDExtension object, so a
  reload does not call into a freed object.
- `select_backend()` treats a missing Android singleton lookup as the null
  backend. An unknown OS name was already the null backend.
- The display vote is sent after `changed`. A handler that applies
  `recommended_fps_cap()` to `Engine.max_fps` is what gets voted on that
  update, including resume, instead of the previous cap.
- Polled backends re-read refresh rates on every poll. A rate change is
  noticed without a focus event, and float noise within half a hertz does
  not emit `changed`.
- The Android plugin reapplies a pending frame-rate vote when it attaches to
  a render surface that already exists. `SurfaceHolder.addCallback` does not
  deliver `surfaceCreated` in that case, so a vote that raced surface
  creation could sit unused until the next resume or the 30 s safety poll.
- A failed frame-rate vote no longer leaves the facade sure the previous one
  is in force. The Android plugin keeps a rate it could not apply and
  applies it when the surface is created or changed. A game at 120 that
  failed to vote a menu's 30 and then went back to uncapped sent nothing,
  because 120 had been voted before, so a later surface change (a resize,
  multi-window) applied the stale 30. Going back to a rate after a failed
  vote now sends it again.

### Fixed

- The Android plugin registers a `DisplayManager.DisplayListener` while the
  app is resumed, and removes it on pause and on destroy. A refresh-rate
  change on the display the game is using updates the rate list immediately,
  instead of waiting for the next signal or the 30 s safety poll. On
  Android 16 (API 36) the listener subscribes to
  `EVENT_TYPE_DISPLAY_REFRESH_RATE`: the older two-argument registration no
  longer reports a refresh-rate change. Callbacks for other displays are
  ignored, and a failed read keeps the previous list.
- The demo scales its interface by screen density on phones and tablets. On
  a Pixel 10 it was drawn at desktop pixel size: text too small to read and
  a toggle too small to tap.

### Changed

- The README's Godot 4.8 section names the current preview (now RC 1) as the
  CI lane. It had still said, in the present tense, that CI runs beta 2. The
  demo comment and the
  editor plugin description say that Windows reads power through the
  GDExtension when that library is loaded.
- The README platform matrix covers Android, Linux, the Windows GDExtension,
  and the platforms that stay unknown (macOS and iOS until their scaffold is
  built, the web, and Windows when the extension is missing). Unknown is a
  normal result, not an error.
- The non-blocking Godot 4.8 preview in CI (headless suite and the
  `godot-lib` AAR compile check) now runs against 4.8-rc1 (commit
  `7c97c2977`), the first release candidate, instead of 4.8-beta5. It moved
  from 4.8-beta4 to 4.8-beta5 (commit `a661dfdbc`) earlier in this cycle.
  4.7.2 stays the supported engine.

## [0.1.1] - 2026-11-04

### Added

- A `godot-device-power-<version>-asset-store.zip` release archive for the
  Godot Asset Store, rooted at `addons/` with `README.md` and `CHANGELOG.md`
  inside `addons/device_power/` beside its `LICENSE`.
- A 16:9 store thumbnail at `.github/store/thumbnail.png`, and `export-ignore`
  rules so GitHub's source zip ships only the addon.

### Changed

- Godot 4.8 beta 2 is covered as a preview, beside 4.7.2. CI runs the GDScript
  suite and the editor-load check on 4.8 beta 2 without failing the stable
  jobs, and compiles the Android plugin against that release's `godot-lib`
  AAR. The plugin is still built and shipped against `4.7.2.stable`. Device
  checks for 4.8 are listed in the README and have not been run.

## [0.1.0] - 2026-10-17

First version as a standalone project. The addon was written for, and first
shipped in, the author's game Salt Line; this release extracts it and adds the
Android plugin and thermal back-off.

### Added

- `DevicePower` autoload, installed by the **Device Power** editor plugin:
  power source, battery saver, Android Game Mode and refresh rates, and
  `recommended_fps_cap()` built on the pure, static `fps_cap()` and
  `paced_cap()` policy (from Salt Line).
- **Frame rate vote**: `Surface.setFrameRate()` on Godot's render surface,
  seamless-only, following `Engine.max_fps` (from Salt Line).
- **Thermal status and back-off.** `get_thermal_status()` (the
  `ThermalStatus` enum, in `PowerManager`'s numbering) and
  `get_thermal_back_off()`. `fps_cap()` takes a `thermal_status`: from
  Moderate the cap is at most `battery_fps`, from Severe at most
  `battery_mode_fps`, and heat wins over Performance game mode. The facade
  backs off at once and recovers after `thermal_cooldown` seconds (default 30)
  below the current level. The thresholds are a starting point to calibrate.
- **Thermal caps are paced down, other caps up.** `paced_cap_down()` paces a
  cap to the highest evenly shown rate at or below it; `paced_fps_cap()` rounds
  a power or game-mode cap up (`paced_cap()`, as before) and the thermal limit
  (`thermal_limit()`) down, and never exceeds the latter. On a fixed 90 Hz
  panel Moderate heat now gives 45 (Severe 30), while battery alone still
  gives 90; on 144 Hz Moderate gives 48. `recommended_fps_cap()` uses it.
- **`DevicePowerAndroid` Kotlin plugin** (Godot Android plugin v2, AAR), bundled
  into Gradle exports by an `EditorExportPlugin`: a broadcast receiver for
  `ACTION_BATTERY_CHANGED` and `ACTION_POWER_SAVE_MODE_CHANGED`, a thermal
  status listener (API 29+), the game mode re-read on resume (API 31+), refresh
  rates at the current resolution including alternative rates (API 31+), and the
  frame rate vote, kept and re-applied when the render surface is recreated.
  Changes arrive as signals; nothing is polled but an optional 30 s safety
  read (`safety_poll_interval`).
- `DevicePowerAndroidPluginBackend`, which type-checks and range-checks every
  value from the plugin. The `JavaClassWrapper` backend remains as the fallback
  when the plugin is not in the export, and now reads the thermal status too.
- `DevicePower.select_backend()`, a testable backend choice.
- Headless GDScript suite that fails any test during which a script or engine
  error is logged; JVM unit tests for the plugin's logic; an editor-load smoke
  test; demo project; CI and a draft-release workflow that attaches the addon
  with built AARs.

### Fixed before release

- The editor plugin adds the `DevicePower` autoload in `_enable_plugin()` and
  removes it in `_disable_plugin()`. Doing it on every editor start and quit
  made a game's headless Android export rewrite `project.godot`, stripping
  its comments and dropping the autoload line.
- The plugin's battery receiver updates only the power source on
  `ACTION_BATTERY_CHANGED`, which fires on every level, voltage and
  temperature tick.
- Refresh rates within half a hertz of each other count as one (a Pixel 10
  listed 120 Hz twice).

### Verified on devices

On a Pixel 10 (60/120 Hz), a Lenovo Tab TB336FU (90 Hz) and a Galaxy A16
(90 Hz as apps see it), all Android 16, inside a shipping game: 120/90/90 fps
on a charger, 60/90/90 on battery, 60/45/45 at Moderate heat, 30 at Severe;
live charger and heat changes reach the cap within about half a second, and
the frame rate vote survives the app going to the background.

[Unreleased]: https://github.com/KevinTCoughlin/godot-device-power/compare/v0.5.1...HEAD
[0.5.1]: https://github.com/KevinTCoughlin/godot-device-power/releases/tag/v0.5.1
[0.5.0]: https://github.com/KevinTCoughlin/godot-device-power/releases/tag/v0.5.0
[0.4.0]: https://github.com/KevinTCoughlin/godot-device-power/releases/tag/v0.4.0
[0.3.0]: https://github.com/KevinTCoughlin/godot-device-power/releases/tag/v0.3.0
[0.2.0]: https://github.com/KevinTCoughlin/godot-device-power/releases/tag/v0.2.0
[0.1.1]: https://github.com/KevinTCoughlin/godot-device-power/releases/tag/v0.1.1
[0.1.0]: https://github.com/KevinTCoughlin/godot-device-power/releases/tag/v0.1.0
