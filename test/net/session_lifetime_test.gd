extends SessionHarness

## What a session leaves behind: its SceneMultiplayers are freed with it, and a join that ends
## before admission leaves the player where they were.

## Nobody listens here.
var dead_port := TestPorts.at(33219)

## Set by test_join_under_the_main_multiplayer for after_test to undo, so a failure part way cannot
## leave the tree's main MultiplayerAPI swapped for later suites.
var _main_swap: Dictionary = {}


func after_test() -> void:
	await super()
	if _main_swap.is_empty():
		return
	var tree := get_tree()
	var client: Node = _main_swap.client
	var server_root: Node = _main_swap.server_root
	for session: Node in [client, server_root.get_node_or_null("MainSession")]:
		if is_instance_valid(session):
			session.menu_level = &""
			session.leave()
	await _settle(2)
	if is_instance_valid(client):
		client.free()
	if is_instance_valid(server_root):
		server_root.free()
	tree.set_multiplayer(null, _main_swap.server_path)
	tree.set_multiplayer(_main_swap.old_main)
	_main_swap = {}


func _menu_session(player_name: String) -> Node:
	var session := _new_session()
	session.menu_level = &"menu"
	session.local_player_name = player_name
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	return session


## Tears `session` down as the harness does, a few frames later.
func _free_session(session: Node) -> void:
	session.menu_level = &""
	session.leave()
	await _settle(2)
	_sessions.erase(session)
	var path := session.get_path()
	var world := session.get_parent()
	session.free()
	world.free()
	get_tree().set_multiplayer(null, path)
	await _settle(2)


func test_hosted_session_frees_its_multiplayer() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(33200), false)).is_equal(OK)
	await _settle(3)
	var api: WeakRef = weakref(session.multiplayer)
	await _free_session(session)
	assert_object(api.get_ref()).is_null()


func test_offline_session_frees_its_multiplayer() -> void:
	var session := _menu_session("Ada")
	await _settle(3)
	var api: WeakRef = weakref(session.multiplayer)
	await _free_session(session)
	assert_object(api.get_ref()).is_null()


func test_joined_session_frees_both_multiplayers() -> void:
	var server := _new_session()
	assert_int(server.host(TestPorts.at(33201), true)).is_equal(OK)
	var session := _menu_session("Ada")
	await _settle(3)
	var menu_api: WeakRef = weakref(session.multiplayer)
	assert_int(session.switch_to_join("127.0.0.1", TestPorts.at(33201), "Ada")).is_equal(OK)
	var join_api: WeakRef = weakref(session._switch.join_api())
	var joined := func() -> bool:
		return session.current_level_id() == &"lobby" and not session.is_offline() and session.get_body(_id(session)) != null
	assert_bool(await _wait_seconds_for(joined, 5.0)).is_true()
	# Compared as a bool: an object assertion keeps its value alive until the test ends.
	assert_bool(session.multiplayer == join_api.get_ref()).is_true()
	await _settle(2)
	assert_object(menu_api.get_ref()).is_null()
	await _free_session(session)
	assert_object(join_api.get_ref()).is_null()


func test_cancelled_join_frees_its_multiplayer() -> void:
	var session := _menu_session("Ada")
	await _settle(3)
	assert_int(session.switch_to_join("127.0.0.1", dead_port, "Ada")).is_equal(OK)
	var join_api: WeakRef = weakref(session._switch.join_api())
	await _settle(3)
	session.leave()
	assert_bool(session.is_connecting()).is_false()
	await _settle(3)
	assert_object(join_api.get_ref()).is_null()


func test_session_freed_during_a_join_frees_it() -> void:
	var session := _menu_session("Ada")
	await _settle(3)
	assert_int(session.switch_to_join("127.0.0.1", dead_port, "Ada")).is_equal(OK)
	var join_api: WeakRef = weakref(session._switch.join_api())
	var menu_api: WeakRef = weakref(session.multiplayer)
	await _settle(3)
	_sessions.erase(session)
	var path := session.get_path()
	var world := session.get_parent()
	session.free()
	world.free()
	get_tree().set_multiplayer(null, path)
	await _settle(2)
	assert_object(join_api.get_ref()).is_null()
	assert_object(menu_api.get_ref()).is_null()


## A server that accepts the connection and goes away before it admits the player.
func test_server_gone_before_admission_keeps_the_menu() -> void:
	var raw := ENetMultiplayerPeer.new()
	assert_int(raw.create_server(TestPorts.at(33202))).is_equal(OK)
	var connected: Array[int] = []
	raw.peer_connected.connect(func(id: int) -> void: connected.append(id))
	var session := _menu_session("Ada")
	await _settle(3)
	var level: Level = session.get_level()
	var body: Player = session.get_body(1)
	assert_int(session.switch_to_join("127.0.0.1", TestPorts.at(33202), "Ada")).is_equal(OK)
	var deadline := Clock.now() + 5.0
	while connected.is_empty() and Clock.now() < deadline:
		raw.poll()
		await await_idle_frame()
	assert_array(connected).has_size(1)
	assert_bool(session.is_connecting()).is_true()
	raw.close()
	assert_bool(await _wait_seconds_for(func() -> bool: return not session.is_connecting(), 10.0)).is_true()
	await _settle(3)
	assert_str(session.last_end_reason).is_equal(GameSession.REASON_CONNECT_FAILED)
	assert_object(session.get_level()).is_same(level)
	assert_object(session.get_body(1)).is_same(body)
	assert_bool(session.is_offline()).is_true()


## The game's own case: the session is under the tree's main MultiplayerAPI, which the join
## replaces. The server is rooted one node above a session of the same name, so both see the same
## paths, as two game processes do.
func test_join_under_the_main_multiplayer() -> void:
	var tree := get_tree()
	var old_main := tree.get_multiplayer()
	var server_root := SubViewport.new()
	server_root.name = "ServerRoot"
	server_root.own_world_3d = true
	add_child(server_root)
	_main_swap = {"old_main": old_main, "server_root": server_root, "server_path": server_root.get_path(), "client": null}
	var server: Node = SESSION_SCENE.instantiate()
	server.name = "MainSession"
	server.voice_devices = false
	server.advertise_lan = false
	tree.set_multiplayer(SceneMultiplayer.new(), server_root.get_path())
	server_root.add_child(server)
	var fresh_main := SceneMultiplayer.new()
	tree.set_multiplayer(fresh_main)
	var client: Node = SESSION_SCENE.instantiate()
	client.name = "MainSession"
	client.voice_devices = false
	client.advertise_lan = false
	client.menu_level = &"menu"
	client.local_player_name = "Ada"
	tree.root.add_child(client)
	_main_swap.client = client
	assert_object(client.multiplayer).is_same(fresh_main)

	assert_int(server.host(TestPorts.at(33203), true)).is_equal(OK)
	assert_int(client.start_offline(&"menu")).is_equal(OK)
	await _settle(3)
	var log := TestErrorLog.start()
	assert_int(client.switch_to_join("127.0.0.1", TestPorts.at(33203), "Ada")).is_equal(OK)
	var joined := func() -> bool:
		return client.current_level_id() == &"lobby" and client.get_body(_id(client)) != null
	assert_bool(await _wait_seconds_for(joined, 5.0)).is_true()
	await _settle()
	log.stop()
	assert_array(Array(log.errors())).is_empty()
	assert_object(tree.get_multiplayer()).is_same(client.multiplayer)
	assert_object(client.multiplayer).is_not_same(fresh_main)
	assert_object(server.get_body(_id(client))).is_not_null()
	assert_str(server.get_player(_id(client)).player_name).is_equal("Ada")
