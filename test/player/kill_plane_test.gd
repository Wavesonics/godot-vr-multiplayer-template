extends SessionHarness

## A player whose head drops below the level's kill plane is put back at their spawn point by the
## server, unhurt, with no death counted and no spawn protection. A dead player is left to their
## respawn, or placed there once, still dead, when no respawn is coming.

const DM_LEVEL := "res://test/game_modes/deathmatch_level.tscn"
## Spawn points 2 m above the floor.
const RAISED_LEVEL := "res://test/player/kill_plane_raised_level.tscn"
const FALL_SPEED := Vector3(0, -30, 0)
const BELOW := Vector3(0, -25, 0)
## Seconds the server and the owner have to bring the player back: a deadline, since the return needs
## the owner's poses from below, the server's rpc and the owner's poses from the spawn point.
const RETURN_SECONDS := 3.0
## Seconds a player who must not be returned is watched for.
const QUIET_SECONDS := 1.0

var _ada: Node = null
var _ada_id: int = 0


func _new_session() -> Node:
	var session := super()
	var registry := LevelRegistry.new()
	for pair: Array in [[&"dm", DM_LEVEL], [&"raised", RAISED_LEVEL]]:
		var entry := LevelEntry.new()
		entry.id = pair[0]
		entry.scene_path = pair[1]
		registry.entries.append(entry)
	session.level_registry = registry
	return session


func _begin(port: int, level: StringName = &"dm", hold_still: bool = true) -> void:
	var clients := await _start(port, ["Ada", "Bob"] as Array[String], level)
	_ada = clients[0]
	_ada_id = _id(_ada)
	if hold_still:
		TestScenarios.hold_rig_still(_own_body(_ada))
	# Within this window after spawning, a jump anywhere but the spawn point is dropped.
	await _seconds(Player.EXPECTED_JUMP_WINDOW)


## As a fall moves a player: the rig goes down, its PlayerBody (top level) and the origin with the
## head together; a body without a rig has only the head pose.
func _drop(body: Player) -> void:
	var origin := body.get_node_or_null("XROrigin3D") as Node3D
	if origin != null:
		var down := BELOW - body.head_pose.origin
		origin.global_position += down
		var rig := origin.get_node("PlayerBody") as CharacterBody3D
		rig.global_position += down
		rig.velocity = FALL_SPEED
	else:
		body.head_pose = Transform3D(Basis.IDENTITY, BELOW)


func _near_spawn(head: Vector3) -> bool:
	return head.distance_to(_server().spawn_transform_for(_ada_id).origin) < 2.0


## Whether both the server and the owner have the head near the spawn point within RETURN_SECONDS.
func _returned(server_body: Player, own_body: Player) -> bool:
	var back := func() -> bool:
		return _near_spawn(server_body.head_pose.origin) and _near_spawn(own_body.head_pose.origin)
	var deadline := Clock.now() + RETURN_SECONDS
	while not back.call() and Clock.now() < deadline:
		await get_tree().physics_frame
	return back.call()


func _rig_velocity(body: Player) -> Vector3:
	var rig := body.get_node_or_null("XROrigin3D/PlayerBody") as CharacterBody3D
	return rig.velocity if rig != null else Vector3.ZERO


func test_player_below_the_kill_plane_returns_to_spawn_unhurt() -> void:
	await _begin(TestPorts.at(34900))
	var server_body: Player = _server().get_body(_ada_id)
	var own_body := _own_body(_ada)
	var health: int = _server().get_player(_ada_id).health
	_drop(own_body)
	await _poll(func() -> bool: return own_body.head_pose.origin.y < -20.0)
	assert_bool(await _returned(server_body, own_body)).is_true()
	assert_vector(_rig_velocity(own_body)).is_equal(Vector3.ZERO)
	await _seconds(0.5)
	assert_bool(_near_spawn(server_body.head_pose.origin)).is_true()
	for session: Node in [_server(), _ada]:
		var info: PlayerInfo = session.get_player(_ada_id)
		assert_int(info.health).is_equal(health)
		assert_bool(info.alive).is_true()
		for player: PlayerInfo in session.get_players():
			assert_int(player.kills).is_equal(0)
			assert_int(player.deaths).is_equal(0)


func test_a_lower_kill_plane_leaves_the_player_where_they_are() -> void:
	await _begin(TestPorts.at(34901))
	var level: Level = _server().get_level()
	level.kill_plane_y = -100.0
	var server_body: Player = _server().get_body(_ada_id)
	_drop(_own_body(_ada))
	await _poll(func() -> bool: return server_body.head_pose.origin.y < -20.0)
	assert_float(server_body.head_pose.origin.y).is_less(-20.0)
	await _seconds(QUIET_SECONDS)
	assert_float(server_body.head_pose.origin.y).is_less(-20.0)
	assert_float(_own_body(_ada).head_pose.origin.y).is_less(-20.0)


## No spawn protection comes with a return, so a client cannot buy immunity by reporting a fall.
func test_damage_lands_right_after_a_return() -> void:
	await _begin(TestPorts.at(34902))
	var server_body: Player = _server().get_body(_ada_id)
	var own_body := _own_body(_ada)
	_drop(own_body)
	await _poll(func() -> bool: return server_body.head_pose.origin.y < -20.0)
	assert_bool(await _returned(server_body, own_body)).is_true()
	var health: int = _server().get_player(_ada_id).health
	var other: int = _server().join_order().filter(func(peer: int) -> bool: return peer != _ada_id)[0]
	assert_bool(_server().lives.damage(_ada_id, 10, other)).is_true()
	assert_int(_server().get_player(_ada_id).health).is_equal(health - 10)


## A client that keeps reporting its head below the plane is returned again and again, but at most
## once a RETURN_GUARD (a second), as the server's clock counts it.
func test_a_client_stuck_below_is_returned_at_most_once_a_second() -> void:
	await _begin(TestPorts.at(34903))
	var returns: Array[int] = []
	var times: Array[float] = []
	_server().lives.player_returned.connect(func(peer: int) -> void:
		returns.append(peer)
		times.append(Clock.now()))
	var own_body := _own_body(_ada)
	own_body.set_physics_process(false)
	var until := Clock.now() + 3.5
	while Clock.now() < until:
		own_body.head_pose = Transform3D(Basis.IDENTITY, BELOW)
		await get_tree().physics_frame
	assert_int(returns.size()).is_greater_equal(2)
	assert_int(returns.size()).is_less_equal(4)
	# Timed in the signal handler, a moment after the server read its clock for the check.
	for i: int in range(1, times.size()):
		assert_float(times[i] - times[i - 1]).is_greater_equal(Lives.RETURN_GUARD - 0.01)
	assert_bool(returns.all(func(peer: int) -> bool: return peer == _ada_id)).is_true()


## A player host's own body is placed by the server itself, with no rpc.
func test_a_player_host_below_the_plane_returns_to_spawn() -> void:
	var host := _new_session()
	assert_int(host.host(TestPorts.at(34904), false)).is_equal(OK)
	await _poll(func() -> bool: return host.get_level() != null and host.get_body(1) != null)
	var body: Player = host.get_body(1)
	TestScenarios.hold_rig_still(body)
	await _seconds(Player.EXPECTED_JUMP_WINDOW)
	var health: int = host.get_player(1).health
	var returns: Array[int] = []
	host.lives.player_returned.connect(func(peer: int) -> void: returns.append(peer))
	_drop(body)
	await _poll(func() -> bool: return not returns.is_empty())
	assert_array(returns).is_equal([1])
	var spawn: Vector3 = host.spawn_transform_for(1).origin
	var back := func() -> bool: return body.head_pose.origin.distance_to(spawn) < 2.0
	var deadline := Clock.now() + RETURN_SECONDS
	while not back.call() and Clock.now() < deadline:
		await get_tree().physics_frame
	assert_bool(back.call()).is_true()
	assert_vector(_rig_velocity(body)).is_equal(Vector3.ZERO)
	assert_int(host.get_player(1).health).is_equal(health)


## A dead player with a respawn coming is left below the plane, still dead: the respawn places them.
func test_a_dead_player_below_the_plane_is_left_to_the_respawn() -> void:
	await _begin(TestPorts.at(34905))
	var returns: Array[int] = []
	_server().lives.player_returned.connect(func(peer: int) -> void: returns.append(peer))
	var other: int = _server().join_order().filter(func(peer: int) -> bool: return peer != _ada_id)[0]
	assert_bool(_server().lives.damage(_ada_id, _server().config.max_health, other)).is_true()
	assert_float(_server().config.respawn_delay).is_greater(QUIET_SECONDS + 1.0)
	var server_body: Player = _server().get_body(_ada_id)
	_drop(_own_body(_ada))
	await _poll(func() -> bool: return server_body.head_pose.origin.y < -20.0)
	await _seconds(QUIET_SECONDS)
	assert_array(returns).is_empty()
	assert_float(server_body.head_pose.origin.y).is_less(-20.0)
	assert_bool(_server().get_player(_ada_id).alive).is_false()


## A dead player with no respawn coming (out of lives, or a mode without respawns) is placed at their
## spawn point once, still dead, with nothing counted, so their own client does not fall forever.
func test_a_dead_player_who_will_not_respawn_is_placed_at_spawn_once() -> void:
	await _begin(TestPorts.at(34907))
	var returns: Array[int] = []
	_server().lives.player_returned.connect(func(peer: int) -> void: returns.append(peer))
	var info: PlayerInfo = _server().get_player(_ada_id)
	info.alive = false
	var health := info.health
	var server_body: Player = _server().get_body(_ada_id)
	var own_body := _own_body(_ada)
	_drop(own_body)
	await _poll(func() -> bool: return server_body.head_pose.origin.y < -20.0)
	assert_bool(await _returned(server_body, own_body)).is_true()
	assert_array(returns).is_empty()
	assert_bool(info.alive).is_false()
	assert_int(info.health).is_equal(health)
	for player: PlayerInfo in _server().get_players():
		assert_int(player.kills).is_equal(0)
		assert_int(player.deaths).is_equal(0)
	# Once: a second fall while still dead is left alone.
	await _seconds(Lives.RETURN_GUARD)
	_drop(own_body)
	await _poll(func() -> bool: return server_body.head_pose.origin.y < -20.0)
	await _seconds(QUIET_SECONDS)
	assert_float(server_body.head_pose.origin.y).is_less(-20.0)


## The rig keeps falling as a real one would; returned with its fall speed it would land hard from
## the raised spawn point.
func test_a_return_to_a_raised_spawn_does_no_fall_damage() -> void:
	await _begin(TestPorts.at(34906), &"raised", false)
	await _seconds(1.0)
	var server_body: Player = _server().get_body(_ada_id)
	var own_body := _own_body(_ada)
	var health: int = _server().get_player(_ada_id).health
	_drop(own_body)
	await _poll(func() -> bool: return server_body.head_pose.origin.y < -20.0)
	assert_bool(await _returned(server_body, own_body)).is_true()
	await _seconds(1.5)
	assert_int(_server().get_player(_ada_id).health).is_equal(health)
	assert_bool(_near_spawn(server_body.head_pose.origin)).is_true()
