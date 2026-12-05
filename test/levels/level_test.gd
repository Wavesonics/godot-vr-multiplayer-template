extends GdUnitTestSuite

const SESSION_SCENE := preload("res://net/session.tscn")
const LOBBY_PATH := "res://levels/lobby/lobby.tscn"
const TEST_ROOM_PATH := "res://levels/test_room/test_room.tscn"
const PORTAL_PATH := "res://test/levels/portal_level.tscn"

var _sessions: Array[Node] = []


## Headless runs keep the local rig too (see Player.keep_rig_headless).
func before() -> void:
	Player.keep_rig_headless = true


func after() -> void:
	Player.keep_rig_headless = false


func _new_session() -> Node:
	var session: Node = SESSION_SCENE.instantiate()
	session.voice_devices = false
	session.advertise_lan = false
	session.name = "Session%d" % _sessions.size()
	# Session connects to its multiplayer signals in _ready, so the instance gets its own before entering the tree.
	get_tree().set_multiplayer(SceneMultiplayer.new(), NodePath("%s/%s" % [get_path(), session.name]))
	add_child(session)
	_sessions.append(session)
	return session


func after_test() -> void:
	for session: Node in _sessions:
		session.leave()
	# leave() queues the level for deletion; let that happen before the session goes.
	await await_idle_frame()
	for session: Node in _sessions:
		var path := session.get_path()
		session.free()
		get_tree().set_multiplayer(null, path)
	_sessions.clear()


func _level_children(session: Node) -> Array[Level]:
	var levels: Array[Level] = []
	for child: Node in session.get_node("LevelRoot").get_children():
		if child is Level:
			levels.append(child)
	return levels


func test_spawn_point_wraps() -> void:
	var level: Level = auto_free((load("res://levels/lobby/lobby.tscn") as PackedScene).instantiate())
	add_child(level)
	assert_int(level.get_node("SpawnPoints").get_child_count()).is_equal(4)
	assert_bool(level.spawn_point(5).is_equal_approx(level.spawn_point(1))).is_true()
	assert_bool(level.spawn_point(0).is_equal_approx(level.spawn_point(1))).is_false()


func test_spawn_points_face_center() -> void:
	for path: String in ["res://levels/lobby/lobby.tscn", "res://levels/test_room/test_room.tscn",
			"res://levels/arena/arena.tscn", "res://levels/menu/menu.tscn"]:
		var level: Level = auto_free((load(path) as PackedScene).instantiate())
		add_child(level)
		for i: int in 4:
			var t := level.spawn_point(i)
			assert_float(t.origin.y).is_equal_approx(0.0, 0.001)
			var to_center := (Vector3.ZERO - t.origin).normalized()
			assert_vector(-t.basis.z).is_equal_approx(to_center, Vector3.ONE * 0.001)


func test_spawn_point_without_markers_is_identity() -> void:
	var level: Level = auto_free(Level.new())
	add_child(level)
	assert_bool(level.spawn_point(3).is_equal_approx(Transform3D.IDENTITY)).is_true()


func test_host_loads_default_level() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32120), true)).is_equal(OK)
	assert_str(String(session.current_level_id())).is_equal("lobby")
	assert_object(session.get_level()).is_not_null()


func test_host_loads_start_level() -> void:
	var session := _new_session()
	session.start_level = &"test_room"
	assert_int(session.host(TestPorts.at(32121), true)).is_equal(OK)
	assert_str(String(session.current_level_id())).is_equal("test_room")


func test_host_with_unknown_start_level_loads_default() -> void:
	var session := _new_session()
	session.start_level = &"nope"
	assert_int(session.host(TestPorts.at(32122), true)).is_equal(OK)
	assert_str(String(session.current_level_id())).is_equal("lobby")


func test_change_level_replaces_level() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32123), true)).is_equal(OK)
	var changed: Array[StringName] = []
	session.level_changed.connect(func(id: StringName) -> void: changed.append(id))
	assert_bool(session.change_level(&"test_room")).is_true()
	await await_idle_frame()
	assert_str(String(session.current_level_id())).is_equal("test_room")
	assert_int(_level_children(session).size()).is_equal(1)
	assert_object(session.get_level()).is_same(_level_children(session)[0])
	assert_array(changed).contains_exactly([&"test_room"])
	assert_str(session.get_level().scene_file_path).is_equal(TEST_ROOM_PATH)


func test_change_level_unknown_keeps_level() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32124), true)).is_equal(OK)
	var level: Level = session.get_level()
	assert_bool(session.change_level(&"nope")).is_false()
	await await_idle_frame()
	assert_str(String(session.current_level_id())).is_equal("lobby")
	assert_object(session.get_level()).is_same(level)


func test_change_level_when_not_server_fails() -> void:
	var session := _new_session()
	assert_bool(session.change_level(&"lobby")).is_false()
	assert_object(session.get_level()).is_null()
	assert_str(String(session.current_level_id())).is_empty()


func test_leave_frees_level() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32125), true)).is_equal(OK)
	session.leave()
	await await_idle_frame()
	assert_object(session.get_level()).is_null()
	assert_array(_level_children(session)).is_empty()
	assert_str(String(session.current_level_id())).is_empty()


func _entry(id: StringName, scene_path: String) -> LevelEntry:
	var entry := LevelEntry.new()
	entry.id = id
	entry.scene_path = scene_path
	return entry


## Lobby first, then a missing scene and a scene whose root is not a Level.
func _broken_registry(include_lobby: bool) -> LevelRegistry:
	var registry := LevelRegistry.new()
	if include_lobby:
		registry.entries.append(_entry(&"lobby", LOBBY_PATH))
	registry.entries.append(_entry(&"missing", "res://test/levels/does_not_exist.tscn"))
	registry.entries.append(_entry(&"not_level", "res://test/levels/not_a_level.tscn"))
	return registry


func test_change_level_to_missing_scene_keeps_level() -> void:
	var session := _new_session()
	session.level_registry = _broken_registry(true)
	assert_int(session.host(TestPorts.at(32126), true)).is_equal(OK)
	var level: Level = session.get_level()
	var changed: Array[StringName] = []
	session.level_changed.connect(func(id: StringName) -> void: changed.append(id))
	assert_bool(session.change_level(&"missing")).is_false()
	await await_idle_frame()
	assert_object(session.get_level()).is_same(level)
	assert_str(String(session.current_level_id())).is_equal("lobby")
	assert_array(changed).is_empty()


func test_change_level_to_non_level_scene_keeps_level() -> void:
	var session := _new_session()
	session.level_registry = _broken_registry(true)
	assert_int(session.host(TestPorts.at(32127), true)).is_equal(OK)
	var level: Level = session.get_level()
	var changed: Array[StringName] = []
	session.level_changed.connect(func(id: StringName) -> void: changed.append(id))
	assert_bool(session.change_level(&"not_level")).is_false()
	await await_idle_frame()
	assert_object(session.get_level()).is_same(level)
	assert_str(String(session.current_level_id())).is_equal("lobby")
	assert_int(_level_children(session).size()).is_equal(1)
	assert_array(changed).is_empty()


func test_host_with_broken_start_level_loads_default() -> void:
	var session := _new_session()
	session.level_registry = _broken_registry(true)
	session.start_level = &"not_level"
	assert_int(session.host(TestPorts.at(32128), true)).is_equal(OK)
	assert_str(String(session.current_level_id())).is_equal("lobby")


func test_host_with_no_loadable_level_fails() -> void:
	var session := _new_session()
	session.level_registry = _broken_registry(false)
	assert_int(session.host(TestPorts.at(32129), true)).is_not_equal(OK)
	assert_bool(session.is_active()).is_false()
	assert_object(session.get_level()).is_null()
	assert_str(String(session.current_level_id())).is_empty()
	# The port is released, so hosting again with a working registry succeeds.
	session.level_registry = LevelRegistry.load_default()
	assert_int(session.host(TestPorts.at(32129), true)).is_equal(OK)


func test_change_level_from_inside_level() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32130), true)).is_equal(OK)
	# The level itself emits, as a level script or portal signal would; an object cannot be freed while emitting.
	var level: Level = session.get_level()
	level.add_user_signal("entered")
	var results: Array[bool] = []
	level.connect("entered", func() -> void: results.append(session.change_level(&"test_room")))
	level.emit_signal("entered")
	assert_array(results).contains_exactly([true])
	await await_idle_frame()
	assert_int(_level_children(session).size()).is_equal(1)
	assert_str(session.get_level().scene_file_path).is_equal(TEST_ROOM_PATH)
	assert_str(String(session.current_level_id())).is_equal("test_room")


func test_change_level_from_portal_body_entered() -> void:
	var session := _new_session()
	var registry := LevelRegistry.new()
	registry.entries.append(_entry(&"portal", PORTAL_PATH))
	registry.entries.append(_entry(&"lobby", LOBBY_PATH))
	session.level_registry = registry
	var errors := TestErrorLog.start()
	assert_int(session.host(TestPorts.at(32131), true)).is_equal(OK)
	assert_str(String(session.current_level_id())).is_equal("portal")
	for i: int in 300:
		await get_tree().physics_frame
		if session.current_level_id() == &"lobby":
			break
	await _settle(2)
	errors.stop()
	assert_str(String(session.current_level_id())).is_equal("lobby")
	assert_int(_level_children(session).size()).is_equal(1)
	assert_str(session.get_level().scene_file_path).is_equal(LOBBY_PATH)
	assert_array(Array(errors.errors())).is_empty()


func test_change_level_twice_in_physics_frame_last_wins() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32132), true)).is_equal(OK)
	var level: Level = session.get_level()
	var changed: Array[StringName] = []
	session.level_changed.connect(func(id: StringName) -> void: changed.append(id))
	await get_tree().physics_frame
	assert_bool(Engine.is_in_physics_frame()).is_true()
	assert_bool(session.change_level(&"test_room")).is_true()
	assert_bool(session.change_level(&"lobby")).is_true()
	assert_object(session.get_level()).is_same(level)
	await _settle(2)
	assert_array(changed).contains_exactly([&"lobby"])
	assert_int(_level_children(session).size()).is_equal(1)
	assert_object(session.get_level()).is_not_same(level)
	assert_str(session.get_level().scene_file_path).is_equal(LOBBY_PATH)


func test_leave_drops_level_change_from_physics_frame() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32133), true)).is_equal(OK)
	await get_tree().physics_frame
	var changes: Array[StringName] = []
	session.level_changed.connect(func(level_id: StringName) -> void: changes.append(level_id))
	var entered: Array[Node] = []
	var on_added := func(node: Node) -> void:
		if node is Level:
			entered.append(node)
	get_tree().node_added.connect(on_added)
	assert_bool(session.change_level(&"test_room")).is_true()
	session.leave()
	assert_bool(session.change_level(&"lobby")).is_false()
	await _settle(2)
	get_tree().node_added.disconnect(on_added)
	assert_array(changes).is_empty()
	assert_array(entered).is_empty()
	assert_object(session.get_level()).is_null()
	assert_array(_level_children(session)).is_empty()
	assert_str(String(session.current_level_id())).is_empty()


func test_change_level_when_spawner_cannot_spawn_keeps_level() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32134), true)).is_equal(OK)
	var level: Level = session.get_level()
	var spawner: MultiplayerSpawner = session.get_node("LevelRoot/LevelSpawner")
	spawner.set_multiplayer_authority(2)
	assert_bool(session.change_level(&"test_room")).is_false()
	await _settle(2)
	assert_object(session.get_level()).is_same(level)
	assert_str(String(session.current_level_id())).is_equal("lobby")
	spawner.set_multiplayer_authority(1)


func _join(server: Node, client: Node, port: int) -> void:
	assert_int(server.host(port, true)).is_equal(OK)
	assert_int(client.join("127.0.0.1", port, "Ada")).is_equal(OK)
	for i: int in 300:
		await await_idle_frame()
		if client.get_player(client.multiplayer.get_unique_id()) != null and client.get_level() != null:
			return
	fail("client never joined")


func _settle(frames: int = 20) -> void:
	for i: int in frames:
		await await_idle_frame()


func test_connected_client_follows_level_changes() -> void:
	var server := _new_session()
	var client := _new_session()
	await _join(server, client, TestPorts.at(32135))
	assert_str(String(client.current_level_id())).is_equal("lobby")
	var changed: Array[StringName] = []
	client.level_changed.connect(func(id: StringName) -> void: changed.append(id))

	assert_bool(server.change_level(&"test_room")).is_true()
	await _settle()
	assert_int(_level_children(client).size()).is_equal(1)
	assert_str(client.get_level().scene_file_path).is_equal(TEST_ROOM_PATH)
	assert_str(String(client.current_level_id())).is_equal("test_room")

	assert_bool(server.change_level(&"test_room")).is_true()
	await _settle()
	assert_int(_level_children(client).size()).is_equal(1)
	assert_str(String(client.current_level_id())).is_equal("test_room")
	assert_array(changed).contains_exactly([&"test_room", &"test_room"])

	var level: Level = client.get_level()
	assert_bool(client.change_level(&"lobby")).is_false()
	await _settle(2)
	assert_object(client.get_level()).is_same(level)
	assert_str(String(client.current_level_id())).is_equal("test_room")

	client.leave()
	await await_idle_frame()
	assert_array(_level_children(client)).is_empty()
	assert_str(String(client.current_level_id())).is_empty()


func test_client_clears_level_id_on_despawn() -> void:
	var server := _new_session()
	var client := _new_session()
	await _join(server, client, TestPorts.at(32136))
	var level: Level = server.get_level()
	level.get_parent().remove_child(level)
	level.queue_free()
	await _settle()
	assert_object(client.get_level()).is_null()
	assert_str(String(client.current_level_id())).is_empty()
