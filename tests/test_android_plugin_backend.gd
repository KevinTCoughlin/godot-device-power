# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
extends DevicePowerTestCase

## DevicePowerAndroidPluginBackend over a fake DevicePowerAndroid singleton:
## value checking, signals, and the facade on top of it.

const Facade := DevicePowerTestCase.FACADE_SCRIPT
const FakePlugin := preload("res://tests/fake_plugin.gd")


# Android's JNISingleton exposes registered Java methods through a separate probe.
class JavaMethodProbe:
	extends RefCounted

	func has_java_method(method: StringName) -> bool:
		return method == &"getApiVersion"


var plugin: Object = null
var backend: DevicePowerAndroidPluginBackend = null


func before_each() -> void:
	super()
	plugin = FakePlugin.new()
	backend = DevicePowerAndroidPluginBackend.new(plugin)


func after_each() -> void:
	super()
	backend = null
	if plugin != null:
		plugin.free()
		plugin = null


func test_reads_well_formed_values() -> void:
	plugin.power_source = 1
	plugin.power_saver = 0
	plugin.game_mode = 2
	plugin.thermal_status = 3
	plugin.refresh_rates = PackedFloat32Array([60.0, 120.0])
	assert_true(backend.is_compatible(), "API version 1")
	assert_true(backend.pushes_changes(), "pushes")
	assert_true(backend.can_vote_frame_rate(), "Surface.setFrameRate")
	assert_eq(backend.get_backend_name(), "android_plugin")
	assert_eq(backend.get_power_source(), 1, "external")
	assert_eq(backend.is_power_saver_enabled(), false, "saver off")
	assert_eq(backend.get_game_mode(), 2, "performance")
	assert_eq(backend.get_thermal_status(), 3, "severe")
	assert_eq(backend.get_refresh_rates(), PackedFloat32Array([60.0, 120.0]), "rates")
	plugin.power_saver = 1
	assert_eq(backend.is_power_saver_enabled(), true, "saver on")


func test_wrong_types_read_as_unknown() -> void:
	# Each of these would be a script error somewhere in a careless caller.
	plugin.power_source = true
	plugin.power_saver = true
	plugin.game_mode = "2"
	plugin.thermal_status = 3.0
	plugin.refresh_rates = "60,120"
	assert_eq(backend.get_power_source(), -1, "a bool source")
	assert_null(backend.is_power_saver_enabled(), "a bool saver is not the plugin's tri-state")
	assert_eq(backend.get_game_mode(), 0, "a string game mode")
	assert_eq(backend.get_thermal_status(), -1, "a float status")
	assert_eq(backend.get_refresh_rates(), PackedFloat32Array(), "a string of rates")
	plugin.power_source = null
	plugin.refresh_rates = null
	assert_eq(backend.get_power_source(), -1, "null source")
	assert_eq(backend.get_refresh_rates(), PackedFloat32Array(), "null rates")


func test_out_of_range_values_read_as_unknown() -> void:
	plugin.power_source = 5
	plugin.power_saver = 2
	plugin.game_mode = 9
	plugin.thermal_status = 7
	assert_eq(backend.get_power_source(), -1, "source")
	assert_null(backend.is_power_saver_enabled(), "saver")
	assert_eq(backend.get_game_mode(), 0, "game mode")
	assert_eq(backend.get_thermal_status(), -1, "thermal")


func test_refresh_rates_drop_garbage_and_accept_other_array_types() -> void:
	plugin.refresh_rates = PackedFloat64Array([90.0, 1.0e100, 1.0e-100, NAN, -1.0, 0.0])
	assert_eq(backend.get_refresh_rates(), PackedFloat32Array([90.0]), "float64 array")
	plugin.refresh_rates = [60, "x", null, 120.0]
	assert_eq(backend.get_refresh_rates(), PackedFloat32Array([60.0, 120.0]), "a plain array")


func test_duplicate_rates_are_merged_within_half_a_hertz() -> void:
	# A Pixel 10 through the JavaClassWrapper backend: the 60 Hz mode's
	# alternative 120 repeated the 120 Hz mode, with float noise.
	plugin.refresh_rates = PackedFloat32Array([60.0000038, 120.0000076, 120.0000076, 119.7])
	assert_eq(
		backend.get_refresh_rates(), PackedFloat32Array([60.0000038, 120.0000076]), "one of each"
	)


func test_merge_refresh_rate() -> void:
	var rates := PackedFloat32Array()
	assert_true(DevicePowerBackend.merge_refresh_rate(rates, 60.0000038), "first 60")
	assert_true(DevicePowerBackend.merge_refresh_rate(rates, 120.0000076), "first 120")
	assert_false(DevicePowerBackend.merge_refresh_rate(rates, 120.0000076), "exact repeat")
	assert_false(DevicePowerBackend.merge_refresh_rate(rates, 120.4), "within 0.5 Hz")
	assert_false(DevicePowerBackend.merge_refresh_rate(rates, 59.94), "59.94 is 60")
	assert_true(DevicePowerBackend.merge_refresh_rate(rates, 90.0), "a new rate")
	assert_false(DevicePowerBackend.merge_refresh_rate(rates, NAN), "NaN")
	assert_false(DevicePowerBackend.merge_refresh_rate(rates, 0.0), "zero")
	assert_false(DevicePowerBackend.merge_refresh_rate(rates, -60.0), "negative")
	assert_eq(
		rates, PackedFloat32Array([60.0000038, 120.0000076, 90.0]), "first seen kept, in order"
	)


func test_vote_results() -> void:
	assert_true(backend.vote_frame_rate(120.0), "true")
	assert_eq(plugin.votes, [120.0], "passed through")
	plugin.vote_result = false
	assert_false(backend.vote_frame_rate(60.0), "false")
	plugin.vote_result = 1
	assert_true(backend.vote_frame_rate(60.0), "an int 1 counts")
	plugin.vote_result = null
	assert_false(backend.vote_frame_rate(60.0), "null is not made")
	plugin.vote_result = "yes"
	assert_false(backend.vote_frame_rate(60.0), "nor is a string")


func test_the_vote_needs_android_11() -> void:
	for sdk: int in [24, 29]:
		var old := FakePlugin.new()
		old.sdk_int = sdk
		assert_false(DevicePowerAndroidPluginBackend.new(old).can_vote_frame_rate(), "API %d" % sdk)
		old.free()
	for sdk: int in [30, 31, 37]:
		var current := FakePlugin.new()
		current.sdk_int = sdk
		assert_true(
			DevicePowerAndroidPluginBackend.new(current).can_vote_frame_rate(), "API %d" % sdk
		)
		current.free()


func test_an_unreadable_api_level_leaves_the_vote_to_the_plugin() -> void:
	for sdk: Variant in [null, "29", true, 29.0]:
		var odd := FakePlugin.new()
		odd.sdk_int = sdk
		assert_true(
			DevicePowerAndroidPluginBackend.new(odd).can_vote_frame_rate(),
			"%s is not a level" % [sdk]
		)
		odd.free()


func test_the_facade_does_not_vote_below_android_11() -> void:
	var old := FakePlugin.new()
	old.sdk_int = 29
	old.refresh_rates = PackedFloat32Array([60.0, 90.0])
	power.set_backend(DevicePowerAndroidPluginBackend.new(old))
	Engine.max_fps = 30
	power._process(0.0)
	power.refresh()
	power.vote_frame_rate = false
	assert_eq(old.votes, [], "no vote sent")
	power.set_backend(DevicePowerMockBackend.new())
	old.free()


func test_garbage_rates_are_not_sent() -> void:
	assert_false(backend.vote_frame_rate(NAN), "NaN")
	assert_false(backend.vote_frame_rate(-1.0), "negative")
	assert_false(backend.vote_frame_rate(INF), "infinite")
	assert_eq(plugin.votes, [], "none reached the plugin")


func test_frame_rate_vote_respects_the_plugin_ceiling() -> void:
	assert_false(backend.vote_frame_rate(1001.0), "above the ceiling")
	assert_eq(plugin.votes, [], "the invalid vote must not reach the plugin")
	assert_true(backend.vote_frame_rate(1000.0), "the ceiling is inclusive")
	assert_eq(plugin.votes, [1000.0], "the valid vote reaches the plugin")


func test_request_update_asks_the_plugin_to_refresh() -> void:
	backend.request_update()
	assert_eq(plugin.refreshes, 1)


func test_every_plugin_signal_becomes_changed() -> void:
	var seen := [0]
	backend.changed.connect(func() -> void: seen[0] += 1)
	plugin.emit_signal("power_changed", 0, 1)
	plugin.emit_signal("game_mode_changed", 3)
	plugin.emit_signal("thermal_status_changed", 2)
	plugin.emit_signal("refresh_rates_changed")
	assert_eq(seen[0], 4, "one changed per plugin signal")


func test_an_incompatible_plugin_is_left_alone() -> void:
	var old := FakePlugin.new()
	old.api_version = 2
	var other := DevicePowerAndroidPluginBackend.new(old)
	assert_false(other.is_compatible(), "API 2")
	assert_false(old.is_connected("power_changed", other._on_plugin_signal), "no signals connected")
	old.api_version = true
	assert_false(other.is_compatible(), "a bool version is not 1")
	old.free()


func test_java_method_probe_is_used_for_android_singletons() -> void:
	var singleton := JavaMethodProbe.new()
	assert_false(singleton.has_method(&"getApiVersion"), "not a GDScript method")
	# Attach only for discovery: the fake does not implement native call dispatch.
	var other := DevicePowerAndroidPluginBackend.new(null)
	other._plugin = singleton
	assert_true(other._has_plugin_method(&"getApiVersion"), "registered Java method")
	assert_false(other._has_plugin_method(&"refresh"), "unregistered Java method")


func test_missing_plugin_methods_do_not_log_errors() -> void:
	# A mismatched or older AAR can lack entry points the addon expects.
	var bare := Object.new()
	var other := DevicePowerAndroidPluginBackend.new(bare)
	assert_false(other.is_compatible(), "no getApiVersion")
	assert_eq(other.get_thermal_status(), -1, "no getThermalStatus")
	assert_false(other.vote_frame_rate(60.0), "no voteFrameRate")
	other.request_update()
	bare.free()


func test_the_facade_follows_the_plugins_signals() -> void:
	plugin.refresh_rates = PackedFloat32Array([60.0, 120.0])
	plugin.power_source = 1
	power.set_backend(backend)
	assert_eq(power.get_backend_name(), "android_plugin")
	assert_eq(power.recommended_fps_cap(120.0), 0, "external")
	var before := changes
	plugin.power_source = 0
	plugin.emit_signal("power_changed", 0, 0)
	assert_eq(changes - before, 1, "the signal is read at once")
	assert_eq(power.get_power_source(), Facade.PowerSource.BATTERY, "battery")
	assert_eq(power.recommended_fps_cap(120.0), 60, "battery cap")
	plugin.thermal_status = 3
	plugin.emit_signal("thermal_status_changed", 3)
	assert_eq(power.recommended_fps_cap(120.0), 30, "severe heat")
	plugin.game_mode = 3
	plugin.emit_signal("game_mode_changed", 3)
	assert_eq(power.get_game_mode(), Facade.GameMode.BATTERY, "game mode read on its signal")


func test_the_facade_votes_through_the_plugin() -> void:
	plugin.refresh_rates = PackedFloat32Array([60.0, 120.0])
	power.set_backend(backend)
	assert_eq(plugin.votes.back(), 120.0, "the peak, uncapped")
	Engine.max_fps = 30
	power._process(0.0)
	assert_eq(plugin.votes.back(), 30.0, "the game's cap")


func test_release_disconnects_plugin_signals() -> void:
	var lone: Object = FakePlugin.new()
	var other := DevicePowerAndroidPluginBackend.new(lone)
	assert_eq(_signal_listeners(lone), 4, "one hook per plugin signal")
	other.release()
	assert_eq(_signal_listeners(lone), 0, "every hook dropped")
	lone.emit_signal("power_changed", 0, 0)
	lone.emit_signal("refresh_rates_changed")
	other.release()
	lone.free()


func test_freeing_the_facade_disconnects_plugin_signals() -> void:
	var lone: Object = FakePlugin.new()
	var facade := make_facade()
	facade.set_backend(DevicePowerAndroidPluginBackend.new(lone))
	assert_eq(_signal_listeners(lone), 4, "connected")
	facade.free()
	assert_eq(_signal_listeners(lone), 0, "facade released the backend")
	lone.emit_signal("power_changed", 0, 0)
	lone.free()


func _signal_listeners(target: Object) -> int:
	var count: int = target.get_signal_connection_list(&"power_changed").size()
	count += target.get_signal_connection_list(&"game_mode_changed").size()
	count += target.get_signal_connection_list(&"thermal_status_changed").size()
	count += target.get_signal_connection_list(&"refresh_rates_changed").size()
	return count


func test_the_facade_asks_the_plugin_to_refresh_on_focus() -> void:
	power.set_backend(backend)
	power._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	assert_eq(plugin.refreshes, 1)


func test_reassigning_the_active_plugin_backend_keeps_it_live() -> void:
	plugin.power_source = 1
	plugin.refresh_rates = PackedFloat32Array([60.0, 120.0])
	power.set_backend(backend)
	plugin.votes.clear()
	power.set_backend(backend)
	assert_eq(
		power.get_power_source(),
		Facade.PowerSource.EXTERNAL,
		"re-setting the active backend must not release the plugin"
	)
	assert_eq(_signal_listeners(plugin), 4, "plugin signals stay connected once")
	assert_eq(plugin.votes, [120.0], "active vote is not withdrawn before re-voting")
	var before := changes
	plugin.power_source = 0
	plugin.emit_signal("power_changed", 0, 0)
	assert_eq(changes - before, 1, "plugin signals still reach the facade")
	assert_eq(power.get_power_source(), Facade.PowerSource.BATTERY)
