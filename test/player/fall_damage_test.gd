extends SessionHarness

## The faller drives its own head along a free-fall curve, one pose per physics frame, the way a
## headset would.

const GROUND_LEVEL_PATH := "res://test/player/fall_ground_level.tscn"
const HIGH_LEVEL_PATH := "res://test/player/fall_high_level.tscn"
const G := 9.8
const RESPAWN_DELAY := 0.3

var _registry: LevelRegistry = null
var _ada: Node = null
var _bob: Node = null
var _ada_id: int = 0
var _bob_id: int = 0
var _all: Array[Node] = []


func before_test() -> void:
	_registry = LevelRegistry.new()
	for pair: Array in [[&"ground", GROUND_LEVEL_PATH], [&"high", HIGH_LEVEL_PATH]]:
		var entry := LevelEntry.new()
		entry.id = pair[0]
		entry.scene_path = pair[1]
		_registry.entries.append(entry)


func _new_session() -> Node:
	var session := super()
	session.level_registry = _registry
	return session


func _begin(port: int, level: StringName = &"ground") -> void:
	var clients := await _start(port, ["Ada", "Bob"] as Array[String], level)
	_ada = clients[0]
	_bob = clients[1]
	_ada_id = _id(_ada)
	_bob_id = _id(_bob)
	_all = [_server(), _ada, _bob]
	_server().config = _server().config.duplicate()
	_server().config.respawn_delay = RESPAWN_DELAY
	# The rig's PlayerBody would carry a raised head down with its own gravity and bend the curve the
	# test drives.
	_hold_rig_still(_ada)
	# Within this window after spawning, a jump anywhere but the spawn point is dropped.
	await _seconds(Player.EXPECTED_JUMP_WINDOW)


func _info(session: Node, peer_id: int) -> PlayerInfo:
	return session.get_player(peer_id)


## Where `session`'s own head is now. The windowed runner's rig may hold it a little off the height
## the test last placed it at.
func _rest_head(session: Node) -> Vector3:
	return _own_body(session).head_pose.origin


## Puts the head `height` above where it rests, in one step, and waits until the server holds it there.
func _raise(session: Node, height: float) -> Vector3:
	var server_body: Player = _server().get_body(_id(session))
	var top := await TestScenarios.raise_head(_own_body(session), server_body, height)
	assert_float(server_body.head_pose.origin.distance_to(top)).is_less(0.05)
	await _seconds(0.2)
	return top


## Drops the head from `height` above rest in free fall, then holds it at rest.
func _fall(session: Node, height: float) -> void:
	assert_bool(await TestScenarios.fall(_own_body(session), _server().get_body(_id(session)), height)).is_true()
	await _settle()


## Moves the head straight down by `depth` over `seconds` at an even pace, then back up the same way.
func _duck(session: Node, depth: float, seconds: float) -> void:
	var body := _own_body(session)
	var rest := _rest_head(session)
	for direction: float in [1.0, -1.0]:
		var start := Time.get_ticks_usec()
		while true:
			await get_tree().physics_frame
			var share := minf((Time.get_ticks_usec() - start) / 1000000.0 / seconds, 1.0)
			var down := depth * (share if direction > 0.0 else 1.0 - share)
			TestHands.place_head(body, rest + Vector3.DOWN * down)
			if share >= 1.0:
				break
		await _seconds(0.2)
	await _settle()


func _assert_unhurt(peer_id: int) -> void:
	for session: Node in _all:
		assert_int(_info(session, peer_id).health).is_equal(100)
		assert_int(_info(session, peer_id).deaths).is_equal(0)


func test_a_long_fall_hurts_on_every_peer() -> void:
	await _begin(TestPorts.at(32850))
	await _fall(_ada, 4.0)
	for session: Node in _all:
		assert_int(_info(session, _ada_id).health).is_between(TestScenarios.FOUR_METRE_FALL_HEALTH_MIN,
				TestScenarios.FOUR_METRE_FALL_HEALTH_MAX)
		assert_bool(_info(session, _ada_id).alive).is_true()
		assert_int(_info(session, _ada_id).deaths).is_equal(0)
		assert_int(_info(session, _ada_id).kills).is_equal(0)
		assert_int(_info(session, _bob_id).kills).is_equal(0)
		assert_int(_info(session, _bob_id).health).is_equal(100)


func test_a_lethal_fall_is_a_death_with_no_kill() -> void:
	await _begin(TestPorts.at(32851))
	var died: Array = []
	_server().lives.player_died.connect(func(victim: int, killer: int) -> void: died.append([victim, killer]))
	await _fall(_ada, 15.0)
	assert_array(died).is_equal([[_ada_id, _ada_id]])
	for session: Node in _all:
		assert_int(_info(session, _ada_id).deaths).is_equal(1)
		assert_int(_info(session, _ada_id).kills).is_equal(0)
		assert_int(_info(session, _bob_id).kills).is_equal(0)
	await _poll(func() -> bool: return _all.all(func(s: Node) -> bool: return _info(s, _ada_id).alive))
	await _settle()
	var spawn: Transform3D = _server().spawn_transform_for(_ada_id)
	assert_float(_feet(_own_body(_ada)).distance_to(spawn.origin)).is_less(0.1)
	for session: Node in _all:
		assert_bool(_info(session, _ada_id).alive).is_true()
		assert_int(_info(session, _ada_id).health).is_equal(100)
		assert_int(_info(session, _ada_id).deaths).is_equal(1)


func test_a_short_drop_and_ducking_do_not_hurt() -> void:
	await _begin(TestPorts.at(32852))
	await _fall(_ada, 1.5)
	await _duck(_ada, 0.8, 0.3)
	_assert_unhurt(_ada_id)


func test_tuning_is_respected() -> void:
	await _begin(TestPorts.at(32853))
	var server := _server()
	var level: Level = server.get_level()
	server.config.fall_damage_enabled = false
	await _fall(_ada, 15.0)
	_assert_unhurt(_ada_id)
	server.config.fall_damage_enabled = true
	level.fall_damage_scale = 0.0
	await _fall(_ada, 15.0)
	_assert_unhurt(_ada_id)
	level.fall_damage_scale = 1.0
	level.damage_enabled = false
	await _fall(_ada, 15.0)
	_assert_unhurt(_ada_id)
	level.damage_enabled = true
	await _fall(_ada, 1.0)
	_assert_unhurt(_ada_id)
	server.config.fall_safe_speed = 2.0
	await _fall(_ada, 1.0)
	for session: Node in _all:
		assert_int(_info(session, _ada_id).health).is_less(100)
		assert_bool(_info(session, _ada_id).alive).is_true()


func test_being_moved_by_the_server_does_not_hurt() -> void:
	await _begin(TestPorts.at(32854), &"high")
	var server := _server()
	# Moved to the spawn point in mid-fall, while the head is still more than 1 m above where it rests
	# there: a step too short to count as a head jump, so only the reset that expect_jump() makes keeps
	# the fall from landing there. Lives.respawn() also gives spawn protection, which would hide a
	# landing, so the test moves the body the way it does, without that.
	var spawn: Transform3D = server.spawn_transform_for(_ada_id)
	var rest := spawn.origin + Vector3(0, Player.HEAD_HEIGHT, 0)
	var top := await _raise(_ada, 6.0)
	var body := _own_body(_ada)
	var start := Time.get_ticks_usec()
	while true:
		await get_tree().physics_frame
		var t := (Time.get_ticks_usec() - start) / 1000000.0
		var head := top + Vector3.DOWN * (0.5 * G * t * t)
		if head.y < rest.y + 1.2:
			break
		TestHands.place_head(body, head)
	var server_body: Player = server.get_body(_ada_id)
	server_body.expect_jump(spawn.origin)
	server_body.respawn_at.rpc_id(_ada_id, spawn)
	var held_until := Clock.now() + 0.6
	while Clock.now() < held_until:
		await get_tree().physics_frame
		TestHands.place_head(body, rest)
	await _settle()
	assert_float(_feet(body).distance_to(spawn.origin)).is_less(0.1)
	_assert_unhurt(_ada_id)

	# A level change from spawn points 10 m up to ones on the ground.
	var old_bodies: Array[Player] = []
	for session: Node in _all:
		for id: int in [_ada_id, _bob_id]:
			old_bodies.append(session.get_body(id))
	_retire_rigs(get_tree(), old_bodies)
	assert_float(_feet(_own_body(_ada)).y).is_equal_approx(10.0, 0.1)
	assert_bool(server.change_level(&"ground")).is_true()
	await _poll(func() -> bool: return _all.all(_in_new_level.bind(old_bodies)))
	await _seconds(1.0)
	await _settle()
	for session: Node in _all:
		for id: int in [_ada_id, _bob_id]:
			assert_float(_feet(session.get_body(id)).y).is_equal_approx(0.0, 0.1)
	_assert_unhurt(_ada_id)
	_assert_unhurt(_bob_id)


func _in_new_level(session: Node, old_bodies: Array[Player]) -> bool:
	if session.current_level_id() != &"ground":
		return false
	for id: int in [_ada_id, _bob_id]:
		var body: Player = session.get_body(id)
		if body == null or old_bodies.has(body):
			return false
	return true


## Skipping a fall is an accepted limit (see FallTracker). Skipped with one head jump of more than
## 2 m, as here, it costs the client some reach for a moment; skipped in steps just under 2 m with a
## still pose between, with one non-finite pose, or by pausing its poses, it costs nothing.
func test_a_client_cannot_skip_its_fall() -> void:
	await _begin(TestPorts.at(32855))
	var server_body: Player = _server().get_body(_ada_id)
	var top := await _raise(_ada, 15.0)
	await _seconds(PoseRules.JUMP_PENALTY)
	assert_bool(server_body.reach_trusted()).is_true()
	var log := TestErrorLog.start()
	var bottom := top + Vector3.DOWN * 15.0
	TestHands.place_head(_own_body(_ada), bottom)
	await _poll(func() -> bool: return server_body.head_pose.origin.distance_to(bottom) < 0.05)
	assert_bool(server_body.reach_trusted()).is_false()
	await _seconds(0.5)
	await _settle()
	log.stop()
	_assert_unhurt(_ada_id)
	assert_array(log.errors()).is_empty()


func test_player_host_takes_fall_damage() -> void:
	var host := _new_session()
	assert_int(host.host(TestPorts.at(32856), false)).is_equal(OK)
	_all = [host]
	await _settle()
	_hold_rig_still(host)
	await _seconds(Player.EXPECTED_JUMP_WINDOW)
	await _fall(host, 4.0)
	assert_int(_info(host, 1).health).is_between(TestScenarios.FOUR_METRE_FALL_HEALTH_MIN,
			TestScenarios.FOUR_METRE_FALL_HEALTH_MAX)
	assert_int(_info(host, 1).deaths).is_equal(0)
	assert_int(_info(host, 1).kills).is_equal(0)


## A jump takes off at 3 m/s and lands at about 3 m/s, far under the safe speed.
func test_a_jump_on_flat_ground_does_not_hurt() -> void:
	await _begin(TestPorts.at(32857))
	await TestScenarios.drive_jump(_own_body(_ada), _rest_head(_ada), TestScenarios.JUMP_SPEED, 0.0)
	await _settle()
	_assert_unhurt(_ada_id)


## Jumping off a 4 m ledge adds the jump's half metre to the drop, which stays within the range a 4 m
## fall gives.
func test_a_jump_off_a_ledge_hurts_as_a_fall_does() -> void:
	await _begin(TestPorts.at(32858))
	assert_bool(await TestScenarios.jump_off(_own_body(_ada), _server().get_body(_ada_id), 4.0)).is_true()
	await _settle()
	for session: Node in _all:
		assert_int(_info(session, _ada_id).health).is_between(TestScenarios.FOUR_METRE_FALL_HEALTH_MIN,
				TestScenarios.FOUR_METRE_FALL_HEALTH_MAX)
		assert_int(_info(session, _ada_id).deaths).is_equal(0)
