extends GdUnitTestSuite

const EPSILON := Vector3(0.001, 0.001, 0.001)

var t: VelocityTracker

func before_test() -> void:
	t = VelocityTracker.new()

func _push_steady(count: int, start_x: float) -> void:
	for i: int in count:
		t.push(Vector3(start_x + 0.1 * i, 0, 0), 0.1)

func test_fewer_than_two_pushes_is_zero() -> void:
	assert_vector(t.velocity()).is_equal(Vector3.ZERO)
	t.push(Vector3(1, 2, 3), 0.1)
	assert_vector(t.velocity()).is_equal(Vector3.ZERO)

func test_steady_motion_gives_its_speed() -> void:
	_push_steady(5, 0.0)
	assert_vector(t.velocity()).is_equal_approx(Vector3(1, 0, 0), EPSILON)

func test_only_last_samples_count() -> void:
	t.push(Vector3(0, 50, 0), 0.1)
	t.push(Vector3(0, -50, 0), 0.1)
	t.push(Vector3(20, 0, 0), 0.1)
	_push_steady(5, 0.0)
	assert_vector(t.velocity()).is_equal_approx(Vector3(1, 0, 0), EPSILON)

func test_zero_delta_push_is_ignored() -> void:
	t.push(Vector3(0, 0, 0), 0.1)
	t.push(Vector3(0.1, 0, 0), 0.1)
	t.push(Vector3(99, 99, 99), 0.0)
	t.push(Vector3(0.2, 0, 0), 0.1)
	assert_vector(t.velocity()).is_equal_approx(Vector3(1, 0, 0), EPSILON)

func test_reset_returns_to_zero() -> void:
	_push_steady(5, 0.0)
	t.reset()
	assert_vector(t.velocity()).is_equal(Vector3.ZERO)
	t.push(Vector3(5, 5, 5), 0.1)
	assert_vector(t.velocity()).is_equal(Vector3.ZERO)

## A hand speeding up at 9 m/s/s for 1/3 s, sampled at `rate`: the velocity the tracker gives at the end.
func _throw_at(rate: int) -> Vector3:
	var tracker := VelocityTracker.new()
	var steps := roundi(rate / 3.0)
	for i: int in steps + 1:
		var t := float(i) / rate
		tracker.push(Vector3(0.5 * 9.0 * t * t, 0, 0), 1.0 / rate)
	return tracker.velocity()

func test_a_throw_is_as_fast_at_any_rate() -> void:
	var at_sixty := _throw_at(60)
	# The mean over the window behind the release: 9 m/s/s at half a window before 1/3 s.
	assert_float(at_sixty.x).is_equal_approx(9.0 * (1.0 / 3.0 - VelocityTracker.WINDOW / 2.0), 0.001)
	for rate: int in [72, 90, 120]:
		assert_vector(_throw_at(rate)).is_equal_approx(at_sixty, Vector3(0.05, 0.001, 0.001))

func test_the_window_is_a_time() -> void:
	for rate: int in [60, 120]:
		t.reset()
		t.push(Vector3(0, 50, 0), 1.0 / rate)
		var samples := ceili(VelocityTracker.WINDOW * rate) + 1
		for i: int in samples:
			t.push(Vector3(float(i) / rate, 0, 0), 1.0 / rate)
		assert_vector(t.velocity()).is_equal_approx(Vector3(1, 0, 0), EPSILON)
