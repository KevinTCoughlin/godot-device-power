# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
extends SceneTree

## Run after scripts/build_native.sh. Not part of the default suite: without
## the installed library this fails on purpose.
##
## On Linux the library must load and refuse to report a power source. On
## Windows and macOS it must load, report itself supported, make a successful
## read, and be the backend the facade selects. Set DEVICE_POWER_EXPECT_SOURCE to the
## [enum DevicePower.PowerSource] value the machine should report (a CI runner
## has no battery, so 1, external) to check the value as well as its range.

const Facade := preload("res://addons/device_power/device_power.gd")


func _initialize() -> void:
	if not ClassDB.class_exists(&"DevicePowerNative"):
		_fail("DevicePowerNative did not load")
		return
	var native: Variant = ClassDB.instantiate(&"DevicePowerNative")
	if not native is Object or native == null:
		_fail("DevicePowerNative did not instantiate")
		return
	match OS.get_name():
		"Windows", "macOS":
			_check_supported(native)
		_:
			_check_unsupported(native)


func _check_unsupported(native: Object) -> void:
	if native.call(&"is_supported") != false:
		_fail("this binary reported power support; the Linux build must not")
		return
	if native.call(&"get_power_source") != -1:
		_fail("an unsupported read returned a power source")
		return
	if native.call(&"is_power_saver_enabled") != null:
		_fail("an unsupported read returned a battery saver")
		return
	# A failed read: valid false, nothing known. The addon keeps its last
	# good value on exactly this answer.
	var status: Variant = native.call(&"read_power_status")
	if status != {"valid": false, "source": -1, "saver": null, "thermal": -1}:
		_fail("an unsupported read was not a failed one: %s" % [status])
		return
	print("native smoke: loaded, unsupported on this OS")
	quit(0)


func _check_supported(native: Object) -> void:
	var problem := _supported_problem(native)
	if not problem.is_empty():
		_fail(problem)
		return
	print("native smoke: loaded and supported on %s" % OS.get_name())
	quit(0)


## Empty when the supported build read the platform properly, otherwise what
## went wrong first.
func _supported_problem(native: Object) -> String:
	if native.call(&"is_supported") != true:
		return "the %s build did not report power support" % OS.get_name()
	var status: Variant = native.call(&"read_power_status")
	print("native smoke: read_power_status() = %s" % [status])
	var problem := ""
	if not status is Dictionary or status.get("valid") != true:
		problem = "the platform read failed: %s" % [status]
	else:
		problem = _reading_problem(status)
	if problem.is_empty():
		var backend := Facade.select_backend(OS.get_name(), Callable())
		if not backend is DevicePowerNativeBackend:
			problem = "the facade did not select the native backend: %s" % [backend]
		elif backend.get_power_source() != status.get("source"):
			problem = "the backend disagrees with the extension: %s" % [backend.get_power_source()]
		elif backend.get_thermal_status() != status.get("thermal"):
			problem = "the backend's thermal status disagrees: %s" % [backend.get_thermal_status()]
		backend.release()
	return problem


## Empty when a successful read's values are in range and match
## DEVICE_POWER_EXPECT_SOURCE, if set.
func _reading_problem(status: Dictionary) -> String:
	var source: Variant = status.get("source")
	var expected := OS.get_environment("DEVICE_POWER_EXPECT_SOURCE")
	if not source is int or source < -1 or source > 1:
		return "the power source is out of range: %s" % [source]
	if not status.get("saver") is bool:
		return "a successful read did not report the battery saver: %s" % [status]
	if not expected.is_empty() and source != int(expected):
		return "expected power source %s, got %s" % [expected, source]
	return _thermal_problem(status.get("thermal"))


## Empty when [param thermal] is what this OS should report: a
## [enum DevicePower.ThermalStatus] from Apple's thermal state on macOS, and
## unknown on Windows. Set DEVICE_POWER_EXPECT_THERMAL to check the exact
## value (an idle CI runner is nominal, 0).
func _thermal_problem(thermal: Variant) -> String:
	var expected := OS.get_environment("DEVICE_POWER_EXPECT_THERMAL")
	if not thermal is int:
		return "the read did not report a thermal status: %s" % [thermal]
	if OS.get_name() == "Windows" and thermal != -1:
		return "Windows reported a thermal status: %s" % [thermal]
	if OS.get_name() == "macOS" and thermal not in [0, 1, 3, 4]:
		return "the thermal status is not one Apple's states map to: %s" % [thermal]
	if not expected.is_empty() and thermal != int(expected):
		return "expected thermal status %s, got %s" % [expected, thermal]
	return ""


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
