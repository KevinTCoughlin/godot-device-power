# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
extends "res://tests/android_backend_case.gd"

## DevicePowerAndroidBackend's display reads: which refresh rates count
## (current resolution, alternatives from API 31, noise and garbage), and
## the frame rate vote: which call each API level makes, and none without a
## render surface.


## Backend that reads [member slot] in [method _ok], simulating
## [method JavaClassWrapper.get_exception] across consecutive Java calls.
class ExceptionBackend:
	extends DevicePowerAndroidBackend

	var slot: FakeAndroid.ExceptionSlot = null

	func _ok() -> bool:
		return slot == null or not slot.active


func test_refresh_rates_need_api_30() -> void:
	display.modes = [display.current, FakeAndroid.Mode.new(120.0)]
	assert_eq(_make_backend(29).get_refresh_rates(), PackedFloat32Array(), "API 29")
	assert_eq(_make_backend(30).get_refresh_rates(), _rates([60.0, 120.0]), "API 30")


func test_only_modes_at_the_current_resolution_count() -> void:
	display.modes = [
		display.current,
		FakeAndroid.Mode.new(120.0),
		FakeAndroid.Mode.new(90.0, 720, 1600),
		FakeAndroid.Mode.new(144.0, 1080, 1600),
	]
	assert_eq(backend.get_refresh_rates(), _rates([60.0, 120.0]))


func test_refresh_rate_exceptions_only_matter_at_the_current_resolution() -> void:
	var slot := FakeAndroid.ExceptionSlot.new()
	var checked := ExceptionBackend.new(runtime)
	checked._sdk = 34
	checked.slot = slot
	assert_eq(checked.get_refresh_rates(), _rates([60.0]), "initial good read")

	var other := FakeAndroid.Mode.new(90.0, 720, 1600)
	other.exception_slot = slot
	other.throw_methods = {"getRefreshRate": true}
	display.modes = [display.current, FakeAndroid.Mode.new(120.0), other]
	assert_eq(checked.get_refresh_rates(), _rates([60.0, 120.0]), "ignore the other resolution")

	other.width = 1080
	other.height = 2400
	display.modes = [display.current, other]
	assert_eq(checked.get_refresh_rates(), _rates([60.0, 120.0]), "keep cache on relevant failure")


func test_float_dimensions_match_int_ones() -> void:
	display.modes = [display.current, FakeAndroid.Mode.new(120.0, 1080.0, 2400.0)]
	assert_eq(backend.get_refresh_rates(), _rates([60.0, 120.0]))


func test_float_noise_is_merged() -> void:
	display.modes = [
		FakeAndroid.Mode.new(60.0000038),
		FakeAndroid.Mode.new(60.0),
		FakeAndroid.Mode.new(120.0000076),
	]
	var rates := backend.get_refresh_rates()
	assert_eq(rates.size(), 2, "60 and 120: %s" % [rates])


func test_alternative_rates_need_api_31() -> void:
	# A Pixel 10: the 60 Hz mode lists 120 as an alternative, and the other
	# way round; a 1 Hz alternative is only on the 120 Hz mode.
	var sixty := FakeAndroid.Mode.new(60.0)
	sixty.alternatives = PackedFloat32Array([120.0])
	var one_twenty := FakeAndroid.Mode.new(120.0)
	one_twenty.alternatives = PackedFloat32Array([60.0, 1.0])
	display.current = sixty
	display.modes = [sixty, one_twenty]
	assert_eq(_make_backend(30).get_refresh_rates(), _rates([60.0, 120.0]), "API 30")
	assert_eq(_make_backend(31).get_refresh_rates(), _rates([60.0, 120.0, 1.0]), "API 31")


func test_alternatives_of_other_resolutions_are_ignored() -> void:
	var other := FakeAndroid.Mode.new(60.0, 720, 1600)
	other.alternatives = [30.0]
	display.modes = [display.current, other]
	assert_eq(backend.get_refresh_rates(), _rates([60.0]))


func test_null_alternatives_are_none() -> void:
	display.current.alternatives = null
	assert_eq(backend.get_refresh_rates(), _rates([60.0]))


func test_unusable_rates_are_dropped() -> void:
	display.current.alternatives = [0.0, -60.0, INF, NAN, "90", null, 90]
	display.modes = [null, display.current, FakeAndroid.Mode.new("120")]
	assert_eq(backend.get_refresh_rates(), _rates([60.0, 90.0]))


func test_the_current_mode_counts_when_the_mode_list_leaves_it_out() -> void:
	# getSupportedModes() is the modes apps may pick (Android 15's
	# appsSupportedModes); the panel can still be running one outside it. The
	# plugin always counts the current mode, and so must the fallback.
	display.current = FakeAndroid.Mode.new(60.0)
	display.current.alternatives = [30.0]
	display.modes = [FakeAndroid.Mode.new(90.0)]
	assert_eq(backend.get_refresh_rates(), _rates([60.0, 30.0, 90.0]), "current, then the list")
	display.modes = []
	assert_eq(backend.get_refresh_rates(), _rates([60.0, 30.0]), "an empty list is not no rates")


func test_a_mode_without_a_size_makes_the_read_unknown() -> void:
	var broken := FakeAndroid.Mode.new(120.0)
	broken.width = null
	display.modes = [display.current, broken]
	assert_eq(backend.get_refresh_rates(), PackedFloat32Array(), "one bad mode, no guess")


func test_a_missing_display_or_mode_list_is_unknown() -> void:
	display.modes = null
	assert_eq(backend.get_refresh_rates(), PackedFloat32Array(), "no mode list")
	display.modes = [display.current]
	display.current = null
	assert_eq(backend.get_refresh_rates(), PackedFloat32Array(), "no current mode")
	runtime.activity.display = null
	assert_eq(backend.get_refresh_rates(), PackedFloat32Array(), "no display")
	runtime.activity = null
	assert_eq(backend.get_refresh_rates(), PackedFloat32Array(), "no activity")


func test_the_current_mode_without_a_size_is_unknown() -> void:
	display.current.height = null
	assert_eq(backend.get_refresh_rates(), PackedFloat32Array())


func test_editing_returned_refresh_rates_does_not_corrupt_the_cache() -> void:
	display.modes = [display.current, FakeAndroid.Mode.new(120.0)]
	var rates := backend.get_refresh_rates()
	assert_eq(rates, _rates([60.0, 120.0]), "initial read")
	rates[0] = 50.0
	display.modes = null
	var fallback := backend.get_refresh_rates()
	assert_eq(fallback, _rates([60.0, 120.0]), "failed read keeps the unmutated cache")
	fallback.clear()
	assert_eq(
		backend.get_refresh_rates(),
		_rates([60.0, 120.0]),
		"mutating the fallback copy keeps the cache intact"
	)


func test_no_vote_without_a_render_surface() -> void:
	assert_false(_make_backend(30).vote_frame_rate(60.0), "API 30, no surface")
	assert_false(backend.vote_frame_rate(60.0), "the Godot class cannot be wrapped here")


func test_the_vote_needs_android_11() -> void:
	var surface := FakeAndroid.Surface.new()
	for sdk: int in [0, 24, 29]:
		var old := _make_voting_backend(sdk, surface)
		assert_false(old.can_vote_frame_rate(), "API %d cannot vote" % sdk)
		assert_false(old.vote_frame_rate(60.0), "API %d" % sdk)
	assert_eq(surface.calls, [], "no call below API 30")
	for sdk: int in [30, 31, 34, 37]:
		assert_true(_make_backend(sdk).can_vote_frame_rate(), "API %d can vote" % sdk)


func test_android_11_votes_without_a_strategy() -> void:
	# Surface.setFrameRate(float, int): the only call Android 11 has.
	var surface := FakeAndroid.Surface.new()
	var android_11 := _make_voting_backend(30, surface)
	assert_true(android_11.vote_frame_rate(120.0), "made")
	assert_true(android_11.vote_frame_rate(0.0), "withdrawn")
	assert_eq(surface.calls, [[120.0, 0], [0.0, 0]], "rate and FRAME_RATE_COMPATIBILITY_DEFAULT")


func test_android_12_and_later_vote_seamless_only() -> void:
	for sdk: int in [31, 34, 37]:
		var surface := FakeAndroid.Surface.new()
		assert_true(_make_voting_backend(sdk, surface).vote_frame_rate(90.0), "API %d" % sdk)
		assert_eq(
			surface.calls,
			[[90.0, 0, 0]],
			"API %d: DEFAULT compatibility, CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS" % sdk
		)


func test_garbage_rates_are_not_sent() -> void:
	for sdk: int in [30, 34]:
		var surface := FakeAndroid.Surface.new()
		var voting := _make_voting_backend(sdk, surface)
		assert_false(voting.vote_frame_rate(NAN), "API %d: NaN" % sdk)
		assert_false(voting.vote_frame_rate(-1.0), "API %d: negative" % sdk)
		assert_false(voting.vote_frame_rate(INF), "API %d: infinite" % sdk)
		assert_false(voting.vote_frame_rate(-INF), "API %d: negative infinite" % sdk)
		assert_eq(surface.calls, [], "API %d: none reached the surface" % sdk)


func test_frame_rate_vote_respects_the_plugin_ceiling() -> void:
	for sdk: int in [30, 34]:
		var surface := FakeAndroid.Surface.new()
		var voting := _make_voting_backend(sdk, surface)
		assert_false(voting.vote_frame_rate(1001.0), "API %d: above the ceiling" % sdk)
		assert_eq(surface.calls, [], "the invalid vote must not reach the surface")
		assert_true(voting.vote_frame_rate(1000.0), "API %d: the ceiling is inclusive" % sdk)
		assert_eq(surface.calls.size(), 1, "the valid vote reaches the surface")


func test_the_facade_votes_on_android_11() -> void:
	display.modes = [display.current, FakeAndroid.Mode.new(120.0)]
	var surface := FakeAndroid.Surface.new()
	power.set_backend(_make_voting_backend(30, surface))
	assert_eq(surface.calls, [[120.0, 0]], "the peak, uncapped")
	Engine.max_fps = 30
	power._process(0.0)
	assert_eq(surface.calls.back(), [30.0, 0], "the game's cap")
	power.vote_frame_rate = false
	assert_eq(surface.calls.back(), [0.0, 0], "turning the vote off withdraws it")


func test_the_facade_does_not_vote_below_android_11() -> void:
	display.modes = [display.current, FakeAndroid.Mode.new(120.0)]
	var surface := FakeAndroid.Surface.new()
	power.set_backend(_make_voting_backend(29, surface))
	Engine.max_fps = 30
	power._process(0.0)
	power.refresh()
	power.vote_frame_rate = false
	assert_eq(surface.calls, [], "nothing asked of a platform without the call")


func test_a_thrown_java_exception_is_checked_before_the_next_call() -> void:
	var slot := FakeAndroid.ExceptionSlot.new()
	var checked := ExceptionBackend.new(runtime)
	checked._sdk = 34
	checked._filter = RefCounted.new()
	checked.slot = slot

	var sixty := FakeAndroid.Mode.new(60.0)
	var one_twenty := FakeAndroid.Mode.new(120.0)
	for target: Object in [display, sixty, one_twenty]:
		target.exception_slot = slot
	display.current = sixty
	display.modes = [sixty, one_twenty]
	assert_eq(checked.get_refresh_rates(), _rates([60.0, 120.0]), "initial good read")

	# If getPhysicalWidth() throws (returning 0) and getPhysicalHeight() clears
	# the exception, a batched _ok() check would miss it and wipe the cache.
	sixty.throw_methods = {"getPhysicalWidth": true}
	assert_eq(
		checked.get_refresh_rates(),
		_rates([60.0, 120.0]),
		"current.getPhysicalWidth() exception keeps the cached list"
	)
	sixty.throw_methods = {}

	# Same inside the mode loop: an exception on width or height must not be
	# masked by the following getter and silently drop the 120 Hz mode.
	for method_name: String in ["getPhysicalWidth", "getPhysicalHeight"]:
		one_twenty.throw_methods = {method_name: true}
		assert_eq(
			checked.get_refresh_rates(),
			_rates([60.0, 120.0]),
			"mode.%s() exception keeps the cached list" % method_name
		)
	one_twenty.throw_methods = {}

	# An exception in display.getMode() must stop before calling getSupportedModes().
	var reads_before := display.supported_modes_reads
	display.throw_methods = {"getMode": true}
	assert_eq(
		checked.get_refresh_rates(),
		_rates([60.0, 120.0]),
		"display.getMode() exception keeps the cached list"
	)
	assert_eq(
		display.supported_modes_reads,
		reads_before,
		"getSupportedModes() is not called after getMode() throws"
	)
