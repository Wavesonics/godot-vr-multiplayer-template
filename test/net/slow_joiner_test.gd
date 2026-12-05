extends SessionHarness

## The server keeps a joiner that is blocked loading its first level (a headset, say) on the loading
## timeouts until the joiner reports its level or the grace ends. The server's PeerLink is shortened
## so a test takes seconds: a normal timeout of 1 to 2 s, and a grace of GRACE in place of 30 s. A
## stalled client stops polling its MultiplayerAPI while the server goes on (multiplayer_poll off,
## the server polled by hand), as in level_announce_order_test.gd.

const NORMAL_MIN_MS := 1000
const NORMAL_MAX_MS := 2000
const GRACE := 4.0


func _shortened_server(port: int, grace: float) -> Node:
	var server := _new_session()
	var link: PeerLink = server._link
	link.peer_timeout_min_ms = NORMAL_MIN_MS
	link.peer_timeout_max_ms = NORMAL_MAX_MS
	link.level_load_grace = grace
	assert_int(server.host(port, true)).is_equal(OK)
	return server


## A client that stops polling right after it sends its hello, so it is blocked from before the
## server admits it, and the server after it admitted the client. `others` go on polling.
func _stalled_joiner(server: Node, port: int, others: Array[Node] = []) -> Node:
	var client := _new_session()
	assert_int(client.join("127.0.0.1", port, "Ada")).is_equal(OK)
	client.multiplayer.peer_authenticating.connect(func(_id: int) -> void: get_tree().multiplayer_poll = false,
			CONNECT_ONE_SHOT)
	await _poll(func() -> bool: return not get_tree().multiplayer_poll)
	assert_bool(get_tree().multiplayer_poll).is_false()
	await _server_alone(server, 2.0, func() -> bool: return server.get_player(_id(client)) != null, others)
	assert_object(server.get_player(_id(client))).is_not_null()
	assert_object(client.get_level()).is_null()
	return client


## Polls only the server and `others`, for `seconds` or until `done`.
func _server_alone(server: Node, seconds: float, done: Callable = func() -> bool: return false,
		others: Array[Node] = []) -> void:
	var deadline := Clock.now() + seconds
	while Clock.now() < deadline and not done.call():
		server.multiplayer.poll()
		for other: Node in others:
			other.multiplayer.poll()
		await await_idle_frame()


## Loading ends LEVEL_ARRIVED_GRACE after a valid report, so the acks a blocked client sends outlast
## the server's next timeout check.
func _report_taken(server: Node, client: Node) -> bool:
	return _joined(server, client) and not server._link.is_loading(_id(client))


func _joined(server: Node, client: Node) -> bool:
	var id := _id(client)
	return client.get_level() != null and client.get_body(id) != null and server.get_player(id) != null


func test_a_slow_joiner_keeps_its_place_and_then_loads() -> void:
	var server := _shortened_server(TestPorts.at(33300), GRACE)
	var client := await _stalled_joiner(server, TestPorts.at(33300))
	var id := _id(client)
	# Past the normal timeout, within the grace.
	await _server_alone(server, GRACE - 1.0)
	assert_object(server.get_player(id)).is_not_null()
	get_tree().multiplayer_poll = true
	var reported := func() -> bool: return _report_taken(server, client)
	assert_bool(await _wait_seconds_for(reported, 2.0 + PeerLink.LEVEL_ARRIVED_GRACE)).is_true()
	await _seconds(GRACE)
	assert_bool(_joined(server, client)).is_true()
	assert_bool(client.is_active()).is_true()


func test_a_joiner_silent_past_the_grace_is_dropped() -> void:
	var server := _shortened_server(TestPorts.at(33301), GRACE)
	var client := await _stalled_joiner(server, TestPorts.at(33301))
	var id := _id(client)
	var admitted := Clock.now()
	await _server_alone(server, GRACE - 1.0)
	assert_object(server.get_player(id)).is_not_null()
	var gone := func() -> bool: return server.get_player(id) == null
	await _server_alone(server, 1.0 + NORMAL_MAX_MS / 1000.0 + 2.0, gone)
	assert_bool(gone.call()).is_true()
	assert_float(Clock.now() - admitted).is_greater_equal(GRACE)


## With a grace far longer than the test, only the report can end the loading timeouts.
func test_the_level_report_ends_the_loading_timeout() -> void:
	var server := _shortened_server(TestPorts.at(33302), 60.0)
	var client := _new_session()
	assert_int(client.join("127.0.0.1", TestPorts.at(33302), "Ada")).is_equal(OK)
	var id := _id(client)
	var reported := func() -> bool: return _report_taken(server, client)
	assert_bool(await _wait_seconds_for(reported, 2.0 + PeerLink.LEVEL_ARRIVED_GRACE)).is_true()
	get_tree().multiplayer_poll = false
	var gone := func() -> bool: return server.get_player(id) == null
	await _server_alone(server, NORMAL_MAX_MS / 1000.0 + 3.0, gone)
	assert_bool(gone.call()).is_true()


func test_a_report_for_another_level_is_ignored() -> void:
	var clients := await _start(TestPorts.at(33303), ["Ada"] as Array[String])
	var server := _server()
	var client: Node = clients[0]
	var id := _id(client)
	var link: PeerLink = server._link
	var loader := client.get_node("LevelRoot")
	var serial: int = client.get_level().serial
	link.raise_timeout_for(id, 60.0)
	loader._level_loaded.rpc_id(1, serial + 1)
	# Past the grace a report would end the load in.
	await _seconds(PeerLink.LEVEL_ARRIVED_GRACE + 0.5)
	assert_bool(link.is_loading(id)).is_true()
	loader._level_loaded.rpc_id(1, serial)
	await _settle()
	assert_bool(link.is_loading(id)).is_true()
	var lowered := func() -> bool: return not link.is_loading(id)
	assert_bool(await _wait_seconds_for(lowered, PeerLink.LEVEL_ARRIVED_GRACE + 1.0)).is_true()


func _station(session: Node) -> LevelStation:
	return session.get_level().get_node("Station") as LevelStation


func _station_lever(session: Node) -> Lever:
	return _station(session).get_node("StartLever") as Lever


func _door(session: Node) -> Door:
	return session.get_level().get_node("Wall/Door") as Door


func _cube(session: Node) -> Grabbable:
	return session.get_level().get_node("Cube1") as Grabbable


## Hal, the host, puts his left fingertip on the station's first button and his right hand on its
## lever's handle, as level_station_test.gd does, presses the button and grips the lever.
func _hal_runs_the_station(server: Node, hal: Node) -> void:
	var body := _own_body(hal)
	var button := _station(server).buttons()[0].touchable()
	var press := button.global_position + Vector3(0, 0.12, 0) - TouchRules.TIP_OFFSET
	var lever := _station_lever(server)
	var handle := lever.global_transform * LeverRules.tip(0.0, lever.arm_length)
	TestHands.aim(body, 0, press, press + Vector3.FORWARD)
	TestHands.place(body, 1, handle, false)
	TestHands.place_head(body, (press + handle) / 2.0 + Vector3(0, 0.4, 0.3))
	var server_body: Player = server.get_body(_id(hal))
	var there := func() -> bool:
		return server_body.hand(0).global_position.distance_to(press) < 0.01 \
				and server_body.hand(1).global_position.distance_to(handle) < 0.01 and server_body.reach_trusted()
	assert_bool(await _wait_seconds_for(there, Player.EXPECTED_JUMP_WINDOW + PoseRules.JUMP_PENALTY + 2.0)).is_true()
	_station(hal).buttons()[0].touchable().request_touch(0)
	TestHands.toucher(body, 1).grip_pressed()
	var done := func() -> bool:
		return _station(server).selected != &"" and _station_lever(server).holder_peer == _id(hal)
	assert_bool(await _wait_seconds_for(done, 3.0)).is_true()


## A joiner blocked loading while the others play finds, once it loads, everything as the server has
## it: who holds the cube, the open door, who holds the station's lever and the level selected. It
## logs no errors.
func test_a_slow_joiner_sees_the_state_it_loaded_into() -> void:
	var server := _shortened_server(TestPorts.at(33306), GRACE)
	var hal := _new_session()
	assert_int(hal.join("127.0.0.1", TestPorts.at(33306), "Hal")).is_equal(OK)
	var bob := _new_session()
	assert_int(bob.join("127.0.0.1", TestPorts.at(33306), "Bob")).is_equal(OK)
	var bodies := func() -> bool:
		return hal.get_body(_id(hal)) != null and bob.get_body(_id(bob)) != null and server.host_peer_id() == _id(hal)
	assert_bool(await _wait_seconds_for(bodies, 5.0)).is_true()
	assert_str(String(server.current_level_id())).is_equal("lobby")
	for session: Node in [hal, bob]:
		TestScenarios.hold_rig_still(_own_body(session))
	await _seconds(Player.EXPECTED_JUMP_WINDOW)
	await _hal_runs_the_station(server, hal)
	await _put_hand_at(bob, 1, _cube(server).global_position + Vector3(0, 0.3, 0))
	_cube(bob).request_grab(1)
	assert_bool(await _wait_seconds_for(func() -> bool: return _cube(server).holder_peer == _id(bob), 3.0)).is_true()
	_door(server).open = true

	var log := TestErrorLog.start()
	var others: Array[Node] = [hal, bob]
	var ada := await _stalled_joiner(server, TestPorts.at(33306), others)
	# Past the normal timeout, within the grace.
	await _server_alone(server, GRACE - 1.0, func() -> bool: return false, others)
	get_tree().multiplayer_poll = true
	var loaded := func() -> bool:
		return _report_taken(server, ada) and _cube(ada).holder_peer == _id(bob) and _door(ada).open \
				and _station_lever(ada).holder_peer == _id(hal) and _station(ada).selected == _station(server).selected
	assert_bool(await _wait_seconds_for(loaded, 2.0 + PeerLink.LEVEL_ARRIVED_GRACE)).is_true()
	await _settle()
	log.stop()
	assert_int(_cube(ada).holder_peer).is_equal(_id(bob))
	assert_bool(_door(ada).open).is_true()
	assert_int(_station_lever(ada).holder_peer).is_equal(_id(hal))
	assert_str(String(_station(ada).selected)).is_equal(String(_station(server).selected))
	assert_str(String(_station(ada).selected)).is_not_empty()
	assert_array(Array(log.errors())).is_empty()
	assert_bool(_joined(server, ada)).is_true()


## Only the first report of a load counts: a client that repeats it cannot restart the grace, so it is
## on the normal timeouts one grace after its first report.
func test_a_repeated_report_cannot_keep_the_loading_timeouts() -> void:
	var clients := await _start(TestPorts.at(33305), ["Ada"] as Array[String])
	var server := _server()
	var client: Node = clients[0]
	var id := _id(client)
	var link: PeerLink = server._link
	var loader := client.get_node("LevelRoot")
	var serial: int = client.get_level().serial
	link.raise_timeout_for(id, 60.0)
	var first := Clock.now()
	var lowered_at := -1.0
	while Clock.now() < first + PeerLink.LEVEL_ARRIVED_GRACE + 1.5:
		loader._level_loaded.rpc_id(1, serial)
		var next := Clock.now() + 0.5
		while Clock.now() < next:
			if lowered_at < 0.0 and not link.is_loading(id):
				lowered_at = Clock.now()
			await await_idle_frame()
	assert_float(lowered_at).is_greater(0.0)
	assert_float(lowered_at - first).is_less(PeerLink.LEVEL_ARRIVED_GRACE + 0.5)
	assert_bool(link.is_loading(id)).is_false()


## A grace timer from an earlier raise never ends a later one: the admission's grace ends while the
## peer loads again (a level change, say), and the peer keeps the loading timeouts.
func test_an_earlier_grace_never_ends_a_later_load() -> void:
	var server := _shortened_server(TestPorts.at(33304), GRACE)
	var client := _new_session()
	assert_int(client.join("127.0.0.1", TestPorts.at(33304), "Ada")).is_equal(OK)
	var id := _id(client)
	assert_bool(await _wait_seconds_for(func() -> bool: return server.get_player(id) != null, 3.0)).is_true()
	var admitted := Clock.now()
	var link: PeerLink = server._link
	assert_bool(await _wait_seconds_for(func() -> bool: return _report_taken(server, client), 3.0)).is_true()
	link.raise_timeout_for(id, 60.0)
	await _seconds(admitted + GRACE + 0.5 - Clock.now())
	assert_bool(link.is_loading(id)).is_true()
	# Still on the long timeout: silent past the normal one, the peer stays.
	get_tree().multiplayer_poll = false
	await _server_alone(server, NORMAL_MAX_MS / 1000.0 + 1.5)
	assert_object(server.get_player(id)).is_not_null()
