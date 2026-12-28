# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
class_name DevicePowerBackend
extends RefCounted

## Backend contract used by the [code]DevicePower[/code] facade.
##
## Every read has an honest default meaning "unknown". A read that fails
## after a good one returns the last good value instead, so a transient
## platform error does not lift a battery or heat cap mid-session; a read
## that has never succeeded is unknown. A real change, such as a battery
## that is gone, is a reading, not a failure. Concrete backends are
## [DevicePowerAndroidPluginBackend], [DevicePowerAndroidBackend],
## [DevicePowerLinuxBackend], [DevicePowerNativeBackend],
## [DevicePowerNullBackend] and [DevicePowerMockBackend].
##
## A backend either is polled ([method pushes_changes] is [code]false[/code];
## reads must then be cheap) or emits [signal changed] itself.

## Emitted by a backend that [method pushes_changes] when something it
## reports may have changed. The facade then reads it again.
@warning_ignore("unused_signal")
signal changed

## Refresh rates closer than this are one rate.
const SAME_RATE_HZ := 0.5
## Exclusive upper bound for display rates usable with Engine.max_fps.
const MAX_FPS := 2147483647.0


## Short identifier used for diagnostics, e.g. [code]"android_plugin"[/code].
func get_backend_name() -> String:
	return "abstract"


## Whether this backend emits [signal changed]. A pushing backend is polled
## only as a slow safety net ([member DevicePower.safety_poll_interval]).
func pushes_changes() -> bool:
	return false


## Asks the backend to re-read the platform now, for a backend that caches.
## Called when the app resumes or regains focus.
func request_update() -> void:
	pass


## Drops anything this backend subscribed to. [DevicePower] calls this before
## it lets go of the backend (a replacement, or the node being freed). The
## default has nothing to drop. Do the work here, not in a pre-delete
## notification: by then the script instance may already be gone.
func release() -> void:
	pass


## A [code]DevicePower.PowerSource[/code] value.
func get_power_source() -> int:
	return -1


## [code]true[/code] or [code]false[/code], or [code]null[/code] when unknown.
func is_power_saver_enabled() -> Variant:
	return null


## A [code]DevicePower.GameMode[/code] value (Android's own numbering).
func get_game_mode() -> int:
	return 0


## A [code]DevicePower.ThermalStatus[/code] value (Android's own numbering),
## [code]-1[/code] when unknown.
func get_thermal_status() -> int:
	return -1


## The refresh rates the display can switch to at its current resolution,
## or an empty array when unknown.
func get_refresh_rates() -> PackedFloat32Array:
	return PackedFloat32Array()


## Adds [param rate] to [param rates] unless it is not a usable rate (not
## finite, not positive, or outside the FPS range) or one already there is within
## [constant SAME_RATE_HZ]. Display rates carry float noise (60.0000038,
## 120.0000076), and the same rate can come from several modes and their
## alternative rates, so exact equality is not enough. Returns whether the
## rate was added.
static func merge_refresh_rate(rates: PackedFloat32Array, rate: float) -> bool:
	# A finite positive double can overflow to infinity or underflow to zero in storage.
	rate = PackedFloat32Array([rate])[0]
	if not is_finite(rate) or rate <= 0.0 or rate >= MAX_FPS:
		return false
	for known in rates:
		if absf(known - rate) < SAME_RATE_HZ:
			return false
	rates.append(rate)
	return true


## Whether [method vote_frame_rate] can ask this platform for a rate. False
## means the call would always fail, so the facade does not make it and does
## not log a failed vote. Android can; a desktop compositor cannot.
func can_vote_frame_rate() -> bool:
	return false


## Asks the platform to run the game's surface at [param rate] frames per
## second ([code]0.0[/code] withdraws the request). Returns whether the
## request was made.
func vote_frame_rate(_rate: float) -> bool:
	return false
