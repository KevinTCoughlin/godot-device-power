# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
class_name DevicePowerLinuxBackend
extends DevicePowerBackend

## Power source on Linux, including Steam Deck, from the kernel's
## [code]/sys/class/power_supply[/code].
##
## Godot 4 has no power API. [code]OS.get_power_state()[/code] was removed
## before 4.0, and it was never implemented for every desktop in the first
## place. sysfs is world-readable and needs no permission, no daemon and no
## process. Supplies are usually symlinks; directory listing follows that.
##
## [b]Plugged in wins.[/b] An adapter whose [code]online[/code] file is
## [code]1[/code] or [code]2[/code] (mains, USB-C, wireless; 2 is a
## programmable USB PD source) is external power, even when the
## battery says [code]Discharging[/code] or [code]Not charging[/code]. A
## charge limit looks like "not charging" while the adapter stays online, and
## that is still a charger, the same rule as Android's [code]plugged[/code]
## extra. [code]Charging[/code] is external power even if no adapter device
## is enumerated. Anything else with a battery that is present is battery.
## No supply, or a status of [code]Unknown[/code] with no adapter, is
## unknown, and the policy imposes nothing.
##
## [b]A failed read keeps the last answer.[/b] A supply file that exists but
## cannot be opened or read (an ACPI battery can return an I/O error for a
## moment), or a [code]power_supply[/code] directory that exists but cannot
## be listed, is a failed read: the power source stays what the last good
## read said, or unknown if there has been none. A supply that is gone or
## reports [code]present[/code] [code]0[/code] is a real change and is read
## as such. A peripheral's failed read does not count (a sleeping wireless
## mouse can refuse its [code]status[/code]).
##
## [b]Peripherals are not the computer.[/b] A supply whose [code]scope[/code]
## is [code]Device[/code] powers a mouse, a headset or a controller. The
## kernel's own [code]power_supply_is_system_supplied()[/code] ignores those,
## and so does this. Counted in, a desktop whose only battery is a wireless
## mouse is capped as if the machine were unplugged, and a peripheral that
## reports [code]Charging[/code] makes a laptop on battery look plugged in.
## No [code]scope[/code] file usually means a system supply: that is how a
## laptop battery and a mains adapter appear. Some peripheral drivers (older
## kernels, out-of-tree ones) leave [code]scope[/code] unset, so a supply
## without it is still a peripheral when its parent device sits on the
## [code]hid[/code], [code]bluetooth[/code] or [code]usb[/code] bus (the
## [code]device/subsystem[/code] link), or when its name is one the HID
## battery drivers give ([code]hidpp_battery_0[/code],
## [code]hid-...-battery[/code] and the like). A [code]scope[/code] of
## [code]System[/code] is taken at its word and none of that applies.
##
## [b]Battery saver is the platform profile.[/b] GNOME's and KDE's Power
## Saver, and the automatic one at low battery, go through
## power-profiles-daemon or tuned, which set the firmware's
## [code]/sys/firmware/acpi/platform_profile[/code] to [code]low-power[/code],
## or to [code]quiet[/code] on firmware that has no [code]low-power[/code].
## So [code]low-power[/code] is on, [code]quiet[/code] is on only when
## [code]low-power[/code] is not among the choices, and [code]balanced[/code]
## and the performance profiles are off. Any other profile
## ([code]cool[/code], [code]custom[/code]), or no file (a desktop, a Steam
## Deck, a sandbox), is unknown. A file that exists but cannot be read keeps
## the last answer, as for the power source.
##
## Game mode and thermal status are not here. Mapping a raw
## zone temperature onto Android's thermal enum would be a guess, so heat
## imposes nothing. The frame-rate vote is not made: nothing portable asks a
## desktop compositor to change rate. The current refresh rate is reported,
## so a cap is paced as if the panel were fixed at that rate. Other modes the
## monitor could switch to are invisible. A failed display read keeps the
## last known rate.

## Kernel [code]power_supply[/code] class directory.
const POWER_SUPPLY_ROOT := "/sys/class/power_supply"
## Directory holding the firmware's [code]platform_profile[/code] and
## [code]platform_profile_choices[/code].
const PLATFORM_PROFILE_DIR := "/sys/firmware/acpi"
## Platform profiles that mean battery saver is off.
const _SAVER_OFF_PROFILES := {
	"balanced": true,
	"balanced-performance": true,
	"performance": true,
	"max-power": true,
}
## [code]DevicePower.PowerSource[/code], copied so this file does not depend
## on the facade.
const _SOURCE_UNKNOWN := -1
const _SOURCE_BATTERY := 0
const _SOURCE_EXTERNAL := 1
## [code]POWER_SUPPLY_TYPE_TEXT[/code] values that mean "something is feeding
## the machine" when [code]online[/code] is [code]1[/code]. A battery's own
## [code]online[/code] file, on drivers that have one, means the pack is
## connected, not that a charger is.
const _ADAPTER_TYPES := {
	"Mains": true,
	"USB": true,
	"USB_DCP": true,
	"USB_CDP": true,
	"USB_ACA": true,
	"USB_C": true,
	"USB_PD": true,
	"USB_PD_DRP": true,
	"BrickID": true,
	"Wireless": true,
}
const _BATTERY_TYPES := {"Battery": true, "UPS": true}
## Buses a supply's parent device ([code]device/subsystem[/code]) sits on when
## it powers a peripheral. A laptop pack or adapter hangs off ACPI, platform,
## i2c or a USB-C port controller, not these.
const _PERIPHERAL_BUSES := {"hid": true, "bluetooth": true, "usb": true}
## Name prefixes the kernel's HID battery drivers use, for a supply whose
## [code]device[/code] link cannot be read: hid-input, Logitech HID++,
## Sony and PlayStation controllers, Nintendo controllers, Wacom tablets,
## Wiimotes and Steam controllers.
const _PERIPHERAL_NAME_PREFIXES: Array[String] = [
	"hid-",
	"hidpp_battery",
	"sony_controller_battery",
	"ps-controller-battery",
	"nintendo_switch_controller",
	"wacom_",
	"wiimote_",
	"steam-controller-",
]
## sysfs and proc files report a length of 0, so a read must stop on its own.
const _VALUE_MAX_BYTES := 128
## Allow a longer list of profile names without changing the scalar read limit.
const _CHOICES_MAX_BYTES := 4096

var _root: String
var _profile_dir: String
var _read_refresh_rate: Callable
## The last power source a good read gave, returned when a read fails.
var _power_source: int = _SOURCE_UNKNOWN
## The last battery saver a good read gave, returned when a read fails.
var _power_saver: Variant = null
var _refresh_rates := PackedFloat32Array()


func _init(
	root: String = POWER_SUPPLY_ROOT,
	read_refresh_rate: Callable = Callable(),
	profile_dir: String = PLATFORM_PROFILE_DIR,
) -> void:
	_root = root
	_profile_dir = profile_dir
	_read_refresh_rate = (
		read_refresh_rate if read_refresh_rate.is_valid() else _screen_refresh_rate
	)


func get_backend_name() -> String:
	return "linux"


func get_power_source() -> int:
	var supplies: Variant = _read_supplies(_root)
	if supplies is Dictionary and not read_failed(supplies):
		_power_source = power_source_from_supplies(supplies)
	return _power_source


func is_power_saver_enabled() -> Variant:
	var profile: Variant = _read_file(_profile_dir.path_join("platform_profile"))
	if profile == null:
		return _power_saver
	# Only quiet needs the list to tell whether it means Power Saver.
	var choices: Variant = ""
	if profile == "quiet":
		choices = _read_file(
			_profile_dir.path_join("platform_profile_choices"), _CHOICES_MAX_BYTES, true
		)
	if choices != null:
		_power_saver = power_saver_from_profile(profile, choices)
	return _power_saver


## Battery saver for a [code]platform_profile[/code] value and the
## space-separated [code]platform_profile_choices[/code]: [code]true[/code],
## [code]false[/code], or [code]null[/code] when the profile says neither. An
## empty profile (no such file) is [code]null[/code].
static func power_saver_from_profile(profile: String, choices: String) -> Variant:
	var current := profile.strip_edges()
	if current == "low-power":
		return true
	if current == "quiet":
		# power-profiles-daemon and tuned fall back to quiet for Power Saver
		# only when the firmware offers no low-power profile.
		var normalized := choices.replace("\t", " ").replace("\r", " ").replace("\n", " ")
		var available := normalized.split(" ", false)
		# Missing or empty choices cannot show that low-power is unavailable.
		if available.is_empty() or "low-power" in available:
			return null
		return true
	if _SAVER_OFF_PROFILES.has(current):
		return false
	return null


func get_refresh_rates() -> PackedFloat32Array:
	var rates := PackedFloat32Array()
	var rate: Variant = _read_refresh_rate.call()
	if (rate is float or rate is int) and merge_refresh_rate(rates, float(rate)):
		_refresh_rates = rates
	return _refresh_rates.duplicate()


## The [enum DevicePower.PowerSource] value for supplies already read.
## Each value is a Dictionary with string fields [code]type[/code],
## [code]status[/code], [code]online[/code], [code]present[/code] and
## [code]scope[/code], as the sysfs files read after stripping, and
## [code]subsystem[/code], the bus of the parent device. A missing file is an
## empty string. A file that exists but could not be read is also an empty
## string, and marks the supply with [code]unreadable[/code] set to
## [code]true[/code] (see [method read_failed]). A [code]present[/code] of
## [code]0[/code] drops that supply,
## and so does a peripheral (see [method is_peripheral]). Keys are the
## supply names.
static func power_source_from_supplies(supplies: Dictionary) -> int:
	var adapter_online := false
	var adapter_offline := false
	var adapter_unknown := false
	var battery_present := false
	var battery_charging := false
	var battery_known := false
	for key in supplies:
		var raw: Variant = supplies[key]
		if not raw is Dictionary:
			continue
		var supply: Dictionary = raw
		var supply_name: String = key if key is String else ""
		if is_peripheral(supply_name, supply) or _field(supply, "present") == "0":
			continue
		var type := _field(supply, "type")
		var status := _field(supply, "status")
		if _ADAPTER_TYPES.has(type):
			var state := _online_state(_field(supply, "online"))
			# The kernel counts both 1 (fixed) and 2 (programmable USB PD)
			# as online, and treats any positive value as supplying power.
			adapter_online = adapter_online or state > 0
			adapter_offline = adapter_offline or state == 0
			adapter_unknown = adapter_unknown or state < 0
		elif _BATTERY_TYPES.has(type):
			battery_present = true
			if status == "Charging":
				battery_charging = true
			elif status == "Discharging" or status == "Not charging" or status == "Full":
				battery_known = true
	# Plugged in, or the pack itself says it is taking charge.
	if adapter_online or battery_charging:
		return _SOURCE_EXTERNAL
	# If the pack's status is unknown, infer battery power only when at
	# least one adapter exists and every adapter explicitly reports offline.
	if battery_present and (battery_known or (adapter_offline and not adapter_unknown)):
		return _SOURCE_BATTERY
	return _SOURCE_UNKNOWN


## Whether [param supplies], as [method power_source_from_supplies] takes
## them, came from a failed read: a supply that counts (not a peripheral, not
## [code]present[/code] [code]0[/code]) has a file that exists but could not
## be read. The answer would be built on a hole, so the caller keeps its last
## one instead.
static func read_failed(supplies: Dictionary) -> bool:
	for key in supplies:
		var raw: Variant = supplies[key]
		if not raw is Dictionary:
			continue
		var supply: Dictionary = raw
		var unreadable: Variant = supply.get("unreadable", false)
		if not (unreadable is bool and unreadable):
			continue
		var supply_name: String = key if key is String else ""
		if not is_peripheral(supply_name, supply) and _field(supply, "present") != "0":
			return true
	return false


## Whether a supply powers a peripheral (a mouse, a headset, a controller)
## rather than the computer. [code]scope[/code] decides when it is
## [code]Device[/code] or [code]System[/code]. Without it, or with
## [code]Unknown[/code], a parent device on a peripheral bus or a HID battery
## driver's name marks a peripheral, and anything else is the machine's.
static func is_peripheral(supply_name: String, supply: Dictionary) -> bool:
	var scope := _field(supply, "scope")
	if scope == "Device":
		return true
	if scope == "System":
		return false
	if _PERIPHERAL_BUSES.has(_field(supply, "subsystem")):
		return true
	for prefix: String in _PERIPHERAL_NAME_PREFIXES:
		if supply_name.begins_with(prefix):
			return true
	return false


## Every supply under [param root], or [code]null[/code] when [param root]
## cannot be opened or listed for a reason other than being absent (such as an
## unreadable directory or an unsearchable parent). A missing [param root] is
## no supplies.
static func _read_supplies(root: String) -> Variant:
	# open() on a missing directory returns null and does not log. The
	# static get_directories_at() logs an error, which a release build would
	# surface on a machine with no power_supply class.
	var dir := DirAccess.open(root)
	if dir == null:
		return null if _root_open_failed(root) else {}
	# open() only checks searchability, so an execute-only directory opens
	# and get_directories() then returns empty. Confirm listing succeeds.
	if dir.list_dir_begin() != OK:
		return null
	dir.list_dir_end()
	var supplies := {}
	for name in dir.get_directories():
		if name.begins_with("."):
			continue
		var base := root.path_join(name)
		var supply := {"subsystem": _read_subsystem(base)}
		for field: String in ["type", "status", "online", "present", "scope"]:
			var value: Variant = _read_file(base.path_join(field))
			if value == null:
				supply["unreadable"] = true
			supply[field] = value if value is String else ""
		supplies[name] = supply
	# Symlinks whose target cannot be stat'd (such as a blocked /sys/devices
	# parent) land in get_files() instead of get_directories().
	for name in dir.get_files():
		if name.begins_with(".") or not dir.is_link(name):
			continue
		if _symlink_target_blocked(root.path_join(name)):
			supplies[name] = {"unreadable": true}
	return supplies


## Whether a symlink entry in [code]power_supply[/code] failed to resolve for
## a reason other than being absent or pointing at a regular file.
static func _symlink_target_blocked(path: String) -> bool:
	if FileAccess.file_exists(path):
		return false
	var probe := FileAccess.open(path, FileAccess.READ)
	if probe != null:
		probe.close()
		return false
	return FileAccess.get_open_error() != ERR_FILE_NOT_FOUND


## Whether [param root] failed to open for a reason other than being absent
## (an unreadable directory, a non-directory, or an unsearchable parent).
static func _root_open_failed(root: String) -> bool:
	if DirAccess.dir_exists_absolute(root):
		return true
	var probe := FileAccess.open(root, FileAccess.READ)
	if probe != null:
		probe.close()
		return true
	return FileAccess.get_open_error() != ERR_FILE_NOT_FOUND


## The bus of a supply's parent device: the last part of the
## [code]device/subsystem[/code] link ([code]../../bus/hid[/code] is
## [code]hid[/code]). Empty when there is no parent or the link is unreadable.
static func _read_subsystem(base: String) -> String:
	var device := DirAccess.open(base.path_join("device"))
	if device == null or not device.is_link("subsystem"):
		return ""
	return device.read_link("subsystem").get_file()


## One sysfs file. [code]get_file_as_string[/code] trusts the reported length,
## and these files report 0, so that call returns empty. Read until EOF,
## bounded so a wedged file cannot spin.
static func _read_value(path: String) -> String:
	var value: Variant = _read_file(path)
	return value if value is String else ""


## [method _read_value], but [code]null[/code] on a failed read. When
## [param require_complete] is set, a file that exceeds the byte limit also
## counts as a failed read. A missing file is an empty string: no such field.
static func _read_file(
	path: String, max_bytes: int = _VALUE_MAX_BYTES, require_complete: bool = false
) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "" if FileAccess.get_open_error() == ERR_FILE_NOT_FOUND else null
	var bytes := PackedByteArray()
	# A list needs one extra byte to distinguish truncation from exact fit.
	for index in range(max_bytes + int(require_complete)):
		var next := file.get_8()
		if file.eof_reached():
			break
		if file.get_error() != OK or index == max_bytes:
			file.close()
			return null
		bytes.append(next)
	# Every value compared against is ASCII. get_string_from_utf8() prints an
	# error for a byte that is not UTF-8, which a garbled file would repeat on
	# every poll; get_string_from_ascii() reads it silently, and it matches
	# nothing.
	var text := bytes.get_string_from_ascii().strip_edges()
	file.close()
	return text


static func _online_state(online: String) -> int:
	if not online.is_valid_int():
		return -1
	var body := online
	var negative := body.begins_with("-")
	if negative or body.begins_with("+"):
		body = body.substr(1)
	var trimmed := body.lstrip("0")
	if trimmed.is_empty():
		return 0
	# Reject oversized integers before to_int(), which logs an error and clamps
	# to INT64_MAX (making a garbled value look online).
	if (
		negative
		or trimmed.length() > 19
		or (trimmed.length() == 19 and trimmed > "9223372036854775807")
	):
		return -1
	return trimmed.to_int()


static func _field(supply: Dictionary, key: String) -> String:
	var value: Variant = supply.get(key, "")
	if value == null or not (value is String):
		return ""
	return value.strip_edges()


static func _screen_refresh_rate() -> float:
	return DisplayServer.screen_get_refresh_rate()
