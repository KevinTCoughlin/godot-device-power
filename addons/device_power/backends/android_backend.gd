# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
class_name DevicePowerAndroidBackend
extends DevicePowerBackend

## Reads Android's power state through [JavaClassWrapper], with no Java code
## of its own to build or ship.
##
## This is the fallback: [DevicePowerAndroidPluginBackend] is used instead
## whenever the [code]DevicePowerAndroid[/code] plugin is in the export (a
## Gradle build with this addon enabled). This one is polled, and reads the
## game mode only when the facade asks for a full read.
##
## [b]Power source[/b] comes from the sticky [code]ACTION_BATTERY_CHANGED[/code]
## broadcast ([code]registerReceiver(null, filter)[/code] returns the last one
## without registering anything). Its [code]plugged[/code] extra is the right
## question: [code]BatteryManager.isCharging()[/code] turns false on a full or
## charge-limited battery that is still on the charger. It also follows
## [code]adb shell dumpsys battery unplug[/code], which makes the battery path
## testable on a device that has to stay on USB.
##
## [b]Game mode[/b] is [code]GameManager.getGameMode()[/code] (API 31+). It
## reports [code]UNSUPPORTED[/code] unless the app is classified as a game
## ([code]android:appCategory="game"[/code]).
##
## [b]Thermal status[/b] is [code]PowerManager.getCurrentThermalStatus()[/code]
## (API 29+), read on every poll.
##
## [b]Frame rate vote[/b] is [code]Surface.setFrameRate()[/code] (API 30+) on
## Godot's render surface, with [code]CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS[/code]
## so a change of plan mid-game (a charger, a menu) never blanks the screen
## for a mode switch. It is how a game asks for more than Android's game
## default frame rate while staying a game, and how it lets the panel drop to
## a lower rate. The user's peak refresh rate setting still caps it. Android
## 11 (API 30) has only the two-argument call, without a strategy; its
## SurfaceFlinger keeps a vote within the current mode's group, so it is
## seamless there too. Below API 30 there is no vote, and
## [method can_vote_frame_rate] is false.
##
## Every Java call is checked with [method JavaClassWrapper.get_exception].
## A failed read is never a guess: it keeps the value from the last good read
## of the same thing, and is unknown when there has been none. A call that
## throws once must not lift a battery or heat cap mid-session. A value
## Android did return, even one out of range, is a reading and replaces it,
## and an API level below the one a reading needs is always unknown.

# Every Java call can fail, and each failure is an early return, so the
# readers here have more returns than gdlint's default allows.
# gdlint: disable=max-returns

const _BATTERY_CHANGED := "android.intent.action.BATTERY_CHANGED"
const _FRAME_RATE_COMPATIBILITY_DEFAULT := 0
const _CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS := 0
# Match FrameRateVote.MAX_RATE in the bundled Android plugin.
const _MAX_VOTE_RATE := 1000.0
## [code]Surface.setFrameRate(float, int)[/code] arrived here (Android 11).
const VOTE_SDK := 30
## The three-argument call, with a change strategy, arrived here (Android 12).
const VOTE_STRATEGY_SDK := 31

var _runtime: Object
var _sdk: int = 0
var _filter: Object = null
var _power_manager: Object = null
var _game_manager: Object = null
## The last good read of each value, returned when a read fails.
var _power_source: int = -1
var _power_saver: Variant = null
var _game_mode: int = 0
var _thermal_status: int = -1
var _refresh_rates := PackedFloat32Array()


func _init(runtime: Object) -> void:
	_runtime = runtime
	var version = JavaClassWrapper.wrap("android.os.Build$VERSION")
	if _ok() and version:
		_sdk = version.SDK_INT


func get_backend_name() -> String:
	return "android"


## False below Android 11, and when the API level could not be read.
func can_vote_frame_rate() -> bool:
	return _sdk >= VOTE_SDK


## A failed read, or a broadcast without the [code]plugged[/code] extra
## (every battery broadcast carries it), keeps the last good answer.
func get_power_source() -> int:
	var context = _context()
	if context == null:
		return _power_source
	if _filter == null:
		var intent_filter = JavaClassWrapper.wrap("android.content.IntentFilter")
		if not _ok() or not intent_filter:
			return _power_source
		_filter = intent_filter.IntentFilter(_BATTERY_CHANGED)
		if not _ok():
			_filter = null
			return _power_source
	var status = context.registerReceiver(null, _filter)
	if not _ok() or status == null:
		return _power_source
	var plugged = status.getIntExtra("plugged", -1)
	if not _ok() or not (plugged is int) or plugged < 0:
		return _power_source
	# 0 is on battery; AC, USB, wireless and dock are all bit flags above it.
	_power_source = 1 if plugged > 0 else 0
	return _power_source


## A failed read, or an answer that is not a boolean, keeps the last good one.
func is_power_saver_enabled() -> Variant:
	var power = _service("power")
	if power == null:
		return _power_saver
	var saver = power.isPowerSaveMode()
	if not _ok():
		return _power_saver
	# The wrapper hands a Java boolean back as an int; the contract is a bool.
	if saver is bool:
		_power_saver = saver
	elif saver is int:
		_power_saver = saver != 0
	return _power_saver


## A failed read keeps the last good mode. An int outside the documented
## modes is Android's answer, and reads as unsupported.
func get_game_mode() -> int:
	if _sdk < 31:
		return 0
	var manager = _service("game")
	if manager == null:
		return _game_mode
	var mode = manager.getGameMode()
	if not _ok() or not (mode is int):
		return _game_mode
	_game_mode = mode if mode >= 0 and mode <= 4 else 0
	return _game_mode


## A failed read keeps the last good status. An int outside the documented
## statuses is Android's answer, and reads as unknown.
func get_thermal_status() -> int:
	if _sdk < 29:
		return -1
	var power = _service("power")
	if power == null:
		return _thermal_status
	var status = power.getCurrentThermalStatus()
	if not _ok() or not (status is int):
		return _thermal_status
	_thermal_status = status if status >= 0 and status <= 6 else -1
	return _thermal_status


## A failed read keeps the last good list, and is empty when there has been
## none. Without an activity or its display (between a pause and a resume, or
## while the activity is recreated) the display cannot be read, so that is a
## failed read too; the display's modes have not changed. A read that
## succeeds replaces the list. The current mode always counts, as in the
## plugin, even when [code]getSupportedModes()[/code] leaves it out. Below
## API 30 the list is always empty.
func get_refresh_rates() -> PackedFloat32Array:
	if _sdk < 30:
		return PackedFloat32Array()
	var activity = _runtime.getActivity()
	if not _ok() or not activity:
		return _refresh_rates.duplicate()
	var display = activity.getDisplay()
	if not _ok() or not display:
		return _refresh_rates.duplicate()
	var current = display.getMode()
	if not _ok() or not current:
		return _refresh_rates.duplicate()
	var modes = display.getSupportedModes()
	if not _ok() or modes == null:
		return _refresh_rates.duplicate()
	var width = current.getPhysicalWidth()
	if not _ok() or width == null:
		return _refresh_rates.duplicate()
	var height = current.getPhysicalHeight()
	if not _ok() or height == null:
		return _refresh_rates.duplicate()
	var rates := PackedFloat32Array()
	# The current mode first, as the plugin does: the panel can run it even
	# when getSupportedModes() (the modes offered to apps) leaves it out.
	var all_modes: Array = [current]
	for mode in modes:
		all_modes.append(mode)
	for mode in all_modes:
		if mode == null:
			continue
		var w = mode.getPhysicalWidth()
		if not _ok() or w == null:
			return _refresh_rates.duplicate()
		var h = mode.getPhysicalHeight()
		if not _ok() or h == null:
			return _refresh_rates.duplicate()
		if int(w) != int(width) or int(h) != int(height):
			continue
		var r = mode.getRefreshRate()
		if not _ok() or r == null:
			return _refresh_rates.duplicate()
		if r is float or r is int:
			merge_refresh_rate(rates, r)
		# A panel can also run a mode at lower rates it switches to seamlessly.
		# Those repeat other modes' rates (a Pixel 10's 60 Hz mode lists 120),
		# so every rate is merged within SAME_RATE_HZ.
		# Only what apps are told counts: a Galaxy A16 lists 60 as an
		# alternative of its one 90 Hz mode in dumpsys, but apps get none.
		if _sdk >= 31:
			var alternatives = mode.getAlternativeRefreshRates()
			if not _ok():
				return _refresh_rates.duplicate()
			if alternatives != null:
				for alt in alternatives:
					if alt is float or alt is int:
						merge_refresh_rate(rates, alt)
	_refresh_rates = rates
	return _refresh_rates.duplicate()


func vote_frame_rate(rate: float) -> bool:
	if _sdk < VOTE_SDK or not is_finite(rate) or rate < 0.0 or rate > _MAX_VOTE_RATE:
		return false
	var surface = _surface()
	if surface == null:
		return false
	if _sdk >= VOTE_STRATEGY_SDK:
		surface.setFrameRate(
			rate, _FRAME_RATE_COMPATIBILITY_DEFAULT, _CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS
		)
	else:
		surface.setFrameRate(rate, _FRAME_RATE_COMPATIBILITY_DEFAULT)
	return _ok()


## Godot's render surface, or null before it exists or after it is gone.
func _surface() -> Object:
	var context = _context()
	if context == null:
		return null
	var godot_class = JavaClassWrapper.wrap("org.godotengine.godot.Godot")
	if not _ok() or not godot_class:
		return null
	var godot = godot_class.getInstance(context)
	if not _ok() or not godot:
		return null
	var render_view = godot.getRenderView()
	if not _ok() or not render_view:
		return null
	var view = render_view.getView()
	if not _ok() or not view:
		return null
	var holder = view.getHolder()
	if not _ok() or not holder:
		return null
	var surface = holder.getSurface()
	if not _ok() or not surface:
		return null
	var valid = surface.isValid()
	if not _ok() or not valid:
		return null
	return surface


## A system service, fetched once.
func _service(name: String) -> Object:
	var cached: Object = _power_manager if name == "power" else _game_manager
	if cached:
		return cached
	var context = _context()
	if context == null:
		return null
	var service = context.getSystemService(name)
	if not _ok() or not service:
		return null
	if name == "power":
		_power_manager = service
	else:
		_game_manager = service
	return service


func _context() -> Object:
	var context = _runtime.getApplicationContext()
	return context if _ok() and context else null


func _ok() -> bool:
	return JavaClassWrapper.get_exception() == null
