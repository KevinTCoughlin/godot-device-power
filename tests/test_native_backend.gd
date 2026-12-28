# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
extends DevicePowerTestCase

## The GDExtension backend, driven by a fake native object. The real library
## is optional; when it is loaded on Linux it reports unsupported and
## [method DevicePowerNativeBackend.from_runtime] stays null.

const Backend := preload("res://addons/device_power/backends/native_backend.gd")
const Fake := preload("res://tests/fake_native.gd")
const Facade := DevicePowerTestCase.FACADE_SCRIPT


func test_a_missing_extension_stays_on_the_null_backend() -> void:
	var runtime: DevicePowerNativeBackend = Backend.from_runtime()
	if runtime != null:
		# A supported binary is loaded (the macOS CI job): there is no missing
		# extension to test here. Only Windows, macOS and iOS builds may be one.
		assert_true(
			OS.get_name() in ["Windows", "macOS", "iOS"],
			"only a Windows, macOS or iOS binary may claim support, not %s" % OS.get_name()
		)
		runtime.release()
		return
	for os_name: String in ["Windows", "macOS", "iOS"]:
		var backend: DevicePowerBackend = Facade.select_backend(
			os_name, func(_name: String) -> Object: return null
		)
		assert_eq(backend.get_backend_name(), "null", os_name)


func test_an_unsupported_native_is_declined() -> void:
	var fake: RefCounted = Fake.new()
	fake.supported = false
	assert_eq(_from(fake), null, "is_supported false")


func test_saver_on_a_charger_caps_like_battery() -> void:
	var fake: RefCounted = Fake.new()
	fake.power_source = 1
	fake.power_saver = true
	var backend := Backend.new(fake, func() -> float: return 120.0)
	assert_eq(backend.get_power_source(), Facade.PowerSource.EXTERNAL, "plugged in")
	assert_eq(backend.is_power_saver_enabled(), true, "saver")
	assert_eq(backend.get_refresh_rates(), PackedFloat32Array([120.0]), "current rate")
	var facade := make_facade()
	facade.set_backend(backend)
	assert_eq(facade.recommended_fps_cap(120.0), 60, "saver beats the charger")
	assert_eq(facade.get_thermal_status(), Facade.ThermalStatus.UNKNOWN, "no thermal guess")
	facade.free()


func test_apple_thermal_status_caps_like_android() -> void:
	# The extension reports Apple's thermal state already in ThermalStatus
	# terms: serious is Severe, critical is Critical.
	var fake: RefCounted = Fake.new()
	fake.power_source = 1
	fake.power_saver = false
	fake.thermal_status = Facade.ThermalStatus.NONE
	var backend := Backend.new(fake, func() -> float: return 120.0)
	var facade := make_facade()
	facade.set_backend(backend)
	assert_eq(facade.get_thermal_status(), Facade.ThermalStatus.NONE, "nominal")
	assert_eq(facade.recommended_fps_cap(120.0), 0, "a cool charger is uncapped")
	fake.thermal_status = Facade.ThermalStatus.LIGHT
	facade.refresh()
	assert_eq(facade.get_thermal_status(), Facade.ThermalStatus.LIGHT, "fair")
	assert_eq(facade.recommended_fps_cap(120.0), 0, "fair is not capped")
	fake.thermal_status = Facade.ThermalStatus.SEVERE
	facade.refresh()
	assert_eq(facade.get_thermal_back_off(), Facade.ThermalBackOff.SEVERE, "serious")
	assert_eq(facade.recommended_fps_cap(120.0), 30, "serious caps to battery_mode_fps")
	fake.thermal_status = Facade.ThermalStatus.CRITICAL
	facade.refresh()
	assert_eq(facade.get_thermal_status(), Facade.ThermalStatus.CRITICAL, "critical")
	assert_eq(facade.recommended_fps_cap(120.0), 30, "critical caps to battery_mode_fps")
	facade.free()


func test_a_read_without_thermal_is_unknown() -> void:
	# Windows reports no thermal state, and a library built before the
	# extension read it has no "thermal" entry at all.
	var fake: RefCounted = Fake.new()
	fake.power_source = 0
	fake.power_saver = false
	var backend := Backend.new(fake, func() -> float: return 60.0)
	assert_eq(backend.get_thermal_status(), -1, "no entry")
	fake.thermal_status = -1
	assert_eq(backend.get_thermal_status(), -1, "a reported unknown")
	for bad: Variant in [7, -2, 3.0, "3", true]:
		fake.thermal_status = Facade.ThermalStatus.SEVERE
		backend.get_thermal_status()
		fake.thermal_status = bad
		assert_eq(backend.get_thermal_status(), -1, "%s is not a ThermalStatus" % [bad])


func test_a_failed_read_keeps_the_last_thermal_status() -> void:
	var fake: RefCounted = Fake.new()
	fake.power_source = 1
	fake.power_saver = false
	fake.thermal_status = Facade.ThermalStatus.SEVERE
	var backend := Backend.new(fake, func() -> float: return 120.0)
	var facade := make_facade()
	facade.set_backend(backend)
	assert_eq(facade.recommended_fps_cap(120.0), 30, "serious caps")
	fake.read_ok = false
	facade.refresh()
	assert_eq(facade.get_thermal_status(), Facade.ThermalStatus.SEVERE, "a failed read keeps it")
	assert_eq(facade.recommended_fps_cap(120.0), 30, "the heat cap holds")
	facade.free()
	assert_eq(backend.get_thermal_status(), -1, "unknown once the extension object is dropped")
	backend.release()


func test_bad_native_values_are_unknown() -> void:
	var fake: RefCounted = Fake.new()
	fake.power_source = 9
	fake.power_saver = 1
	var backend := Backend.new(fake, func() -> Variant: return "120")
	assert_eq(backend.get_power_source(), -1, "out of range")
	assert_null(backend.is_power_saver_enabled(), "an int is not the bool the extension returns")
	assert_eq(backend.get_refresh_rates(), PackedFloat32Array(), "a string rate is dropped")
	fake.power_saver = null
	assert_null(backend.is_power_saver_enabled(), "null stays unknown")


func test_a_failed_display_read_does_not_change_the_facade_cap() -> void:
	var current := [90.0]
	var fake: RefCounted = Fake.new()
	fake.power_source = Facade.PowerSource.BATTERY
	var facade := make_facade()
	facade.set_backend(Backend.new(fake, func() -> float: return current[0]))
	assert_eq(facade.recommended_fps_cap(-1.0), 90, "paced to 90 Hz")
	var before := changes
	current[0] = -1.0
	facade.refresh()
	assert_eq(facade.recommended_fps_cap(-1.0), 90, "no cap change on a failed read")
	assert_eq(changes, before, "a failed read does not emit")
	current[0] = 60.0
	facade.refresh()
	assert_eq(facade.recommended_fps_cap(-1.0), 60, "paced to the new rate")
	assert_eq(changes, before + 1, "a new rate emits")
	facade.free()


func test_a_failed_read_keeps_the_last_good_value() -> void:
	var fake: RefCounted = Fake.new()
	fake.power_source = 0
	fake.power_saver = true
	var backend := Backend.new(fake, func() -> float: return 60.0)
	assert_eq(backend.get_power_source(), 0, "battery")
	assert_eq(backend.is_power_saver_enabled(), true, "saver on")
	fake.read_ok = false
	assert_eq(backend.get_power_source(), 0, "a failed read keeps battery")
	assert_eq(backend.is_power_saver_enabled(), true, "a failed read keeps the saver")
	for broken: Variant in [null, "valid", {}, {"valid": 1, "source": 1, "saver": false}]:
		fake.status_override = broken
		assert_eq(backend.get_power_source(), 0, "%s is a failed read" % [broken])
		assert_eq(backend.is_power_saver_enabled(), true, "%s keeps the saver" % [broken])
	fake.status_override = null
	fake.read_ok = true
	fake.power_source = 1
	fake.power_saver = false
	assert_eq(backend.get_power_source(), 1, "a good read replaces it")
	assert_eq(backend.is_power_saver_enabled(), false, "saver off")


func test_a_failed_first_read_is_unknown() -> void:
	var fake: RefCounted = Fake.new()
	fake.power_source = 0
	fake.power_saver = true
	fake.read_ok = false
	var backend := Backend.new(fake, func() -> float: return 60.0)
	assert_eq(backend.get_power_source(), -1, "nothing to keep")
	assert_null(backend.is_power_saver_enabled(), "nothing to keep")


func test_a_good_read_of_unknown_replaces_the_last_value() -> void:
	# A valid read can still say unknown: Windows reports an AC line of 255
	# on a machine with a battery. That is the platform's answer, not a
	# failure, so it is not hidden behind the last value.
	var fake: RefCounted = Fake.new()
	fake.power_source = 0
	fake.power_saver = true
	var backend := Backend.new(fake, func() -> float: return 60.0)
	assert_eq(backend.get_power_source(), 0, "battery")
	fake.power_source = -1
	fake.power_saver = null
	assert_eq(backend.get_power_source(), -1, "a reported unknown is a reading")
	assert_null(backend.is_power_saver_enabled(), "a reported unknown saver is a reading")
	fake.power_source = 0
	backend.get_power_source()
	fake.power_source = 9
	assert_eq(backend.get_power_source(), -1, "an out-of-range value is a reading")


func test_the_facade_keeps_a_cap_through_a_failed_poll() -> void:
	var fake: RefCounted = Fake.new()
	fake.power_source = 1
	fake.power_saver = true
	var facade := make_facade()
	facade.set_backend(Backend.new(fake, func() -> float: return 120.0))
	assert_eq(facade.recommended_fps_cap(120.0), 60, "saver caps")
	var changes := [0]
	facade.changed.connect(func() -> void: changes[0] += 1)
	fake.read_ok = false
	facade.refresh()
	assert_eq(facade.get_power_source(), Facade.PowerSource.EXTERNAL, "still plugged in")
	assert_eq(facade.is_power_saver_enabled(), true, "still saving")
	assert_eq(facade.recommended_fps_cap(120.0), 60, "the cap holds")
	assert_eq(changes[0], 0, "a failed read is not a change")
	facade.free()


func test_freeing_the_facade_releases_the_native_object() -> void:
	var fake: RefCounted = Fake.new()
	fake.power_source = 0
	fake.power_saver = true
	var backend := Backend.new(fake, func() -> float: return 60.0)
	var facade := make_facade()
	facade.set_backend(backend)
	assert_eq(backend.get_power_source(), 0, "battery before shutdown")
	facade.free()
	assert_eq(backend.get_power_source(), -1, "the extension object was dropped")
	assert_null(backend.is_power_saver_enabled(), "saver is unknown after release")
	backend.release()


func test_reassigning_the_active_native_backend_keeps_it_live() -> void:
	var fake: RefCounted = Fake.new()
	fake.power_source = 0
	fake.power_saver = true
	var backend := Backend.new(fake, func() -> float: return 60.0)
	var facade := make_facade()
	facade.set_backend(backend)
	facade.set_backend(backend)
	assert_eq(
		facade.get_power_source(),
		Facade.PowerSource.BATTERY,
		"re-setting the active backend must not drop the native object"
	)
	assert_eq(facade.is_power_saver_enabled(), true)
	facade.free()


func test_backend_name_follows_the_os() -> void:
	var backend := Backend.new(Fake.new(), func() -> float: return -1.0)
	var expected := "native"
	match OS.get_name():
		"Windows":
			expected = "windows"
		"macOS":
			expected = "macos"
		"iOS":
			expected = "ios"
	assert_eq(backend.get_backend_name(), expected, OS.get_name())


func _from(fake: Object) -> DevicePowerNativeBackend:
	var supported: Variant = fake.call(&"is_supported")
	if not (supported is bool) or not supported:
		return null
	return Backend.new(fake)
