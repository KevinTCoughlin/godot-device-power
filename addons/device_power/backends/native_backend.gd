# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
class_name DevicePowerNativeBackend
extends DevicePowerBackend

## Power source and battery saver from the [code]DevicePowerNative[/code]
## GDExtension, on Windows, macOS and iOS, and thermal status on macOS and
## iOS.
##
## The extension is optional. If it is missing, built for another platform,
## or [method is_supported] is false, [method from_runtime] returns null and
## the facade keeps the null backend.
##
## [b]A failed read keeps the last answer.[/b] Each read is the extension's
## [code]read_power_status()[/code], whose [code]valid[/code] is
## [code]false[/code] when the platform call failed (a failed
## [code]GetSystemPowerStatus[/code] on Windows, a power-source snapshot
## IOKit could not take on macOS, or an iOS read made off the main thread).
## The power source, battery saver and thermal status then stay what the
## last good read said, or unknown if there has been none. A good read that
## reports unknown, such as an AC line of 255 on a machine with a battery, is
## the platform's answer and replaces it, and so does a value out of range.
##
## [b]Thermal status[/b] is Apple's [code]NSProcessInfo.thermalState[/code]
## in [enum DevicePower.ThermalStatus] terms: nominal is None, fair is Light
## (not capped), serious is Severe and critical is Critical. Windows reports
## none, so it stays unknown there, and so does a library built before the
## extension read it.
##
## Refresh rate is the current one from [DisplayServer], the same limit as
## Linux: other modes are invisible, and this addon cannot switch them. A
## failed display read keeps the last known rate. The frame-rate vote is not made.

var _native: Object
var _read_refresh_rate: Callable
## The last good read of each value, returned when a read fails.
var _power_source: int = -1
var _power_saver: Variant = null
var _thermal_status: int = -1
var _refresh_rates := PackedFloat32Array()


func _init(native: Object, read_refresh_rate: Callable = Callable()) -> void:
	_native = native
	_read_refresh_rate = read_refresh_rate if read_refresh_rate.is_valid() else _screen_refresh_rate


## Drops the extension object. [DevicePower] calls this before it frees the
## backend, on shutdown and when a backend is replaced.
func release() -> void:
	_native = null


func get_backend_name() -> String:
	match OS.get_name():
		"Windows":
			return "windows"
		"macOS":
			return "macos"
		"iOS":
			return "ios"
		_:
			return "native"


## The extension's backend when it is loaded, has
## [code]read_power_status()[/code], and reports that this binary can read the
## platform, otherwise null.
static func from_runtime() -> DevicePowerNativeBackend:
	if not ClassDB.class_exists(&"DevicePowerNative"):
		return null
	var native: Variant = ClassDB.instantiate(&"DevicePowerNative")
	if not native is Object or native == null:
		return null
	if not native.has_method(&"read_power_status"):
		return null
	var supported: Variant = native.call(&"is_supported")
	if not (supported is bool) or not supported:
		return null
	return DevicePowerNativeBackend.new(native)


func get_power_source() -> int:
	if not is_instance_valid(_native):
		return -1
	var status: Variant = _read_status()
	if status is Dictionary:
		_power_source = _source_from(status.get("source"))
	return _power_source


func is_power_saver_enabled() -> Variant:
	if not is_instance_valid(_native):
		return null
	var status: Variant = _read_status()
	if status is Dictionary:
		_power_saver = _saver_from(status.get("saver"))
	return _power_saver


func get_thermal_status() -> int:
	if not is_instance_valid(_native):
		return -1
	var status: Variant = _read_status()
	if status is Dictionary:
		_thermal_status = _thermal_from(status.get("thermal"))
	return _thermal_status


func get_refresh_rates() -> PackedFloat32Array:
	var rates := PackedFloat32Array()
	var rate: Variant = _read_refresh_rate.call()
	if (rate is float or rate is int) and merge_refresh_rate(rates, float(rate)):
		_refresh_rates = rates
	return _refresh_rates.duplicate()


static func _screen_refresh_rate() -> float:
	return DisplayServer.screen_get_refresh_rate()


## One [code]read_power_status()[/code], or [code]null[/code] when the read
## failed: [code]valid[/code] is not [code]true[/code], or the answer is not
## a [Dictionary] at all.
func _read_status() -> Variant:
	var status: Variant = _native.call(&"read_power_status")
	if not status is Dictionary:
		return null
	var valid: Variant = status.get("valid")
	if not (valid is bool and valid):
		return null
	return status


static func _source_from(source: Variant) -> int:
	if source is int and source >= -1 and source <= 1:
		return source
	return -1


static func _saver_from(saver: Variant) -> Variant:
	return saver if saver is bool else null


## A [enum DevicePower.ThermalStatus] value, or -1 when it is missing (a
## Windows read, or an older library) or out of range.
static func _thermal_from(thermal: Variant) -> int:
	if thermal is int and thermal >= -1 and thermal <= 6:
		return thermal
	return -1
