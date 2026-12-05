extends SessionHarness

## A player host alone in the arena, its own rig's XRToolsPlayerBody doing the moving and the falling,
## off the Lookout, whose top is 4 m up. The head is wherever the rig puts the camera, as on a headset.

const RATES := [[72], [90], [120]]
const LEFT := 0
const RIGHT := 1
## On the Lookout, 0.4 m from its west edge.
const ON_LOOKOUT := Vector3(6.0, 4.0, -2.4)
## A main thread stall, in milliseconds, of the size a Quest's FRAME_REPORT shows as its worst frame.
## The frame after it runs the missed physics steps back to back, within a millisecond.
const STALL_MSEC := 90

var _rate: int = 0


func before_test() -> void:
	_rate = Engine.physics_ticks_per_second


func after_test() -> void:
	Engine.physics_ticks_per_second = _rate
	TestButtons.clear()
	await super()


## A player host alone in the arena at `rate`, standing on the Lookout. Its body.
func _on_lookout(port: int, rate: int) -> Player:
	Engine.physics_ticks_per_second = rate
	await get_tree().physics_frame
	var host := _new_session()
	host.start_level = &"arena"
	assert_int(host.host(port, false)).is_equal(OK)
	await _poll(func() -> bool: return _own_body(host) != null)
	await _seconds(Player.EXPECTED_JUMP_WINDOW + 0.2)
	var body := _own_body(host)
	body.teleport(Transform3D(Basis.IDENTITY, ON_LOOKOUT))
	await _seconds(1.0)
	assert_float(_feet(body).y).is_equal_approx(4.0, 0.02)
	return body


## Walks west off the Lookout with the left stick, or jumps off it walking, then stands for a second
## on the floor. With `stall_after_drop`, the main thread stalls STALL_MSEC once, when the head has
## come that far down from where it started.
func _go_off(body: Player, jump: bool, stall_after_drop: float = INF) -> void:
	var start := body.head_pose.origin.y
	var stalled := false
	TestButtons.stick(body, LEFT, Vector2(-1, 0))
	if jump:
		TestButtons.press(body, RIGHT, "ax_button")
	while _feet(body).y > 0.05:
		await get_tree().physics_frame
		if body.head_pose.origin.y > start + 0.05:
			TestButtons.release(body, RIGHT, "ax_button")
		if not stalled and body.head_pose.origin.y < start - stall_after_drop:
			stalled = true
			OS.delay_msec(STALL_MSEC)
	TestButtons.stick(body, LEFT, Vector2.ZERO)
	TestButtons.release(body, RIGHT, "ax_button")
	await _seconds(1.0)
	assert_float(_feet(body).y).is_equal_approx(0.0, 0.02)


func _assert_hurt_by_four_metres(body: Player) -> void:
	var info := body.info()
	assert_int(info.health).is_between(TestScenarios.FOUR_METRE_FALL_HEALTH_MIN, TestScenarios.FOUR_METRE_FALL_HEALTH_MAX)
	assert_int(info.deaths).is_equal(0)


func test_walking_off_the_lookout_hurts() -> void:
	var body := await _on_lookout(TestPorts.at(34800), 90)
	await _go_off(body, false)
	_assert_hurt_by_four_metres(body)


## A jump adds about half a metre to the drop, which stays within the range a 4 m fall gives.
func test_jumping_off_the_lookout_hurts() -> void:
	var body := await _on_lookout(TestPorts.at(34801), 90)
	await _go_off(body, true)
	_assert_hurt_by_four_metres(body)


## A stall halfway down gives the tracker one slow reading in mid-air, then a burst of steps.
func test_a_stall_halfway_down_still_hurts(rate: int, test_parameters := RATES) -> void:
	var body := await _on_lookout(TestPorts.at(34802) + RATES.find([rate]), rate)
	await _go_off(body, true, 2.2)
	_assert_hurt_by_four_metres(body)
