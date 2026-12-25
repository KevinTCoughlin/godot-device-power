# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
extends SceneTree

## Headless editor check for GDExtension early-init on reload.
##
## Godot 4.9 includes godotengine/godot#125122, which stops skipping early
## initialization levels when a library is loaded after the engine has already
## passed them. Without that fix, a hot-reloaded extension never releases its
## bindings on engine singletons and the editor can crash at quit
## (godotengine/godot-cpp#2084).
##
## Run after scripts/build_native.sh, with reloadable = true in the installed
## .gdextension:
## [codeblock]
## godot --headless --editor --path . --quit-after 180 --script res://tests/reload_native.gd
## [/codeblock]

const EXTENSION_PATH := "res://addons/device_power/bin/native/device_power_native.gdextension"
const WAIT_FRAMES := 600

var _frames: int = 0
var _phase: int = 0
var _native: Object = null


func _initialize() -> void:
	if not Engine.is_editor_hint():
		_fail("this check must run in the editor (--editor)")


func _process(_delta: float) -> bool:
	_frames += 1
	match _phase:
		0:
			return _wait_for_extension()
		1:
			return _reload_extension()
		2:
			return _after_reload()
		_:
			# Stay alive until --quit-after ends the editor.
			return false


func _wait_for_extension() -> bool:
	if ClassDB.class_exists(&"DevicePowerNative"):
		if not _touch_extension("before reload"):
			return true
		_phase = 1
		return false
	if _frames >= WAIT_FRAMES:
		_fail("DevicePowerNative did not load in the editor")
		return true
	return false


func _reload_extension() -> bool:
	# Drop the instance first so the reload is not holding a live object from
	# the image that is about to be replaced.
	_native = null
	if not GDExtensionManager.is_extension_loaded(EXTENSION_PATH):
		_fail("the GDExtension was not loaded before reload")
		return true
	var status: int = GDExtensionManager.reload_extension(EXTENSION_PATH)
	if status != GDExtensionManager.LOAD_STATUS_OK:
		_fail("reload_extension failed with status %s" % status)
		return true
	print("reload check: reloaded %s" % EXTENSION_PATH)
	_frames = 0
	_phase = 2
	return false


func _after_reload() -> bool:
	if ClassDB.class_exists(&"DevicePowerNative"):
		if not _touch_extension("after reload"):
			return true
		print("reload check: editor open, reload and quit without a crash")
		# Leave shutdown to --quit-after so the editor can tear down cleanly.
		_phase = 3
		return false
	if _frames >= WAIT_FRAMES:
		_fail("DevicePowerNative did not come back after reload")
		return true
	return false


## Instantiates the extension and reads through it so the reloaded image
## touches ClassDB, matching the hot-reload path in godot-cpp#2084.
func _touch_extension(when: String) -> bool:
	var native: Variant = ClassDB.instantiate(&"DevicePowerNative")
	if not native is Object or native == null:
		_fail("DevicePowerNative did not instantiate %s" % when)
		return false
	_native = native
	var supported: Variant = _native.call(&"is_supported")
	if not supported is bool:
		_fail("is_supported did not return a bool %s" % when)
		return false
	var status: Variant = _native.call(&"read_power_status")
	if not status is Dictionary:
		_fail("read_power_status did not return a Dictionary %s" % when)
		return false
	print("reload check: touched DevicePowerNative %s (supported=%s)" % [when, supported])
	return true


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
