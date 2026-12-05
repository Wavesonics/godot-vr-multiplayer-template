extends SessionHarness

## Ada's right hand, 1 in Player.hand().
const HAND := 1
## Radians per second the hand is swung through a pull.
const PULL_SPEED := 1.0

var _ada: Node = null
var _bob: Node = null
var _ada_id: int = 0
var _bob_id: int = 0
var _all: Array[Node] = []
## Per session: the peers `pulled` and `pull_shown` carried, and each holder change as [peer, hand].
var _pulled: Dictionary[Node, Array] = {}
var _shown: Dictionary[Node, Array] = {}
var _holders: Dictionary[Node, Array] = {}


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
	_hold_rig_still(_ada)


func _record(session: Node) -> void:
	_pulled[session] = []
	_shown[session] = []
	_holders[session] = []
	var lever := _lever(session)
	lever.pulled.connect(func(peer: int) -> void: _pulled[session].append(peer))
	lever.pull_shown.connect(func(peer: int) -> void: _shown[session].append(peer))
	lever.holder_changed.connect(func(peer: int, hand: int) -> void: _holders[session].append([peer, hand]))


func _lever(session: Node) -> Lever:
	return session.get_level().get_node("TestLever") as Lever


func _toucher() -> HandToucher:
	return TestHands.toucher(_own_body(_ada), HAND)


## Where the handle is at `angle`, in the world.
func _handle_at(angle: float) -> Vector3:
	return TestScenarios.handle_at(_lever(_server()), angle)


func _levers() -> Array[Lever]:
	var result: Array[Lever] = []
	for session: Node in _all:
		result.append(_lever(session))
	return result


func _holders_now() -> Array[int]:
	var result: Array[int] = []
	for session: Node in _all:
		result.append(_lever(session).holder_peer)
	return result


func _counts(per_session: Dictionary[Node, Array]) -> Array[int]:
	var result: Array[int] = []
	for session: Node in _all:
		result.append(per_session[session].size())
	return result


func _ada_hand_settled(at: Vector3) -> void:
	assert_bool(await TestScenarios.hand_settled(_own_body(_ada), _server().get_body(_ada_id), HAND, at)).is_true()


func _server_hand_near(at: Vector3) -> void:
	assert_bool(await TestScenarios.server_hand_near(_server().get_body(_ada_id), HAND, at)).is_true()


func _ada_hand_to(at: Vector3) -> void:
	TestHands.place(_own_body(_ada), HAND, at, false)


func _ada_grips() -> void:
	_toucher().grip_pressed()
	await _poll(func() -> bool: return _holders_now() == [_ada_id, _ada_id, _ada_id])
	assert_array(_holders_now()).is_equal([_ada_id, _ada_id, _ada_id])


func _all_free() -> void:
	await _poll(func() -> bool: return _holders_now() == [0, 0, 0])
	assert_array(_holders_now()).is_equal([0, 0, 0])


## Swings Ada's hand with the handle from `from` to `to` radians, then returns the largest angle
## Bob's copy showed on the way.
func _swing(from: float, to: float) -> float:
	return await TestScenarios.swing(_own_body(_ada), HAND, _lever(_server()), from, to, PULL_SPEED, _lever(_bob))


func _ask(session: Node, serial: int) -> void:
	_lever(session)._ask_grip.rpc_id(GameSession.SERVER, serial, HAND)


func test_pull_fires_once_for_everyone() -> void:
	await _begin(TestPorts.at(32900))
	await _ada_hand_settled(_handle_at(0.0))
	await _ada_grips()
	var bob_max := await _swing(0.0, LeverRules.MAX_ANGLE)
	for i: int in 30:
		await get_tree().physics_frame
		bob_max = maxf(bob_max, _lever(_bob).angle)
	assert_float(bob_max).is_greater(LeverRules.PULL_ANGLE)
	assert_array(_pulled[_server()]).is_equal([_ada_id])
	assert_array(_counts(_pulled)).is_equal([1, 0, 0])
	assert_array(_shown[_bob]).is_equal([_ada_id])
	assert_array(_counts(_shown)).is_equal([1, 1, 1])

	await _seconds(0.5)
	assert_array(_counts(_pulled)).is_equal([1, 0, 0])
	assert_array(_counts(_shown)).is_equal([1, 1, 1])

	_toucher().grip_released()
	assert_bool(await TestScenarios.levers_at_rest_within(_levers(), 0.5)).is_true()
	assert_array(_holders_now()).is_equal([0, 0, 0])

	_ada_hand_to(_handle_at(0.0))
	await _server_hand_near(_handle_at(0.0))
	await _ada_grips()
	await _swing(0.0, LeverRules.MAX_ANGLE)
	await _seconds(0.5)
	assert_array(_pulled[_server()]).is_equal([_ada_id, _ada_id])
	assert_array(_counts(_shown)).is_equal([2, 2, 2])


func test_grips_a_client_cannot_make() -> void:
	await _begin(TestPorts.at(32901))
	var server := _server()
	var serial: int = _ada.get_level().serial
	var log := TestErrorLog.start()

	await _ada_hand_settled(_handle_at(0.0) + Vector3(1, 0, 0))
	_ask(_ada, serial)
	await _seconds(0.3)
	assert_array(_holders[server]).is_empty()

	await _ada_hand_settled(_handle_at(0.0))
	server.get_player(_ada_id).alive = false
	_ask(_ada, serial)
	await _seconds(0.3)
	assert_array(_holders[server]).is_empty()
	server.get_player(_ada_id).alive = true
	await _poll(func() -> bool: return _ada.get_player(_ada_id).alive)

	_ask(_ada, serial - 1)
	await _seconds(0.3)
	assert_array(_holders[server]).is_empty()

	# Bob's hand is at the handle and trusted on the server, so the only reason left to refuse him is
	# that Ada holds the lever; once she lets go, the same request takes it.
	var bob_at := _handle_at(0.0) + Vector3(0, 0, 0.05)
	TestHands.place(_bob.get_body(_bob_id), HAND, bob_at)
	await _seconds(TestHands.LEAD)
	var bob_on_server: Player = server.get_body(_bob_id)
	var bob_there := func() -> bool:
		return bob_on_server.hand(HAND).global_position.distance_to(bob_at) < 0.01 and bob_on_server.reach_trusted()
	var deadline := Clock.now() + Player.EXPECTED_JUMP_WINDOW + PoseRules.JUMP_PENALTY + 1.0
	while not bob_there.call() and Clock.now() < deadline:
		await await_idle_frame()
	assert_bool(bob_there.call()).is_true()
	await _ada_grips()
	_ask(_bob, serial)
	await _seconds(0.3)
	assert_array(_holders[server]).is_equal([[_ada_id, HAND]])
	assert_array(_holders_now()).is_equal([_ada_id, _ada_id, _ada_id])

	_toucher().grip_released()
	await _all_free()
	assert_bool(bob_there.call()).is_true()
	_ask(_bob, serial)
	await _poll(func() -> bool: return _holders_now() == [_bob_id, _bob_id, _bob_id])
	assert_array(_holders_now()).is_equal([_bob_id, _bob_id, _bob_id])
	log.stop()
	assert_array(log.errors()).is_empty()


func test_lever_frees_itself() -> void:
	await _begin(TestPorts.at(32902))
	await _ada_hand_settled(_handle_at(0.0))
	await _ada_grips()
	_ada_hand_to(_handle_at(0.0) + Vector3(0, -1, 0))
	await _all_free()

	_toucher().grip_released()
	_ada_hand_to(_handle_at(0.0))
	await _server_hand_near(_handle_at(0.0))
	await _ada_grips()
	_server().get_player(_ada_id).alive = false
	await _all_free()
	_server().get_player(_ada_id).alive = true
	await _poll(func() -> bool: return _ada.get_player(_ada_id).alive)

	await _ada_grips()
	_forget_rig_of(_ada)
	_ada.leave()
	_all = [_server(), _bob]
	await _poll(func() -> bool: return _holders_now() == [0, 0])
	assert_array(_holders_now()).is_equal([0, 0])


func test_disabled_lever_lets_go() -> void:
	await _begin(TestPorts.at(32903))
	await _ada_hand_settled(_handle_at(0.0))
	await _ada_grips()
	_lever(_server()).enabled = false
	await _all_free()
	_toucher().grip_released()
	_toucher().grip_pressed()
	await _seconds(0.5)
	assert_array(_holders_now()).is_equal([0, 0, 0])


func test_a_client_cannot_fake_a_pull() -> void:
	await _begin(TestPorts.at(32904))
	await _ada_hand_settled(_handle_at(0.0))
	await _ada_grips()
	var lever := _lever(_ada)
	lever.angle = LeverRules.MAX_ANGLE
	lever._pull_shown.rpc(_ada_id)
	for i: int in 30:
		await get_tree().physics_frame
		lever.angle = LeverRules.MAX_ANGLE
	await _seconds(0.3)
	assert_array(_counts(_pulled)).is_equal([0, 0, 0])
	assert_array(_counts(_shown)).is_equal([0, 0, 0])
	assert_float(_lever(_server()).angle).is_less(0.1)


func test_late_joiner_sees_the_holder() -> void:
	await _begin(TestPorts.at(32905))
	await _ada_hand_settled(_handle_at(0.0))
	await _ada_grips()
	await _swing(0.0, 0.6)
	var cy := _new_session()
	assert_int(cy.join("127.0.0.1", TestPorts.at(32905), "Cy")).is_equal(OK)
	await _poll(func() -> bool: return cy.get_level() != null and _lever(cy).holder_peer == _ada_id)
	assert_int(_lever(cy).holder_peer).is_equal(_ada_id)
	assert_int(_lever(cy).holder_hand).is_equal(HAND)
	await _poll(func() -> bool: return cy.get_body(_ada_id) != null)
	await _seconds(0.5)
	assert_float(_lever(cy).angle).is_equal_approx(0.6, 0.05)


func test_grip_away_from_the_handle_takes_nothing() -> void:
	await _begin(TestPorts.at(32906))
	await _ada_hand_settled(_handle_at(0.0) + Vector3(0, 0, LeverRules.GRIP_REACH + 0.1))
	_toucher().grip_pressed()
	await _seconds(0.5)
	assert_array(_holders[_server()]).is_empty()


## The server's copy of Ada stops following her poses, so it refuses her grip; the toucher asks again
## while the grip stays closed at the handle, and stops once it holds the lever.
func test_refused_grip_is_retried_while_the_grip_stays_closed() -> void:
	await _begin(TestPorts.at(32907))
	var start := _handle_at(0.0) + Vector3(0, 0, 0.6)
	await _ada_hand_settled(start)
	var server_body: Player = _server().get_body(_ada_id)
	server_body.set_physics_process(false)
	_ada_hand_to(_handle_at(0.0))
	await _seconds(0.1)
	_toucher().grip_pressed()
	await _seconds(0.6)
	assert_array(_holders[_server()]).is_empty()

	server_body.set_physics_process(true)
	await _seconds(0.6)
	assert_array(_holders[_server()]).is_equal([[_ada_id, HAND]])
	assert_array(_holders_now()).is_equal([_ada_id, _ada_id, _ada_id])


## A grant that arrives after the grip has opened is let go again.
func test_open_hand_lets_go_of_a_lever_it_holds() -> void:
	await _begin(TestPorts.at(32908))
	var toucher := _toucher()
	await _ada_hand_settled(_handle_at(0.0))
	_lever(_ada).request_grip(HAND)
	await _poll(func() -> bool: return toucher.held_lever() != null)
	await _seconds(1.0)
	assert_array(_holders[_server()]).is_equal([[_ada_id, HAND], [0, -1]])
	assert_array(_holders_now()).is_equal([0, 0, 0])


## A server-side may_grip refuses a grip, reported with grip_refused, and lets go of a holder it
## stops allowing.
func test_grip_filter_refuses_and_lets_go() -> void:
	await _begin(TestPorts.at(32909))
	var lever := _lever(_server())
	var refused: Array[int] = []
	lever.grip_refused.connect(func(peer: int) -> void: refused.append(peer))
	var allowed: Array[bool] = [false]
	lever.may_grip = func(peer: int) -> bool: return peer != _ada_id or allowed[0]
	await _ada_hand_settled(_handle_at(0.0))
	_toucher().grip_pressed()
	await _poll(func() -> bool: return not refused.is_empty())
	assert_array(refused).is_not_empty()
	assert_bool(refused.all(func(peer: int) -> bool: return peer == _ada_id)).is_true()
	await _seconds(0.3)
	assert_array(_holders[_server()]).is_empty()

	allowed[0] = true
	await _ada_grips()
	allowed[0] = false
	await _all_free()
	assert_array(_holders[_server()]).is_equal([[_ada_id, HAND], [0, -1]])


func test_handle_position_follows_the_arm() -> void:
	var lever: Lever = load("res://interaction/lever.tscn").instantiate()
	add_child(lever)
	lever.position = Vector3(1, 2, 3)
	lever.angle = PI / 2.0
	assert_vector(lever.handle_position()).is_equal_approx(Vector3(1, 2, 3.35), Vector3.ONE * 0.001)
	lever.free()
