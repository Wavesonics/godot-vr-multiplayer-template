extends SessionHarness

## Above the button's center, where Ada's fingertip is for a request made in code: in touch for the
## server, but clear of her hand toucher, which would otherwise ask as well.
const NEAR := Vector3(0, 0.12, 0)
## From the button's center to where a pressing fingertip starts and where it stops.
const PRESS_FROM := Vector3(0, 0, 0.35)

var _ada: Node = null
var _bob: Node = null
var _ada_id: int = 0
var _bob_id: int = 0
var _all: Array[Node] = []
## Per session, what each signal of the test button carried: [peer, hand] for `touched`, the peer
## for `touch_shown` and `pressed`.
var _touched: Dictionary[Node, Array] = {}
var _shown: Dictionary[Node, Array] = {}
var _pressed: Dictionary[Node, Array] = {}
var _rate: int = 0


func before_test() -> void:
	_rate = Engine.physics_ticks_per_second


func after_test() -> void:
	Engine.physics_ticks_per_second = _rate
	await super()


func _begin(port: int) -> void:
	var clients := await _start(port, ["Ada", "Bob"] as Array[String], &"test_room")
	_ada = clients[0]
	_bob = clients[1]
	_ada_id = _id(_ada)
	_bob_id = _id(_bob)
	_all = [_server()]
	_all.append_array(clients)
	for session: Node in _all:
		_record(session)


func _record(session: Node) -> void:
	_touched[session] = []
	_shown[session] = []
	_pressed[session] = []
	var touchable := _touchable(session)
	touchable.touched.connect(func(peer: int, hand: int) -> void: _touched[session].append([peer, hand]))
	touchable.touch_shown.connect(func(peer: int) -> void: _shown[session].append(peer))
	_button(session).pressed.connect(func(peer: int) -> void: _pressed[session].append(peer))


func _button(session: Node) -> PushButton:
	return session.get_level().get_node("TestButton") as PushButton


func _touchable(session: Node) -> Touchable:
	return _button(session).get_node("Touchable") as Touchable


func _center() -> Vector3:
	return _touchable(_server()).global_position


## How many times each session's signal fired, in the order of _all.
func _counts(per_session: Dictionary[Node, Array]) -> Array[int]:
	var result: Array[int] = []
	for session: Node in _all:
		result.append(per_session[session].size())
	return result


func _ada_tip_at(tip: Vector3, move_head: bool = true) -> void:
	TestScenarios.tip_at(_own_body(_ada), 1, tip, move_head)


func _ada_tip_settled(tip: Vector3) -> void:
	assert_bool(await TestScenarios.tip_settled(_own_body(_ada), _server().get_body(_ada_id), 1, tip)).is_true()


func _ask(serial: int, contact: int = 0) -> void:
	_touchable(_ada)._ask_touch.rpc_id(1, serial, 1, contact)


func _local_touchable(parent: Node, at: Vector3, count: Array[int]) -> Touchable:
	return TestScenarios.local_touchable(parent, at, count)


func test_touch_reaches_every_peer() -> void:
	await _begin(TestPorts.at(32700))
	_hold_rig_still(_ada)
	await _ada_tip_settled(_center() + NEAR)
	_touchable(_ada).request_touch(1)
	await _seconds(0.3)
	assert_array(_touched[_server()]).is_equal([[_ada_id, 1]])
	assert_array(_counts(_touched)).is_equal([1, 0, 0])
	assert_array(_counts(_shown)).is_equal([1, 1, 1])
	assert_array(_pressed[_server()]).is_equal([_ada_id])
	assert_array(_counts(_pressed)).is_equal([1, 0, 0])


func test_touches_a_client_cannot_make() -> void:
	await _begin(TestPorts.at(32701))
	_hold_rig_still(_ada)
	var server := _server()
	var serial: int = _ada.get_level().serial
	var log := TestErrorLog.start()

	await _ada_tip_settled(_center() + Vector3(2, 0, 0))
	_ask(serial)
	await _seconds(0.3)
	assert_array(_counts(_touched)).is_equal([0, 0, 0])

	await _ada_tip_settled(_center() + NEAR)
	server.get_player(_ada_id).alive = false
	_ask(serial)
	await _seconds(0.3)
	assert_array(_counts(_touched)).is_equal([0, 0, 0])
	server.get_player(_ada_id).alive = true

	_ask(serial - 1)
	await _seconds(0.3)
	assert_array(_counts(_touched)).is_equal([0, 0, 0])

	_button(server).enabled = false
	_ask(serial)
	await _seconds(0.3)
	assert_array(_counts(_touched)).is_equal([0, 0, 0])
	_button(server).enabled = true

	_button(server).local_only = true
	_ask(serial)
	await _seconds(0.3)
	assert_array(_counts(_touched)).is_equal([0, 0, 0])
	_button(server).local_only = false

	_ask(serial)
	await _seconds(0.05)
	_ask(serial)
	await _seconds(0.3)
	log.stop()
	assert_array(_counts(_touched)).is_equal([1, 0, 0])
	assert_array(_counts(_shown)).is_equal([1, 1, 1])
	assert_array(log.errors()).is_empty()


func test_one_touch_per_contact() -> void:
	await _begin(TestPorts.at(32705))
	_hold_rig_still(_ada)
	var serial: int = _ada.get_level().serial
	await _ada_tip_settled(_center() + NEAR)
	_ask(serial, 7)
	await _seconds(0.5)
	_ask(serial, 7)
	await _seconds(0.5)
	assert_array(_counts(_touched)).is_equal([1, 0, 0])
	_ask(serial, 8)
	await _seconds(0.3)
	assert_array(_counts(_touched)).is_equal([2, 0, 0])


func test_touch_flood_is_capped() -> void:
	await _begin(TestPorts.at(32702))
	_hold_rig_still(_ada)
	var serial: int = _ada.get_level().serial
	await _ada_tip_settled(_center() + NEAR)
	for i: int in 100:
		_ask(serial)
	await _seconds(0.3)
	assert_array(_counts(_touched)).is_equal([1, 0, 0])
	await _seconds(1.0)
	_ask(serial)
	await _seconds(0.3)
	assert_array(_counts(_touched)).is_equal([2, 0, 0])


## Ada's hand is on the button and only her copy is local_only, so a request reaching the server
## would be accepted.
func test_local_only_touch_stays_local() -> void:
	await _begin(TestPorts.at(32703))
	_hold_rig_still(_ada)
	await _ada_tip_settled(_center() + NEAR)
	_button(_ada).local_only = true
	_touchable(_ada).request_touch(1)
	await _seconds(0.3)
	assert_array(_touched[_ada]).is_equal([[_ada_id, 1]])
	assert_array(_counts(_touched)).is_equal([0, 1, 0])
	assert_array(_counts(_shown)).is_equal([0, 1, 0])
	assert_array(_counts(_pressed)).is_equal([0, 1, 0])


func test_local_only_touch_needs_no_session() -> void:
	var log := TestErrorLog.start()
	var touchable := Touchable.new()
	touchable.local_only = true
	add_child(touchable)
	var seen: Array = []
	touchable.touched.connect(func(peer: int, hand: int) -> void: seen.append(["touched", peer, hand]))
	touchable.touch_shown.connect(func(peer: int) -> void: seen.append(["shown", peer]))
	touchable.request_touch(0)
	log.stop()
	var me := touchable.multiplayer.get_unique_id()
	touchable.free()
	assert_array(seen).is_equal([["touched", me, 0], ["shown", me]])
	assert_array(log.errors()).is_empty()


## The fingertip moves onto the button at `speed` and stops at its center. The server's smoothed
## view of the hand trails it, yet the request made at contact is the one accepted, well before the
## toucher would ask again.
func _press_at(speed: float) -> void:
	_hold_rig_still(_ada)
	var toucher := TestHands.toucher(_own_body(_ada), 1)
	var press := await TestScenarios.press_button(toucher, _own_body(_ada), _server().get_body(_ada_id), 1,
			_touchable(_server()), _center() + PRESS_FROM, speed)
	assert_bool(press["settled"]).is_true()
	var contact_at: float = press["contact_at"]
	var accepted_at: Array[float] = press["accepted_at"]
	assert_float(contact_at).is_less(INF)
	assert_int(accepted_at.size()).is_equal(1)
	if accepted_at.size() == 1:
		assert_float(accepted_at[0] - contact_at).is_less(HandToucher.RETRY_EVERY - 0.05)
	assert_array(_counts(_touched)).is_equal([1, 0, 0])


func test_press_at_half_a_metre_a_second() -> void:
	await _begin(TestPorts.at(32706))
	await _press_at(0.5)


func test_press_at_a_metre_a_second() -> void:
	await _begin(TestPorts.at(32707))
	await _press_at(1.0)


## The server's copy of Ada stops following her poses, so it refuses her touch until it catches up;
## the toucher keeps asking while the hand stays on the button, and stops once a touch is accepted.
func test_refused_touch_is_retried_while_in_contact() -> void:
	await _begin(TestPorts.at(32708))
	_hold_rig_still(_ada)
	var toucher := TestHands.toucher(_own_body(_ada), 1)
	var center := _center()
	await _ada_tip_settled(center + Vector3(0, 0, 0.4))
	var server_body: Player = _server().get_body(_ada_id)
	server_body.set_physics_process(false)
	_ada_tip_at(center + Vector3(0, 0, 0.03), false)
	await _seconds(0.6)
	assert_array(toucher.touching()).is_equal([_touchable(_ada)])
	assert_array(_counts(_touched)).is_equal([0, 0, 0])

	server_body.set_physics_process(true)
	await _seconds(0.6)
	assert_array(toucher.touching()).is_equal([_touchable(_ada)])
	assert_array(_counts(_touched)).is_equal([1, 0, 0])
	await _seconds(1.0)
	assert_array(_counts(_touched)).is_equal([1, 0, 0])
	assert_array(_counts(_shown)).is_equal([1, 1, 1])


## Runs on the real rig in the windowed runner, its body left to move. The rig settles after the
## head jump before the hand-only moves, which do not disturb it.
func test_hand_toucher_requests_on_contact() -> void:
	const APPROACH := Vector3(0, 0.2, 0)
	await _begin(TestPorts.at(32704))
	var toucher := TestHands.toucher(_own_body(_ada), 1)
	var center := _center()
	_ada_tip_at(center + APPROACH)
	await _seconds(TestHands.LEAD + 1.5)
	_ada_tip_at(center + APPROACH, false)
	await _seconds(0.3)
	assert_array(toucher.touching()).is_empty()
	assert_array(_counts(_touched)).is_equal([0, 0, 0])

	_ada_tip_at(center, false)
	await _seconds(0.3)
	assert_array(toucher.touching()).is_equal([_touchable(_ada)])
	assert_array(_touched[_server()]).is_equal([[_ada_id, 1]])

	await _seconds(0.5)
	assert_array(_counts(_touched)).is_equal([1, 0, 0])

	_ada_tip_at(center + APPROACH, false)
	await _seconds(0.5)
	assert_array(toucher.touching()).is_empty()
	_ada_tip_at(center, false)
	await _seconds(0.3)
	assert_array(_counts(_touched)).is_equal([2, 0, 0])
	assert_array(_counts(_shown)).is_equal([2, 2, 2])


## A wrist panel on Bob's body exists on Ada's machine too; her hand must not press her copy of it.
func test_hand_toucher_skips_local_only_controls_of_others() -> void:
	await _begin(TestPorts.at(32709))
	_hold_rig_still(_ada)
	var toucher := TestHands.toucher(_own_body(_ada), 1)
	var spot := _center() + Vector3(0.5, 0, 0)
	var away := spot + Vector3(0, 0.25, 0)
	await _ada_tip_settled(away)
	var bobs: Array[int] = [0]
	var bobs_panel := _local_touchable(_ada.get_body(_bob_id), spot, bobs)
	var own: Array[int] = [0]
	var own_panel := _local_touchable(_own_body(_ada), spot + Vector3(0.3, 0, 0), own)
	await _seconds(0.5)

	_ada_tip_at(spot, false)
	await _seconds(0.3)
	assert_array(toucher.touching()).is_equal([bobs_panel])
	assert_int(bobs[0]).is_equal(0)

	_ada_tip_at(spot + Vector3(0.3, 0, 0), false)
	await _seconds(0.3)
	assert_array(toucher.touching()).is_equal([own_panel])
	assert_int(own[0]).is_equal(1)
	assert_int(bobs[0]).is_equal(0)


## A local_only control in the level, on no player's body, as a roster board's mute buttons are: the
## local player's hand presses its own machine's copy, and nothing reaches any other peer.
func test_hand_toucher_presses_local_only_controls_in_the_world() -> void:
	await _begin(TestPorts.at(32712))
	_hold_rig_still(_ada)
	var toucher := TestHands.toucher(_own_body(_ada), 1)
	var spot := _center() + Vector3(0.5, 0, 0)
	await _ada_tip_settled(spot + Vector3(0, 0.25, 0))
	var counts: Dictionary[Node, Array] = {}
	var controls: Dictionary[Node, Touchable] = {}
	for session: Node in _all:
		var count: Array[int] = [0]
		counts[session] = count
		controls[session] = _local_touchable(session.get_level(), spot, count)
	await _seconds(0.5)

	_ada_tip_at(spot, false)
	await _seconds(0.3)
	assert_array(toucher.touching()).is_equal([controls[_ada]])
	assert_array(_all.map(func(s: Node) -> int: return counts[s][0])).is_equal([0, 1, 0])


## A control that appears where the hand already rests, as a level loading with a button at the
## hand would, is not pressed until the hand leaves and comes back.
func test_control_appearing_at_the_hand_is_not_pressed() -> void:
	await _begin(TestPorts.at(32710))
	_hold_rig_still(_ada)
	var toucher := TestHands.toucher(_own_body(_ada), 1)
	var spot := _center() + Vector3(0.5, 0, 0)
	await _ada_tip_settled(spot)
	var result := await TestScenarios.appear_at_hand(toucher, _own_body(_ada), 1, spot)
	assert_array(result["touching"]).is_equal([result["panel"]])
	assert_int(result["resting"]).is_equal(0)
	assert_array(result["left"]).is_empty()
	assert_int(result["returned"]).is_equal(1)


## Seconds of physics a new touchable settles for, starting at `rate` and switching to `then_rate`
## after `switch_after` seconds of it.
func _settle_seconds(rate: int, then_rate: int = 0, switch_after: float = INF) -> float:
	Engine.physics_ticks_per_second = rate
	await get_tree().physics_frame
	var touchable := Touchable.new()
	add_child(touchable)
	var elapsed := 0.0
	var frames := 0
	while HandToucher.is_settling(touchable) and frames < 1000:
		if then_rate > 0 and elapsed >= switch_after:
			Engine.physics_ticks_per_second = then_rate
		await get_tree().physics_frame
		elapsed += 1.0 / Engine.physics_ticks_per_second
		frames += 1
	touchable.free()
	return elapsed


## A touchable entering the tree settles for the same time, give or take a frame, at any tick rate.
func test_settling_lasts_the_same_time_at_any_rate() -> void:
	for rate: int in [60, 90, 120]:
		assert_float(await _settle_seconds(rate)).is_between(0.25, 0.35)


## The headset can change its rate while a touchable settles. A drop never shortens the settle; a
## rise can lengthen it by the extra frames the higher rate asks for.
func test_settling_survives_a_rate_change() -> void:
	assert_float(await _settle_seconds(120, 72, 0.15)).is_between(0.25, 0.35)
	assert_float(await _settle_seconds(72, 120, 0.15)).is_between(0.25, 0.4)


## Sets Ada's right hand pose as given, scale included, on her rig's controller or her body.
func _set_ada_hand(pose: Transform3D) -> void:
	var body := _own_body(_ada)
	var controller := body.get_node_or_null("XROrigin3D/RightController") as Node3D
	if controller != null:
		controller.global_transform = pose
	else:
		body.right_pose = pose


## Ada sends a hand pose whose basis is scaled by SCALE, aimed at the button from HAND_OFF away. Her
## raw hand is far enough past arm's reach that the server's copy snaps to every pose and is clamped
## to HAND_OFF from the button, where a fingertip scaled by SCALE would land on the button. The server
## keeps only the rotation of a received basis, and TouchRules.tip_of() ignores scale as well.
func test_scaled_hand_pose_does_not_reach() -> void:
	const SCALE := 25.0
	const HAND_OFF := 2.0
	await _begin(TestPorts.at(32711))
	_hold_rig_still(_ada)
	var center := _center()
	var serial: int = _ada.get_level().serial
	var head := center + Vector3(HAND_OFF - PoseRules.ARM_REACH, 0, 0)
	var raw := head + Vector3(3.5, 0, 0)
	var clamped := center + Vector3(HAND_OFF, 0, 0)
	var basis := Basis.looking_at(Vector3.LEFT).scaled(Vector3(SCALE, SCALE, SCALE))
	assert_float(clamped.distance_to(Transform3D(basis, clamped) * TouchRules.TIP_OFFSET)).is_equal_approx(HAND_OFF, 0.001)
	_set_ada_hand(Transform3D(basis, raw))
	TestHands.place_head(_own_body(_ada), head)
	var server_body: Player = _server().get_body(_ada_id)
	# The server keeps only the rotation of a received basis, so the scale never reaches it; what
	# arrives is the pose itself, at the far place it was sent from.
	var arrived := func() -> bool:
		var hand := server_body.hand(1)
		return server_body.right_pose.origin.distance_to(raw) < 0.05 \
				and hand.global_position.distance_to(clamped) < 0.05 and server_body.reach_trusted()
	var deadline := Clock.now() + Player.EXPECTED_JUMP_WINDOW + PoseRules.JUMP_PENALTY + 2.0
	while not arrived.call() and Clock.now() < deadline:
		await await_idle_frame()
	assert_bool(arrived.call()).is_true()
	assert_float(server_body.hand(1).global_basis.x.length()).is_equal_approx(1.0, 0.01)
	_ask(serial)
	await _seconds(0.3)
	assert_array(_counts(_touched)).is_equal([0, 0, 0])


## An announcement for an earlier contact, or any touch_shown, must not end a contact that is still
## waiting to be accepted.
func test_late_announcement_does_not_end_a_new_contact() -> void:
	await _begin(TestPorts.at(32712))
	_hold_rig_still(_ada)
	var toucher := TestHands.toucher(_own_body(_ada), 1)
	var center := _center()
	var away := center + Vector3(0, 0, 0.4)
	await _ada_tip_settled(away)
	_ada_tip_at(center, false)
	await _poll(func() -> bool: return _counts(_touched) == [1, 0, 0])
	assert_array(_counts(_touched)).is_equal([1, 0, 0])
	var first: int = toucher._contacts[_touchable(_ada)].id

	_ada_tip_at(away, false)
	var server_body: Player = _server().get_body(_ada_id)
	var radius := _touchable(_server()).radius
	# The server's copy eases toward each pose inside its physics steps, which lag wall time under
	# load, so it is frozen only once its fingertip is out of touch.
	var left := func() -> bool: return not TouchRules.tip_in_touch(server_body.hand(1).global_transform, center, radius)
	await _poll(left)
	assert_bool(left.call()).is_true()
	server_body.set_physics_process(false)
	_ada_tip_at(center, false)
	await _seconds(0.3)
	assert_array(_counts(_touched)).is_equal([1, 0, 0])
	var ada_touchable := _touchable(_ada)
	ada_touchable.contact_shown.emit(_ada_id, first)
	ada_touchable.touch_shown.emit(_ada_id)
	server_body.set_physics_process(true)
	await _poll(func() -> bool: return _counts(_touched) == [2, 0, 0])
	assert_array(toucher.touching()).is_equal([ada_touchable])
	assert_array(_counts(_touched)).is_equal([2, 0, 0])


## Dying ends a pending contact, so a hand resting on a control does not press it on revival.
func test_death_ends_a_pending_contact() -> void:
	await _begin(TestPorts.at(32713))
	_hold_rig_still(_ada)
	var toucher := TestHands.toucher(_own_body(_ada), 1)
	var center := _center()
	var away := center + Vector3(0, 0, 0.4)
	await _ada_tip_settled(away)
	var server_body: Player = _server().get_body(_ada_id)
	server_body.set_physics_process(false)
	_ada_tip_at(center, false)
	await _seconds(0.3)
	assert_array(_counts(_touched)).is_equal([0, 0, 0])

	var server_info: PlayerInfo = _server().get_player(_ada_id)
	var own_info: PlayerInfo = _ada.get_player(_ada_id)
	server_info.alive = false
	await _poll(func() -> bool: return not own_info.alive)
	assert_bool(own_info.alive).is_false()
	await _seconds(0.1)
	server_info.alive = true
	await _poll(func() -> bool: return own_info.alive)
	assert_bool(own_info.alive).is_true()
	server_body.set_physics_process(true)
	await _seconds(1.0)
	assert_array(toucher.touching()).is_equal([_touchable(_ada)])
	assert_array(_counts(_touched)).is_equal([0, 0, 0])

	_ada_tip_at(away, false)
	await _seconds(0.3)
	_ada_tip_at(center, false)
	await _seconds(0.3)
	assert_array(_counts(_touched)).is_equal([1, 0, 0])


## A hand resting on a disabled button does not press it the moment it is enabled: the hand has to
## leave and come back.
func test_resting_hand_does_not_press_a_button_as_it_is_enabled() -> void:
	await _begin(TestPorts.at(32714))
	_hold_rig_still(_ada)
	var toucher := TestHands.toucher(_own_body(_ada), 1)
	var center := _center()
	var away := center + Vector3(0, 0, 0.4)
	await _ada_tip_settled(away)
	for session: Node in _all:
		_button(session).enabled = false
	_ada_tip_at(center, false)
	await _seconds(0.5)
	assert_array(toucher.touching()).is_equal([_touchable(_ada)])
	assert_array(_counts(_touched)).is_equal([0, 0, 0])

	for session: Node in _all:
		_button(session).enabled = true
	await _seconds(0.8)
	assert_array(toucher.touching()).is_equal([_touchable(_ada)])
	assert_array(_counts(_touched)).is_equal([0, 0, 0])

	_ada_tip_at(away, false)
	await _seconds(0.3)
	_ada_tip_at(center, false)
	await _poll(func() -> bool: return _counts(_touched) == [1, 0, 0])
	assert_array(_counts(_touched)).is_equal([1, 0, 0])


func test_click_sound() -> void:
	var stream := ClickSound.make()
	assert_int(stream.format).is_equal(AudioStreamWAV.FORMAT_16_BITS)
	assert_bool(stream.stereo).is_false()
	assert_float(stream.get_length()).is_equal_approx(0.03, 0.001)


## Every button and lever plays the one click, built once.
func test_click_sound_is_shared() -> void:
	assert_object(ClickSound.shared()).is_same(ClickSound.shared())
	var buttons: Array[PushButton] = []
	for i: int in 2:
		var button: PushButton = auto_free(preload("res://interaction/push_button.tscn").instantiate())
		add_child(button)
		buttons.append(button)
	var lever: Lever = auto_free(preload("res://interaction/lever.tscn").instantiate())
	add_child(lever)
	await await_idle_frame()
	for button: PushButton in buttons:
		assert_object((button.get_node("Click") as AudioStreamPlayer3D).stream).is_same(ClickSound.shared())
	assert_object((lever.get_node("Arm/Handle/Click") as AudioStreamPlayer3D).stream).is_same(ClickSound.shared())
