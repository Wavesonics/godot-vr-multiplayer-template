extends SessionHarness

var host_port := TestPorts.at(33500)
## Never the real ServerAdvertiser.DEFAULT_PORT.
var lan_port := TestPorts.at(33501)


func _assert_shape(report: Dictionary) -> void:
	assert_array(report.keys()).contains_exactly_in_any_order([
			"platform", "renderer", "xr", "refresh_rate", "physics_rate", "refresh_rates_offered",
			"refresh_rate_asked", "refresh_rate_asked_at", "refresh_log", "preferred_refresh_rate", "opus",
			"mic_permission", "mic_input", "lan_listening", "lan_advertising"])
	assert_int(typeof(report.platform)).is_equal(TYPE_STRING)
	assert_int(typeof(report.renderer)).is_equal(TYPE_STRING)
	assert_int(typeof(report.xr)).is_equal(TYPE_BOOL)
	assert_int(typeof(report.refresh_rate)).is_equal(TYPE_FLOAT)
	assert_int(typeof(report.physics_rate)).is_equal(TYPE_INT)
	assert_int(typeof(report.refresh_rates_offered)).is_equal(TYPE_ARRAY)
	assert_int(typeof(report.refresh_rate_asked)).is_equal(TYPE_FLOAT)
	assert_int(typeof(report.refresh_rate_asked_at)).is_equal(TYPE_STRING)
	assert_int(typeof(report.refresh_log)).is_equal(TYPE_ARRAY)
	assert_int(typeof(report.preferred_refresh_rate)).is_equal(TYPE_FLOAT)
	assert_int(typeof(report.opus)).is_equal(TYPE_BOOL)
	assert_int(typeof(report.mic_permission)).is_equal(TYPE_STRING)
	assert_int(typeof(report.mic_input)).is_equal(TYPE_BOOL)
	assert_int(typeof(report.lan_listening)).is_equal(TYPE_BOOL)
	assert_int(typeof(report.lan_advertising)).is_equal(TYPE_BOOL)


func test_headless_report() -> void:
	var report := DeviceReport.collect(_new_session())
	_assert_shape(report)
	assert_str(report.platform).is_equal(OS.get_name())
	assert_bool(report.xr).is_false()
	assert_int(report.physics_rate).is_equal(Engine.physics_ticks_per_second)
	assert_bool(report.opus).is_true()
	assert_str(report.mic_permission).is_equal("n/a")
	assert_bool(report.mic_input).is_false()
	assert_bool(report.lan_listening).is_false()
	assert_bool(report.lan_advertising).is_false()


func test_without_a_session() -> void:
	var report := DeviceReport.collect(null)
	_assert_shape(report)
	assert_bool(report.lan_listening).is_false()
	assert_bool(report.lan_advertising).is_false()


func test_a_hosted_game_on_the_lan_is_advertising() -> void:
	var session: GameSession = _new_session()
	session.advertise_lan = true
	session.lan_port = lan_port
	assert_int(session.host(host_port, true)).is_equal(OK)
	assert_bool(DeviceReport.collect(session).lan_advertising).is_true()


func test_the_menu_room_board_is_listening() -> void:
	var session: GameSession = _new_session()
	session.advertise_lan = true
	session.lan_port = lan_port
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	var report := DeviceReport.collect(session)
	assert_bool(report.lan_listening).is_true()
	assert_bool(report.lan_advertising).is_false()


func test_the_line_holds_the_report_as_json() -> void:
	var session: GameSession = _new_session()
	var line := DeviceReport.line(session)
	assert_str(line).starts_with("DEVICE_REPORT {")
	var parsed: Variant = JSON.parse_string(line.trim_prefix("DEVICE_REPORT "))
	assert_bool(parsed is Dictionary).is_true()
	assert_bool((parsed as Dictionary).has("mic_permission")).is_true()


## Reported as the session holds it on Android; everywhere else there is no such permission.
func test_mic_permission_is_not_applicable_off_android() -> void:
	var session: GameSession = _new_session()
	session.mic_permission = GameSession.MIC_DENIED
	var expected := GameSession.MIC_DENIED if OS.get_name() == "Android" else "n/a"
	assert_str(DeviceReport.collect(session).mic_permission).is_equal(expected)


## What XrStartup last read from the headset and asked of it.
func test_the_refresh_rate_requests_are_reported() -> void:
	var saved := [XrStartup.offered_rates, XrStartup.asked_rate, XrStartup.asked_at, XrStartup.refresh_log.duplicate()]
	var entry := {"moment": "begun", "before": 72.0, "offered": 2, "preferred": 90.0, "pick": 90.0, "asked": true}
	XrStartup.refresh_log.assign([entry])
	XrStartup.offered_rates = [72.0, 90.0]
	XrStartup.asked_rate = 90.0
	XrStartup.asked_at = "focused"
	var report := DeviceReport.collect(null)
	XrStartup.offered_rates = saved[0]
	XrStartup.asked_rate = saved[1]
	XrStartup.asked_at = saved[2]
	XrStartup.refresh_log.assign(saved[3])
	assert_array(report.refresh_rates_offered).is_equal([72.0, 90.0])
	assert_float(report.refresh_rate_asked).is_equal(90.0)
	assert_str(report.refresh_rate_asked_at).is_equal("focused")
	assert_array(report.refresh_log).is_equal([entry])
	assert_float(report.preferred_refresh_rate).is_equal(XrStartup.preferred_rate())
