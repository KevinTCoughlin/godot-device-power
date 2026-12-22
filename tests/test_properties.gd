# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
extends DevicePowerTestCase

## Randomized property tests: hostile sysfs contents for the Linux backend,
## hostile values for the pacing policy, and random event sequences for the
## facade's state machine. Each uses a fixed seed, so a failure reproduces;
## the failure message names the seed and the step.

const Linux := preload("res://addons/device_power/backends/linux_backend.gd")
const Facade := DevicePowerTestCase.FACADE_SCRIPT

## Values no sysfs file should hold, plus a few it does.
const _HOSTILE_TEXT: Array[String] = [
	"",
	" ",
	"\n",
	"1",
	"0",
	"-1",
	"NaN",
	"nan",
	"inf",
	"-inf",
	"1e309",
	"99999999999999999999999",
	"0x1",
	"1\n\n",
	"\t1 ",
	"Charging",
	"Discharging",
	"Not charging",
	"Full",
	"Unknown",
	"Mains",
	"Battery",
	"USB_C",
	"System",
	"Device",
	"low-power",
	"quiet",
	"balanced",
	"low-power quiet balanced performance",
	"quiet balanced performance",
	"charging",
	"﻿Charging",
	"Chàrging",
	"\r\nFull\r\n",
]


func test_hostile_sysfs_contents_read_as_a_known_value() -> void:
	if OS.get_name() == "Windows":
		print("  skip: the sysfs fixtures need a POSIX filesystem")
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261215
	var base := "/tmp/device-power-sysfs-%d" % Time.get_ticks_usec()
	var root := base.path_join("ps")
	var acpi := base.path_join("acpi")
	var fields: Array[String] = ["type", "status", "online", "present", "scope"]
	for step in 150:
		var backend := Linux.new(root, func() -> float: return 60.0, acpi)
		for supply: String in ["BAT0", "AC", "hid-mouse-battery"]:
			for field in fields:
				var path := root.path_join(supply).path_join(field)
				if rng.randi_range(0, 4) == 0:
					DirAccess.remove_absolute(path)
				else:
					_write_bytes(path, _hostile_bytes(rng))
		for file_name: String in ["platform_profile", "platform_profile_choices"]:
			var profile_path := acpi.path_join(file_name)
			if rng.randi_range(0, 4) == 0:
				DirAccess.remove_absolute(profile_path)
			else:
				_write_bytes(profile_path, _hostile_bytes(rng))
		var source := backend.get_power_source()
		assert_true(source >= -1 and source <= 1, "step %d: power source %d" % [step, source])
		var saver: Variant = backend.is_power_saver_enabled()
		assert_true(saver == null or saver is bool, "step %d: saver %s" % [step, saver])
		# The same files read the same way twice: the parse has no hidden state.
		assert_eq(backend.get_power_source(), source, "step %d: reread" % step)
		if not failures.is_empty():
			break
	_delete_tree(base)


func test_a_huge_sysfs_file_is_read_bounded() -> void:
	if OS.get_name() == "Windows":
		print("  skip: the sysfs fixtures need a POSIX filesystem")
		return
	var base := "/tmp/device-power-sysfs-%d" % Time.get_ticks_usec()
	var path := base.path_join("BAT0").path_join("status")
	_write_bytes(path, ("Charging" + " ".repeat(1 << 20)).to_utf8_buffer())
	assert_eq(Linux._read_value(path), "Charging", "only the first bytes are read")
	_delete_tree(base)


func test_a_file_that_is_not_utf8_reads_without_logging() -> void:
	if OS.get_name() == "Windows":
		print("  skip: the sysfs fixtures need a POSIX filesystem")
		return
	var base := "/tmp/device-power-sysfs-%d" % Time.get_ticks_usec()
	var path := base.path_join("BAT0").path_join("status")
	_write_bytes(path, PackedByteArray([0x43, 0xFF, 0x68, 0xC3, 0x0A]))
	var printed := PrintedErrors.new()
	OS.add_logger(printed)
	var text := Linux._read_value(path)
	OS.remove_logger(printed)
	assert_eq(printed.lines, PackedStringArray(), "nothing printed for a garbled file")
	assert_false(text in ["Charging", "Discharging", "Full", "Not charging"], text)
	_delete_tree(base)


func test_power_source_from_random_supplies_is_in_range() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var keys: Array[String] = ["type", "status", "online", "present", "scope", "subsystem"]
	for step in 2000:
		var supplies := {}
		for index in rng.randi_range(0, 4):
			var supply := {}
			for key in keys:
				if rng.randi_range(0, 3) > 0:
					supply[key] = _random_value(rng)
			if rng.randi_range(0, 5) == 0:
				supply["unreadable"] = _random_value(rng)
			var supply_name: Variant = (
				_HOSTILE_TEXT[rng.randi_range(0, _HOSTILE_TEXT.size() - 1)]
				if rng.randi_range(0, 5) > 0
				else index
			)
			supplies[supply_name] = supply if rng.randi_range(0, 9) > 0 else _random_value(rng)
		var source := Linux.power_source_from_supplies(supplies)
		assert_true(source >= -1 and source <= 1, "step %d: %d from %s" % [step, source, supplies])
		var failed: Variant = Linux.read_failed(supplies)
		assert_true(failed is bool, "step %d: read_failed gave %s" % [step, failed])
		var saver: Variant = Linux.power_saver_from_profile(
			_HOSTILE_TEXT[rng.randi_range(0, _HOSTILE_TEXT.size() - 1)],
			_HOSTILE_TEXT[rng.randi_range(0, _HOSTILE_TEXT.size() - 1)]
		)
		assert_true(saver == null or saver is bool, "step %d: saver %s" % [step, saver])
		if not failures.is_empty():
			return


## Metamorphic properties of the supply decision, on realistic supplies: the
## answer does not depend on listing order or on whitespace around values;
## a peripheral or a supply that is not present never changes it; an online
## adapter (1, or 2 for a programmable USB PD source) always makes it
## external; an offline adapter never makes it external.
func test_supply_decision_metamorphic() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261216
	for step in 3000:
		var supplies := _random_system_supplies(rng)
		var where := "step %d: %s" % [step, supplies]
		var source := Linux.power_source_from_supplies(supplies)
		assert_false(Linux.read_failed(supplies), "%s: nothing unreadable" % where)
		var keys := supplies.keys()
		keys.reverse()
		var reordered := {}
		for key: String in keys:
			reordered[key] = supplies[key]
		assert_eq(Linux.power_source_from_supplies(reordered), source, "%s: order" % where)
		var padded := {}
		for key: String in supplies:
			var supply: Dictionary = supplies[key].duplicate()
			for field: String in supply:
				var pad: Array[String] = [" ", "\n", "\t", "  \n"]
				supply[field] = (
					pad[rng.randi_range(0, 3)] + supply[field] + pad[rng.randi_range(0, 3)]
				)
			padded[key] = supply
		assert_eq(Linux.power_source_from_supplies(padded), source, "%s: whitespace" % where)
		var with_peripheral := supplies.duplicate()
		var peripheral := _random_peripheral(rng)
		with_peripheral[peripheral[0]] = peripheral[1]
		assert_eq(
			Linux.power_source_from_supplies(with_peripheral),
			source,
			"%s: plus peripheral %s" % [where, peripheral]
		)
		var unreadable_peripheral: Dictionary = peripheral[1].duplicate()
		unreadable_peripheral["unreadable"] = true
		with_peripheral[peripheral[0]] = unreadable_peripheral
		assert_false(
			Linux.read_failed(with_peripheral), "%s: an unreadable peripheral counts" % where
		)
		var with_absent := supplies.duplicate()
		var absent := _random_supply(rng)
		absent["present"] = "0"
		absent["unreadable"] = rng.randi_range(0, 1) == 1
		with_absent["BATX"] = absent
		assert_eq(Linux.power_source_from_supplies(with_absent), source, "%s: plus absent" % where)
		assert_false(Linux.read_failed(with_absent), "%s: an absent supply counts" % where)
		var plugged := supplies.duplicate()
		plugged["ADP9"] = {
			"type": ["Mains", "USB", "USB_PD", "Wireless"][rng.randi_range(0, 3)],
			"online": ["1", "2"][rng.randi_range(0, 1)],
		}
		assert_eq(Linux.power_source_from_supplies(plugged), 1, "%s: plus online" % where)
		var unplugged := supplies.duplicate()
		unplugged["ADP9"] = {"type": "Mains", "online": "0"}
		var after := Linux.power_source_from_supplies(unplugged)
		if source == -1:
			assert_true(after == -1 or after == 0, "%s: plus offline gave %d" % [where, after])
		else:
			assert_eq(after, source, "%s: plus offline" % where)
		if not failures.is_empty():
			return


## The battery saver answer ignores whitespace around the profile, the
## spacing and order of the choices, and is true only for low-power, or quiet without
## low-power among the choices.
func test_platform_profile_metamorphic() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1216
	var profiles: Array[String] = [
		"low-power",
		"quiet",
		"cool",
		"balanced",
		"balanced-performance",
		"performance",
		"max-power",
		"custom",
		"",
	]
	for step in 1000:
		var choices: Array[String] = []
		for profile in profiles:
			if not profile.is_empty() and rng.randi_range(0, 1) == 1:
				choices.append(profile)
		var current := profiles[rng.randi_range(0, profiles.size() - 1)]
		var saver: Variant = Linux.power_saver_from_profile(current, " ".join(choices))
		var where := "step %d: %s of %s" % [step, current, choices]
		choices.shuffle()
		# The reader strips the file's ends; between names, any run of spaces.
		var shuffled := "  ".join(choices)
		assert_eq(
			Linux.power_saver_from_profile(" %s\n" % current, shuffled), saver, where + ": padded"
		)
		var expected: Variant = null
		if current == "low-power" or (current == "quiet" and not "low-power" in choices):
			expected = true
		elif current in ["balanced", "balanced-performance", "performance", "max-power"]:
			expected = false
		assert_eq(saver, expected, where)
		if not failures.is_empty():
			return


func test_pacing_never_breaks_its_promises() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var specials: Array[float] = [
		NAN,
		INF,
		-INF,
		0.0,
		-60.0,
		0.4,
		1.0,
		23.976,
		29.97,
		59.94,
		60.0,
		90.0,
		120.00001,
		144.0,
		165.0,
		240.0,
		360.0,
		1000.0,
		1.0e9,
		1.0e18,
		1.0e30,
		3.4e38,
	]
	for step in 3000:
		var rates := PackedFloat32Array()
		for i in rng.randi_range(0, 4):
			rates.append(
				(
					specials[rng.randi_range(0, specials.size() - 1)]
					if rng.randi_range(0, 2) == 0
					else rng.randf_range(1.0, 500.0)
				)
			)
		var cap := _random_cap(rng)
		var limit := _random_cap(rng)
		var paced := Facade.paced_fps_cap(cap, limit, rates)
		var what := "step %d: cap %d limit %d rates %s -> %d" % [step, cap, limit, rates, paced]
		# Heat wins: a thermal limit is never exceeded, and never lifts a cap.
		if limit > 0:
			assert_true(paced > 0 and paced <= limit, "heat wins; " + what)
		elif cap > 0:
			assert_true(paced >= cap, "a power cap only rounds up; " + what)
		else:
			assert_eq(paced, cap, "no cap stays no cap; " + what)
		var up := Facade.paced_cap(cap, rates)
		if cap > 0:
			assert_true(up >= cap, "paced_cap rounds up; " + what)
		var down := Facade.paced_cap_down(cap, rates)
		if cap > 0:
			assert_true(down >= 1 and down <= cap, "paced_cap_down rounds down; " + what)
		if not failures.is_empty():
			return


## Random event sequences against the facade. After each event, changed has
## fired at most once, and exactly when something a caller can read changed;
## the thermal back-off is never below what the current status asks for, and
## only ever falls after the status has stayed lower for the cooldown.
func test_the_state_machine_under_random_events() -> void:
	for seed_value in [1, 2, 3, 4, 5, 6, 7, 8]:
		_run_state_machine(seed_value)
		if not failures.is_empty():
			return


func _run_state_machine(seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	mock = DevicePowerMockBackend.new()
	power.free()
	power = make_facade()
	now = 0.0
	power.thermal_cooldown = [0.0, 5.0, 30.0][rng.randi_range(0, 2)]
	power.poll_interval = 2.0
	power.set_backend(mock)
	# Last time the status asked for at least the back-off in force.
	var hot_since := now
	for step in 400:
		var before := _observable()
		var back_off_before: int = power.get_thermal_back_off()
		var changes_before := changes
		var event := rng.randi_range(0, 9)
		match event:
			0:
				mock.power_source = [-2, -1, 0, 1, 2, 99][rng.randi_range(0, 5)]
			1:
				mock.power_saver = [null, true, false, 1, "true"][rng.randi_range(0, 4)]
			2, 3:
				mock.thermal_status = rng.randi_range(-2, 7)
			4:
				mock.game_mode = rng.randi_range(-1, 5)
			5:
				var rates := PackedFloat32Array()
				for i in rng.randi_range(0, 3):
					rates.append([60.0, 90.0, 120.0, 59.94, NAN, -1.0, 0.0][rng.randi_range(0, 6)])
				mock.refresh_rates = rates
			6:
				now += rng.randf_range(0.0, 40.0)
		# Then let the facade see it, one way or another.
		match rng.randi_range(0, 3):
			0:
				power.refresh()
			1:
				var delta := rng.randf_range(0.0, 3.0)
				now += delta
				power._process(delta)
			2:
				power.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
			3:
				mock.push = rng.randi_range(0, 1) == 1
				mock.push_change()
		var after := _observable()
		var fired := changes - changes_before
		var where := "seed %d step %d" % [seed_value, step]
		assert_true(fired <= 1, "%s: changed fired %d times" % [where, fired])
		assert_eq(
			fired == 1, before != after, "%s: fired %d, %s -> %s" % [where, fired, before, after]
		)
		var thermal: int = power.get_thermal_status()
		var wanted := Facade.thermal_back_off(thermal)
		var back_off: int = power.get_thermal_back_off()
		assert_true(
			back_off >= wanted, "%s: back-off %d under status %d" % [where, back_off, thermal]
		)
		if back_off < back_off_before:
			assert_true(
				now - hot_since >= power.thermal_cooldown,
				(
					"%s: back-off fell %d -> %d %.1f s after the last hot read (cooldown %.1f)"
					% [where, back_off_before, back_off, now - hot_since, power.thermal_cooldown]
				)
			)
		if wanted >= back_off:
			hot_since = now
		if not failures.is_empty():
			return


## Random caps, rates and ways of noticing them: whenever the platform takes
## every vote, the last vote is the game's cap paced up to the known rates, or
## the peak when uncapped or capped above it; never above a known peak, and
## never below a cap the panel can reach.
func test_the_vote_tracks_the_cap_and_never_passes_the_peak() -> void:
	for seed_value in [11, 12, 13, 14, 15, 16]:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		mock = DevicePowerMockBackend.new()
		power.free()
		power = make_facade()
		power.set_backend(mock)
		for step in 300:
			match rng.randi_range(0, 2):
				0:
					Engine.max_fps = [0, -1, 24, 30, 60, 90, 120, 144, 240, 1000, 5000][
						rng.randi_range(0, 10)
					]
				1:
					var rates := PackedFloat32Array()
					for i in rng.randi_range(0, 3):
						rates.append([60.0, 90.0, 120.0, 59.94, 144.0][rng.randi_range(0, 4)])
					mock.refresh_rates = rates
			match rng.randi_range(0, 3):
				0:
					power.refresh()
				1:
					power._process(rng.randf_range(0.0, 3.0))
				2:
					power.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
				3:
					mock.push_change()
			var where := "seed %d step %d" % [seed_value, step]
			var peak: float = power.get_peak_refresh_rate()
			var vote: float = mock.votes.back()
			var rates: PackedFloat32Array = power.get_refresh_rates()
			assert_eq(vote, Facade.frame_rate_vote(Engine.max_fps, peak, rates), where)
			if peak > 0.0:
				assert_true(vote <= peak, "%s: vote %.1f above peak %.1f" % [where, vote, peak])
				if Engine.max_fps > 0 and Engine.max_fps <= peak:
					assert_true(
						vote >= Engine.max_fps - 0.5,
						"%s: vote %.1f below cap %d" % [where, vote, Engine.max_fps]
					)
			if not failures.is_empty():
				return


func test_editing_returned_refresh_rates_does_not_change_the_facade() -> void:
	mock.refresh_rates = PackedFloat32Array([60.0, 120.0])
	power.refresh()
	var before := changes
	var rates: PackedFloat32Array = power.get_refresh_rates()
	rates[0] = 50.0
	assert_eq(power.get_refresh_rates(), mock.refresh_rates, "cached rates")
	Engine.max_fps = 45
	power._process(0.0)
	assert_eq(mock.votes.back(), 60.0, "voting still uses the backend's rates")
	power.refresh()
	assert_eq(changes, before, "polling an unchanged display does not emit a change")


func _observable() -> Array:
	return [
		power.get_power_source(),
		power.is_power_saver_enabled(),
		power.get_game_mode(),
		power.get_thermal_status(),
		power.get_thermal_back_off(),
		power.get_refresh_rates(),
		power.get_peak_refresh_rate(),
	]


## One to four supplies a machine (not a peripheral) could list, every field
## a string as the reader leaves it.
func _random_system_supplies(rng: RandomNumberGenerator) -> Dictionary:
	var supplies := {}
	var names: Array[String] = ["BAT0", "BAT1", "AC", "ACAD", "ucsi-source-psy-USBC000:001"]
	for index in rng.randi_range(0, 4):
		supplies[names[index]] = _random_supply(rng)
	return supplies


func _random_supply(rng: RandomNumberGenerator) -> Dictionary:
	return {
		"type":
		["Battery", "UPS", "Mains", "USB", "USB_PD", "Wireless", "Unknown", ""][rng.randi_range(
			0, 7
		)],
		"status":
		["Charging", "Discharging", "Not charging", "Full", "Unknown", ""][rng.randi_range(0, 5)],
		"online": ["0", "1", "2", ""][rng.randi_range(0, 3)],
		"present": ["1", ""][rng.randi_range(0, 1)],
		"scope": ["", "System", "Unknown"][rng.randi_range(0, 2)],
		"subsystem": ["", "acpi", "platform", "i2c"][rng.randi_range(0, 3)],
	}


## [name, supply] for a peripheral: scoped Device, or unscoped on a
## peripheral bus, or unscoped with a HID battery driver's name.
func _random_peripheral(rng: RandomNumberGenerator) -> Array:
	var supply := _random_supply(rng)
	match rng.randi_range(0, 2):
		0:
			supply["scope"] = "Device"
			return ["MOUSE", supply]
		1:
			supply["scope"] = ["", "Unknown"][rng.randi_range(0, 1)]
			supply["subsystem"] = ["hid", "bluetooth", "usb"][rng.randi_range(0, 2)]
			return ["PAD", supply]
	supply["scope"] = ""
	supply["subsystem"] = ""
	return ["hidpp_battery_%d" % rng.randi_range(0, 9), supply]


func _random_cap(rng: RandomNumberGenerator) -> int:
	match rng.randi_range(0, 5):
		0:
			return 0
		1:
			return -rng.randi_range(1, 100)
		2:
			return [1, 2, 24, 25, 30, 45, 59, 60, 61, 72, 90, 120, 144, 2147483647][rng.randi_range(
				0, 13
			)]
	return rng.randi_range(1, 300)


func _random_value(rng: RandomNumberGenerator) -> Variant:
	match rng.randi_range(0, 7):
		0:
			return null
		1:
			return rng.randi_range(-5, 5)
		2:
			return rng.randf_range(-2.0, 2.0)
		3:
			return true
		4:
			return []
	return _HOSTILE_TEXT[rng.randi_range(0, _HOSTILE_TEXT.size() - 1)]


func _hostile_bytes(rng: RandomNumberGenerator) -> PackedByteArray:
	match rng.randi_range(0, 4):
		0:
			var junk := PackedByteArray()
			for i in rng.randi_range(0, 300):
				junk.append(rng.randi_range(0, 255))
			return junk
		1:
			return " ".repeat(rng.randi_range(120, 140)).to_utf8_buffer() + "1".to_utf8_buffer()
		2:
			# A NUL inside a value (a GDScript literal can't hold one quietly).
			return "Charging".to_utf8_buffer() + PackedByteArray([0]) + "Full".to_utf8_buffer()
	return _HOSTILE_TEXT[rng.randi_range(0, _HOSTILE_TEXT.size() - 1)].to_utf8_buffer()


func _write_bytes(path: String, data: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		fail("could not write %s" % path)
		return
	file.store_buffer(data)
	file.close()


func _delete_tree(path: String) -> void:
	if not path.begins_with("/tmp/device-power-sysfs-"):
		fail("refusing to delete %s" % path)
		return
	OS.execute("/bin/rm", ["-rf", path])


## Counts what the engine prints as an error, including printerr-style
## messages, which the suite runner's own logger leaves alone.
class PrintedErrors:
	extends Logger

	var lines: PackedStringArray = []

	func _log_error(
		_function: String,
		_file: String,
		_line: int,
		code: String,
		rationale: String,
		_editor_notify: bool,
		_error_type: int,
		_script_backtraces: Array[ScriptBacktrace]
	) -> void:
		lines.append(rationale if not rationale.is_empty() else code)

	func _log_message(message: String, error: bool) -> void:
		if error:
			lines.append(message)
