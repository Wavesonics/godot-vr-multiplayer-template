extends GdUnitTestSuite

const DELTA := 1.0 / 60.0
## Height of a resting cube's centre on the floor the landing samples come from.
const REST_Y := 0.065


func _at(x: float, y: float = 0.0) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(x, y, 0))


func _run(follower: ItemFollower, from: Transform3D, seconds: float) -> Transform3D:
	var current := from
	for i: int in roundi(seconds / DELTA):
		current = follower.step(current, DELTA)
	return current


func test_first_word_snaps_and_later_ones_ease() -> void:
	var follower := ItemFollower.new()
	assert_bool(follower.sync(_at(1.0), Vector3.ZERO, 0)).is_true()
	assert_vector(follower.step(_at(0.0), DELTA).origin).is_equal(Vector3(1, 0, 0))
	assert_bool(follower.sync(_at(1.5), Vector3.ZERO, 0)).is_true()
	var eased := follower.step(_at(1.0), DELTA).origin.x
	assert_float(eased).is_greater(1.0)
	assert_float(eased).is_less(1.5)


func test_a_jump_past_two_metres_snaps() -> void:
	var follower := ItemFollower.new()
	follower.aim(_at(0.0))
	follower.sync(_at(3.0), Vector3.ZERO, 0)
	assert_vector(follower.step(_at(0.0), DELTA).origin).is_equal(Vector3(3, 0, 0))


func test_syncs_older_than_the_last_rest_or_wake_are_ignored() -> void:
	var follower := ItemFollower.new()
	follower.aim(_at(0.0))
	assert_bool(follower.rest(_at(1.0), 3)).is_true()
	assert_bool(follower.at_rest).is_true()
	# Sent before the rest.
	assert_bool(follower.sync(_at(0.5), Vector3.ONE, 2)).is_false()
	# The server's heartbeat during the rest.
	assert_bool(follower.sync(_at(1.0), Vector3.ZERO, 3)).is_false()
	assert_bool(follower.at_rest).is_true()
	# The wake.
	assert_bool(follower.sync(_at(1.2), Vector3.ONE, 4)).is_true()
	assert_bool(follower.at_rest).is_false()
	# The rest announcement retransmitted after the wake.
	assert_bool(follower.rest(_at(1.0), 3)).is_false()
	assert_bool(follower.at_rest).is_false()
	assert_vector(follower.target.origin).is_equal(Vector3(1.2, 0, 0))


func test_non_finite_words_are_ignored() -> void:
	var follower := ItemFollower.new()
	follower.aim(_at(1.0))
	var nan := Transform3D(Basis.IDENTITY, Vector3(NAN, NAN, NAN))
	assert_bool(follower.sync(nan, Vector3.ZERO, 1)).is_false()
	assert_bool(follower.rest(nan, 1)).is_false()
	assert_vector(follower.target.origin).is_equal(Vector3(1, 0, 0))
	assert_bool(follower.sync(_at(1.0), Vector3(NAN, 0, 0), 1)).is_true()
	assert_bool(follower.step(_at(1.0), DELTA).is_finite()).is_true()


func test_lead_is_at_most_max_lead() -> void:
	var follower := ItemFollower.new()
	follower.aim(_at(0.0))
	follower.sync(_at(0.0), Vector3(2, 0, 0), 0)
	follower.sync(_at(0.0), Vector3(2, 0, 0), 0)
	var shown := _run(follower, _at(0.0), 1.0)
	assert_float(shown.origin.x).is_equal_approx(2.0 * ItemFollower.MAX_LEAD, 0.001)


## Ticks run after the app was paused (on a headset, taken off) for seconds lead no further either,
## so a moving item is not extrapolated through the gap.
func test_a_long_gap_leads_no_further_than_max_lead() -> void:
	var follower := ItemFollower.new()
	follower.aim(_at(0.0))
	follower.sync(_at(0.0), Vector3(2, 0, 0), 0)
	var shown := follower.step(_at(0.0), 30.0)
	for i: int in 8:
		shown = follower.step(shown, DELTA)
	assert_float(shown.origin.x).is_less_equal(2.0 * ItemFollower.MAX_LEAD + 0.001)
	assert_bool(shown.is_finite()).is_true()


func test_no_lead_after_a_bounce_or_when_nearly_still() -> void:
	var follower := ItemFollower.new()
	follower.aim(_at(0.0, 1.0))
	follower.sync(_at(0.0, 0.1), Vector3(0, -4, 0), 0)
	follower.sync(_at(0.0, 0.05), Vector3(0, 3, 0), 0)
	assert_float(_run(follower, _at(0.0, 0.05), 1.0).origin.y).is_equal_approx(0.05, 0.001)
	follower.sync(_at(0.0, 0.2), Vector3(0, 0.05, 0), 0)
	assert_float(_run(follower, _at(0.0, 0.2), 1.0).origin.y).is_equal_approx(0.2, 0.001)


func test_comes_exactly_to_rest() -> void:
	var follower := ItemFollower.new()
	follower.aim(_at(0.0))
	follower.rest(_at(0.5), 1)
	assert_vector(_run(follower, _at(0.0), 2.0).origin).is_equal(Vector3(0.5, 0, 0))


func test_ending_a_hold_guess_returns_to_the_server_and_letting_go_stays() -> void:
	var follower := ItemFollower.new()
	follower.aim(_at(0.0))
	follower.shown(false, false, _at(0.0))
	follower.shown(true, false, _at(1.0))
	assert_vector(follower.shown(false, false, _at(1.0)).origin).is_equal(Vector3.ZERO)
	follower.shown(true, true, _at(2.0))
	assert_vector(follower.shown(false, false, _at(2.0)).origin).is_equal(Vector3(2, 0, 0))
	assert_vector(follower.target.origin).is_equal(Vector3(2, 0, 0))


## The fraction of `motion` from `from` that keeps a cube's centre above REST_Y.
func _floor_clearance(from: Transform3D, motion: Vector3) -> float:
	if from.origin.y <= REST_Y:
		return 0.0
	if motion.y >= 0.0:
		return 1.0
	return minf(1.0, (from.origin.y - REST_Y) / -motion.y)


## Steps `follower` from `from` one 60 Hz tick at a time through `ticks`, taking each sync of
## `syncs` ([tick, position, velocity]) after the step of its tick, as a client does. Returns the
## shown position at every tick.
func _follow(follower: ItemFollower, from: Vector3, syncs: Array[Array], ticks: int) -> Array[Vector3]:
	var shown: Array[Vector3] = []
	var current := Transform3D(Basis.IDENTITY, from)
	var next_sync := 0
	for tick: int in ticks:
		current = follower.step(current, DELTA)
		shown.append(current.origin)
		while next_sync < syncs.size() and syncs[next_sync][0] == tick:
			follower.sync(Transform3D(Basis.IDENTITY, syncs[next_sync][1]), syncs[next_sync][2], 1)
			next_sync += 1
	return shown


## Samples a 60 Hz server sent for a cube thrown at (2, 3, 0) m/s, with the sync after the impact
## 4 ticks late. The impact sample is already 2.5 cm inside the floor and still falling.
func test_a_late_sync_after_a_landing_never_shows_the_item_under_the_floor_or_running_back() -> void:
	var syncs: Array[Array] = [
		[0, Vector3(-0.249998, 0.07228, 0), Vector3(2.0, 3.0, 0)],
		[3, Vector3(-0.150331, 0.205465, 0), Vector3(1.990017, 2.495841, 0)],
		[6, Vector3(-0.051162, 0.313527, 0), Vector3(1.980083, 1.994199, 0)],
		[10, Vector3(0.080295, 0.418743, 0), Vector3(1.966916, 1.329236, 0)],
		[13, Vector3(0.178313, 0.468669, 0), Vector3(1.957097, 0.833417, 0)],
		[16, Vector3(0.275842, 0.493885, 0), Vector3(1.947328, 0.340073, 0)],
		[20, Vector3(0.405124, 0.489286, 0), Vector3(1.934378, -0.313891, 0)],
		[23, Vector3(0.501521, 0.457328, 0), Vector3(1.924723, -0.801508, 0)],
		[26, Vector3(0.597437, 0.401071, 0), Vector3(1.915115, -1.286691, 0)],
		[30, Vector3(0.72458, 0.288472, 0), Vector3(1.902379, -1.929836, 0)],
		[33, Vector3(0.819382, 0.175986, 0), Vector3(1.892883, -2.409387, 0)],
		[36, Vector3(0.913711, 0.039603, 0), Vector3(1.883435, -2.886544, 0)],
		[40, Vector3(0.913708, 0.064796, 0), Vector3(-0.000075, -0.000006, 0)],
		[43, Vector3(0.913706, 0.064999, 0), Vector3.ZERO],
	]
	var follower := ItemFollower.new()
	follower.clearance = _floor_clearance
	follower.aim(Transform3D(Basis.IDENTITY, syncs[0][1]))
	var shown := _follow(follower, syncs[0][1], syncs, 80)
	var lowest := INF
	var most_back := 0.0
	for i: int in shown.size():
		lowest = minf(lowest, shown[i].y)
		if i > 0:
			most_back = minf(most_back, shown[i].x - shown[i - 1].x)
	# Where the cube rested before the throw, as item_sync_test measures the floor.
	assert_float(lowest).is_greater_equal(syncs[0][1].y - 0.05)
	assert_float(lowest).is_greater_equal(REST_Y - 0.002)
	assert_float(most_back).is_greater_equal(-0.0001)
	assert_float(shown[-1].distance_to(syncs[-1][1])).is_less(0.005)


## A 60 Hz server's syncs come 3, 3 and then 4 ticks apart. The shown item keeps its speed across
## the late one.
func test_flight_speed_holds_across_a_sync_one_tick_late() -> void:
	var velocity := Vector3(2.0, 0, 0)
	var syncs: Array[Array] = []
	var tick := 0
	var gaps: Array[int] = [3, 3, 4]
	while tick < 120:
		syncs.append([tick, velocity * tick * DELTA, velocity])
		tick += gaps[syncs.size() % gaps.size()]
	var follower := ItemFollower.new()
	follower.aim(_at(0.0))
	var shown := _follow(follower, Vector3.ZERO, syncs, 120)
	var steps: Array[float] = []
	# Past the first half second, which brings the shown item up to speed.
	for i: int in range(30, shown.size()):
		steps.append(shown[i].x - shown[i - 1].x)
	assert_float(steps.min()).is_greater_equal(0.98 * velocity.x * DELTA)
	assert_float(steps.max()).is_less_equal(1.02 * velocity.x * DELTA)
