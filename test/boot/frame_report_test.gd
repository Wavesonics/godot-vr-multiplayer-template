extends SessionHarness

var test_port := TestPorts.at(33510)


func _keys() -> Array:
	return ["fps", "frame_ms_avg", "frame_ms_worst", "physics_ms_avg", "physics_ms_worst", "players"]


func test_averages_and_worst_frame_over_the_window() -> void:
	var report: FrameReport = auto_free(FrameReport.new())
	report.add_frame(0.010)
	report.add_frame(0.030)
	report.add_frame(0.020)
	var taken := report.take()
	assert_array(taken.keys()).contains_exactly_in_any_order(_keys())
	assert_float(taken.frame_ms_avg).is_equal_approx(20.0, 0.01)
	assert_float(taken.frame_ms_worst).is_equal_approx(30.0, 0.01)
	assert_int(taken.players).is_equal(0)


## Three frames in 0.06 s: 50 frames per second, from the window itself.
func test_fps_comes_from_the_frames_in_the_window() -> void:
	var report: FrameReport = auto_free(FrameReport.new())
	report.add_frame(0.010)
	report.add_frame(0.030)
	report.add_frame(0.020)
	assert_float(report.take().fps).is_equal_approx(50.0, 0.01)


func test_averages_and_worst_physics_tick_over_the_window() -> void:
	var report: FrameReport = auto_free(FrameReport.new())
	report.add_tick(0.002)
	report.add_tick(0.004)
	report.add_tick(0.003)
	var taken := report.take()
	assert_float(taken.physics_ms_avg).is_equal_approx(3.0, 0.01)
	assert_float(taken.physics_ms_worst).is_equal_approx(4.0, 0.01)


func test_each_window_starts_afresh() -> void:
	var report: FrameReport = auto_free(FrameReport.new())
	report.add_frame(0.100)
	report.add_tick(0.050)
	report.take()
	report.add_frame(0.010)
	report.add_tick(0.001)
	var second := report.take()
	assert_float(second.frame_ms_worst).is_equal_approx(10.0, 0.01)
	assert_float(second.physics_ms_worst).is_equal_approx(1.0, 0.01)
	var empty := report.take()
	for key: String in ["fps", "frame_ms_avg", "frame_ms_worst", "physics_ms_avg", "physics_ms_worst"]:
		assert_float(empty[key]).is_equal(0.0)


## The first frame, which carries startup, opens the first window and is not counted; nor are ticks
## before it. A line comes once a window has run INTERVAL seconds, and the next window starts then.
func test_the_update_rule() -> void:
	var report: FrameReport = auto_free(FrameReport.new())
	report.add_tick(0.5)
	assert_str(report.advance(2.0, 100.0)).is_empty()
	report.add_tick(0.002)
	assert_str(report.advance(0.016, 105.0)).is_empty()
	var line := report.advance(0.020, 100.0 + FrameReport.INTERVAL)
	assert_str(line).starts_with(FrameReport.PREFIX)
	var parsed: Dictionary = JSON.parse_string(line.trim_prefix(FrameReport.PREFIX))
	assert_float(parsed.frame_ms_worst).is_equal_approx(20.0, 0.01)
	assert_float(parsed.frame_ms_avg).is_equal_approx(18.0, 0.01)
	assert_float(parsed.physics_ms_worst).is_equal_approx(2.0, 0.01)
	assert_str(report.advance(0.016, 100.0 + FrameReport.INTERVAL * 2.0 - 0.1)).is_empty()
	assert_str(report.advance(0.016, 100.0 + FrameReport.INTERVAL * 2.0)).starts_with(FrameReport.PREFIX)


## In the tree, the report times its physics ticks by itself.
func test_times_physics_ticks_in_the_tree() -> void:
	var report: FrameReport = auto_free(FrameReport.new())
	add_child(report)
	for i: int in 5:
		await get_tree().physics_frame
	assert_int(report.tick_count()).is_greater_equal(4)


func test_counts_the_session_players() -> void:
	var clients := await _start(test_port, ["Ada", "Bob"] as Array[String])
	var report: FrameReport = auto_free(FrameReport.new())
	report.session = clients[0]
	assert_int(report.take().players).is_equal(2)


func test_the_line_holds_the_report_as_json() -> void:
	var report: FrameReport = auto_free(FrameReport.new())
	report.add_frame(0.016)
	var line := report.take_line()
	assert_str(line).starts_with("FRAME_REPORT {")
	var parsed: Variant = JSON.parse_string(line.trim_prefix("FRAME_REPORT "))
	assert_bool(parsed is Dictionary).is_true()
	assert_array((parsed as Dictionary).keys()).contains_exactly_in_any_order(_keys())
