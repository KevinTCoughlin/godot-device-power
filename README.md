# godot-device-power

[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/KevinTCoughlin/godot-device-power/badge)](https://scorecard.dev/viewer/?uri=github.com/KevinTCoughlin/godot-device-power)

A Godot 4 addon that tells a game where its power comes from, whether the
device is running hot, and what the player asked for in the OS's game mode,
and turns that into a frame cap and a display refresh request: full refresh
rate on a charger, a lower cap on battery or when hot, and the player's game
mode respected over the power source.

On Android it ships a small Kotlin plugin that listens for the platform's own
change notifications, so nothing is polled. Without the plugin (a non-Gradle
export) it falls back to reading the same state through `JavaClassWrapper`.
On Linux, including Steam Deck, it reads `/sys/class/power_supply`: Godot 4
has no power API (`OS.get_power_state()` was removed before 4.0). Battery
saver comes from the firmware's platform profile, which the desktop's Power
Saver sets. Game mode and thermal status stay unknown there, and there is no portable way to ask the compositor
for a refresh rate, so the vote is not made. On Windows, a GDExtension reads
`GetSystemPowerStatus`, including battery saver, when that library is present.
On macOS the same extension reads IOKit's power source and Low Power Mode,
and on iOS `UIDevice`'s battery state and Low Power Mode (not yet tested on a
device). On both it reads Apple's thermal state. If it is missing or declines, the result is unknown, which imposes
nothing. The web stays unknown.

- Website: <https://kevintcoughlin.com/godot-device-power/>
- Repository: <https://github.com/KevinTCoughlin/godot-device-power>
- License: MIT (see [`LICENSE`](LICENSE))
- Status: 0.5.1. See [What has been tested](#what-has-been-tested).

## Why

Android 15 introduced a default frame rate for games: a Pixel runs an app
classified as a game at 60 fps however fast its panel is, unless the app asks
for more ([godotengine/godot#104179](https://github.com/godotengine/godot/issues/104179)).
Godot, as of 4.8, never asks. Asking is one call, `Surface.setFrameRate()`, but
asking for 120 fps all the time costs battery a player may not want to spend.
So the question a game actually has is "how fast should I draw *right now*",
and the answer depends on the charger, battery saver, the OS game mode, the
device's temperature and what the panel can pace evenly. This addon answers
that, in one place, with a policy you can read and replace.

## Requirements

- Godot 4.7.x and 4.8. CI runs 4.7.2 and 4.8 (both required for the GDScript
  suite and the editor-load check). Device tests used 4.7.2 and 4.8. The
  Android plugin is built and shipped against `4.8.0.stable`. See
  [Godot 4.8](#godot-48).
- For the Android plugin: an Android export with **Use Gradle Build** on
  (Godot's Android build template installed), minSdk 24, as Godot's own.
  Without a Gradle build the addon still works on Android through the
  `JavaClassWrapper` fallback.

### Godot 4.8

Godot 4.8 stable was released on 10 December 2026 (`4.8-stable`). The
Android plugin is built and shipped against
`org.godotengine:godot:4.8.0.stable`. 4.7.2 is still supported: CI runs
4.7.2 and 4.8, the GDScript suite and the editor-load check are required on
both, and the macOS and Windows native workflows load the extension on both.
`scripts/check_godot_lib.sh` compiles the Kotlin plugin against
`org.godotengine:godot:4.7.2.stable` from Maven Central. That job does not
fail the workflow.

What has been checked on 4.8, against the official editor and the
`4.8.0.stable` AAR (the same bytes as
`godot-lib.4.8.stable.template_release.aar`):

- On the release candidates, the headless GDScript suite and the editor-load
  smoke test passed, and opening the project did not rewrite `project.godot`.
  The same checks run on 4.8 stable and fail the workflow if they do not pass.
- The plugin API this addon uses was unchanged through RC 3: `GodotPlugin`,
  `SignalInfo`, `UsedByGodot`, `AndroidRuntime`, `JavaClassWrapper` and
  `EditorExportPlugin._get_android_libraries`. The plugin compiles against
  both the 4.8.0.stable and the 4.7.2.stable AAR, and references the same
  Godot classes and methods either way.
- The 4.8 Android template keeps Kotlin 2.1.21, Java 17, minSdk 24, compile
  and target SDK 36 and NDK r29. Its Android Gradle Plugin is 8.13.2 (4.7.2
  has 8.6.1). This library is built with AGP 8.13.2 and Gradle 8.14.9, and
  stays on Kotlin 2.1.21 so a 4.7.2 export can still dex the AAR.
- An arm64 release APK of the demo was about 6 MB smaller on 4.8 (beta 2),
  all of it in `libgodot_android.so`.

Checked on an arm64 device with 4.8-stable, on a Galaxy A16 5G (Android 16,
Mali-G68, one 90 Hz display mode), with debug exports of the demo:

- The Gradle export reports `get_backend_name()` as `android_plugin`. The
  non-Gradle export reports the `JavaClassWrapper` backend (`android`). Both
  make the frame rate vote at startup.
- Power and thermal signals follow on both backends: `adb shell dumpsys
  battery unplug` and `reset`, battery saver on and off, and `adb shell cmd
  thermalservice override-status 3`.
- Frame cap, on both backends: none on external power, the battery cap on
  battery (60, paced up to 90 on this panel), the thermal cap at Severe (30).
  The thermal cap was still applied after the app was backgrounded and
  resumed, and was held through the cooldown after the status cleared.

The per-release notes (beta 2 to RC 1: template versions, APK byte counts,
what changed under `platform/android`) are in
[#3](https://github.com/KevinTCoughlin/godot-device-power/issues/3).

### Godot 4.9

Godot 4.9 is not a supported engine yet. Required CI stays on 4.7.2 and 4.8,
and the GDExtension is still built with `api_version=4.7`. A separate
Linux-only workflow, **Godot 4.9 trial**, can be started by hand
(`workflow_dispatch`) against `4.9-dev1` from
[godotengine/godot-builds](https://github.com/godotengine/godot-builds/releases/tag/4.9-dev1).
It checks the editor zip against that release's `SHA512-SUMS.txt`, reuses
the Linux GDScript, editor-load, native build and smoke scripts, then opens
the editor headlessly, reloads the GDExtension and quits. That last step
covers the early-init fix in
[godotengine/godot#125122](https://github.com/godotengine/godot/pull/125122)
([godot-cpp#2084](https://github.com/godotengine/godot-cpp/issues/2084)).
The trial is not a required check and does not run on pull requests.

## Installation

### From a release archive

1. Download `godot-device-power-<version>.zip` from the
   [releases page](https://github.com/KevinTCoughlin/godot-device-power/releases)
   and verify it against the published `.sha256` file. Releases also carry
   `godot-device-power-<version>-asset-store.zip`, the same addon rooted at
   `addons/` as published on the Godot Asset Store. From 0.2.0 both archives
   also have signed build provenance:
   `gh attestation verify <zip> --repo KevinTCoughlin/godot-device-power`.
2. Extract its `addons/device_power` directory into your project's `addons/`.
   It contains the debug and release AARs in `bin/`. It does not contain the
   Windows, macOS or iOS GDExtension: build that from source
   (see [Windows, macOS and iOS](#windows-macos-and-ios)), or those platforms
   stay on the null backend.
3. Enable **Device Power** in *Project → Project Settings → Plugins*. The
   plugin installs the `DevicePower` autoload and registers the export plugin
   that bundles the AAR into Android exports.

CI on pull requests and on `main` builds those same two zips and uploads
them as the `godot-device-power-package` artifact. That job does not create
a tag, a release, or an Asset Library entry. The square icon for the library
form is [`.github/store/icon.png`](.github/store/icon.png) (256×256, also
shipped as `addons/device_power/icon.png`). The 16:9 preview stays
[`.github/store/thumbnail.png`](.github/store/thumbnail.png).

### From source

```bash
git clone https://github.com/KevinTCoughlin/godot-device-power.git
cd godot-device-power
./scripts/build_android.sh     # JDK 21 and the Android SDK; writes addons/device_power/bin/
```

Then copy `addons/device_power` into your project and enable the plugin.

### Android export

- Turn on **Gradle Build → Use Gradle Build** in the Android export preset
  (*Project → Install Android Build Template* first). The export plugin hands
  Godot `bin/debug/device_power-debug.aar` or `bin/release/device_power-release.aar`
  and the AAR's manifest registers the `DevicePowerAndroid` singleton. If the
  AARs are missing the export warns and the fallback backend is used.
- Keep **Package → App Category** at *Game* (Godot's default). Game modes, and
  Android's game default frame rate, apply only to apps classified as games.
- To let players pick Performance or Battery in the Game Dashboard, declare
  them in a `game_mode_config` resource referenced from the manifest
  (`android.game_mode_config` meta-data, with `supportsPerformanceGameMode` /
  `supportsBatteryGameMode`). The addon does not add this for you: it is a
  promise about your game.

#### Which JDK the export uses

Godot does not read `JAVA_HOME` at export time. It reads the editor setting
**Export → Android → Java SDK Path**, and for a Gradle build it sets
`JAVA_HOME` to that path itself. `JAVA_HOME` only gives the setting its first
value:

- The first time the editor runs with `JAVA_HOME` set, it saves that path in
  its editor settings. From then on the saved path is used, whatever
  `JAVA_HOME` says. To change JDK, change the setting.
- A setting that is saved but blank is an error ("Invalid Java SDK path in
  Editor Settings"), even with `JAVA_HOME` set.
- With no setting and no `JAVA_HOME`, Godot 4.8 points the setting at its own
  JDK 17 in the editor's data folder (`java-sdk-17`). The editor offers to
  download it; a headless export does not, and fails with "Invalid Java SDK
  setup". Godot 4.7.2 leaves the setting blank in this case.

The Android template needs JDK 17. On a build machine, set `JAVA_HOME` to a
JDK 17 before the editor's first run, or write
`export/android/java_sdk_path` into the editor settings file.

Checked on 4.8-stable (official) and 4.7.2 with headless exports in fresh
editor profiles; the lookup is in `platform/android/export/export.cpp` and
`export_plugin.cpp`. The same holds for the Android SDK path and
`ANDROID_HOME`.

## Usage

```gdscript
func _ready() -> void:
    DevicePower.changed.connect(_apply_cap)
    _apply_cap()

func _apply_cap() -> void:
    var cap = DevicePower.recommended_fps_cap(DisplayServer.screen_get_refresh_rate())
    # Checked, not trusted: see "Release exports" below.
    if cap is int:
        Engine.max_fps = cap
```

Menus and other idle screens are the game's business: apply your own lower cap
on top (the tighter of the two wins). The display vote follows whatever
`Engine.max_fps` ends up being.

### API

| Member | What it is |
| --- | --- |
| `changed` | Emitted when anything below changes, and once when a backend is set. |
| `get_power_source() -> PowerSource` | `UNKNOWN` (-1), `BATTERY` (0), `EXTERNAL` (1). |
| `is_power_saver_enabled() -> Variant` | `true`, `false`, or `null` when unknown. |
| `get_game_mode() -> GameMode` | Android's `GameManager` modes: `UNSUPPORTED`, `STANDARD`, `PERFORMANCE`, `BATTERY`, `CUSTOM`. |
| `get_thermal_status() -> ThermalStatus` | `PowerManager`'s numbering: `NONE` 0 … `SHUTDOWN` 6, `UNKNOWN` -1. |
| `get_thermal_back_off() -> ThermalBackOff` | `NONE`, `MODERATE`, `SEVERE`, after the cool-down. |
| `get_refresh_rates()`, `get_peak_refresh_rate()` | What the panel can run at its current resolution. |
| `recommended_fps_cap(refresh_rate) -> int` | The policy below for the current state, paced to the panel. `0` is no cap. |
| `refresh()` | Read the backend now. |
| `get_backend_name()` | `android_plugin`, `android`, `linux`, `windows`, `macos`, `ios`, `native`, `null` or `mock`. |
| `set_backend(backend)` | Inject a backend (tests use `DevicePowerMockBackend`). |
| `fps_cap()`, `thermal_limit()`, `paced_cap()`, `paced_cap_down()`, `paced_fps_cap()`, `thermal_back_off()`, `frame_rate_vote()`, `select_backend()` | The pure, static policy, usable with your own state. |

| Export | Default | Meaning |
| --- | --- | --- |
| `battery_fps` | 60 | Cap on battery or with battery saver; the most that Moderate heat allows. |
| `battery_mode_fps` | 30 | Cap in Battery game mode; the most that Severe heat allows. |
| `thermal_cooldown` | 30 s | How long the status must stay lower before the cap recovers. |
| `vote_frame_rate` | on | Ask the display for the rate the game runs at. |
| `poll_interval` | 2 s | Poll period for the `JavaClassWrapper` fallback, the Linux backend and the native (Windows, macOS, iOS) backend. |
| `safety_poll_interval` | 30 s | Safety read of the plugin backend; `0` turns it off. |

## Policy

`fps_cap()` is a pure static function, so a game can call it with its own
state or replace it. Rows are in priority order; heat is applied last and only
ever lowers the cap.

| State | Cap |
| --- | --- |
| OS game mode Performance | the panel's peak refresh rate at the current resolution, with no fixed limit (480 Hz runs at 480); 0 when the peak is unknown |
| OS game mode Battery | `battery_mode_fps` (30) |
| Battery saver on | `battery_fps` (60), even on a charger |
| On battery | `battery_fps` (60) |
| On external power | 0 (no cap: V-Sync and the display decide) |
| Unknown (no bridge) | 0 |
| **then** thermal status Moderate | at most `battery_fps` (60), paced *down*; an uncapped game gets it |
| **then** thermal status Severe or worse | at most `battery_mode_fps` (30), paced *down* |

Heat wins over Performance mode: a player's request for smoothness does not
outrank a device that is throttling. Light throttling is left to the platform.
Without heat, Performance never caps harder than Standard in the same state,
at any refresh rate: it runs at the panel's peak with no fixed limit below it
(a 480 Hz panel runs at 480), and when the peak is unknown it imposes no cap
of its own.

"External power" means plugged in (the battery broadcast's `plugged` extra is
non-zero), not that the battery is gaining charge: a weak port or a charge
limit still counts.

**Pacing.** Every cap is then paced to the panel, to a rate the display can
show evenly: one it can switch to, or one divided by a whole number. Which way
it rounds depends on where the cap comes from (`paced_fps_cap()`):

- A **power or game-mode cap rounds up** (`paced_cap()`), so it never costs
  more smoothness than it asked for. On a 60/120 Hz phone the battery cap
  stays 60; on a panel fixed at 90 Hz it becomes 90 (no saving, rather than
  an uneven 60 or a halved 45); 72 on 144 Hz; Battery game mode's 30 stays
  30 on 90 Hz.
- A **thermal cap rounds down** (`paced_cap_down()`), because its point is to
  shed heat: Moderate's 60 becomes 45 on a fixed 90 Hz panel, stays 60 on
  60/120 Hz, and becomes 48 on 144 Hz; Severe's 30 stays 30 on 90 Hz.
- **Heat wins.** When both apply, the result never exceeds the paced-down
  thermal cap: on battery with Moderate heat a fixed 90 Hz panel gets 45, not
  90, and so does Performance mode.

| Panel | Battery only | Moderate heat | Severe heat |
| --- | --- | --- | --- |
| 60 / 120 Hz | 60 | 60 | 30 |
| fixed 90 Hz | 90 | 45 | 30 |
| 144 Hz | 72 | 48 | 29 (144 / 5) |

**Hysteresis.** The facade backs off as soon as the status rises, and recovers
only after the status has stayed below the current level for
`thermal_cooldown` seconds; it then steps down to the highest level seen
during that time. A status flickering at a boundary does not make the frame
rate flicker. Linux and Windows do not report a thermal status, so this does
not run there.

**Calibrate it.** The thresholds and the 30 s cool-down are a starting point,
not a measurement. Play your hottest scene on your target devices and adjust
`battery_fps`, `battery_mode_fps` and `thermal_cooldown`, or call `fps_cap()`
with your own numbers.

## Asking the display for a rate

With `vote_frame_rate` on, the addon asks the platform for the rate the game
actually runs at: `Engine.max_fps` when set, the panel's peak when it is 0 or
above the peak (a game that sets a huge `max_fps` to mean uncapped). A cap the
panel cannot show evenly is rounded up first, as `paced_cap()` does: 90 on a
60/120 Hz panel is voted as 120, because a Pixel 10 asked for 90 draws at 60
and holds the game below its own cap. A
game that drops to 30 fps on menus lets the panel follow instead of holding it
at its peak. The vote follows a change of `Engine.max_fps` within a frame, and
is resent after the app resumes. The handler that applies
`recommended_fps_cap()` to `Engine.max_fps` runs before the vote, so the
display is asked for the cap that update just chose, not the previous one.
The plugin also keeps the last rate and
re-applies it when Godot's render surface is recreated, including when the
surface already exists at the moment the callback is attached
(`SurfaceHolder.addCallback` does not deliver `surfaceCreated` then). A vote
of 0 withdraws the request. On Linux the vote is not made.

Turning `vote_frame_rate` off at runtime sends that 0 vote, so the display goes
back to the platform's defaults instead of keeping the last rate. Turning it
back on votes the current rate at once.

## Android notes

Facts the design rests on, from testing on a Pixel 10, a Lenovo Tab
(TB336FU) and a Galaxy A16, all on Android 16:

- **The vote** is `Surface.setFrameRate(rate, FRAME_RATE_COMPATIBILITY_DEFAULT,
  CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS)` on Godot's render surface (Android 12+).
  Android 11 has only `Surface.setFrameRate(rate,
  FRAME_RATE_COMPATIBILITY_DEFAULT)`, with no strategy, and gets that call.
  It is seamless too: Android 11's SurfaceFlinger only considers modes in the
  current mode's config group (`allowGroupSwitching` is off outside its
  tests), so a vote there never asks for a switch that blanks the screen.
  Below Android 11 there is no vote, and `can_vote_frame_rate()` is false on
  both Android backends, so the facade does not try. The vote lifts Android
  15+'s game default frame rate (60 on Pixels,
  `ro.surface_flinger.game_default_frame_rate_override`) while the app stays
  classified as a game: 120 fps on a Pixel 10 on USB power. Seamless-only, so
  a change mid-game never blanks the screen for a mode switch. The user's peak
  refresh rate setting (Smooth Display) still caps every app.
- **Power source** is the sticky `ACTION_BATTERY_CHANGED` broadcast's
  `plugged` extra, not `BatteryManager.isCharging()`, which turns false on a
  full or charge-limited battery still on the charger. It follows
  `adb shell dumpsys battery unplug` / `dumpsys battery reset`, so the battery
  path can be tested on a device that has to stay on USB.
- **Refresh rates** are the modes at the current resolution plus each mode's
  alternative refresh rates (Android 12+). A `DisplayManager.DisplayListener`
  registered while the app is resumed, and removed on pause and on destroy,
  re-reads them when that display changes. On Android 16 it also subscribes
  to `EVENT_TYPE_DISPLAY_REFRESH_RATE`, which the older registration does not
  deliver, so a refresh-rate switch reaches the cap without waiting for the
  30 s safety poll. A failed read, including on resume and when battery saver
  changes, keeps the previous list: publishing none would drop the peak to 0
  and an uncapped game would withdraw its vote. The `JavaClassWrapper`
  fallback does the same on its polls, and counts a missing activity or
  display as a failed read; before its first good read the list is empty.
  Only what apps are told counts: a
  Galaxy A16's `dumpsys display` lists 60 as an alternative of its single
  90 Hz mode, but `Display.Mode.getAlternativeRefreshRates()` and
  `Display.getSupportedRefreshRates()` both give `[90]`. It is treated as fixed
  at 90 Hz, like the Lenovo tablet.
- **What 120 fps costs.** On a Pixel 10, 120 vs 60 fps drew 1841 vs 1714 mW
  (+7%; display +83 mW, GPU +56 mW), from Perfetto power rails, 4 runs each.
  Worth having on a charger; a reasonable default to give up on battery.
- **Game modes** need the app classified as a game and Android 12+.
- **Thermal status** is `PowerManager`'s (Android 10+): a listener in the
  plugin, a read every poll in the fallback.

| Device | Android | Panel as apps see it | Verified |
| --- | --- | --- | --- |
| Pixel 10 | 16 | 60 / 120 Hz | vote lifts the game default to 120 fps; 60 on battery; power numbers above |
| Pixel 10 | 17 (beta, API 37) | 60 / 120 Hz | 2026-12-16, 4.8-stable demo, both backends: charger, saver, thermal, resume, and the vote from 20 to 5000 fps (below) |
| Lenovo Tab TB336FU | 16 | fixed 90 Hz | reports one rate; the reason a 60 cap is paced up to 90 |
| Galaxy A16 (SM-A166U1) | 16 | fixed 90 Hz (60 hidden from apps) | apps are told `[90]` by both display APIs |

## Linux and Steam Deck

`DevicePowerLinuxBackend` reads `/sys/class/power_supply`. A supply is
usually a symlink; that is followed. No process is spawned and nothing is
parsed except the fixed `type`, `status`, `online`, `present` and `scope`
files, and the name the parent device's `subsystem` link points at.

- An adapter (`Mains`, `USB`, `USB_C`, `USB_PD`, `Wireless`, and the other
  USB types the kernel names) with `online` of `1`, or `2` (a programmable
  USB PD source), is external power. So is
  a battery whose `status` is `Charging`. A charge limit (`Not charging`
  while the adapter stays online) stays external: plugged in counts, whether
  or not the pack is gaining charge.
- Otherwise a present battery or UPS whose status is `Discharging`,
  `Not charging` or `Full` is battery. An adapter that is present and offline
  means unplugged, even if the status file could not be read.
- No supply, or a battery status of `Unknown` with no adapter, is unknown.
  A desktop with an empty `power_supply` class is unknown and stays uncapped.
  A missing directory is unknown and does not log an error.
- A supply file that exists but cannot be opened or read, or a
  `power_supply` directory that exists but cannot be listed, is a failed
  read: the last answer stands (unknown if there was none). A supply that
  disappears or reports `present` of `0` is a real change. A peripheral's
  failed read does not count.
- A supply whose `scope` is `Device` powers a peripheral, not the computer
  (a wireless mouse, a headset, a controller). It is ignored, as the kernel's
  `power_supply_is_system_supplied()` ignores it. A desktop whose only
  supplies are those stays unknown and uncapped, and a peripheral that
  reports `Charging` does not make a laptop on battery look plugged in.
  No `scope` file usually means a system supply, which is how a laptop
  battery and a mains adapter appear. Some peripheral drivers leave `scope`
  unset, so a supply without it is still a peripheral when its parent device
  (`device/subsystem`) is on the `hid`, `bluetooth` or `usb` bus, or when its
  name is a HID battery driver's (`hidpp_battery_*`, `hid-*-battery`,
  `ps-controller-battery-*` and the like). `scope` set to `System` is taken
  at its word.

**Battery saver** is `/sys/firmware/acpi/platform_profile`. GNOME's and
KDE's Power Saver go through power-profiles-daemon or tuned (Fedora's
tuned-ppd), and so does the automatic one at low battery. Those set the
profile to `low-power`, or to `quiet` on firmware that has no `low-power`.
- `low-power` is on.
- `quiet` is on only when a nonempty `platform_profile_choices` lists no
  `low-power`. Missing or empty choices leave the saver state unknown.
- `balanced`, `balanced-performance`, `performance` and `max-power` are
  off.
- Any other profile (`cool`, `custom`), or no file, is unknown. That covers
  a desktop without the firmware interface, a Steam Deck and a sandbox.
- An unreadable file keeps the last answer.

Saver on caps to `battery_fps` even on a charger, as on Android.

The backend is polled (`poll_interval`, 2 s), same as the Android fallback.
Plugging in is noticed within that, not by a kernel notification.

Only the **current** refresh rate is known (`DisplayServer.screen_get_refresh_rate`).
Pacing treats the panel as fixed at that rate: a 90 Hz Steam Deck OLED on
battery paces a 60 cap up to 90, and a 144 Hz monitor paces it to 72. Modes
the display could switch to are not visible, and this addon cannot switch
them. Set `battery_fps` to a divisor of the rate you actually run (45 for a
90 Hz panel, 40 for a Deck at 40 Hz) if the round-up is not what you want.
A rate change while the game is focused is picked up on the next poll; float
noise within half a hertz does not emit `changed`.

Battery saver, game mode and thermal status are unknown on purpose. A raw
zone temperature is not Android's thermal enum, and guessing one would cap
frames on a number that means something different per device.

## Platform support

Unknown is a normal result. It imposes no frame cap, and it is not an error.
A missing file, a missing Android bridge, or a platform Godot 4 cannot ask
all read the same way.

| Platform | Power source | Battery saver | Game mode | Thermal | Refresh rates | Frame-rate vote |
| --- | --- | --- | --- | --- | --- | --- |
| Android, Gradle plugin | read | read | API 31+ | API 29+ | modes at the current resolution | `Surface.setFrameRate`, API 30+ |
| Android, no plugin | read, polled | read, polled | API 31+, on focus | API 29+, polled | same from API 30, polled | same |
| Linux, including Steam Deck | sysfs, polled | platform profile, polled | unknown | unknown | current rate only | not made |
| Windows, extension loaded | `GetSystemPowerStatus`, polled | read | unknown | unknown | current rate only | not made |
| macOS, extension loaded | IOKit, polled | Low Power Mode (macOS 12+) | unknown | `thermalState`, polled | current rate only | not made |
| iOS, extension loaded (untested on a device) | `UIDevice.batteryState`, polled | Low Power Mode | unknown | `thermalState`, polled | current rate only | not made |
| web, or Windows, macOS and iOS without the extension | unknown | unknown | unknown | unknown | not read | not made |

On Android, an older API level is unknown for that one value, and so is a
read that fails before any has succeeded. The rest still work. A read that
fails after a good one keeps that value, on every backend that reads (both
Android backends, Linux and the native extension): a binder call, sysfs
file or `GetSystemPowerStatus` that errors for a moment must not lift a
battery or heat cap mid-session. There is no staleness bound; the next good
read replaces it, including one that reports unknown. If the plugin is
missing or speaks another API, the addon uses the `JavaClassWrapper`
backend, then the null backend. Linux with no `power_supply` class (a
desktop, or a sandbox that hides sysfs) is unknown and stays uncapped.
Windows, macOS and iOS without the GDExtension, and the web, stay on the null
backend and impose no cap.

## Backends

| Backend | When | How |
| --- | --- | --- |
| `DevicePowerAndroidPluginBackend` | Android, plugin in the export | The `DevicePowerAndroid` singleton's signals; getters are cached reads. |
| `DevicePowerAndroidBackend` | Android, no plugin | `JavaClassWrapper`, polled every `poll_interval`; game mode on resume and focus. |
| `DevicePowerLinuxBackend` | Linux, including Steam Deck | sysfs `power_supply` and `platform_profile`, polled; current refresh rate only. No game mode, thermal status or frame-rate vote. |
| `DevicePowerNativeBackend` | Windows, macOS and iOS, when the GDExtension loaded and `is_supported` is true | Windows: `GetSystemPowerStatus`, including battery saver. macOS: IOKit's providing power source and Low Power Mode. iOS: `UIDevice.batteryState` and Low Power Mode. macOS and iOS: `NSProcessInfo.thermalState` as the thermal status. |
| `DevicePowerNullBackend` | the web, and Windows, macOS or iOS when the extension is missing | Everything unknown; the policy imposes nothing. |
| `DevicePowerMockBackend` | tests | Fields you set. |

`release()` is part of the backend contract. The facade calls it before it
drops a backend, on shutdown and when a backend is replaced. A backend that
subscribed to anything overrides it. The Android plugin backend disconnects
the engine singleton there, and the native backend drops the GDExtension
object, so a reload does not call into a freed object.

The plugin (`android-plugin/`, Kotlin, Godot Android plugin v2) registers a
broadcast receiver for `ACTION_BATTERY_CHANGED` and
`ACTION_POWER_SAVE_MODE_CHANGED`, a thermal status listener, and a
`DisplayManager.DisplayListener` while the app is resumed (removed on pause
and on destroy; on Android 16 the subscription includes refresh-rate
changes), re-reads the game mode on resume and when the facade regains
focus, and emits `power_changed`,
`game_mode_changed`, `thermal_status_changed` and `refresh_rates_changed`.
Registration and platform reads run on the main thread; Godot's calls arrive
on its render thread and only read a published snapshot, so a game never
waits on a system call. Everything degrades by API level to "unknown".

The plugin's singleton is `DevicePowerAndroid`, not `DevicePower`, so it does
not collide with the autoload.

### Windows, macOS and iOS

`native/` is a GDExtension, `DevicePowerNative`, built against godot-cpp with
`api_version=4.7` and single precision (what the official 4.7.2 editor
reports). `scripts/build_native.sh` compiles it and installs the libraries
under `addons/device_power/bin/native/`, which is not committed.

On Windows the read is `GetSystemPowerStatus`. AC online is external power
even when the battery is not charging. AC offline is battery. An unknown AC
line with the no-battery flag is external (a desktop). Battery saver is bit 0
of `SystemStatusFlag`. A failed `GetSystemPowerStatus` keeps the last
good power source and battery saver (unknown if there was none); a good read
whose AC line is unknown, on a machine with a battery, is unknown. The
extension's `read_power_status()` returns `valid`, `source`, `saver` and
`thermal` (always -1 on Windows) from one read, so the addon can tell the two apart; `get_power_source()` and
`is_power_saver_enabled()` cannot, and are kept for compatibility. The
current refresh rate comes from `DisplayServer`; other modes are not
visible, and there is no frame-rate vote.

On macOS the read is `native/src/apple_power.mm`, one universal (x86_64 +
arm64) library. The power source is IOKit's providing power source:
- **AC Power** is external, also when the battery is held at a charge limit.
  A Mac with no battery reports AC Power, so a desktop is external.
- **Battery Power** is the battery.
- **UPS Power** is unknown. The addon doesn't guess whether a desktop on a
  UPS should save power.

Battery saver is `NSProcessInfo.isLowPowerModeEnabled`. Earlier than
macOS 12 the Mac has no Low Power Mode, so it reads as off. A snapshot that
can't be taken is a failed read and keeps the last good value. No permission
or entitlement is needed.

Thermal status, on macOS and iOS, is `NSProcessInfo.thermalState` in
`ThermalStatus` terms. Apple has four states and Android seven, so the
mapping follows what Apple asks apps to do at each one:

| Apple | `ThermalStatus` | Cap |
| --- | --- | --- |
| nominal | `NONE` 0 | none |
| fair | `LIGHT` 1 | none; Apple suggests deferring background work |
| serious | `SEVERE` 3 | `battery_mode_fps` (30); Apple asks for less work, such as a lower frame rate |
| critical | `CRITICAL` 4 | `battery_mode_fps` (30) |

Nothing maps to `MODERATE`. The status is polled with the power source, and
the usual cool-down applies.

On iOS the read is the same file's iOS part. The power source is
`UIDevice.batteryState`; the first read turns on `batteryMonitoringEnabled`,
without which the state is always unknown:
- **Charging** and **Full** are external power.
- **Unplugged** is the battery.
- **Unknown** (as on the Simulator) is unknown.

Battery saver is Low Power Mode. `UIDevice` is main-thread API. Godot runs
its main loop on the main thread, where the addon reads, so a read from any
other thread is reported as failed and keeps the last good value. Thermal
status is the same as on the Mac. The library is built for devices (arm64)
and the Simulator (x86_64 + arm64) and packaged as one xcframework per build
type. It has not yet been loaded in an exported app on a device or the
Simulator.

The Linux build of the same library loads and returns
`is_supported() == false`, so a Linux machine that has the file installed
does not start capping.

On Linux, `./scripts/build_native.sh` builds the Linux and Windows libraries;
it needs a C++ compiler, scons, and `x86_64-w64-mingw32-g++`. On macOS it
builds the macOS library; it needs the Xcode command line tools and scons.
From Git Bash on Windows it builds the Windows library with MSVC
(`NATIVE_ARCH=arm64` on an Arm machine); it needs Visual Studio's C++ tools
and scons. With `NATIVE_PLATFORM=ios` on macOS it builds the iOS
xcframeworks instead; that needs full Xcode. It clones godot-cpp (or uses
`GODOT_CPP`). The `Native macOS and iOS` and `Native Windows` workflows build
and load the library on macOS and Windows (x86_64 and arm64) runners whenever
the native code changes. The runners have no battery, so they check that a
read succeeds and reports external power and, on macOS, a mapped thermal
status; unplugging, Low Power Mode, battery saver and a hot Mac are
untested. The iOS library is built and its slices and
symbols checked, but it is not loaded.

### Release exports

In a Godot release export, a GDScript runtime error makes the function it
happens in return `null`, with no message. A `null` handed on to a typed
native method can crash. So every value that crosses from Android is
type-checked and range-checked before use (Java booleans can arrive as ints
through `JavaClassWrapper`, and `int == bool` is itself a script error), and
the policy functions never compare across types. Check
`recommended_fps_cap()`'s result with `is int` in your own code for the same
reason.

## Testing

```bash
./scripts/run_tests.sh              # GDScript suite: policy, hysteresis, backends, fake plugin
./scripts/build_android.sh          # AARs, JVM unit tests, Android lint
./scripts/check.sh check            # all of it, plus lint, REUSE and an editor-load smoke test
```

The GDScript suite runs headlessly with no device: Android is a fake singleton
and time is a fake clock. A test during which any script or engine error is
logged fails, because a script error otherwise ends the test early and quietly.

On a device, run the demo (`demo/demo.tscn`), then plug and unplug a charger,
toggle battery saver, change the game mode from the Game Dashboard, or use
`adb shell dumpsys battery unplug` and `adb shell cmd thermalservice
override-status 3` to exercise the battery and thermal paths.

### What has been tested

- The policy, pacing and vote behaviour, and the `JavaClassWrapper` backend,
  on the three devices above, as part of a shipping game.
- Linux sysfs:
  - **Fixtures:** the power-source and battery-saver decisions, against a
    tree laid out like the kernel's (symlinks, trailing newlines, a
    zero-length proc read).
  - **Charge limit:** on a ThinkPad running Fedora with the `balanced`
    profile, the backend reported external power and saver off. AC was
    online and the battery reported `Not charging` at 77% with a 75% start
    threshold and an 80% stop threshold.
  - **Not yet:** unplugging and toggling Power Saver on that laptop, and a
    Steam Deck.

  A desktop with no battery reads as unknown and stays uncapped.
- The Kotlin plugin, the thermal back-off and the plugin backend: unit tests,
  the GDScript suite against a fake singleton, a Gradle export of the demo,
  and on the same three devices inside the game (Android 16; charger state
  faked with `dumpsys battery unplug`, heat with
  `cmd thermalservice override-status`):

  | | Pixel 10 (60/120 Hz) | Lenovo Tab (90 Hz) | Galaxy A16 (90 Hz to apps) |
  |---|---|---|---|
  | Charger | 120 | 90 | 90 |
  | Battery | 60 | 90 | 90 |
  | Moderate heat | 60 | 45 | 45 |
  | Severe heat | 30 | 30 | 30 |

  On the Pixel, within one session: a change of heat or charger reached the
  cap within about half a second; after heat cleared the cap was held for the
  30 s cool-down and then released; after the app went to the background and
  came back, its new surface carried the 120 Hz vote again.
- The Android 11 vote (the two-argument `Surface.setFrameRate`): on an
  Android 11 (API 30) x86_64 emulator, with Gradle and non-Gradle 4.8 exports
  of the demo. Both backends reported the vote as made, and SurfaceFlinger
  listed it as the render surface's explicit frame rate: 60 at start, 30
  under `cmd thermalservice override-status 3`, 60 again after the
  cool-down. The emulator's panel has one 60 Hz mode, so no rate switch was
  seen; an Android 11 phone with a 90 or 120 Hz panel has not been tested.
  The same exports on the Pixel 10 (Android 17 beta) still voted 120 with
  `OnlySeamless`, and 60 on battery.
- Pixel 10, Android 17 beta (API 37), 2026-12-16, Gradle (`android_plugin`)
  and non-Gradle (`android`) 4.8-stable debug exports of the demo. Charger
  (`cmd battery unplug`, `set ac|usb|wireless|dock 1`, `reset`): battery
  is 60, any plug type is uncapped at 120; a level change alone emits
  nothing. Battery saver on battery reads on and off (Android refuses it on
  the charger). `cmd thermalservice override-status` 1 to 6: Light none,
  Moderate 60, Severe and above 30, released 30 s after the status cleared.
  A change made while the app was in the background (unplug plus Moderate)
  was read within 2 s of resuming, and the new surface carried the vote.
  `dumpsys display` lists two modes, 60 and 120 Hz, each the other's
  alternative; render rates 120, 60, 40, 30, 24 and 20. Votes as
  SurfaceFlinger saw them: every cap from 20 to 120 was reached (24, 30, 40,
  60 and 120 as voted; 45 and 50 as 60; 72, 90, 100 and 119 as 120), and
  121 to `2147483647` voted the peak (120). Before the cap was paced, a vote
  of 72, 90 or 100 drew at 60 and held the game to 60 fps.
  The device's thermal headroom (`cmd thermalservice headroom`, 0.39 at rest)
  and the Performance and Battery game modes (not offered to an app without
  a game mode config) were not exercised: the addon does not read headroom.

## Prior art

None of the Android facts here are new; the packaging is: a Godot addon with a
power-source policy, a pacing rule and a thermal back-off on top.

- [ballistica's Android game mode design notes](https://github.com/efroemling/ballistica/blob/main/docs/design/android-game-mode.md)
  describe the same `setFrameRate()` approach inside an engine.
- [godotengine/godot#104179](https://github.com/godotengine/godot/issues/104179):
  FPS locked to 60 on Android 15.
- [godotengine/godot-proposals#8692](https://github.com/godotengine/godot-proposals/issues/8692):
  a battery API for Godot.

## Contributing

See [`CONTRIBUTING.md`](CONTRIBUTING.md). Commits are signed off under the
[DCO](DCO.txt).

## License

MIT. See [`LICENSE`](LICENSE).
