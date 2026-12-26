# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
extends DevicePowerTestCase

## The facade over a polled backend: reads, signals, the recommendation and
## the frame rate vote.

const Facade := DevicePowerTestCase.FACADE_SCRIPT
const S := Facade.PowerSource
const M := Facade.GameMode


func before_each() -> void:
	super()
	mock.refresh_rates = PackedFloat32Array([60.0, 120.0])
	power.set_backend(mock)
	changes = 0
	mock.votes.clear()
	power._voted = -1.0
	power._vote()


func test_set_backend_reads_and_emits_once() -> void:
	var fresh := make_facade()
	var before := changes
	fresh.set_backend(mock)
	assert_eq(changes - before, 1, "set_backend emits once")
	assert_eq(fresh.get_backend_name(), "mock")
	assert_eq(fresh.get_peak_refresh_rate(), 120.0, "the peak")

	var replacement := DevicePowerMockBackend.new()
	replacement.refresh_rates = PackedFloat32Array([60.0, 119.75])
	fresh.set_backend(replacement)
	assert_eq(changes - before, 2, "replacing the backend emits once more")
	assert_eq(fresh.get_refresh_rates(), replacement.refresh_rates, "rates from the new backend")
	assert_eq(fresh.get_peak_refresh_rate(), 119.75, "peak from the new backend")
	assert_eq(replacement.votes, [119.75] as Array[float], "vote uses the new peak")
	fresh.free()


func test_unknown_state_imposes_no_cap() -> void:
	assert_eq(typeof(power.recommended_fps_cap(120.0)), TYPE_INT, "the cap is an int")
	assert_eq(power.recommended_fps_cap(120.0), 0, "unknown state, no cap")
	assert_eq(mock.votes, [120.0] as Array[float], "an uncapped game votes the peak")


func test_an_unchanged_poll_is_silent() -> void:
	power.refresh()
	assert_eq(changes, 0, "no signal")
	assert_eq(mock.votes.size(), 1, "the vote is not resent")


func test_unplugging_and_plugging_in() -> void:
	mock.power_source = S.BATTERY
	power.refresh()
	assert_eq(changes, 1, "unplugging emits")
	assert_eq(power.get_power_source(), S.BATTERY, "reads the source")
	assert_eq(power.recommended_fps_cap(120.0), 60, "battery cap")
	mock.power_source = S.EXTERNAL
	power.refresh()
	assert_eq(changes, 2, "plugging in emits")
	assert_eq(power.recommended_fps_cap(120.0), 0, "external, uncapped")


func test_the_vote_follows_the_games_cap() -> void:
	Engine.max_fps = 60
	power._process(0.0)
	assert_eq(mock.votes.back(), 60.0, "votes the game's cap within a frame")
	Engine.max_fps = 30
	power._process(0.0)
	assert_eq(mock.votes.back(), 30.0, "a menu cap is voted too")
	Engine.max_fps = 0
	power._process(0.0)
	assert_eq(mock.votes.back(), 120.0, "uncapped votes the peak again")


func test_a_cap_above_the_peak_votes_the_peak() -> void:
	# Some games set a huge max_fps to mean "uncapped". The Android plugin
	# refuses a vote above 1000 and keeps the last one it made, so voting the
	# cap itself would leave a menu's 30 in force for the rest of the game.
	Engine.max_fps = 30
	power._process(0.0)
	assert_eq(mock.votes.back(), 30.0, "the menu's cap")
	Engine.max_fps = 5000
	power._process(0.0)
	assert_eq(mock.votes.back(), 120.0, "the panel's peak, not 5000")


func test_a_cap_between_the_panels_rates_votes_the_next_rate_up() -> void:
	# A Pixel 10 (60/120 Hz, Android 17) asked for 90 draws at 60, holding
	# the game below its own cap. Asked for 120 it draws at 120 and the game
	# runs at its 90.
	for case in [[90, 120.0], [72, 120.0], [100, 120.0], [45, 60.0], [50, 60.0], [40, 40.0]]:
		Engine.max_fps = case[0]
		power._process(0.0)
		assert_eq(mock.votes.back(), case[1], "a cap of %d" % case[0])
	Engine.max_fps = 30
	power._process(0.0)
	assert_eq(mock.votes.back(), 30.0, "a menu's 30 is shown evenly and stays 30")
	mock.refresh_rates = PackedFloat32Array([90.0])
	power.refresh()
	Engine.max_fps = 60
	power._process(0.0)
	assert_eq(mock.votes.back(), 90.0, "60 on a panel fixed at 90 votes 90, as paced_cap() does")
	Engine.max_fps = 45
	power._process(0.0)
	assert_eq(mock.votes.back(), 45.0, "45 is half of 90")


func test_resuming_resends_the_vote_and_asks_for_an_update() -> void:
	var before := mock.votes.size()
	power._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	assert_eq(mock.votes.size(), before + 1, "resuming resends the vote")
	assert_eq(mock.update_requests, 1, "and asks the backend to re-read")


func test_losing_focus_does_not_reread_or_revote() -> void:
	var votes := mock.votes.size()
	power._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	power._notification(Node.NOTIFICATION_ENTER_TREE)
	assert_eq(mock.update_requests, 0, "only resume and focus-in re-read")
	assert_eq(mock.votes.size(), votes, "and neither re-votes")


func test_a_change_handler_cap_is_what_gets_voted() -> void:
	# The handler applies the recommendation to Engine.max_fps. The vote has
	# to see that value in the same refresh: voting first would ask the
	# display for the previous cap (the panel's peak) for a frame.
	power.changed.connect(func() -> void: Engine.max_fps = power.recommended_fps_cap(120.0))
	mock.votes.clear()
	mock.power_source = S.BATTERY
	power.refresh()
	assert_eq(Engine.max_fps, 60, "the handler applied the battery cap")
	assert_eq(mock.votes, [60.0] as Array[float], "and that cap was voted, not the old peak")
	mock.power_source = S.EXTERNAL
	power._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	assert_eq(mock.votes.back(), 120.0, "resume votes the cap the handler just applied")


func test_a_polled_backend_notices_a_refresh_rate_change_without_focus() -> void:
	mock.refresh_rates = PackedFloat32Array([60.0])
	power.refresh()
	var before := changes
	mock.refresh_rates = PackedFloat32Array([144.0])
	power.refresh()
	assert_eq(changes - before, 1, "a poll sees the new rate")
	assert_eq(power.get_peak_refresh_rate(), 144.0, "peak")
	mock.power_source = S.BATTERY
	power.refresh()
	assert_eq(power.recommended_fps_cap(144.0), 72, "60 paces up to 72 on 144 Hz")


func test_float_noise_in_the_refresh_rate_does_not_flap() -> void:
	var initial := PackedFloat32Array([60.0, 60.625])
	mock.refresh_rates = initial
	power.refresh()
	var before := changes
	# 60.25 is close to both old rates, but 59.6875 is only close to 60.
	mock.refresh_rates = PackedFloat32Array([60.25, 59.6875])
	power.refresh()
	assert_eq(changes - before, 0, "both rates still have a distinct match")
	assert_eq(power.get_refresh_rates(), initial, "keep the original reading")
	var updated := PackedFloat32Array([60.25, 59.375])
	mock.refresh_rates = updated
	power.refresh()
	assert_eq(changes - before, 1, "a rate outside the tolerance still emits")
	assert_eq(power.get_refresh_rates(), updated, "report new rates in backend order")


func test_a_failed_vote_is_retried_on_polls_not_every_frame() -> void:
	mock.vote_ok = false
	Engine.max_fps = 60
	power._process(0.0)
	var before := mock.votes.size()
	power._process(0.0)
	power._process(0.0)
	assert_eq(mock.votes.size(), before, "not every frame")
	mock.vote_ok = true
	power.refresh()
	assert_eq(mock.votes.size(), before + 1, "a poll retries it")
	power.refresh()
	assert_eq(mock.votes.size(), before + 1, "and stops once it is made")


func test_returning_to_the_last_made_vote_after_a_failed_one_resends_it() -> void:
	# The plugin keeps a rate it could not apply and applies it when the
	# surface is created or changed, so the failed 30 replaced the 120 there.
	assert_eq(mock.votes, [120.0] as Array[float], "the peak was voted")
	mock.vote_ok = false
	Engine.max_fps = 30
	power._process(0.0)
	assert_eq(mock.votes.back(), 30.0, "a menu cap was tried and failed")
	mock.vote_ok = true
	Engine.max_fps = 0
	power._process(0.0)
	assert_eq(mock.votes.back(), 120.0, "the peak is asked for again, not assumed")
	assert_eq(mock.votes.size(), 3, "vote, failed vote, vote")


func test_polls_happen_on_the_interval() -> void:
	mock.power_source = S.BATTERY
	power._process(power.poll_interval * 0.5)
	assert_eq(changes, 0, "not yet")
	power._process(power.poll_interval * 0.6)
	assert_eq(changes, 1, "polled")


func test_vote_frame_rate_off_withdraws_the_vote_and_sends_nothing_more() -> void:
	assert_eq(mock.votes.size(), 1, "a vote was made")
	power.vote_frame_rate = false
	assert_eq(mock.votes[-1], 0.0, "turning it off withdraws the vote")
	Engine.max_fps = 45
	power._process(0.0)
	power.refresh()
	power._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	assert_eq(mock.votes.size(), 2, "nothing after the withdrawal")
	power.vote_frame_rate = false
	assert_eq(mock.votes.size(), 2, "setting it off again sends nothing")


func test_vote_frame_rate_back_on_votes_at_once() -> void:
	power.vote_frame_rate = false
	Engine.max_fps = 40
	power.vote_frame_rate = true
	assert_eq(mock.votes[-1], 40.0, "the current cap, without waiting for a frame")
	assert_eq(mock.votes.size(), 3, "vote, withdrawal, vote")


func test_vote_frame_rate_off_withdraws_a_vote_that_reported_failure() -> void:
	# The plugin keeps a rate it could not apply yet and applies it later.
	mock.vote_ok = false
	Engine.max_fps = 40
	power._process(0.0)
	assert_eq(mock.votes[-1], 40.0, "tried")
	power.vote_frame_rate = false
	assert_eq(mock.votes[-1], 0.0, "withdrawn anyway")
	var after_disable := mock.votes.size()
	power._process(0.0)
	power._process(0.0)
	assert_eq(mock.votes.size(), after_disable, "failed withdrawal is not retried every frame")
	mock.vote_ok = true
	power.refresh()
	assert_eq(mock.votes.size(), after_disable + 1, "a poll retries the failed withdrawal")
	assert_eq(mock.votes[-1], 0.0, "poll retried the zero-rate withdrawal")
	power.refresh()
	power._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	assert_eq(mock.votes.size(), after_disable + 1, "stops retrying once the withdrawal succeeds")

	# Also verify resume retries a failed withdrawal when no poll happened first.
	Engine.max_fps = 0
	var backend := DevicePowerMockBackend.new()
	backend.refresh_rates = PackedFloat32Array([120.0])
	var facade := make_facade()
	facade.set_backend(backend)
	backend.vote_ok = false
	facade.vote_frame_rate = false
	assert_eq(backend.votes, [120.0, 0.0] as Array[float], "initial withdrawal failed")
	backend.vote_ok = true
	facade._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	assert_eq(
		backend.votes, [120.0, 0.0, 0.0] as Array[float], "resume retries the failed withdrawal"
	)
	facade.set_backend(DevicePowerNullBackend.new())
	assert_eq(backend.votes.size(), 3, "detach does not repeat a confirmed withdrawal")
	facade.free()


func test_vote_frame_rate_off_before_any_vote_sends_nothing() -> void:
	var fresh := Facade.new()
	var quiet := DevicePowerMockBackend.new()
	fresh.vote_frame_rate = false
	fresh.set_backend(quiet)
	fresh.vote_frame_rate = false
	assert_eq(quiet.votes.size(), 0, "never voted, nothing to withdraw")
	fresh.free()


func test_a_polled_backends_game_mode_is_read_on_focus_only() -> void:
	mock.game_mode = M.BATTERY
	power.refresh()
	assert_eq(power.get_game_mode(), M.UNSUPPORTED, "a poll does not read the game mode")
	power._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	assert_eq(power.get_game_mode(), M.BATTERY, "focus reads it")
	assert_eq(power.recommended_fps_cap(120.0), 30, "battery mode")
	mock.game_mode = M.PERFORMANCE
	power._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	assert_eq(power.recommended_fps_cap(0.0), 120, "performance uses the peak")


func test_a_saver_that_is_not_a_bool_reads_as_unknown() -> void:
	mock.power_saver = 1
	power.refresh()
	assert_null(power.is_power_saver_enabled(), "an int saver is unknown")
	assert_eq(changes, 0, "and changes nothing")
	mock.power_saver = true
	power.refresh()
	assert_eq(power.is_power_saver_enabled(), true, "reads the saver")
	assert_eq(changes, 1, "a saver change emits")


func test_out_of_range_backend_values_are_unknown() -> void:
	mock.power_source = 7
	mock.game_mode = 99
	mock.thermal_status = 42
	power._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	assert_eq(power.get_power_source(), S.UNKNOWN, "source")
	assert_eq(power.get_game_mode(), M.UNSUPPORTED, "game mode")
	assert_eq(power.get_thermal_status(), Facade.ThermalStatus.UNKNOWN, "thermal")


func test_garbage_refresh_rates_are_unknown() -> void:
	var bad := DevicePowerMockBackend.new()
	bad.refresh_rates = PackedFloat32Array([NAN, -5.0])
	var broken := make_facade()
	broken.set_backend(bad)
	assert_eq(broken.get_peak_refresh_rate(), 0.0, "no peak")
	assert_eq(broken.get_refresh_rates().size(), 0, "dropped")
	assert_eq(bad.votes, [0.0] as Array[float], "nothing known: the vote is withdrawn")
	broken.free()

	var absurd := DevicePowerMockBackend.new()
	absurd.game_mode = M.PERFORMANCE
	absurd.refresh_rates = PackedFloat32Array([1.0e30, 3.4e38])
	var facade := make_facade()
	facade.set_backend(absurd)
	assert_eq(facade.get_peak_refresh_rate(), 0.0, "absurd rates produce no peak")
	assert_eq(facade.get_refresh_rates(), PackedFloat32Array(), "absurd rates are dropped")
	assert_eq(absurd.votes, [0.0] as Array[float], "absurd peak withdraws the vote")
	assert_eq(
		facade.recommended_fps_cap(120.0),
		120,
		"performance mode falls back to the caller's refresh rate"
	)

	absurd.refresh_rates = PackedFloat32Array([1.0e30, 120.0])
	facade.refresh()
	assert_eq(facade.get_peak_refresh_rate(), 120.0, "real rate remains the peak")
	assert_eq(
		facade.get_refresh_rates(),
		PackedFloat32Array([120.0]),
		"absurd rate is skipped beside a real one"
	)
	assert_eq(absurd.votes.back(), 120.0, "vote uses the real peak")
	facade.free()


func test_the_null_backend_imposes_nothing() -> void:
	var plain := make_facade()
	plain.set_backend(DevicePowerNullBackend.new())
	assert_eq(plain.get_power_source(), S.UNKNOWN, "source")
	assert_eq(plain.get_game_mode(), M.UNSUPPORTED, "game mode")
	assert_eq(plain.get_thermal_status(), Facade.ThermalStatus.UNKNOWN, "thermal")
	assert_eq(plain.recommended_fps_cap(120.0), 0, "no cap")
	assert_eq(plain.get_peak_refresh_rate(), 0.0, "no peak")
	plain.free()


func test_the_recommendation_is_paced_to_a_fixed_90_hz_panel() -> void:
	# Battery keeps 90 (60 cannot be paced there); Battery game mode gets 30.
	var tab_mock := DevicePowerMockBackend.new()
	tab_mock.refresh_rates = PackedFloat32Array([90.0])
	tab_mock.power_source = S.BATTERY
	var tab := make_facade()
	tab.set_backend(tab_mock)
	assert_eq(tab.recommended_fps_cap(90.0), 90, "battery")
	tab_mock.game_mode = M.BATTERY
	tab._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	assert_eq(tab.recommended_fps_cap(90.0), 30, "battery game mode")
	tab_mock.game_mode = M.STANDARD
	tab._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	tab_mock.power_source = S.EXTERNAL
	tab.refresh()
	assert_eq(tab.recommended_fps_cap(90.0), 0, "external, uncapped")
	tab.free()


func test_a_pushing_backend_is_read_on_its_signal() -> void:
	var pusher := DevicePowerMockBackend.new()
	pusher.push = true
	var facade := make_facade()
	facade.set_backend(pusher)
	var before := changes
	pusher.power_source = S.BATTERY
	pusher.game_mode = M.BATTERY
	pusher.push_change()
	assert_eq(changes - before, 1, "one signal for the push")
	assert_eq(facade.get_power_source(), S.BATTERY, "source read on the push")
	assert_eq(facade.get_game_mode(), M.BATTERY, "a pushing backend's game mode is read every time")
	facade.free()


func test_a_pushing_backend_is_polled_only_as_a_safety_net() -> void:
	var pusher := DevicePowerMockBackend.new()
	pusher.push = true
	var facade := make_facade()
	facade.set_backend(pusher)
	var before := changes
	pusher.power_source = S.BATTERY
	facade._process(facade.poll_interval * 2.0)
	assert_eq(changes - before, 0, "the normal poll interval does not apply")
	facade._process(facade.safety_poll_interval)
	assert_eq(changes - before, 1, "the safety poll does")
	facade.safety_poll_interval = 0.0
	pusher.power_source = S.EXTERNAL
	facade._process(1000.0)
	assert_eq(changes - before, 1, "0 turns the safety poll off")
	facade.free()


func test_freeing_the_facade_disconnects_the_backend() -> void:
	var backend := DevicePowerMockBackend.new()
	backend.refresh_rates = PackedFloat32Array([120.0])
	var facade := make_facade()
	facade.set_backend(backend)
	assert_eq(backend.changed.get_connections().size(), 1, "connected")
	facade.free()
	assert_eq(backend.votes, [120.0, 0.0] as Array[float], "freeing withdraws the vote")
	assert_eq(backend.changed.get_connections().size(), 0, "freed facade drops it")
	backend.changed.emit()


func test_replacing_the_backend_disconnects_the_old_one() -> void:
	var first := DevicePowerMockBackend.new()
	first.push = true
	first.refresh_rates = PackedFloat32Array([120.0])
	first.vote_ok = false
	var facade := make_facade()
	facade.set_backend(first)
	facade.set_backend(DevicePowerNullBackend.new())
	assert_eq(first.votes, [120.0, 0.0] as Array[float], "replacing withdraws even a pending vote")
	var before := changes
	first.push_change()
	assert_eq(changes - before, 0, "the old backend is no longer heard")
	facade.free()

	for accepted: bool in [false, true]:
		var backend := DevicePowerMockBackend.new()
		backend.refresh_rates = PackedFloat32Array([120.0])
		facade = make_facade()
		facade.set_backend(backend)
		backend.vote_ok = accepted
		backend.refresh_rates.clear()
		facade.refresh()
		assert_eq(backend.votes, [120.0, 0.0] as Array[float], "zero-rate vote attempted")
		backend.vote_ok = true
		facade.set_backend(DevicePowerNullBackend.new())
		if accepted:
			assert_eq(backend.votes.size(), 2, "do not repeat a successful withdrawal")
		else:
			assert_eq(backend.votes, [120.0, 0.0, 0.0] as Array[float], "retry before release")
		facade.free()
