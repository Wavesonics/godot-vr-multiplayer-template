extends GdUnitTestSuite

const STEP := 0.05
const G := 9.8
const START := 100.0


## Heights of a head that stands still for `still_before` samples, falls `drop` metres in free fall,
## then stands still for `still_after` samples.
func _fall(top: float, drop: float, still_before: int = 4, still_after: int = 6) -> Array[float]:
	var heights: Array[float] = []
	for i: int in still_before:
		heights.append(top)
	var t := STEP
	while 0.5 * G * t * t < drop:
		heights.append(top - 0.5 * G * t * t)
		t += STEP
	for i: int in still_after:
		heights.append(top - drop)
	return heights


func _push_all(tracker: FallTracker, heights: Array[float], start: float = START) -> Array[float]:
	var results: Array[float] = []
	for i: int in heights.size():
		results.append(tracker.push(heights[i], start + i * STEP))
	return results


func _landings(results: Array[float]) -> Array[float]:
	return results.filter(func(speed: float) -> bool: return speed != 0.0)


func test_a_four_metre_drop_lands_once() -> void:
	var tracker := FallTracker.new()
	var heights := _fall(5.6, 4.0)
	var results := _push_all(tracker, heights)
	var landings := _landings(results)
	assert_array(landings).has_size(1)
	assert_float(landings[0]).is_between(8.0, 9.5)
	# The fall ends on the sample after the first one at the bottom, or the one after that if the last
	# sample in the air was still well above the floor.
	var bottom := heights.find(5.6 - 4.0)
	assert_bool(results[bottom + 1] != 0.0 or results[bottom + 2] != 0.0).is_true()


func test_a_landing_that_bounces_up_still_counts() -> void:
	var tracker := FallTracker.new()
	var heights := _fall(5.6, 4.0)
	var bottom := heights.find(5.6 - 4.0)
	heights[bottom] += 0.1
	var landings := _landings(_push_all(tracker, heights))
	assert_array(landings).has_size(1)
	assert_float(landings[0]).is_between(8.0, 9.5)


func test_walking_down_a_ramp_never_lands() -> void:
	var tracker := FallTracker.new()
	var heights: Array[float] = []
	for i: int in 60:
		heights.append(10.0 - 2.0 * STEP * i)
	for i: int in 6:
		heights.append(heights.back())
	assert_array(_landings(_push_all(tracker, heights))).is_empty()


func test_ducking_never_lands() -> void:
	var tracker := FallTracker.new()
	var heights: Array[float] = [1.6, 1.6, 1.6]
	# 0.8 m in 0.3 s, then up again.
	for i: int in range(1, 7):
		heights.append(1.6 - 0.8 * i / 6.0)
	for i: int in 4:
		heights.append(0.8)
	for i: int in range(1, 7):
		heights.append(0.8 + 0.8 * i / 6.0)
	assert_array(_landings(_push_all(tracker, heights))).is_empty()


func test_rising_fast_never_lands() -> void:
	var tracker := FallTracker.new()
	var heights: Array[float] = []
	for i: int in 30:
		heights.append(1.6 + 12.0 * STEP * i)
	for i: int in 6:
		heights.append(heights.back())
	# A second climb, at 8 m/s.
	for i: int in 10:
		heights.append(heights.back() + 0.4)
	assert_array(_landings(_push_all(tracker, heights))).is_empty()


func test_a_single_sample_far_below_is_not_a_fall() -> void:
	var tracker := FallTracker.new()
	var heights: Array[float] = [31.6, 31.6, 31.6, 1.6, 1.6, 1.6, 1.6, 1.6]
	assert_array(_landings(_push_all(tracker, heights))).is_empty()


## The head lands during the gap, so without the reset the first sample after it would end the fall.
func test_a_long_gap_mid_fall_resets() -> void:
	var tracker := FallTracker.new()
	var heights := _fall(20.0, 15.0)
	var gap_at := heights.size() - 6
	var results: Array[float] = []
	for i: int in heights.size():
		var at := START + i * STEP + (0.6 if i >= gap_at else 0.0)
		results.append(tracker.push(heights[i], at))
	assert_float(heights[gap_at - 1]).is_greater(heights[gap_at] + 0.5)
	assert_array(_landings(results)).is_empty()


func test_reset_mid_fall_forgets_it() -> void:
	var tracker := FallTracker.new()
	var heights := _fall(20.0, 15.0)
	var results: Array[float] = []
	for i: int in heights.size():
		# The last sample in the air.
		if i == heights.size() - 7:
			tracker.reset()
		results.append(tracker.push(heights[i], START + i * STEP))
	assert_array(_landings(results)).is_empty()


func test_a_non_finite_height_resets() -> void:
	var tracker := FallTracker.new()
	var heights := _fall(20.0, 15.0)
	var results: Array[float] = []
	for i: int in heights.size():
		if i == heights.size() - 7:
			assert_float(tracker.push(NAN, START + (i - 0.5) * STEP)).is_equal(0.0)
		results.append(tracker.push(heights[i], START + i * STEP))
	assert_array(_landings(results)).is_empty()


## A host that falls behind runs several physics frames at once, all in the same millisecond.
func test_samples_too_close_together_are_passed_over() -> void:
	var tracker := FallTracker.new()
	var heights := _fall(5.6, 4.0)
	var results: Array[float] = []
	for i: int in heights.size():
		results.append(tracker.push(heights[i], START + i * STEP))
		results.append(tracker.push(heights[i], START + i * STEP + 0.0005))
	var landings := _landings(results)
	assert_array(landings).has_size(1)
	assert_float(landings[0]).is_between(8.0, 9.5)


func test_a_clock_going_back_resets() -> void:
	var tracker := FallTracker.new()
	var heights := _fall(20.0, 15.0)
	var results: Array[float] = []
	for i: int in heights.size():
		var at := START + i * STEP - (1.0 if i >= heights.size() - 6 else 0.0)
		results.append(tracker.push(heights[i], at))
	assert_array(_landings(results)).is_empty()


## The player host's own body gets a sample every physics frame.
func test_sixty_hertz_matches_twenty() -> void:
	var tracker := FallTracker.new()
	var landings: Array[float] = []
	var t := 0.0
	var dt := 1.0 / 60.0
	for i: int in 300:
		var fallen := 0.0 if t < 0.2 else minf(0.5 * G * (t - 0.2) * (t - 0.2), 4.0)
		var speed := tracker.push(5.6 - fallen, START + t)
		if speed != 0.0:
			landings.append(speed)
		t += dt
	assert_array(landings).has_size(1)
	assert_float(landings[0]).is_between(8.0, 9.5)


## A player host's own body is sampled at the headset's refresh rate.
func test_headset_rates_match_sixty() -> void:
	for rate: float in [72.0, 90.0, 120.0]:
		var tracker := FallTracker.new()
		var landings: Array[float] = []
		var steps := roundi(5.0 * rate)
		for i: int in steps:
			var t := i / rate
			var fallen := 0.0 if t < 0.2 else minf(0.5 * G * (t - 0.2) * (t - 0.2), 4.0)
			var speed := tracker.push(5.6 - fallen, START + t)
			if speed != 0.0:
				landings.append(speed)
		assert_array(landings).has_size(1)
		assert_float(landings[0]).is_between(8.0, 9.5)
		_assert_harmless(_push_samples(FallTracker.new(), _ramp(rate)))


## Samples bunched by network jitter do not inflate the landing speed.
func test_jittered_arrivals() -> void:
	var tracker := FallTracker.new()
	var heights := _fall(5.6, 4.0)
	var results: Array[float] = []
	for i: int in heights.size():
		# Every other sample arrives one 60 Hz frame late.
		var late := (1.0 / 60.0) if i % 2 == 1 else 0.0
		results.append(tracker.push(heights[i], START + i * STEP + late))
	var landings := _landings(results)
	assert_array(landings).has_size(1)
	assert_float(landings[0]).is_between(7.5, 9.5)


## Arrival times and heights of a head walking down the arena's ramp: 1.4 m/s down over 4 m, then
## standing at the bottom.
func _ramp(rate: float) -> Array[Vector2]:
	var samples: Array[Vector2] = []
	var count := ceili(4.0 / 1.4 * rate)
	for i: int in count + 1:
		samples.append(Vector2(i / rate, 5.6 - minf(1.4 * i / rate, 4.0)))
	for i: int in ceili(0.3 * rate):
		samples.append(Vector2((count + 1 + i) / rate, 1.6))
	return samples


func _push_samples(tracker: FallTracker, samples: Array[Vector2]) -> Array[float]:
	var results: Array[float] = []
	for sample: Vector2 in samples:
		results.append(tracker.push(sample.y, START + sample.x))
	return results


## Every landing at or under the safe speed of the default tuning, so none of them hurts.
func _assert_harmless(results: Array[float]) -> void:
	for speed: float in results:
		assert_float(speed).is_less_equal(7.0)


## After a stall, three pose packets arrive 2 ms apart.
func test_a_burst_of_packets_on_the_ramp_does_not_hurt() -> void:
	for at: float in [0.15, 0.5, 0.85]:
		var samples := _ramp(20.0)
		var first := int(samples.size() * at)
		for k: int in 3:
			samples[first + k].x = samples[first + 2].x + 0.002 * k
		_assert_harmless(_push_samples(FallTracker.new(), samples))


## A player host after a frame hitch runs its physics frames back to back, 2 ms apart.
func test_catch_up_frames_on_the_ramp_do_not_hurt() -> void:
	for first: int in [20, 80, 140]:
		var samples := _ramp(60.0)
		for k: int in 4:
			samples[first + k].x = samples[first + 3].x + 0.002 * k
		_assert_harmless(_push_samples(FallTracker.new(), samples))


## Samples of a head falling 4 m from rest at `rate`, held at the bottom for 0.3 s.
func _drop(rate: float) -> Array[Vector2]:
	var samples: Array[Vector2] = []
	for i: int in ceili(1.5 * rate):
		var t := i / rate
		var fallen := 0.0 if t < 0.2 else minf(0.5 * G * (t - 0.2) * (t - 0.2), 4.0)
		samples.append(Vector2(t, 5.6 - fallen))
	return samples


## Frames a stall holds up in _stall_halfway(). The first reading after it carries one or two frames
## of descent over at least 13 frames' time, under LANDED_SPEED halfway down a 4 m fall.
const STALLED_FRAMES := 14


## A stall halfway down: the samples of STALLED_FRAMES frames come in together, after the last of them
## was due, so the first reading after the stall is slow and the next one fast.
func _stall_halfway(samples: Array[Vector2]) -> Array[Vector2]:
	var count := STALLED_FRAMES
	var first := 0
	while samples[first].y > 5.6 - 2.0:
		first += 1
	for k: int in count:
		samples[first + k].x = samples[first + count - 1].x + 0.0001 * k
	return samples


## A player host's main thread stalls, then its missed physics frames run back to back.
func test_a_frame_stall_mid_fall_still_lands() -> void:
	for rate: float in [72.0, 90.0, 120.0]:
		var landings := _landings(_push_samples(FallTracker.new(), _stall_halfway(_drop(rate))))
		assert_array(landings).has_size(1)
		assert_float(landings[0]).is_between(8.0, 9.5)


## A 3 m fall onto the arena's ramp, then walking down it with the head descending at 1.4 m/s. The
## landing counts at touchdown, not at the foot of the ramp.
func test_landing_on_a_ramp_and_walking_down_it_lands_at_touchdown() -> void:
	for rate: float in [20.0, 72.0, 90.0, 120.0]:
		var fall_time := sqrt(2.0 * 3.0 / G)
		var touchdown := 0.2 + fall_time
		var samples: Array[Vector2] = []
		for i: int in ceili(3.5 * rate):
			var t := i / rate
			var height := 7.6
			if t > 0.2:
				height -= minf(0.5 * G * (t - 0.2) * (t - 0.2), 3.0)
			if t > touchdown:
				height -= minf(1.4 * (t - touchdown), 2.0)
			samples.append(Vector2(t, height))
		var results := _push_samples(FallTracker.new(), samples)
		var landed_at := -1.0
		for i: int in results.size():
			if results[i] != 0.0:
				assert_float(landed_at).override_failure_message("landed twice at %d Hz" % rate).is_equal(-1.0)
				landed_at = samples[i].x
				assert_float(results[i]).is_between(7.0, 8.0)
		assert_float(landed_at - touchdown).override_failure_message("landed at %.3f s, %d Hz" % [landed_at, rate]).is_between(0.0, 0.15)


func test_reports_each_judged_slow_reading_once() -> void:
	var tracker := FallTracker.new()
	assert_dict(tracker.take_report()).is_empty()
	var samples := _stall_halfway(_drop(90.0))
	var reports: Array[Dictionary] = []
	var landing := 0.0
	for sample: Vector2 in samples:
		var speed := tracker.push(sample.y, START + sample.x)
		if speed != 0.0:
			landing = speed
		var report := tracker.take_report()
		if not report.is_empty():
			reports.append(report)
	assert_int(reports.size()).is_equal(2)
	assert_bool(reports[0]["confirmed"]).is_false()
	assert_float(reports[0]["drop"]).is_between(1.9, 2.1)
	assert_bool(reports[1]["confirmed"]).is_true()
	assert_float(reports[1]["drop"]).is_equal_approx(4.0, 0.01)
	assert_float(reports[1]["speed"]).is_equal(landing)
	assert_float(reports[1]["peak"]).is_greater_equal(landing)
	assert_float(reports[1]["elapsed"]).is_greater(0.0)


## Tracking corrects itself by 1.2 m over two samples part-way down.
func test_a_tracking_snap_on_the_ramp_does_not_hurt() -> void:
	var samples := _ramp(20.0)
	for i: int in range(20, samples.size()):
		samples[i].y = maxf(samples[i].y - (0.6 if i == 20 else 1.2), 1.6)
	_assert_harmless(_push_samples(FallTracker.new(), samples))


func test_a_fall_with_arrival_jitter_still_lands() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for attempt: int in 5:
		var tracker := FallTracker.new()
		var heights := _fall(5.6, 4.0)
		var results: Array[float] = []
		for i: int in heights.size():
			results.append(tracker.push(heights[i], START + i * STEP + rng.randf_range(-0.015, 0.015)))
		var landings := _landings(results)
		assert_array(landings).has_size(1)
		assert_float(landings[0]).is_between(8.0, 9.5)


## The tracker's gravity bounds the landing speed, so a project with stronger gravity gets harder falls.
func test_gravity_is_the_given_one() -> void:
	var heights: Array[float] = [5.6, 5.6, 5.6, 5.6]
	var t := STEP
	while 0.5 * 20.0 * t * t < 4.0:
		heights.append(5.6 - 0.5 * 20.0 * t * t)
		t += STEP
	for i: int in 6:
		heights.append(1.6)
	var strong := _landings(_push_all(FallTracker.new(20.0), heights))
	assert_array(strong).has_size(1)
	assert_float(strong[0]).is_between(11.0, 13.0)
	var earth := _landings(_push_all(FallTracker.new(), heights))
	assert_array(earth).has_size(1)
	assert_float(earth[0]).is_less_equal(sqrt(2.0 * 9.8 * 4.0) + 0.01)
