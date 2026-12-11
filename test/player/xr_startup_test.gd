extends GdUnitTestSuite

## Stands in for an OpenXRInterface: offers `offered` and counts the rates asked of it, which the
## runtime takes at once.
class FakeHeadset:
	extends RefCounted

	var offered: Array = [72.0, 90.0, 120.0]
	var requests: Array[float] = []
	var display_refresh_rate: float = 72.0:
		set(value):
			requests.append(value)
			display_refresh_rate = value

	func get_available_display_refresh_rates() -> Array:
		return offered


var _rate: int = 0


func before_test() -> void:
	_rate = Engine.physics_ticks_per_second
	_forget_requests()


func after_test() -> void:
	Engine.physics_ticks_per_second = _rate
	_forget_requests()


func _forget_requests() -> void:
	XrStartup.offered_rates = []
	XrStartup.asked_rate = 0.0
	XrStartup.asked_at = ""
	XrStartup.refresh_log.clear()
	XrStartup._change_requests = 0


func test_pick_refresh_rate() -> void:
	assert_float(XrStartup.pick_refresh_rate([72.0, 90.0, 120.0], 90.0)).is_equal(90.0)
	assert_float(XrStartup.pick_refresh_rate([72.0, 80.0], 90.0)).is_equal(80.0)
	assert_float(XrStartup.pick_refresh_rate([120.0], 90.0)).is_equal(120.0)
	assert_float(XrStartup.pick_refresh_rate([], 90.0)).is_equal(0.0)


func test_physics_rate_for() -> void:
	assert_int(XrStartup.physics_rate_for(72.0)).is_equal(72)
	assert_int(XrStartup.physics_rate_for(89.97)).is_equal(90)
	assert_int(XrStartup.physics_rate_for(144.0)).is_equal(120)
	assert_int(XrStartup.physics_rate_for(30.0)).is_equal(60)
	assert_int(XrStartup.physics_rate_for(0.0)).is_equal(60)
	assert_int(XrStartup.physics_rate_for(NAN)).is_equal(60)


func test_pick_refresh_rate_ignores_entries_that_are_not_rates() -> void:
	assert_float(XrStartup.pick_refresh_rate([72.0, "90", NAN, -1.0, 120.0], 90.0)).is_equal(72.0)
	assert_float(XrStartup.pick_refresh_rate([null], 90.0)).is_equal(0.0)


func test_reported_rate_sets_the_physics_rate() -> void:
	XrStartup.use_refresh_rate(72.0)
	assert_int(Engine.physics_ticks_per_second).is_equal(72)
	XrStartup.use_refresh_rate(119.9)
	assert_int(Engine.physics_ticks_per_second).is_equal(120)
	XrStartup.use_refresh_rate(0.0)
	assert_int(Engine.physics_ticks_per_second).is_equal(60)


## Guards the suites that run after one that changes the tick rate: the rate they find is the
## project's. XrStartup.start() is not called here, as a machine with an OpenXR runtime would start a
## real session.
func test_no_suite_leaks_a_tick_rate() -> void:
	assert_int(Engine.physics_ticks_per_second).is_equal(60)
	assert_int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second")).is_equal(60)


func test_the_preferred_rate_is_asked_for_when_the_session_begins() -> void:
	var headset := FakeHeadset.new()
	XrStartup.ask_for_rate(headset, 90.0, "begun")
	assert_array(headset.requests).is_equal([90.0])
	assert_array(XrStartup.offered_rates).is_equal([72.0, 90.0, 120.0])
	assert_float(XrStartup.asked_rate).is_equal(90.0)
	assert_str(XrStartup.asked_at).is_equal("begun")
	assert_int(Engine.physics_ticks_per_second).is_equal(90)


## Early in a session the rate can read as the pick before the app has asked for it, and an app that
## never asks runs at the headset's default: the pick is asked for on every moment, once each.
func test_the_pick_is_asked_for_even_when_the_rate_reads_as_it() -> void:
	var headset := FakeHeadset.new()
	headset.display_refresh_rate = 90.0
	headset.requests.clear()
	for moment: String in ["begun", "visible", "focused"]:
		XrStartup.ask_for_rate(headset, 90.0, moment)
	assert_array(headset.requests).is_equal([90.0, 90.0, 90.0])
	assert_str(XrStartup.asked_at).is_equal("focused")


## The list is read again each time: a headset that offers 90 Hz only later gets asked for it then.
func test_the_offered_rates_are_read_again_each_time() -> void:
	var headset := FakeHeadset.new()
	headset.offered = [72.0]
	XrStartup.ask_for_rate(headset, 90.0, "begun")
	assert_array(headset.requests).is_equal([72.0])
	assert_array(XrStartup.offered_rates).is_equal([72.0])
	assert_int(Engine.physics_ticks_per_second).is_equal(72)
	headset.offered = [72.0, 90.0]
	XrStartup.ask_for_rate(headset, 90.0, "visible")
	assert_array(headset.requests).is_equal([72.0, 90.0])
	assert_array(XrStartup.offered_rates).is_equal([72.0, 90.0])
	assert_str(XrStartup.asked_at).is_equal("visible")


func test_nothing_offered_asks_for_nothing() -> void:
	var headset := FakeHeadset.new()
	headset.offered = []
	headset.display_refresh_rate = 0.0
	headset.requests.clear()
	XrStartup.ask_for_rate(headset, 90.0, "begun")
	assert_array(headset.requests).is_empty()
	assert_float(XrStartup.asked_rate).is_equal(0.0)
	assert_str(XrStartup.asked_at).is_empty()
	assert_int(Engine.physics_ticks_per_second).is_equal(60)


## SteamVR and other desktop runtimes often offer no refresh rate list while reporting the headset's
## current rate: physics still matches the reported rate (clamped to MAX_PHYSICS_RATE) without asking.
func test_desktop_runtime_without_offered_rates_still_sets_physics_rate() -> void:
	var headset := FakeHeadset.new()
	headset.offered = []
	headset.display_refresh_rate = 90.0
	headset.requests.clear()
	XrStartup.ask_for_rate(headset, 90.0, "begun")
	assert_array(headset.requests).is_empty()
	assert_int(Engine.physics_ticks_per_second).is_equal(90)
	headset.display_refresh_rate = 144.0
	headset.requests.clear()
	XrStartup.ask_for_rate(headset, 90.0, "focused")
	assert_array(headset.requests).is_empty()
	assert_int(Engine.physics_ticks_per_second).is_equal(XrStartup.MAX_PHYSICS_RATE)


## A change away from the pick is answered with one more request, at most
## XrStartup.MAX_CHANGE_REQUESTS times a session, so the game never fights a runtime that refuses it.
func test_a_change_away_from_the_pick_is_asked_back_a_few_times() -> void:
	var headset := FakeHeadset.new()
	XrStartup.ask_for_rate(headset, 90.0, "begun")
	headset.requests.clear()
	XrStartup.on_rate_changed(headset, 90.0, 90.0)
	assert_array(headset.requests).is_empty()
	for i: int in XrStartup.MAX_CHANGE_REQUESTS + 2:
		headset.display_refresh_rate = 72.0
		headset.requests.clear()
		XrStartup.on_rate_changed(headset, 90.0, 72.0)
		assert_array(headset.requests).is_equal([90.0] if i < XrStartup.MAX_CHANGE_REQUESTS else [] as Array)
	assert_str(XrStartup.asked_at).is_equal("changed")
	assert_float(XrStartup.asked_rate).is_equal(90.0)
	# The session's moments still ask once the change requests are spent.
	headset.requests.clear()
	XrStartup.ask_for_rate(headset, 90.0, "visible")
	XrStartup.ask_for_rate(headset, 90.0, "focused")
	assert_array(headset.requests).is_equal([90.0, 90.0])
	# A new session may ask again.
	XrStartup.ask_for_rate(headset, 90.0, "begun")
	headset.display_refresh_rate = 72.0
	headset.requests.clear()
	XrStartup.on_rate_changed(headset, 90.0, 72.0)
	assert_array(headset.requests).is_equal([90.0])


## Physics follows the rate the headset reports, whatever is asked next.
func test_a_reported_change_sets_the_physics_rate() -> void:
	var headset := FakeHeadset.new()
	headset.offered = [72.0]
	XrStartup.on_rate_changed(headset, 90.0, 72.0)
	assert_int(Engine.physics_ticks_per_second).is_equal(72)
	assert_array(headset.requests).is_empty()


func test_each_step_is_logged() -> void:
	var headset := FakeHeadset.new()
	XrStartup.ask_for_rate(headset, 90.0, "begun")
	headset.display_refresh_rate = 72.0
	XrStartup.on_rate_changed(headset, 90.0, 72.0)
	assert_array(XrStartup.refresh_log).is_equal([
		{"moment": "begun", "before": 72.0, "offered": 3, "preferred": 90.0, "pick": 90.0, "asked": true},
		{"moment": "changed", "before": 72.0, "offered": 3, "preferred": 90.0, "pick": 90.0, "asked": true},
	])
	for i: int in XrStartup.MAX_LOG + 5:
		XrStartup.ask_for_rate(headset, 90.0, "visible")
	assert_int(XrStartup.refresh_log.size()).is_equal(XrStartup.MAX_LOG)
	assert_str(XrStartup.refresh_log[0]["moment"]).is_equal("visible")


## The OpenXR signal's handler, with the engine's own OpenXR interface, which a headless run never
## initializes: physics follows the reported rate and the step is logged.
func test_the_refresh_rate_signal_sets_physics_and_logs_the_change() -> void:
	XrStartup._on_refresh_rate_changed(90.0)
	assert_int(Engine.physics_ticks_per_second).is_equal(90)
	assert_object(XRServer.find_interface("OpenXR")).is_not_null()
	assert_int(XrStartup.refresh_log.size()).is_equal(1)
	assert_str(XrStartup.refresh_log[0]["moment"]).is_equal("changed")
	assert_float(XrStartup.refresh_log[0]["before"]).is_equal(90.0)
