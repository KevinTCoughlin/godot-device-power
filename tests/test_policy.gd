# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
extends DevicePowerTestCase

## The pure policy: fps_cap(), thermal_back_off(), paced_cap() and
## frame_rate_vote(). No facade state is involved.

const Facade := DevicePowerTestCase.FACADE_SCRIPT
const S := Facade.PowerSource
const M := Facade.GameMode
const T := Facade.ThermalStatus


func test_external_power_is_uncapped_and_battery_is_held() -> void:
	for mode: int in [M.UNSUPPORTED, M.STANDARD, M.CUSTOM]:
		assert_eq(Facade.fps_cap(S.EXTERNAL, false, mode, 120.0), 0, "external, mode %d" % mode)
		assert_eq(Facade.fps_cap(S.BATTERY, false, mode, 120.0), 60, "battery, mode %d" % mode)
		assert_eq(
			Facade.fps_cap(S.UNKNOWN, null, mode, 120.0),
			0,
			"unknown imposes nothing, mode %d" % mode
		)


func test_battery_saver_counts_as_battery() -> void:
	assert_eq(Facade.fps_cap(S.EXTERNAL, true, M.STANDARD, 120.0), 60, "saver on a charger")
	assert_eq(Facade.fps_cap(S.UNKNOWN, true, M.STANDARD, 120.0), 60, "saver, source unknown")


func test_a_saver_that_is_not_a_bool_is_unknown_not_an_error() -> void:
	# Java booleans can arrive as ints; `int == bool` would be a script error,
	# which a release export turns into a silent null.
	assert_eq(Facade.fps_cap(S.EXTERNAL, 0, M.STANDARD, 120.0), 0, "int saver is unknown")
	assert_eq(Facade.fps_cap(S.EXTERNAL, 1, M.STANDARD, 120.0), 0, "a truthy int is still unknown")
	assert_eq(Facade.fps_cap(S.EXTERNAL, "true", M.STANDARD, 120.0), 0, "so is a string")


func test_an_explicit_game_mode_wins_over_the_power_source() -> void:
	assert_eq(Facade.fps_cap(S.BATTERY, false, M.PERFORMANCE, 120.0), 120, "performance on battery")
	assert_eq(Facade.fps_cap(S.EXTERNAL, true, M.PERFORMANCE, 90.0), 90, "performance beats saver")
	assert_eq(Facade.fps_cap(S.EXTERNAL, false, M.PERFORMANCE, 59.94), 60, "refresh rounds")
	assert_eq(
		Facade.fps_cap(S.EXTERNAL, false, M.PERFORMANCE, 480.0), 480, "no limit below the peak"
	)
	assert_eq(Facade.fps_cap(S.EXTERNAL, false, M.PERFORMANCE, INF), 0, "infinite refresh rate")
	assert_eq(Facade.fps_cap(S.EXTERNAL, false, M.PERFORMANCE, 1e30), 0, "absurd refresh rate")
	# An unknown peak is no cap of ours: Performance never caps harder than Standard.
	assert_eq(Facade.fps_cap(S.EXTERNAL, false, M.PERFORMANCE, -1.0), 0, "no refresh rate")
	assert_eq(Facade.fps_cap(S.EXTERNAL, false, M.PERFORMANCE, NAN), 0, "NaN refresh rate")
	assert_eq(Facade.fps_cap(S.BATTERY, true, M.PERFORMANCE, 0.0), 0, "unknown peak on battery")
	assert_eq(Facade.fps_cap(S.EXTERNAL, false, M.BATTERY, 120.0), 30, "battery mode on a charger")


## The rate a cap lets the game run at: the cap, at most the panel's peak
## (with V-Sync a cap above every rate runs at the peak, as no cap does), or
## the peak when uncapped, or unbounded when the panel is unknown too.
static func _effective_rate(cap: int, rates: PackedFloat32Array) -> float:
	var peak := INF
	for rate in rates:
		peak = rate if is_inf(peak) else maxf(peak, rate)
	if cap > 0:
		return minf(float(cap), peak)
	return peak


## Unknown peaks, then every whole rate from 30 to 1000 Hz (480, 500 and 540
## among them), common fractional rates, and panels that can switch modes.
static func _panels() -> Array:
	var panels := [
		[-1.0, PackedFloat32Array()],
		[0.0, PackedFloat32Array()],
		[NAN, PackedFloat32Array()],
		[INF, PackedFloat32Array()],
	]
	for hz in range(30, 1001):
		panels.append([float(hz), PackedFloat32Array([float(hz)])])
	for hz: float in [47.952, 59.94, 119.88, 143.856, 239.76, 479.52]:
		panels.append([hz, PackedFloat32Array([hz])])
	for rates: Array in [
		[60.0, 120.0],
		[60.0, 90.0, 120.0],
		[60.0, 144.0],
		[60.0, 120.0, 240.0, 480.0],
		[120.0, 500.0],
		[60.0, 180.0, 360.0, 540.0],
		[48.0, 50.0],
	]:
		panels.append([rates.max(), PackedFloat32Array(rates)])
	return panels


func test_performance_never_caps_harder_than_standard() -> void:
	# The owner's rule, at every refresh rate: every power source, saver
	# reading and thermal status the facade models, on unknown peaks and on
	# panels from 30 to 1000 Hz, with the default and the game's own numbers.
	# Compared after pacing, where 0 runs at the peak.
	var panels := _panels()
	var thermals: Array = T.values()
	var failures := 0
	for numbers: Array in [[60, 30], [45, 20]]:
		for source: int in S.values():
			for saver: Variant in [null, false, true]:
				for thermal: int in thermals:
					var limit := Facade.thermal_limit(thermal, numbers[0], numbers[1])
					for panel: Array in panels:
						var peak: float = panel[0]
						var rates: PackedFloat32Array = panel[1]
						var rate := {}
						for mode: int in [M.STANDARD, M.PERFORMANCE]:
							var cap := Facade.fps_cap(
								source, saver, mode, peak, numbers[0], numbers[1]
							)
							rate[mode] = _effective_rate(
								Facade.paced_fps_cap(cap, limit, rates), rates
							)
						# The first few failures are enough to read; thousands
						# would bury them.
						if rate[M.PERFORMANCE] < rate[M.STANDARD] and failures < 5:
							failures += 1
							assert_true(
								false,
								(
									"source %d, saver %s, thermal %d, peak %s, numbers %s: %s < %s"
									% [
										source,
										saver,
										thermal,
										peak,
										numbers,
										rate[M.PERFORMANCE],
										rate[M.STANDARD],
									]
								)
							)
	assert_eq(failures, 0, "Performance never caps harder than Standard")


func test_performance_runs_at_the_peak_on_fast_panels() -> void:
	# No fixed limit below the peak: on a charger Standard is uncapped, so any
	# limit would cap Performance harder. Up to 360 Hz this is what the old
	# 240 limit gave after pacing (360 / 240 is not a whole divisor, so it
	# rounded up to 360); above, a 480 Hz panel now runs at 480, not 240.
	for hz: float in [120.0, 240.0, 360.0, 480.0, 500.0, 540.0, 1000.0]:
		var cap := Facade.fps_cap(S.EXTERNAL, false, M.PERFORMANCE, hz)
		assert_eq(
			Facade.paced_fps_cap(cap, 0, PackedFloat32Array([hz])),
			roundi(hz),
			"%s Hz runs at its peak" % hz
		)
	# Heat still wins: Moderate holds a 480 Hz panel to 60.
	assert_eq(
		Facade.paced_fps_cap(
			Facade.fps_cap(S.EXTERNAL, false, M.PERFORMANCE, 480.0),
			Facade.thermal_limit(T.MODERATE),
			PackedFloat32Array([480.0])
		),
		60,
		"heat still caps 480 Hz"
	)


func test_the_games_own_numbers_are_used() -> void:
	assert_eq(Facade.fps_cap(S.BATTERY, false, M.STANDARD, 120.0, 45, 20), 45, "custom battery_fps")
	assert_eq(
		Facade.fps_cap(S.BATTERY, false, M.BATTERY, 120.0, 45, 20), 20, "custom battery_mode_fps"
	)


func test_thermal_back_off_levels() -> void:
	assert_eq(Facade.thermal_back_off(T.UNKNOWN), Facade.ThermalBackOff.NONE, "unknown")
	assert_eq(Facade.thermal_back_off(T.NONE), Facade.ThermalBackOff.NONE, "none")
	assert_eq(
		Facade.thermal_back_off(T.LIGHT), Facade.ThermalBackOff.NONE, "light is the platform's"
	)
	assert_eq(Facade.thermal_back_off(T.MODERATE), Facade.ThermalBackOff.MODERATE, "moderate")
	for status: int in [T.SEVERE, T.CRITICAL, T.EMERGENCY, T.SHUTDOWN]:
		assert_eq(
			Facade.thermal_back_off(status), Facade.ThermalBackOff.SEVERE, "status %d" % status
		)


func test_moderate_heat_caps_at_battery_fps() -> void:
	assert_eq(
		Facade.fps_cap(S.EXTERNAL, false, M.STANDARD, 120.0, 60, 30, T.MODERATE),
		60,
		"uncapped gets battery_fps"
	)
	assert_eq(
		Facade.fps_cap(S.BATTERY, false, M.STANDARD, 120.0, 60, 30, T.MODERATE), 60, "battery stays"
	)
	assert_eq(
		Facade.fps_cap(S.EXTERNAL, false, M.BATTERY, 120.0, 60, 30, T.MODERATE),
		30,
		"a lower cap stays"
	)
	assert_eq(
		Facade.fps_cap(S.UNKNOWN, null, M.UNSUPPORTED, 0.0, 60, 30, T.MODERATE),
		60,
		"even with nothing else known"
	)


func test_severe_heat_caps_at_battery_mode_fps() -> void:
	assert_eq(
		Facade.fps_cap(S.EXTERNAL, false, M.STANDARD, 120.0, 60, 30, T.SEVERE), 30, "uncapped"
	)
	assert_eq(Facade.fps_cap(S.BATTERY, false, M.STANDARD, 120.0, 60, 30, T.SEVERE), 30, "battery")
	assert_eq(
		Facade.fps_cap(S.BATTERY, false, M.STANDARD, 120.0, 60, 30, T.SHUTDOWN), 30, "shutdown"
	)


func test_heat_wins_over_performance_mode() -> void:
	assert_eq(
		Facade.fps_cap(S.EXTERNAL, false, M.PERFORMANCE, 120.0, 60, 30, T.MODERATE), 60, "moderate"
	)
	assert_eq(
		Facade.fps_cap(S.EXTERNAL, false, M.PERFORMANCE, 120.0, 60, 30, T.SEVERE), 30, "severe"
	)
	assert_eq(
		Facade.fps_cap(S.EXTERNAL, false, M.PERFORMANCE, 120.0, 60, 30, T.LIGHT),
		120,
		"light does not"
	)


func test_no_heat_changes_nothing() -> void:
	for status: int in [T.UNKNOWN, T.NONE, T.LIGHT]:
		assert_eq(
			Facade.fps_cap(S.EXTERNAL, false, M.STANDARD, 120.0, 60, 30, status),
			0,
			"status %d" % status
		)
		assert_eq(
			Facade.fps_cap(S.BATTERY, false, M.STANDARD, 120.0, 60, 30, status),
			60,
			"status %d" % status
		)


func test_a_zero_limit_imposes_nothing() -> void:
	# A game that sets battery_fps to 0 asked for no battery cap; heat at that
	# level must not turn 0 into a cap of its own.
	assert_eq(
		Facade.fps_cap(S.EXTERNAL, false, M.STANDARD, 120.0, 0, 30, T.MODERATE),
		0,
		"moderate, battery_fps 0"
	)


func test_paced_cap_rounds_up_to_an_even_rate() -> void:
	var pixel := PackedFloat32Array([60.000004, 120.00001])
	var tablet := PackedFloat32Array([90.0])
	assert_eq(Facade.paced_cap(60, pixel), 60, "60 on a 60/120 Hz panel")
	assert_eq(Facade.paced_cap(30, pixel), 30, "30 on a 60/120 Hz panel")
	assert_eq(Facade.paced_cap(60, tablet), 90, "60 on a fixed 90 Hz panel rounds up to 90")
	assert_eq(Facade.paced_cap(30, tablet), 30, "30 on a fixed 90 Hz panel")
	assert_eq(Facade.paced_cap(90, tablet), 90, "the panel's own rate")
	assert_eq(Facade.paced_cap(60, PackedFloat32Array([144.0])), 72, "60 on 144 Hz rounds up to 72")
	assert_eq(Facade.paced_cap(45, tablet), 45, "45 on 90 Hz")
	assert_eq(
		Facade.paced_cap(60, PackedFloat32Array([90.0, 60.0])), 60, "a panel that can switch to 60"
	)
	assert_eq(Facade.paced_cap(60, PackedFloat32Array([59.94])), 60, "59.94 Hz counts as 60")


func test_paced_cap_leaves_what_it_cannot_judge() -> void:
	var tablet := PackedFloat32Array([90.0])
	assert_eq(Facade.paced_cap(100, tablet), 100, "a cap above every rate")
	assert_eq(Facade.paced_cap(0, tablet), 0, "no cap stays no cap")
	assert_eq(Facade.paced_cap(60, PackedFloat32Array()), 60, "unknown rates")
	assert_eq(Facade.paced_cap(60, PackedFloat32Array([NAN, -1.0])), 60, "garbage rates")
	assert_eq(
		Facade.paced_cap(60, PackedFloat32Array([1.0e30, 3.4e38])),
		60,
		"absurd refresh rates do not overflow pacing"
	)
	assert_eq(
		Facade.paced_cap(60, PackedFloat32Array([1.0e30, 90.0])),
		90,
		"absurd refresh rates are ignored beside real ones"
	)


func test_negative_power_caps_impose_nothing() -> void:
	assert_eq(
		Facade.fps_cap(S.BATTERY, false, M.STANDARD, 120.0, -10, 30),
		0,
		"negative battery_fps imposes no cap"
	)
	assert_eq(
		Facade.fps_cap(S.EXTERNAL, true, M.STANDARD, 120.0, -10, 30),
		0,
		"negative battery_fps with saver imposes no cap"
	)
	assert_eq(
		Facade.fps_cap(S.EXTERNAL, false, M.BATTERY, 120.0, 60, -10),
		0,
		"negative battery_mode_fps imposes no cap"
	)


func test_paced_cap_down_uses_the_rounding_boundary_after_division() -> void:
	assert_eq(Facade.paced_cap_down(60, PackedFloat32Array([120.75])), 60, "60.375 rounds to 60")
	assert_eq(Facade.paced_cap_down(60, PackedFloat32Array([121.0])), 40, "60.5 rounds above 60")


func test_paced_cap_down_rounds_down_to_an_even_rate() -> void:
	var pixel := PackedFloat32Array([60.000004, 120.00001])
	var tablet := PackedFloat32Array([90.0])
	assert_eq(Facade.paced_cap_down(60, tablet), 45, "60 on a fixed 90 Hz panel rounds down to 45")
	assert_eq(Facade.paced_cap_down(30, tablet), 30, "30 on 90 Hz")
	assert_eq(Facade.paced_cap_down(60, pixel), 60, "60 on 60/120 Hz")
	assert_eq(Facade.paced_cap_down(30, pixel), 30, "30 on 60/120 Hz")
	assert_eq(Facade.paced_cap_down(60, PackedFloat32Array([144.0])), 48, "60 on 144 Hz: 48")
	assert_eq(Facade.paced_cap_down(30, PackedFloat32Array([144.0])), 29, "30 on 144 Hz: 144 / 5")
	assert_eq(Facade.paced_cap_down(60, PackedFloat32Array([59.94])), 60, "59.94 Hz paces 60")
	assert_eq(Facade.paced_cap_down(100, tablet), 90, "a cap above every rate gets the peak")
	assert_eq(Facade.paced_cap_down(0, tablet), 0, "no cap stays no cap")
	assert_eq(Facade.paced_cap_down(60, PackedFloat32Array()), 60, "unknown rates")
	assert_eq(Facade.paced_cap_down(60, PackedFloat32Array([NAN, -1.0])), 60, "garbage rates")


func test_paced_fps_cap_rounds_power_up_and_heat_down() -> void:
	var tablet := PackedFloat32Array([90.0])
	assert_eq(Facade.paced_fps_cap(60, 0, tablet), 90, "battery only: up")
	assert_eq(Facade.paced_fps_cap(0, 60, tablet), 45, "moderate only: down")
	assert_eq(Facade.paced_fps_cap(60, 60, tablet), 45, "battery and moderate: heat wins")
	assert_eq(Facade.paced_fps_cap(90, 60, tablet), 45, "performance and moderate")
	assert_eq(Facade.paced_fps_cap(30, 60, tablet), 30, "a lower power cap still binds")
	assert_eq(Facade.paced_fps_cap(0, 30, tablet), 30, "severe")
	assert_eq(Facade.paced_fps_cap(0, 0, tablet), 0, "nothing")


func test_thermal_limit() -> void:
	assert_eq(Facade.thermal_limit(T.UNKNOWN), 0, "unknown")
	assert_eq(Facade.thermal_limit(T.LIGHT), 0, "light")
	assert_eq(Facade.thermal_limit(T.MODERATE), 60, "moderate")
	assert_eq(Facade.thermal_limit(T.SEVERE), 30, "severe")
	assert_eq(Facade.thermal_limit(T.MODERATE, 45, 20), 45, "the game's numbers")
	assert_eq(Facade.thermal_limit(T.MODERATE, 0, 30), 0, "a zero limit is none")


func test_vote_preserves_rounded_thermal_cap() -> void:
	var rates := PackedFloat32Array([144.0])
	var cap := Facade.paced_cap_down(30, rates)
	assert_eq(Facade.frame_rate_vote(cap, 144.0, rates), 29.0, "keep the 144 / 5 cadence")


func test_frame_rate_vote() -> void:
	assert_eq(Facade.frame_rate_vote(0, 120.0), 120.0, "uncapped votes the peak")
	assert_eq(Facade.frame_rate_vote(60, 120.0), 60.0, "a cap votes the cap")
	assert_eq(Facade.frame_rate_vote(0, 0.0), 0.0, "nothing known, no request")
	assert_eq(Facade.frame_rate_vote(0, -5.0), 0.0, "a negative peak is unknown")
	assert_eq(Facade.frame_rate_vote(0, INF), 0.0, "an infinite peak is unknown")
	assert_eq(Facade.frame_rate_vote(0, -INF), 0.0, "a negative infinite peak is unknown")
	assert_eq(Facade.frame_rate_vote(0, NAN), 0.0, "a NaN peak is unknown")
	assert_eq(Facade.frame_rate_vote(0, 1.0e30), 0.0, "an absurd peak is unknown")
	assert_eq(Facade.frame_rate_vote(60, INF), 60.0, "a cap with an infinite peak votes the cap")
	assert_eq(Facade.frame_rate_vote(60, NAN), 60.0, "a cap with a NaN peak votes the cap")
	assert_eq(Facade.frame_rate_vote(60, 1.0e30), 60.0, "a cap with an absurd peak votes the cap")
	assert_eq(Facade.frame_rate_vote(5000, 120.0), 120.0, "a cap above the peak votes the peak")
	assert_eq(Facade.frame_rate_vote(144, 120.0), 120.0, "the panel cannot go past its peak")
	assert_eq(Facade.frame_rate_vote(120, 120.0), 120.0, "a cap at the peak")
	assert_eq(Facade.frame_rate_vote(5000, 0.0), 5000.0, "an unknown peak leaves the cap")
	var pixel := PackedFloat32Array([60.0, 120.00001])
	assert_eq(
		Facade.frame_rate_vote(90, 120.00001, pixel), 120.0, "90 between 60 and 120 votes 120"
	)
	assert_eq(Facade.frame_rate_vote(72, 120.00001, pixel), 120.0, "72 votes 120")
	assert_eq(Facade.frame_rate_vote(45, 120.00001, pixel), 60.0, "45 votes 60")
	assert_eq(Facade.frame_rate_vote(30, 120.00001, pixel), 30.0, "30 is shown evenly: stays")
	assert_eq(Facade.frame_rate_vote(40, 120.00001, pixel), 40.0, "40 is a third of 120: stays")
	assert_eq(Facade.frame_rate_vote(60, 120.00001, pixel), 60.0, "a panel rate stays")
	assert_eq(
		Facade.frame_rate_vote(144, 120.00001, pixel), 120.00001, "above every rate: the peak"
	)
	assert_eq(Facade.frame_rate_vote(0, 120.00001, pixel), 120.00001, "uncapped: the peak")
	assert_eq(Facade.frame_rate_vote(90, 120.0), 90.0, "without rates the cap is voted as is")
	var tablet := PackedFloat32Array([90.0])
	assert_eq(Facade.frame_rate_vote(60, 90.0, tablet), 90.0, "60 on a fixed 90 Hz panel")
	assert_eq(Facade.frame_rate_vote(30, 90.0, tablet), 30.0, "30 on 90 Hz stays")
