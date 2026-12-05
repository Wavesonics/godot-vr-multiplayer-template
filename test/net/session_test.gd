extends GdUnitTestSuite

const SESSION_SCENE := preload("res://net/session.tscn")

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


func test_host_twice_on_same_port_fails() -> void:
	var first := _new_session()
	var second := _new_session()
	assert_int(first.host(TestPorts.at(32100), true)).is_equal(OK)
	assert_int(second.host(TestPorts.at(32100), true)).is_not_equal(OK)
	assert_bool(second.is_active()).is_false()
	assert_bool(first.is_active()).is_true()


func test_leave_when_inactive_emits_ended_once() -> void:
	var session := _new_session()
	var reasons: Array[String] = []
	session.session_ended.connect(func(reason: String) -> void: reasons.append(reason))
	session.leave("x")
	assert_array(reasons).contains_exactly(["x"])


func test_player_host_has_own_player_info() -> void:
	var session := _new_session()
	session.local_player_name = "Ada"
	assert_int(session.host(TestPorts.at(32101), false)).is_equal(OK)
	assert_int(session.get_players().size()).is_equal(1)
	assert_str(session.get_player(1).player_name).is_equal("Ada")
	assert_int(session.host_peer_id()).is_equal(1)


func test_dedicated_has_no_players() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32102), true)).is_equal(OK)
	assert_array(session.get_players()).is_empty()
	assert_int(session.host_peer_id()).is_equal(0)


func test_huge_hello_name_is_capped_quickly() -> void:
	var server := _new_session()
	var client := _new_session()
	assert_int(server.host(TestPorts.at(32103), true)).is_equal(OK)
	assert_int(client.join("127.0.0.1", TestPorts.at(32103), "x".repeat(1000000))).is_equal(OK)
	var start := Time.get_ticks_msec()
	while server.get_players().is_empty() and Time.get_ticks_msec() - start < 10000:
		await get_tree().process_frame
	assert_int(Time.get_ticks_msec() - start).is_less(3000)
	assert_int(server.get_players().size()).is_equal(1)
	assert_int(server.get_players()[0].player_name.length()).is_equal(Handshake.MAX_NAME_LENGTH)


func test_host_after_leave_in_same_frame_names_info_by_peer() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32104), false)).is_equal(OK)
	session.leave()
	assert_bool(session.player_hosted).is_false()
	assert_int(session.host(TestPorts.at(32105), false)).is_equal(OK)
	assert_str(String(session.get_player(1).name)).is_equal("1")


func _wait_until(done: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if done.call():
			return true
		await get_tree().process_frame
	return done.call()


func test_version_mismatch_is_refused_before_any_replication() -> void:
	var server := _new_session()
	var client := _new_session()
	var config := client.config.duplicate() as GameConfig
	config.protocol_version = 1
	client.config = config
	var ended: Array[String] = []
	var joined: Array[PlayerInfo] = []
	var levels: Array[StringName] = []
	client.session_ended.connect(func(reason: String) -> void: ended.append(reason))
	client.player_joined.connect(func(info: PlayerInfo) -> void: joined.append(info))
	client.level_changed.connect(func(id: StringName) -> void: levels.append(id))
	var server_joined: Array[PlayerInfo] = []
	server.player_joined.connect(func(info: PlayerInfo) -> void: server_joined.append(info))
	var errors := TestErrorLog.start()
	assert_int(server.host(TestPorts.at(32106), true)).is_equal(OK)
	assert_int(client.join("127.0.0.1", TestPorts.at(32106), "Ada")).is_equal(OK)
	assert_bool(await _wait_until(func() -> bool: return not client.is_active(), 10.0)).is_true()
	await _wait_until(func() -> bool: return false, 0.5)
	errors.stop()
	assert_array(Array(errors.errors())).is_empty()
	assert_array(ended).contains_exactly(["Version mismatch: this game is v1, the server is v2."])
	assert_array(server.get_players()).is_empty()
	assert_array(server_joined).is_empty()
	assert_array(joined).is_empty()
	assert_array(levels).is_empty()
	assert_object(client.get_level()).is_null()


## A raw ENet client that connects and never says anything.
func test_silent_peer_is_dropped_and_never_sent_anything() -> void:
	var server := _new_session()
	assert_int(server.host(TestPorts.at(32107), true)).is_equal(OK)
	var raw := ENetMultiplayerPeer.new()
	assert_int(raw.create_client("127.0.0.1", TestPorts.at(32107))).is_equal(OK)
	var seen := {"connected": false, "packets": 0}
	var poll_raw := func() -> bool:
		raw.poll()
		while raw.get_available_packet_count() > 0:
			raw.get_packet()
			seen["packets"] += 1
		if raw.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			seen["connected"] = true
		return seen["connected"] and raw.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED
	var start := Time.get_ticks_msec()
	var dropped: bool = await _wait_until(poll_raw, server.AUTH_TIMEOUT + 10.0)
	raw.close()
	assert_bool(seen["connected"]).is_true()
	assert_bool(dropped).is_true()
	assert_int(Time.get_ticks_msec() - start).is_less(int((server.AUTH_TIMEOUT + 3.0) * 1000.0))
	assert_int(seen["packets"]).is_equal(0)
	assert_array(server.get_players()).is_empty()


## A client that sends `data` as its handshake. Returns what the server answered, or "" if nothing.
func _send_raw_hello(port: int, data: PackedByteArray) -> String:
	var node := Node.new()
	node.name = "RawClient%d" % port
	var mp := SceneMultiplayer.new()
	get_tree().set_multiplayer(mp, NodePath("%s/%s" % [get_path(), node.name]))
	add_child(node)
	var answer := {"reason": "", "failed": false}
	mp.auth_callback = func(_id: int, reply: PackedByteArray) -> void:
		answer["reason"] = Handshake.decode_reason(reply)
	mp.peer_authenticating.connect(func(id: int) -> void:
		mp.send_auth(id, data)
		mp.complete_auth(id))
	mp.peer_authentication_failed.connect(func(_id: int) -> void: answer["failed"] = true)
	var peer := ENetMultiplayerPeer.new()
	assert_int(peer.create_client("127.0.0.1", port)).is_equal(OK)
	mp.multiplayer_peer = peer
	await _wait_until(func() -> bool: return answer["failed"], 10.0)
	mp.multiplayer_peer.close()
	mp.multiplayer_peer = OfflineMultiplayerPeer.new()
	var path := node.get_path()
	node.free()
	get_tree().set_multiplayer(null, path)
	return answer["reason"]


func test_garbage_hello_is_refused_without_errors() -> void:
	var server := _new_session()
	assert_int(server.host(TestPorts.at(32108), true)).is_equal(OK)
	var own: int = server.config.protocol_version
	var bad_utf8 := Handshake.encode_hello(own, "Ada")
	bad_utf8.append_array(PackedByteArray([0xc0, 0x80, 0xff]))
	var huge := Handshake.encode_hello(own, "")
	huge.resize(200000)
	var errors := TestErrorLog.start()
	var reasons: Array[String] = []
	for data: PackedByteArray in [PackedByteArray([1, 2, 3]), bad_utf8, huge, var_to_bytes(["Ada", 1])]:
		reasons.append(await _send_raw_hello(TestPorts.at(32108), data))
	errors.stop()
	assert_array(Array(errors.errors())).is_empty()
	assert_array(reasons).is_equal([Handshake.REASON_INVALID, Handshake.REASON_INVALID, Handshake.REASON_INVALID,
			Handshake.REASON_VERSION % [28, own]])
	assert_array(server.get_players()).is_empty()


func test_large_hello_from_a_newer_version_is_refused_for_its_version() -> void:
	var server := _new_session()
	assert_int(server.host(TestPorts.at(32112), true)).is_equal(OK)
	var newer: int = server.config.protocol_version + 1
	var data := Handshake.encode_hello(newer, "")
	data.append_array("a".repeat(2000).to_utf8_buffer())
	assert_str(await _send_raw_hello(TestPorts.at(32112), data)).is_equal(Handshake.REASON_VERSION % [newer, newer - 1])
	assert_array(server.get_players()).is_empty()


## Its windowed half (voice devices on) runs only in a windowed run, such as runtest.sh with a
## display; tools/test.sh runs headless and checks the other half.
func test_voice_devices_default_to_having_a_display() -> void:
	var session: Node = auto_free(SESSION_SCENE.instantiate())
	assert_bool(session.voice_devices).is_equal(DisplayServer.get_name() != "headless")


func test_of_finds_the_nearest_session_and_level() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32109), true)).is_equal(OK)
	var level: Level = session.get_level()
	var deep := Node.new()
	var mid := Node3D.new()
	level.add_child(mid)
	mid.add_child(deep)
	assert_object(GameSession.of(deep)).is_same(session)
	assert_object(Level.of(deep)).is_same(level)
	assert_object(Level.of(level)).is_null()
	assert_object(GameSession.of(session)).is_null()
	assert_object(GameSession.of(null)).is_null()
	assert_object(Level.of(null)).is_null()


func test_leave_inside_a_physics_frame_is_deferred() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32110), true)).is_equal(OK)
	var reasons: Array[String] = []
	session.session_ended.connect(func(reason: String) -> void: reasons.append(reason))
	var active_in_frame: Array[bool] = []
	var leave_twice := func() -> void:
		session.leave("first")
		session.leave("second")
		active_in_frame.append(session.is_active())
	get_tree().physics_frame.connect(leave_twice, CONNECT_ONE_SHOT)
	await get_tree().physics_frame
	assert_bool(Engine.is_in_physics_frame()).is_true()
	assert_array(active_in_frame).is_equal([true])
	assert_bool(session.is_active()).is_true()
	assert_array(reasons).is_empty()
	await await_idle_frame()
	assert_bool(session.is_active()).is_false()
	assert_array(reasons).contains_exactly(["first"])


## A windowed dedicated server has voice devices but no player to hear them.
func test_dedicated_server_never_plays_voice() -> void:
	var session := _new_session()
	session.voice_devices = true
	assert_int(session.host(TestPorts.at(32111), true)).is_equal(OK)
	assert_bool(session.voice.playback).is_false()


## Checked without a session, which would open the microphone of a player host or client.
func test_players_use_voice_devices_when_they_have_them() -> void:
	assert_bool(GameSession.uses_voice_devices(true, true, true)).is_true()
	assert_bool(GameSession.uses_voice_devices(true, false, false)).is_true()
	assert_bool(GameSession.uses_voice_devices(true, false, true)).is_false()
	assert_bool(GameSession.uses_voice_devices(false, true, true)).is_false()
	assert_bool(GameSession.uses_voice_devices(false, false, false)).is_false()
