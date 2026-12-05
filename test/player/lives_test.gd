extends SessionHarness

const RESPAWN_DELAY := 0.3
## Meters a player is moved away from a spawn: a head jump beyond PoseRules.MAX_HEAD_STEP.
const ASIDE := 3.0

var _ada: Node = null
var _bob: Node = null
var _ada_id: int = 0
var _bob_id: int = 0
var _all: Array[Node] = []


func _begin(port: int) -> void:
	var clients := await _start(port, ["Ada", "Bob"] as Array[String])
	var server := _server()
	server.config = server.config.duplicate()
	server.config.respawn_delay = RESPAWN_DELAY
	_ada = clients[0]
	_bob = clients[1]
	_ada_id = _id(_ada)
	_bob_id = _id(_bob)
	_all = [server, _ada, _bob]


## ASIDE along the spawn's own sideways axis, away from the middle of the room (x = 0): open floor
## inside the lobby's walls (see lobby_test.gd).
static func aside_of(spawn: Transform3D) -> Vector3:
	var side := spawn.basis.x if spawn.origin.x >= 0.0 else -spawn.basis.x
	return spawn.origin + side * ASIDE


func _info(session: Node, peer_id: int) -> PlayerInfo:
	return session.get_player(peer_id)


func test_damage_reaches_every_peer() -> void:
	await _begin(TestPorts.at(32200))
	assert_bool(_server().lives.damage(_bob_id, 25, _ada_id)).is_true()
	await _settle()
	for session: Node in _all:
		assert_int(_info(session, _bob_id).health).is_equal(75)
		assert_bool(_info(session, _bob_id).alive).is_true()


func test_death_and_respawn() -> void:
	await _begin(TestPorts.at(32201))
	var server := _server()
	await _put_hand_at(_bob, 1, _item(server).global_position + Vector3(0, 0.3, 0))
	_item(_bob).request_grab(1)
	await _settle()
	assert_int(_item(server).holder_peer).is_equal(_bob_id)
	var spawn: Transform3D = server.spawn_transform_for(_bob_id)
	_own_body(_bob).teleport(Transform3D(Basis.IDENTITY, aside_of(spawn)))
	var died: Array = []
	server.lives.player_died.connect(func(victim: int, killer: int) -> void: died.append([victim, killer]))

	assert_bool(server.lives.damage(_bob_id, 100, _ada_id)).is_true()
	await _settle()
	assert_int(server.grabs.holder_of(_item(server).item_id())).is_equal(0)
	for session: Node in _all:
		assert_bool(_info(session, _bob_id).alive).is_false()
		assert_int(_info(session, _bob_id).health).is_equal(0)
		assert_int(_info(session, _bob_id).deaths).is_equal(1)
		assert_int(_info(session, _ada_id).kills).is_equal(1)
		assert_int(_item(session).holder_peer).is_equal(0)
		var body: Player = session.get_body(_bob_id)
		assert_bool(body.is_alive()).is_false()
		assert_bool(body.get_node("Avatar").visible).is_false()
		for hurtbox: Hurtbox in body.find_children("*", "Hurtbox", true, false):
			assert_bool(hurtbox.monitorable).is_false()
			assert_int(hurtbox.collision_layer).is_equal(0)
	assert_array(died).is_equal([[_bob_id, _ada_id]])

	# Measured as soon as the respawn lands: the windowed runner's rig later walks the body toward its
	# camera, which _put_hand_at() left near the item.
	var respawned := func() -> bool:
		return (_feet(_own_body(_bob)).distance_to(spawn.origin) < 0.1
				and _all.all(func(session: Node) -> bool: return _info(session, _bob_id).alive))
	var deadline := Clock.now() + 3.0
	while not respawned.call() and Clock.now() < deadline:
		await await_idle_frame()
	assert_float(_feet(_own_body(_bob)).distance_to(spawn.origin)).is_less(0.1)
	await _settle()
	for session: Node in _all:
		assert_bool(_info(session, _bob_id).alive).is_true()
		assert_int(_info(session, _bob_id).health).is_equal(100)
		var body: Player = session.get_body(_bob_id)
		assert_bool(body.get_node("Avatar").visible).is_true()
		for hurtbox: Hurtbox in body.find_children("*", "Hurtbox", true, false):
			assert_bool(hurtbox.monitorable).is_true()
			assert_int(hurtbox.collision_layer).is_equal(Hurtbox.LAYER)
	assert_array(died).has_size(1)


func test_grab_in_reach_right_after_respawn() -> void:
	await _begin(TestPorts.at(32202))
	var server := _server()
	var spawn: Transform3D = server.spawn_transform_for(_bob_id)
	_item(server).gravity_scale = 0.0
	_item(server).global_transform = Transform3D(Basis.IDENTITY, spawn * Player.HAND_OFFSET)
	_item(server).linear_velocity = Vector3.ZERO
	# A jump within the window after the body spawned would be dropped, not shown.
	await _seconds(Player.EXPECTED_JUMP_WINDOW)
	_own_body(_bob).teleport(Transform3D(Basis.IDENTITY, aside_of(spawn)))
	await _seconds(TestHands.LEAD)

	assert_bool(server.lives.damage(_bob_id, 100, _ada_id)).is_true()
	await _poll(func() -> bool: return _feet(_own_body(_bob)).distance_to(spawn.origin) < 0.1)
	assert_float(_feet(_own_body(_bob)).distance_to(spawn.origin)).is_less(0.1)
	await _seconds(0.15)
	_item(_bob).request_grab(1)
	await _settle()
	assert_int(server.grabs.holder_of(_item(server).item_id())).is_equal(_bob_id)


func test_dead_players_cannot_be_hurt_or_grab() -> void:
	await _begin(TestPorts.at(32203))
	var server := _server()
	await _put_hand_at(_bob, 1, _item(server).global_position + Vector3(0, 0.3, 0))
	assert_bool(server.lives.damage(_bob_id, 100, _ada_id)).is_true()
	assert_bool(server.lives.damage(_bob_id, 10, _ada_id)).is_false()
	assert_int(_info(server, _bob_id).deaths).is_equal(1)
	# Sent at once, so the server answers it while Bob is still dead.
	_item(_bob).request_grab(1)
	await _settle()
	assert_int(server.grabs.holder_of(_item(server).item_id())).is_equal(0)
	assert_int(_item(_bob).holder_peer).is_equal(0)


func test_damage_disabled_level() -> void:
	await _begin(TestPorts.at(32204))
	var server := _server()
	server.get_level().damage_enabled = false
	assert_bool(server.lives.damage(_bob_id, 25, _ada_id)).is_false()
	await _settle()
	for session: Node in _all:
		assert_int(_info(session, _bob_id).health).is_equal(100)


func test_zero_or_negative_damage_changes_nothing() -> void:
	await _begin(TestPorts.at(32205))
	var server := _server()
	assert_bool(server.lives.damage(_bob_id, 0, _ada_id)).is_false()
	assert_bool(server.lives.damage(_bob_id, -5, _ada_id)).is_false()
	assert_bool(server.lives.damage(9999, 10, _ada_id)).is_false()
	assert_int(_info(server, _bob_id).health).is_equal(100)


func test_self_kill_gives_no_kill() -> void:
	await _begin(TestPorts.at(32206))
	assert_bool(_server().lives.damage(_bob_id, 100, _bob_id)).is_true()
	await _settle()
	for session: Node in _all:
		assert_int(_info(session, _bob_id).deaths).is_equal(1)
		assert_int(_info(session, _bob_id).kills).is_equal(0)


func test_victim_leaves_while_dead() -> void:
	await _begin(TestPorts.at(32207))
	var server := _server()
	var respawned: Array[int] = []
	server.lives.player_respawned.connect(func(peer_id: int) -> void: respawned.append(peer_id))
	var log := TestErrorLog.start()
	assert_bool(server.lives.damage(_bob_id, 100, _ada_id)).is_true()
	await _settle()
	_forget_rig_of(_bob)
	_bob.leave()
	await _poll(func() -> bool: return server.get_player(_bob_id) == null)
	await _seconds(0.5)
	log.stop()
	assert_object(server.get_player(_bob_id)).is_null()
	assert_array(respawned).is_empty()
	assert_array(log.errors()).is_empty()


func test_killer_already_gone() -> void:
	await _begin(TestPorts.at(32208))
	var server := _server()
	var log := TestErrorLog.start()
	_forget_rig_of(_ada)
	_ada.leave()
	await _poll(func() -> bool: return server.get_player(_ada_id) == null)
	assert_object(server.get_player(_ada_id)).is_null()
	assert_bool(server.lives.damage(_bob_id, 100, _ada_id)).is_true()
	await _settle()
	for session: Node in [server, _bob]:
		assert_bool(_info(session, _bob_id).alive).is_false()
		assert_int(_info(session, _bob_id).deaths).is_equal(1)
		assert_int(_info(session, _bob_id).kills).is_equal(0)
	await _seconds(0.5)
	await _settle()
	log.stop()
	for session: Node in [server, _bob]:
		assert_bool(_info(session, _bob_id).alive).is_true()
		assert_int(_info(session, _bob_id).health).is_equal(100)
	assert_array(log.errors()).is_empty()


func test_level_change_while_dead() -> void:
	await _begin(TestPorts.at(32209))
	var server := _server()
	var respawned: Array[int] = []
	server.lives.player_respawned.connect(func(peer_id: int) -> void: respawned.append(peer_id))
	assert_bool(server.lives.damage(_ada_id, 30, _bob_id)).is_true()
	assert_bool(server.lives.damage(_bob_id, 100, _ada_id)).is_true()
	await _settle()
	var old_bodies: Array[Player] = []
	for session: Node in _all:
		for id: int in [_ada_id, _bob_id]:
			old_bodies.append(session.get_body(id))
	_retire_rigs(get_tree(), old_bodies)
	var log := TestErrorLog.start()
	assert_bool(server.change_level(&"test_room")).is_true()
	await _poll(func() -> bool: return _all.all(_in_new_level.bind(old_bodies)))
	await _settle()
	for session: Node in _all:
		assert_str(String(session.current_level_id())).is_equal("test_room")
		for id: int in [_ada_id, _bob_id]:
			var info := _info(session, id)
			assert_bool(info.alive).is_true()
			assert_int(info.health).is_equal(100)
			assert_int(info.kills).is_equal(0)
			assert_int(info.deaths).is_equal(0)
	await _seconds(RESPAWN_DELAY + 0.2)
	log.stop()
	assert_array(respawned).is_empty()
	assert_array(log.errors_but_stale_sync()).is_empty()


func _in_new_level(session: Node, old_bodies: Array[Player]) -> bool:
	if session.current_level_id() != &"test_room":
		return false
	for id: int in [_ada_id, _bob_id]:
		var body: Player = session.get_body(id)
		if body == null or old_bodies.has(body):
			return false
	return true


func test_respawn_at_is_ignored_from_a_client() -> void:
	await _begin(TestPorts.at(32210))
	var before := _feet(_own_body(_bob))
	_ada.get_body(_bob_id).respawn_at.rpc_id(_bob_id, Transform3D(Basis.IDENTITY, before + Vector3(5, 0, 5)))
	await _settle()
	await _seconds(0.2)
	assert_float(_feet(_own_body(_bob)).distance_to(before)).is_less(0.1)


func test_client_cannot_call_damage() -> void:
	await _begin(TestPorts.at(32211))
	assert_bool(_ada.lives.damage(_bob_id, 100, _ada_id)).is_false()
	await _settle()
	for session: Node in _all:
		assert_int(_info(session, _bob_id).health).is_equal(100)
		assert_bool(_info(session, _bob_id).alive).is_true()
		assert_int(_info(session, _bob_id).deaths).is_equal(0)
		assert_int(_info(session, _ada_id).kills).is_equal(0)


func test_player_host_respawns_itself() -> void:
	var host := _new_session()
	host.config = host.config.duplicate()
	host.config.respawn_delay = RESPAWN_DELAY
	assert_int(host.host(TestPorts.at(32212), false)).is_equal(OK)
	var spawn: Transform3D = host.spawn_transform_for(1)
	host.get_body(1).teleport(Transform3D(Basis.IDENTITY, aside_of(spawn)))
	await _settle(5)
	assert_float(_feet(host.get_body(1)).distance_to(spawn.origin)).is_greater(1.0)
	assert_bool(host.lives.damage(1, 100, 1)).is_true()
	assert_bool(host.get_player(1).alive).is_false()
	await _seconds(0.5)
	assert_bool(host.get_player(1).alive).is_true()
	assert_float(_feet(host.get_body(1)).distance_to(spawn.origin)).is_less(0.1)


func test_a_respawned_player_cannot_be_hurt_at_once() -> void:
	await _begin(TestPorts.at(32213))
	var server := _server()
	assert_bool(server.lives.damage(_bob_id, 100, _ada_id)).is_true()
	await _poll(func() -> bool: return _info(server, _bob_id).alive)
	assert_bool(_info(server, _bob_id).alive).is_true()
	assert_bool(server.lives.damage(_bob_id, 25, _ada_id)).is_false()
	assert_int(_info(server, _bob_id).health).is_equal(100)
	# A SceneTree timer can end slightly before the wall clock the protection reads.
	await _seconds(Lives.SPAWN_PROTECTION + 0.1)
	assert_bool(server.lives.damage(_bob_id, 25, _ada_id)).is_true()
	assert_int(_info(server, _bob_id).health).is_equal(75)


## A game mode may change level from its player_died hook, which resets everyone at once.
func test_reset_from_a_death_listener_cancels_the_respawn() -> void:
	await _begin(TestPorts.at(32214))
	var server := _server()
	var respawned: Array[int] = []
	server.lives.player_respawned.connect(func(peer_id: int) -> void: respawned.append(peer_id))
	server.lives.player_died.connect(func(_victim: int, _killer: int) -> void: server.lives.reset_all())
	assert_bool(server.lives.damage(_bob_id, 100, _ada_id)).is_true()
	assert_bool(_info(server, _bob_id).alive).is_true()
	await _seconds(RESPAWN_DELAY + 0.3)
	assert_array(respawned).is_empty()
