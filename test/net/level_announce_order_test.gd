extends SessionHarness

## A client never logs a missing-node error for a level object's announcement, however late it joins
## or loads: the level spawn and the announcements share the reliable ordered channel, so a client
## always has the level before any announcement for it. Level objects must not announce with
## unreliable RPCs, which could overtake the spawn.

const MISSING_NODE := "Node not found"
## Seconds a join, a level change or an announcement may take to arrive: deadlines, not windows.
const ARRIVAL_SECONDS := 5.0
## Frames the server goes on announcing after the joiner has its level.
const AFTER_LEVEL_FRAMES := 10


func _touchables(level: Node) -> Array[Touchable]:
	var result: Array[Touchable] = []
	for node: Node in level.find_children("*", "Touchable", true, false):
		result.append(node as Touchable)
	return result


## Counts every touch_shown on each level `session` spawns from now on, as the level arrives.
func _count_touches(session: Node, count: Array[int]) -> void:
	session.get_node("LevelRoot").spawner().spawned.connect(func(level: Node) -> void:
		for touchable: Touchable in _touchables(level):
			touchable.touch_shown.connect(func(_peer: int) -> void: count[0] += 1))


func _retire_all_rigs() -> void:
	var bodies: Array[Player] = []
	for session: Node in _sessions:
		for child: Node in session.get_node("Bodies").get_children():
			if child is Player:
				bodies.append(child)
	_retire_rigs(get_tree(), bodies)


func test_late_joiner_while_the_server_announces_every_frame() -> void:
	var clients := await _start(TestPorts.at(32980), ["Ada"] as Array[String], &"test_room")
	var server := _server()
	var ada_id := _id(clients[0])
	var touchable: Touchable = _touchables(server.get_level())[0]
	var log := TestErrorLog.start()
	var cy := _new_session()
	var touches: Array[int] = [0]
	_count_touches(cy, touches)
	assert_int(cy.join("127.0.0.1", TestPorts.at(32980), "Cy")).is_equal(OK)
	var deadline := Clock.now() + ARRIVAL_SECONDS
	while cy.get_level() == null and Clock.now() < deadline:
		touchable._shown.rpc(ada_id, 0)
		await await_idle_frame()
	for i: int in AFTER_LEVEL_FRAMES:
		touchable._shown.rpc(ada_id, 0)
		await await_idle_frame()
	await _wait_seconds_for(func() -> bool: return touches[0] > 0, ARRIVAL_SECONDS)
	log.stop()
	assert_object(cy.get_level()).is_not_null()
	assert_int(touches[0]).is_greater(0)
	assert_array(log.errors()).is_empty()


func test_announcement_in_the_poll_that_connects_the_joiner() -> void:
	var clients := await _start(TestPorts.at(32981), ["Ada"] as Array[String], &"test_room")
	var server := _server()
	var ada_id := _id(clients[0])
	var touchable: Touchable = _touchables(server.get_level())[0]
	var connected: Array[int] = [0]
	server.multiplayer.peer_connected.connect(func(_peer: int) -> void:
		connected[0] += 1
		touchable._shown.rpc(ada_id, 0))
	var log := TestErrorLog.start()
	var cy := _new_session()
	var touches: Array[int] = [0]
	_count_touches(cy, touches)
	assert_int(cy.join("127.0.0.1", TestPorts.at(32981), "Cy")).is_equal(OK)
	await _wait_seconds_for(func() -> bool: return cy.get_level() != null and touches[0] >= 1, ARRIVAL_SECONDS)
	await _settle()
	log.stop()
	assert_int(connected[0]).is_equal(1)
	assert_object(cy.get_level()).is_not_null()
	assert_int(touches[0]).is_greater_equal(1)
	assert_array(log.errors()).is_empty()


func test_announcement_right_after_a_level_change_arrives() -> void:
	var clients := await _start(TestPorts.at(32982), ["Ada", "Bob"] as Array[String], &"test_room")
	var server := _server()
	var bob: Node = clients[1]
	var touches: Array[int] = [0]
	_count_touches(bob, touches)
	_retire_all_rigs()
	var log := TestErrorLog.start()
	assert_bool(server.change_level(&"lobby")).is_true()
	_touchables(server.get_level())[0]._shown.rpc(_id(clients[0]), 0)
	await _wait_seconds_for(func() -> bool: return touches[0] == 1, ARRIVAL_SECONDS)
	await _settle()
	log.stop()
	assert_int(touches[0]).is_equal(1)
	# A level change frees the old level's nodes while unreliable syncs for them may still be in flight.
	assert_array(log.errors_but_stale_sync()).is_empty()


## Bob processes nothing for 30 frames after the server changes level, while the server announces on
## the new level every frame; once he catches up he has the level and every announcement.
func test_slow_loader_logs_nothing_and_gets_every_announcement() -> void:
	const FRAMES := 30
	var clients := await _start(TestPorts.at(32983), ["Ada", "Bob"] as Array[String], &"test_room")
	var server := _server()
	var ada: Node = clients[0]
	var bob: Node = clients[1]
	var ada_id := _id(ada)
	var touches: Array[int] = [0]
	var uses: Array[int] = [0]
	_count_touches(bob, touches)
	bob.get_node("LevelRoot").spawner().spawned.connect(func(level: Node) -> void:
		Grabbable.all_in(level)[0].used.connect(func(_peer: int) -> void: uses[0] += 1))
	_retire_all_rigs()
	var log := TestErrorLog.start()
	get_tree().multiplayer_poll = false
	assert_bool(server.change_level(&"lobby")).is_true()
	var on_server := _touchables(server.get_level())
	var cube: Grabbable = Grabbable.all_in(server.get_level())[0]
	for i: int in FRAMES:
		on_server[i % on_server.size()]._shown.rpc(ada_id, 0)
		cube._used.rpc(ada_id)
		server.multiplayer.poll()
		ada.multiplayer.poll()
		await await_idle_frame()
	assert_int(touches[0]).is_equal(0)
	get_tree().multiplayer_poll = true
	await _wait_seconds_for(func() -> bool: return touches[0] == FRAMES and uses[0] == FRAMES, ARRIVAL_SECONDS)
	await _settle()
	log.stop()
	assert_str(String(bob.current_level_id())).is_equal("lobby")
	assert_int(bob.get_level().serial).is_equal(server.get_level().serial)
	assert_int(touches[0]).is_equal(FRAMES)
	assert_int(uses[0]).is_equal(FRAMES)
	assert_array(log.errors_but_stale_sync()).is_empty()


## The control: the logger does catch the error the other tests rule out.
func test_announcement_from_a_node_the_client_lacks_is_logged() -> void:
	var clients := await _start(TestPorts.at(32984), ["Ada"] as Array[String], &"test_room")
	var server := _server()
	var lever: Lever = load("res://interaction/lever.tscn").instantiate()
	lever.name = "ServerOnly"
	server.get_level().add_child(lever)
	var log := TestErrorLog.start()
	lever._holder_changed.rpc(_id(clients[0]), 1)
	var missing_errors := func() -> Array:
		return Array(log.errors()).filter(func(entry: String) -> bool: return entry.contains(MISSING_NODE))
	await _wait_seconds_for(func() -> bool: return not missing_errors.call().is_empty(), ARRIVAL_SECONDS)
	log.stop()
	var missing: Array = missing_errors.call()
	assert_array(missing).is_not_empty()
