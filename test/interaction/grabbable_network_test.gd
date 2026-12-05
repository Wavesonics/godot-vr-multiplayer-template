extends GdUnitTestSuite

const SESSION_SCENE := preload("res://net/session.tscn")

var _sessions: Array[Node] = []


## Headless runs keep the local rig too (see Player.keep_rig_headless).
func before() -> void:
	Player.keep_rig_headless = true


func after() -> void:
	Player.keep_rig_headless = false


## Each session gets its own physics world, or every peer's copy of a cube would collide with the others.
func _new_session() -> Node:
	var world := SubViewport.new()
	world.name = "World%d" % _sessions.size()
	world.own_world_3d = true
	add_child(world)
	var session: Node = SESSION_SCENE.instantiate()
	session.voice_devices = false
	session.advertise_lan = false
	session.name = "Session%d" % _sessions.size()
	get_tree().set_multiplayer(SceneMultiplayer.new(), NodePath("%s/%s/%s" % [get_path(), world.name, session.name]))
	world.add_child(session)
	_sessions.append(session)
	return session


func after_test() -> void:
	get_tree().multiplayer_poll = true
	for session: Node in _sessions:
		session.leave()
	# Two frames: a test that ends on a timer resumes mid-frame, and queued frees need a full frame.
	await await_idle_frame()
	await await_idle_frame()
	for session: Node in _sessions:
		var path := session.get_path()
		var world := session.get_parent()
		session.free()
		world.free()
		get_tree().set_multiplayer(null, path)
	_sessions.clear()


## physics_frame is emitted before nodes run _physics_process, so two awaits span one full physics step.
func _physics_steps(count: int) -> void:
	for i: int in count + 1:
		await get_tree().physics_frame


## Sync runs on a 0.05 s interval, and idle frames in the windowed runner can be much shorter.
func _seconds(duration: float) -> void:
	await get_tree().create_timer(duration).timeout


func _settle(frames: int = 20) -> void:
	for i: int in frames:
		await await_idle_frame()


## A dedicated server keeps the number of local rigs in the process to the clients' own (see player_test.gd).
func _start(port: int, client_names: Array[String]) -> Array[Node]:
	var server := _new_session()
	assert_int(server.host(port, true)).is_equal(OK)
	var clients: Array[Node] = []
	for player_name: String in client_names:
		var client := _new_session()
		assert_int(client.join("127.0.0.1", port, player_name)).is_equal(OK)
		clients.append(client)
	for i: int in 300:
		await await_idle_frame()
		if clients.all(func(c: Node) -> bool: return _has_all_bodies(c, clients)):
			await _settle()
			return clients
	fail("clients never got their bodies")
	return clients


func _has_all_bodies(session: Node, clients: Array[Node]) -> bool:
	for c: Node in clients:
		if session.get_body(c.multiplayer.get_unique_id()) == null:
			return false
	return true


func _id(session: Node) -> int:
	return session.multiplayer.get_unique_id()


func _item(session: Node, index: int = 0) -> Grabbable:
	return Grabbable.all_in(session.get_level())[index]


## Moves the hand, and the head with it, then waits until the server sees and trusts them.
func _put_hand_at(session: Node, index: int, at: Vector3) -> void:
	TestHands.place(session.get_body(_id(session)), index, at)
	await _seconds(TestHands.LEAD)


func _serial(session: Node) -> int:
	return session.get_level().serial


## Moves the server's copy of an item, which clients follow once it is synced.
func _move_item(server: Node, index: int, at: Vector3) -> void:
	var item := _item(server, index)
	item.global_transform = Transform3D(Basis.IDENTITY, at)
	item.linear_velocity = Vector3.ZERO
	item.angular_velocity = Vector3.ZERO
	await _seconds(0.5)


func _holders(sessions: Array[Node], index: int = 0) -> Array[int]:
	var result: Array[int] = []
	for session: Node in sessions:
		result.append(_item(session, index).holder_peer)
	return result


func _authorities(sessions: Array[Node], index: int = 0) -> Array[int]:
	var result: Array[int] = []
	for session: Node in sessions:
		var item := _item(session, index)
		result.append(item.get_multiplayer_authority())
		result.append(item.get_node("Synchronizer").get_multiplayer_authority())
	return result


func _repeat(value: int, count: int) -> Array[int]:
	var result: Array[int] = []
	for i: int in count:
		result.append(value)
	return result


func test_client_grab_contest_and_throw() -> void:
	var clients := await _start(TestPorts.at(32170), ["Ada", "Bob"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	var bob: Node = clients[1]
	var ada_id := _id(ada)
	var bob_id := _id(bob)
	var all: Array[Node] = [server, ada, bob]
	var above := _item(server).global_position + Vector3(0, 0.3, 0)
	TestHands.place(ada.get_body(ada_id), 1, above)
	await _put_hand_at(bob, 1, above)

	_item(ada).request_grab(1)
	await _settle()
	var id := _item(server).item_id()
	assert_int(server.grabs.holder_of(id)).is_equal(ada_id)
	for session: Node in all:
		assert_int(_item(session).holder_peer).is_equal(ada_id)
		assert_int(_item(session).holder_hand).is_equal(1)
		assert_bool(_item(session).freeze).is_true()
	assert_array(_authorities(all)).is_equal(_repeat(ada_id, 6))
	assert_bool(_item(ada).is_held_by_local()).is_true()

	# The holder now sends the transform and the server only receives it.
	var received := {"server": 0, "ada": 0}
	_item(server).get_node("Synchronizer").synchronized.connect(func() -> void: received["server"] += 1)
	_item(ada).get_node("Synchronizer").synchronized.connect(func() -> void: received["ada"] += 1)
	await _seconds(0.3)
	assert_int(received["server"]).is_greater(0)
	assert_int(received["ada"]).is_equal(0)

	# Bob predicts a grab of the held, non-stealable cube and is corrected.
	_item(bob).request_grab(1)
	assert_bool(_item(bob).is_held_by_local()).is_true()
	await _settle()
	assert_bool(_item(bob).is_held_by_local()).is_false()
	assert_int(_item(bob).holder_peer).is_equal(ada_id)
	assert_int(server.grabs.holder_of(id)).is_equal(ada_id)
	assert_int(server.grabs.item_in_hand(bob_id, 1)).is_equal(0)
	await _physics_steps(2)
	var ada_hand_on_bob: Node3D = bob.get_body(ada_id).hand(1)
	assert_vector(_item(bob).global_position).is_equal_approx(ada_hand_on_bob.global_position, Vector3.ONE * 0.001)

	# A refused grab of a free cube returns it to where the server has it.
	await _put_hand_at(bob, 0, Vector3(0, 1, 5))
	_item(bob, 1).request_grab(0)
	await _settle(30)
	assert_bool(_item(bob, 1).is_held()).is_false()
	assert_int(server.grabs.item_in_hand(bob_id, 0)).is_equal(0)
	assert_vector(_item(bob, 1).global_position).is_equal_approx(_item(server, 1).global_position, Vector3.ONE * 0.01)

	# Release and use requests from a peer that is not the holder are ignored.
	var uses: Array[int] = []
	_item(server).used.connect(func(peer_id: int) -> void: uses.append(peer_id))
	_item(bob)._ask_release.rpc_id(1, _serial(server), 1, _item(bob).global_transform, Vector3.ZERO, Vector3.ZERO)
	_item(bob)._ask_use.rpc_id(1)
	await _settle()
	assert_int(server.grabs.holder_of(id)).is_equal(ada_id)
	assert_array(uses).is_empty()
	_item(ada).request_use()
	await _settle()
	assert_array(uses).contains_exactly([ada_id])

	# Throw: authority returns to the server, which simulates the velocity.
	var released_at := _item(ada).global_position
	_item(ada).request_release(Vector3(3, 0, 0), Vector3.ZERO)
	await _settle()
	assert_int(server.grabs.holder_of(id)).is_equal(0)
	assert_array(_authorities(all)).is_equal(_repeat(1, 6))
	for session: Node in all:
		assert_bool(_item(session).is_held()).is_false()
	assert_bool(_item(server).freeze).is_false()
	assert_bool(_item(ada).freeze).is_true()
	await _seconds(0.3)
	for session: Node in all:
		assert_float(_item(session).global_position.x - released_at.x).is_greater(0.1)


func test_release_far_from_hand_uses_server_transform() -> void:
	var clients := await _start(TestPorts.at(32171), ["Ada"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	await _put_hand_at(ada, 1, _item(server).global_position + Vector3(0, 0.3, 0))
	_item(ada).request_grab(1)
	await _settle()
	var on_server := _item(server).global_position
	var far := Transform3D(Basis.IDENTITY, Vector3(40, 1, 0))
	_item(ada)._ask_release.rpc_id(1, _serial(server), 1, far, Vector3.ZERO, Vector3.ZERO)
	await _settle()
	assert_bool(_item(server).is_held()).is_false()
	# It falls once let go, so only the horizontal position says where it was released.
	var moved := _item(server).global_position - on_server
	assert_float(Vector2(moved.x, moved.z).length()).is_less(0.5)


## The release is judged from the server's `synchronized` handler for a transform Ada's copy forged,
## before the next physics step puts the item back on her hand, so a far release falls back to the
## hand and not to the forged transform.
func test_far_release_ignores_the_holders_claimed_item_transform() -> void:
	var clients := await _start(TestPorts.at(32194), ["Ada"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	var ada_id := _id(ada)
	await _put_hand_at(ada, 1, _item(server).global_position + Vector3(0, 0.3, 0))
	_item(ada).request_grab(1)
	await _settle()
	var hand: Vector3 = server.get_body(ada_id).hand(1).global_position
	var far := Transform3D(Basis.IDENTITY, Vector3(40, 1, 0))
	_item(ada).set_physics_process(false)
	_item(ada).global_transform = far
	var server_item := _item(server)
	var judged: Array[bool] = []
	server_item.get_node("Synchronizer").synchronized.connect(func() -> void:
		if judged.is_empty() and server_item.global_position.distance_to(far.origin) < 0.01:
			judged.append(true)
			server_item._server_release(ada_id, 1, far, Vector3.ZERO, Vector3.ZERO))
	for i: int in 300:
		if not judged.is_empty():
			break
		await await_idle_frame()
	assert_array(judged).is_equal([true])
	await _settle()
	assert_bool(server_item.is_held()).is_false()
	var moved := server_item.global_position - hand
	assert_float(Vector2(moved.x, moved.z).length()).is_less(0.5)


func test_holder_leaving_frees_item() -> void:
	var clients := await _start(TestPorts.at(32172), ["Ada"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	await _put_hand_at(ada, 1, _item(server).global_position + Vector3(0, 0.3, 0))
	_item(ada).request_grab(1)
	await _settle()
	var id := _item(server).item_id()
	assert_int(server.grabs.holder_of(id)).is_equal(_id(ada))
	var held_at := _item(server).global_position
	ada.leave()
	await _settle(30)
	assert_int(server.grabs.holder_of(id)).is_equal(0)
	assert_bool(_item(server).is_held()).is_false()
	assert_int(_item(server).get_multiplayer_authority()).is_equal(1)
	assert_int(_item(server).get_node("Synchronizer").get_multiplayer_authority()).is_equal(1)
	assert_bool(_item(server).freeze).is_false()
	# Let go where it was held, with no velocity, so it can only have fallen straight down.
	var moved := _item(server).global_position - held_at
	assert_float(Vector2(moved.x, moved.z).length()).is_less(0.05)

	# Bob joins after Ada's rig is gone (see _start) and can take the dropped cube.
	var bob := _new_session()
	assert_int(bob.join("127.0.0.1", TestPorts.at(32172), "Bob")).is_equal(OK)
	for i: int in 300:
		await await_idle_frame()
		if bob.get_level() != null and bob.get_body(_id(bob)) != null:
			break
	await _settle()
	await _put_hand_at(bob, 1, _item(server).global_position + Vector3(0, 0.1, 0))
	_item(bob).request_grab(1)
	await _settle()
	assert_int(server.grabs.holder_of(id)).is_equal(_id(bob))
	assert_int(_item(bob).holder_peer).is_equal(_id(bob))
	assert_int(_item(server).holder_peer).is_equal(_id(bob))


func test_non_finite_pose_and_release_from_holder_keep_the_item_finite() -> void:
	var clients := await _start(TestPorts.at(32173), ["Ada"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	var ada_id := _id(ada)
	await _put_hand_at(ada, 1, _item(server).global_position + Vector3(0, 0.3, 0))
	_item(ada).request_grab(1)
	await _settle()
	assert_int(server.grabs.holder_of(_item(server).item_id())).is_equal(ada_id)
	var nan := Vector3(NAN, NAN, NAN)
	TestHands.place(ada.get_body(ada_id), 1, nan, false)
	await _seconds(0.3)
	assert_bool(ada.get_body(ada_id).right_pose.is_finite()).is_false()
	assert_bool(server.get_body(ada_id).right_pose.is_finite()).is_true()
	assert_bool(_item(server).global_transform.is_finite()).is_true()
	assert_bool(_item(ada).global_transform.is_finite()).is_true()

	_item(ada)._ask_release.rpc_id(1, _serial(server), 1, Transform3D(Basis.IDENTITY, nan), nan, nan)
	await _settle()
	assert_bool(_item(server).is_held()).is_false()
	await _seconds(0.3)
	for session: Node in [server, ada]:
		var item := _item(session)
		assert_bool(item.global_transform.is_finite()).is_true()
		assert_bool(item.linear_velocity.is_finite() and item.angular_velocity.is_finite()).is_true()


## While SceneTree polling is off, polls one session by hand until `done` holds, so a test decides
## which replies each peer has read.
func _poll_until(session: Node, done: Callable) -> void:
	for i: int in 300:
		session.multiplayer.poll()
		if done.call():
			return
		await get_tree().process_frame
	fail("polling never reached the expected state")


func _poll_rounds(session: Node, rounds: int) -> void:
	for i: int in rounds:
		session.multiplayer.poll()
		await get_tree().process_frame


func _grabber(session: Node, index: int) -> HandGrabber:
	return TestHands.grabber(session.get_body(_id(session)), index)


## Ada holds Cube1 in her right hand through her right grabber, confirmed by the server.
func _ada_holds_with_grabber(port: int) -> Array[Node]:
	var clients := await _start(port, ["Ada"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	var right := _grabber(ada, 1)
	assert_object(right).is_not_null()
	await _put_hand_at(ada, 1, _item(server).global_position)
	right.grip_pressed()
	await _settle()
	assert_int(server.grabs.holder_of(_item(server).item_id())).is_equal(_id(ada))
	assert_object(right.held_item()).is_same(_item(ada))
	return [server, ada]


func test_regrab_before_replies_can_still_be_released() -> void:
	var peers := await _ada_holds_with_grabber(TestPorts.at(32174))
	var server: Node = peers[0]
	var ada: Node = peers[1]
	var right := _grabber(ada, 1)
	var id := _item(server).item_id()

	get_tree().multiplayer_poll = false
	right.grip_released()
	ada.multiplayer.poll()
	await _poll_until(server, func() -> bool: return server.grabs.holder_of(id) == 0)
	right.grip_pressed()
	assert_bool(_item(ada).is_held_by_local()).is_true()
	# Ada reads the server's release, which is now older than her new grab.
	await _poll_rounds(ada, 5)
	await _physics_steps(2)
	get_tree().multiplayer_poll = true
	await _settle()

	assert_int(server.grabs.holder_of(id)).is_equal(_id(ada))
	assert_bool(_item(ada).is_held_by_local()).is_true()
	assert_object(right.held_item()).is_same(_item(ada))
	right.grip_released()
	await _settle()
	assert_int(server.grabs.holder_of(id)).is_equal(0)
	assert_bool(_item(ada).is_held()).is_false()
	assert_bool(_item(server).is_held()).is_false()


func test_refused_pass_leaves_original_hand_holding() -> void:
	var peers := await _ada_holds_with_grabber(TestPorts.at(32175))
	var server: Node = peers[0]
	var ada: Node = peers[1]
	var right := _grabber(ada, 1)
	var left := _grabber(ada, 0)
	var id := _item(server).item_id()

	# The server has not seen the left hand move, so it refuses the pass.
	get_tree().multiplayer_poll = false
	TestHands.place(ada.get_body(_id(ada)), 0, _item(ada).global_position)
	await _physics_steps(2)
	left.grip_pressed()
	assert_int(_item(ada).holder_hand).is_equal(0)
	await _physics_steps(2)
	get_tree().multiplayer_poll = true
	await _settle()

	assert_int(server.grabs.hand_of(id)).is_equal(1)
	assert_int(_item(ada).holder_hand).is_equal(1)
	assert_object(right.held_item()).is_same(_item(ada))
	assert_object(left.held_item()).is_null()
	right.grip_released()
	await _settle()
	assert_int(server.grabs.holder_of(id)).is_equal(0)
	assert_bool(_item(ada).is_held()).is_false()


func test_item_returned_to_an_open_hand_is_let_go() -> void:
	var peers := await _ada_holds_with_grabber(TestPorts.at(32176))
	var server: Node = peers[0]
	var ada: Node = peers[1]
	var right := _grabber(ada, 1)
	var left := _grabber(ada, 0)
	var id := _item(server).item_id()

	get_tree().multiplayer_poll = false
	TestHands.place(ada.get_body(_id(ada)), 0, _item(ada).global_position)
	await _physics_steps(2)
	left.grip_pressed()
	# The right grip opens while the refused pass is in flight.
	right.grip_released()
	await _physics_steps(2)
	get_tree().multiplayer_poll = true
	await _settle(40)

	assert_int(server.grabs.holder_of(id)).is_equal(0)
	assert_bool(_item(ada).is_held()).is_false()
	assert_object(right.held_item()).is_null()


## Sequence A: release, grip again, the old release reply arrives, the grip opens again before the
## grant arrives. The open hand must end up empty.
func test_grip_opened_before_regrab_is_granted_ends_empty() -> void:
	var peers := await _ada_holds_with_grabber(TestPorts.at(32177))
	var server: Node = peers[0]
	var ada: Node = peers[1]
	var right := _grabber(ada, 1)
	var id := _item(server).item_id()

	get_tree().multiplayer_poll = false
	right.grip_released()
	ada.multiplayer.poll()
	await _poll_until(server, func() -> bool: return server.grabs.holder_of(id) == 0)
	right.grip_pressed()
	await _poll_rounds(ada, 5)
	await _physics_steps(2)
	right.grip_released()
	await _physics_steps(2)
	get_tree().multiplayer_poll = true
	await _seconds(0.3)

	assert_int(server.grabs.holder_of(id)).is_equal(0)
	assert_bool(_item(ada).is_held()).is_false()
	assert_bool(_item(server).is_held()).is_false()
	assert_object(right.held_item()).is_null()


## Sequence B: a pass to the left hand is refused, and the left grip opens before the refusal
## arrives. The right hand, still closed, must keep the cube.
func test_opening_the_other_hand_after_a_refused_pass_keeps_the_cube() -> void:
	var peers := await _ada_holds_with_grabber(TestPorts.at(32178))
	var server: Node = peers[0]
	var ada: Node = peers[1]
	var right := _grabber(ada, 1)
	var left := _grabber(ada, 0)
	var id := _item(server).item_id()

	get_tree().multiplayer_poll = false
	TestHands.place(ada.get_body(_id(ada)), 0, _item(ada).global_position)
	await _physics_steps(2)
	left.grip_pressed()
	left.grip_released()
	await _physics_steps(2)
	get_tree().multiplayer_poll = true
	await _seconds(0.3)

	assert_int(server.grabs.holder_of(id)).is_equal(_id(ada))
	assert_int(server.grabs.hand_of(id)).is_equal(1)
	assert_int(_item(ada).holder_hand).is_equal(1)
	assert_object(right.held_item()).is_same(_item(ada))
	assert_object(left.held_item()).is_null()


func test_grab_from_across_the_room_is_refused() -> void:
	var clients := await _start(TestPorts.at(32179), ["Ada"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	var ada_id := _id(ada)
	var head: Vector3 = server.get_body(ada_id).head().global_position
	await _move_item(server, 1, Vector3(head.x + 3.0, 0.1, head.z))
	var target := _item(server, 1).global_position
	assert_float(head.distance_to(target)).is_greater(3.0)
	TestHands.place(ada.get_body(ada_id), 1, target, false)
	await _seconds(TestHands.LEAD)
	_item(ada, 1).request_grab(1)
	await _settle()
	assert_array(_holders([server, ada], 1)).is_equal([0, 0])
	assert_int(server.grabs.holder_of(_item(server, 1).item_id())).is_equal(0)


func test_head_jump_blocks_reach_briefly() -> void:
	var clients := await _start(TestPorts.at(32180), ["Ada"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	var ada_id := _id(ada)
	var on_server: Player = server.get_body(ada_id)
	assert_bool(on_server.reach_trusted()).is_true()
	var head: Vector3 = on_server.head().global_position
	await _move_item(server, 1, Vector3(head.x, 0.1, head.z - 5.0))
	var target := _item(server, 1).global_position
	TestHands.place(ada.get_body(ada_id), 1, target)
	# Judged in the first frame the server's hand is well within reach of the item, while the jump's
	# untrust is still on: a request over the network could arrive after the penalty is over.
	var near := GrabRules.REACH / 2.0
	for i: int in 300:
		await await_idle_frame()
		if on_server.hand(1).global_position.distance_to(target) < near:
			break
	assert_float(on_server.hand(1).global_position.distance_to(target)).is_less(near)
	assert_bool(on_server.reach_trusted()).is_false()
	_item(server, 1)._server_grab(ada_id, 1)
	assert_int(_item(server, 1).holder_peer).is_equal(0)
	await _settle()
	assert_array(_holders([server, ada], 1)).is_equal([0, 0])

	var trust_back_at: float = on_server._jumped_at + PoseRules.JUMP_PENALTY
	await _seconds(maxf(0.0, trust_back_at - Clock.now()) + 0.05)
	assert_bool(on_server.reach_trusted()).is_true()
	_item(ada, 1).request_grab(1)
	await _settle()
	assert_array(_holders([server, ada], 1)).is_equal([ada_id, ada_id])


func test_request_flood_is_capped_and_recovers() -> void:
	var clients := await _start(TestPorts.at(32181), ["Ada"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	var ada_id := _id(ada)
	await _put_hand_at(ada, 1, _item(server).global_position + Vector3(0, 0.3, 0))
	var changes := [0]
	_item(server).grabbed.connect(func(_peer: int, _hand: int) -> void: changes[0] += 1)
	_item(server).released.connect(func(_peer: int) -> void: changes[0] += 1)
	var log := TestErrorLog.start()
	for i: int in 50:
		_item(ada).request_grab(1)
		_item(ada).request_release(Vector3.ZERO, Vector3.ZERO)
	for i: int in 300:
		await await_idle_frame()
		if _item(ada).is_settled():
			break
	log.stop()
	assert_array(log.errors()).is_empty()
	assert_int(_item(ada)._pending).is_equal(0)
	# Without a limit every one of the 100 requests would change the holder.
	assert_int(changes[0]).is_greater(0)
	assert_int(changes[0]).is_less_equal(GameSession.REQUEST_BURST)
	assert_array(_holders([server, ada])).is_equal([0, 0])

	await _seconds(1.0)
	await _put_hand_at(ada, 1, _item(server).global_position + Vector3(0, 0.3, 0))
	_item(ada).request_grab(1)
	await _settle()
	assert_array(_holders([server, ada])).is_equal([ada_id, ada_id])


## Every item asks for its state as it loads, so a joiner into a level full of held items must get
## each answer even when its request budget is spent; later asks are limited as usual.
func test_first_state_answer_per_item_ignores_the_rate_limit() -> void:
	var clients := await _start(TestPorts.at(32188), ["Ada"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	var ada_id := _id(ada)
	await _put_hand_at(ada, 1, _item(server).global_position + Vector3(0, 0.3, 0))
	_item(ada).request_grab(1)
	await _settle()
	assert_array(_holders([server, ada])).is_equal([ada_id, ada_id])
	for attempt: int in 2:
		var now := Time.get_ticks_msec() / 1000.0
		for i: int in GameSession.REQUEST_BURST:
			server.requests.allow(ada_id, now)
		_item(ada)._confirmed = Vector2i(0, -1)
		_item(ada)._show(0, -1)
		_item(ada)._ask_state.rpc_id(1)
		await _settle()
		assert_int(_item(ada).holder_peer).is_equal(ada_id if attempt == 0 else 0)


func test_grab_with_a_stale_level_serial_is_ignored() -> void:
	var clients := await _start(TestPorts.at(32182), ["Ada"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	await _put_hand_at(ada, 1, _item(server).global_position + Vector3(0, 0.3, 0))
	assert_int(_serial(ada)).is_equal(_serial(server))
	_item(ada)._ask_grab.rpc_id(1, _serial(ada) - 1, 1)
	await _settle()
	assert_array(_holders([server, ada])).is_equal([0, 0])
	assert_int(server.grabs.holder_of(_item(server).item_id())).is_equal(0)


func test_level_serial_changes_with_every_level_load() -> void:
	var clients := await _start(TestPorts.at(32183), ["Ada"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	var first := _serial(server)
	assert_int(first).is_not_equal(0)
	assert_bool(server.change_level(server.current_level_id())).is_true()
	for i: int in 300:
		await await_idle_frame()
		if ada.get_level() != null and _serial(ada) != first:
			break
	assert_int(_serial(server)).is_not_equal(first)
	assert_int(_serial(ada)).is_equal(_serial(server))


func test_stealable_item_changes_hands_between_players() -> void:
	var clients := await _start(TestPorts.at(32184), ["Ada", "Bob"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	var bob: Node = clients[1]
	var ada_id := _id(ada)
	var bob_id := _id(bob)
	var all: Array[Node] = [server, ada, bob]
	for session: Node in all:
		_item(session).stealable = true
	var above := _item(server).global_position + Vector3(0, 0.3, 0)
	TestHands.place(ada.get_body(ada_id), 1, above)
	await _put_hand_at(bob, 1, above)
	_item(ada).request_grab(1)
	await _settle()
	assert_array(_holders(all)).is_equal([ada_id, ada_id, ada_id])

	_item(bob).request_grab(1)
	await _settle()
	assert_array(_holders(all)).is_equal([bob_id, bob_id, bob_id])
	assert_array(_authorities(all)).is_equal(_repeat(bob_id, 6))
	assert_int(server.grabs.item_in_hand(ada_id, 1)).is_equal(0)
	assert_bool(_item(ada).is_held_by_local()).is_false()


## Ada holds Cube1 by code; Bob's right hand is closed on it through his grabber.
func _bob_waits_for_adas_cube(port: int) -> Array[Node]:
	var clients := await _start(port, ["Ada", "Bob"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	var bob: Node = clients[1]
	var grabber := _grabber(bob, 1)
	var above := _item(server).global_position + Vector3(0, 0.3, 0)
	TestHands.place(ada.get_body(_id(ada)), 1, above)
	await _put_hand_at(bob, 1, above + Vector3(0.05, 0, 0))
	_item(ada).request_grab(1)
	await _settle()
	assert_array(_holders([server, ada, bob])).is_equal(_repeat(_id(ada), 3))
	await _physics_steps(2)
	grabber.grip_pressed()
	await _settle()
	assert_array(_holders([server, ada, bob])).is_equal(_repeat(_id(ada), 3))
	assert_bool(_item(bob).is_settled()).is_true()
	assert_object(grabber._awaited).is_same(_item(bob))
	return [server, ada, bob]


func test_closed_hand_takes_an_item_when_the_other_player_lets_go() -> void:
	var peers := await _bob_waits_for_adas_cube(TestPorts.at(32185))
	var bob: Node = peers[2]
	_item(peers[1]).request_release(Vector3.ZERO, Vector3.ZERO)
	# Bob's grabber acts in physics frames, which headless idle frames can outrun.
	await _seconds(0.5)
	assert_array(_holders(peers)).is_equal(_repeat(_id(bob), 3))
	assert_object(_grabber(bob, 1).held_item()).is_same(_item(bob))


func test_opened_hand_forgets_the_item_it_waited_for() -> void:
	var peers := await _bob_waits_for_adas_cube(TestPorts.at(32186))
	var bob: Node = peers[2]
	_grabber(bob, 1).grip_released()
	_item(peers[1]).request_release(Vector3.ZERO, Vector3.ZERO)
	await _seconds(0.5)
	assert_array(_holders(peers)).is_equal([0, 0, 0])
	assert_object(_grabber(bob, 1).held_item()).is_null()


## A grip pass takes a code-held item over as grip-held. When the server refuses the pass, the item
## goes back to the code-held hand, whose grip is open, so it is dropped.
func test_refused_pass_drops_a_code_held_item() -> void:
	var clients := await _start(TestPorts.at(32187), ["Ada"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	var left := _grabber(ada, 0)
	# A body without a rig gets grabbers on demand, and the right one must exist to let go.
	_grabber(ada, 1)
	var id := _item(server).item_id()
	await _put_hand_at(ada, 1, _item(server).global_position + Vector3(0, 0.3, 0))
	_item(ada).request_grab(1)
	await _settle()
	assert_int(server.grabs.holder_of(id)).is_equal(_id(ada))
	assert_bool(_item(ada).held_by_code).is_true()

	get_tree().multiplayer_poll = false
	TestHands.place(ada.get_body(_id(ada)), 0, _item(ada).global_position)
	await _physics_steps(2)
	left.grip_pressed()
	assert_int(_item(ada).holder_hand).is_equal(0)
	await _physics_steps(2)
	get_tree().multiplayer_poll = true
	await _seconds(0.5)

	assert_int(server.grabs.holder_of(id)).is_equal(0)
	assert_array(_holders([server, ada])).is_equal([0, 0])
	assert_object(left.held_item()).is_null()


func _count_uses(sessions: Array[Node]) -> Array[int]:
	var counts: Array[int] = []
	counts.resize(sessions.size())
	for i: int in sessions.size():
		_item(sessions[i]).used.connect(func(_peer: int) -> void: counts[i] += 1)
	return counts


func test_use_fires_once_on_every_peer() -> void:
	var clients := await _start(TestPorts.at(32189), ["Ada", "Bob"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	var all: Array[Node] = [server, ada, clients[1]]
	await _put_hand_at(ada, 1, _item(server).global_position + Vector3(0, 0.3, 0))
	_item(ada).request_grab(1)
	await _settle()
	assert_array(_holders(all)).is_equal(_repeat(_id(ada), 3))
	var counts := _count_uses(all)
	var peers: Array[int] = []
	_item(ada).used.connect(func(peer: int) -> void: peers.append(peer))
	_item(ada).request_use()
	assert_array(counts).is_equal([0, 1, 0])
	await _settle()
	assert_array(counts).is_equal([1, 1, 1])
	assert_array(peers).is_equal([_id(ada)])


func test_use_fires_once_on_every_peer_with_a_player_host() -> void:
	var host := _new_session()
	assert_int(host.host(TestPorts.at(32191), false)).is_equal(OK)
	var ada := _new_session()
	assert_int(ada.join("127.0.0.1", TestPorts.at(32191), "Ada")).is_equal(OK)
	for i: int in 300:
		await await_idle_frame()
		if ada.get_body(1) != null and ada.get_body(_id(ada)) != null:
			break
	await _settle()
	var all: Array[Node] = [host, ada]
	await _put_hand_at(host, 1, _item(host).global_position + Vector3(0, 0.3, 0))
	_item(host).request_grab(1)
	await _settle()
	assert_array(_holders(all)).is_equal([1, 1])
	var counts := _count_uses(all)
	_item(host).request_use()
	assert_array(counts).is_equal([1, 0])
	await _settle()
	assert_array(counts).is_equal([1, 1])


func test_use_rate_is_enforced_by_the_server() -> void:
	var clients := await _start(TestPorts.at(32192), ["Ada"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	var all: Array[Node] = [server, ada]
	for session: Node in all:
		_item(session).use_interval = 0.25
	await _put_hand_at(ada, 1, _item(server).global_position + Vector3(0, 0.3, 0))
	_item(ada).request_grab(1)
	await _settle()
	var counts := _count_uses(all)
	for i: int in 5:
		_item(ada)._ask_use.rpc_id(1)
	await _settle()
	# Ada fires her own uses locally, so the server's announcement of these is not repeated to her.
	assert_array(counts).is_equal([1, 0])


func test_use_sooner_than_the_interval_is_ignored_locally() -> void:
	var clients := await _start(TestPorts.at(32193), ["Ada"] as Array[String])
	var server: Node = _sessions[0]
	var ada: Node = clients[0]
	var all: Array[Node] = [server, ada]
	for session: Node in all:
		_item(session).use_interval = 0.25
	await _put_hand_at(ada, 1, _item(server).global_position + Vector3(0, 0.3, 0))
	_item(ada).request_grab(1)
	await _settle()
	var counts := _count_uses(all)
	_item(ada).request_use()
	_item(ada).request_use()
	await _settle()
	assert_array(counts).is_equal([1, 1])
	await _seconds(0.3)
	_item(ada).request_use()
	await _settle()
	assert_array(counts).is_equal([2, 2])
