extends SessionHarness

## Jump on A and a crouch toggle on B, on the right controller of the local rig, pressed through a
## controller tracker as the XR simulator does (TestButtons). Every suite here keeps one rig in the
## process: a dedicated server and one client, or a player host alone, since trackers are global and
## each rig's PlayerBody collects every movement provider in the tree.

const GROUND_LEVEL_PATH := "res://test/player/fall_ground_level.tscn"
const RIGHT := 1
## The default crouch_height less XR Tools' player_head_height: where a crouched head rests.
const CROUCHED_HEAD := 0.9

var _registry: LevelRegistry = null


func before_test() -> void:
	_registry = (load("res://levels/level_registry.tres") as LevelRegistry).duplicate(true) as LevelRegistry
	var entry := LevelEntry.new()
	entry.id = &"ground"
	entry.scene_path = GROUND_LEVEL_PATH
	_registry.entries.append(entry)


func after_test() -> void:
	TestButtons.clear()
	await super()


func _new_session() -> Node:
	var session := super()
	session.level_registry = _registry
	return session


## A dedicated server and Ada, settled on the ground past the window after spawning. Ada's session.
func _begin_client(port: int, level: StringName = &"ground") -> Node:
	var clients := await _start(port, ["Ada"] as Array[String], level)
	await _seconds(Player.EXPECTED_JUMP_WINDOW + 0.2)
	return clients[0]


## A player host alone, configured by `configure` before its body spawns, settled as _begin_client().
func _begin_host(port: int, configure: Callable = Callable()) -> Node:
	var host := _new_session()
	host.start_level = &"ground"
	if configure.is_valid():
		configure.call(host.config)
	assert_int(host.host(port, false)).is_equal(OK)
	await _poll(func() -> bool: return _own_body(host) != null)
	await _seconds(Player.EXPECTED_JUMP_WINDOW + 0.2)
	return host


func _server_body(session: Node) -> Player:
	return _server().get_body(_id(session))


func _crouch(body: Player) -> PlayerCrouch:
	return body.get_node_or_null("XROrigin3D/RightController/MovementCrouch") as PlayerCrouch


func _jump(body: Player) -> XRToolsMovementJump:
	return body.get_node_or_null("XROrigin3D/RightController/MovementJump") as XRToolsMovementJump


## Whether `server_body`'s head gets within 5 cm of `height` and stays there for 0.3 s, by a deadline.
func _head_rests_at(server_body: Player, height: float) -> bool:
	var there := func() -> bool: return absf(server_body.head_pose.origin.y - height) < 0.05
	if not await _wait_seconds_for(there, 3.0):
		return false
	await _seconds(0.3)
	return there.call()


## The peer whose hurtbox a ray along +X at `height` through `z` meets first in `session`'s world, or 0.
func _hit_at(session: Node, height: float, z: float) -> int:
	await get_tree().physics_frame
	var space: PhysicsDirectSpaceState3D = session.get_level().get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(Vector3(-3, height, z), Vector3(3, height, z), Hurtbox.LAYER)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var hit := space.intersect_ray(query)
	return (hit.collider as Hurtbox).peer_id() if not hit.is_empty() else 0


func test_the_rig_jumps_on_a_and_crouches_on_b() -> void:
	var host := await _begin_host(TestPorts.at(32720))
	var body := _own_body(host)
	var jump := _jump(body)
	var crouch := _crouch(body)
	assert_object(jump).is_not_null()
	assert_bool(jump is PlayerJump).is_true()
	assert_object(crouch).is_not_null()
	assert_str(jump.jump_button_action).is_equal("ax_button")
	assert_str(crouch.crouch_button_action).is_equal("by_button")
	assert_int(crouch.crouch_type).is_equal(XRToolsMovementCrouch.CrouchType.TOGGLE_CROUCH)
	assert_float(crouch.crouch_height).is_equal(host.config.crouch_height)
	var rig := body.get_node("XROrigin3D/PlayerBody") as XRToolsPlayerBody
	assert_float(XRToolsGroundPhysicsSettings.get_jump_velocity(null, rig.default_physics)).is_equal(host.config.jump_velocity)


func test_the_config_tunes_jump_and_crouch() -> void:
	var host := await _begin_host(TestPorts.at(32721), func(config: GameConfig) -> void:
		config.jump_velocity = 2.0
		config.crouch_height = 1.2)
	var body := _own_body(host)
	assert_float(_crouch(body).crouch_height).is_equal(1.2)
	var jumped := await TestScenarios.button_jump(body, body)
	# 2 m/s rises about 0.2 m.
	assert_float(jumped["peak"] - jumped["rest"]).is_between(0.12, 0.28)
	TestButtons.tap(body, RIGHT, "by_button")
	assert_bool(await _head_rests_at(body, 1.1)).is_true()


func test_turned_off_in_the_config_there_is_no_jump_or_crouch() -> void:
	var host := await _begin_host(TestPorts.at(32722), func(config: GameConfig) -> void:
		config.jump_enabled = false
		config.crouch_enabled = false)
	var body := _own_body(host)
	assert_object(_jump(body)).is_null()
	assert_object(_crouch(body)).is_null()
	var rig := body.get_node("XROrigin3D/PlayerBody") as XRToolsPlayerBody
	for provider: Node in rig._movement_providers:
		assert_bool(provider is XRToolsMovementJump or provider is XRToolsMovementCrouch).is_false()
	var jumped := await TestScenarios.button_jump(body, body)
	assert_float(jumped["peak"] - jumped["rest"]).is_less(0.02)
	var rest := body.head_pose.origin.y
	TestButtons.tap(body, RIGHT, "by_button")
	await _seconds(1.0)
	assert_float(body.head_pose.origin.y).is_equal_approx(rest, 0.02)


func test_a_jump_on_flat_ground_costs_a_client_nothing() -> void:
	var ada := await _begin_client(TestPorts.at(32723))
	var jumped := await TestScenarios.button_jump(_own_body(ada), _server_body(ada))
	assert_float(jumped["peak"] - jumped["rest"]).is_between(TestScenarios.JUMP_RISE - 0.15, TestScenarios.JUMP_RISE + 0.1)
	assert_bool(jumped["trusted"]).is_true()
	await _settle()
	for session: Node in [_server(), ada]:
		assert_int(session.get_player(_id(ada)).health).is_equal(100)


func test_a_jump_on_flat_ground_costs_a_player_host_nothing() -> void:
	var host := await _begin_host(TestPorts.at(32724))
	var body := _own_body(host)
	var jumped := await TestScenarios.button_jump(body, body)
	assert_float(jumped["peak"] - jumped["rest"]).is_between(TestScenarios.JUMP_RISE - 0.1, TestScenarios.JUMP_RISE + 0.1)
	await _settle()
	assert_int(host.get_player(1).health).is_equal(100)


## Holding A through the rise adds nothing: a press gives one jump, from the ground.
func test_no_second_jump_in_mid_air() -> void:
	var host := await _begin_host(TestPorts.at(32725))
	var body := _own_body(host)
	var rest := body.head_pose.origin.y
	var peak := rest
	TestButtons.press(body, RIGHT, "ax_button")
	var held_until := Clock.now() + 0.3
	while Clock.now() < held_until:
		await get_tree().physics_frame
		peak = maxf(peak, body.head_pose.origin.y)
	TestButtons.release(body, RIGHT, "ax_button")
	await _seconds(1.0)
	assert_float(peak - rest).is_between(0.2, TestScenarios.JUMP_RISE + 0.1)
	assert_float(body.head_pose.origin.y).is_equal_approx(rest, 0.03)


## Holding A through a whole jump and well past the landing gives one jump: the player has to let go
## and press again.
func test_holding_a_jumps_once() -> void:
	var host := await _begin_host(TestPorts.at(32732))
	var body := _own_body(host)
	var rest := body.head_pose.origin.y
	var take_offs := 0
	var in_air := false
	TestButtons.press(body, RIGHT, "ax_button")
	var held_until := Clock.now() + 2.5
	while Clock.now() < held_until:
		await get_tree().physics_frame
		var up := body.head_pose.origin.y - rest > 0.1
		if up and not in_air:
			take_offs += 1
		in_air = up
	TestButtons.release(body, RIGHT, "ax_button")
	assert_int(take_offs).is_equal(1)
	assert_float(body.head_pose.origin.y).is_equal_approx(rest, 0.03)
	# A new press after letting go jumps again.
	await get_tree().physics_frame
	await get_tree().physics_frame
	var jumped := await TestScenarios.button_jump(body, body)
	assert_float(jumped["peak"] - jumped["rest"]).is_greater(0.3)


## Take-offs of `body`'s head over `duration` seconds, counted as rises of more than 0.1 m above `rest`
## from below it.
func _take_offs(body: Player, rest: float, duration: float) -> int:
	var count := 0
	var in_air := body.head_pose.origin.y - rest > 0.1
	var until := Clock.now() + duration
	while Clock.now() < until:
		await get_tree().physics_frame
		var up := body.head_pose.origin.y - rest > 0.1
		if up and not in_air:
			count += 1
		in_air = up
	return count


## A press held through a death and the respawn gives no jump; a new press after it does.
func test_a_press_held_through_a_respawn_does_not_jump() -> void:
	var host := await _begin_host(TestPorts.at(32733))
	host.config.respawn_delay = 0.5
	var body := _own_body(host)
	var rest := body.head_pose.origin.y
	assert_bool(host.lives.damage(_id(host), 100, _id(host))).is_true()
	await _poll(func() -> bool: return not _jump(body).enabled)
	TestButtons.press(body, RIGHT, "ax_button")
	await _poll(func() -> bool: return _jump(body).enabled)
	assert_int(await _take_offs(body, rest, 1.5)).is_equal(0)
	TestButtons.release(body, RIGHT, "ax_button")
	await get_tree().physics_frame
	await get_tree().physics_frame
	var jumped := await TestScenarios.button_jump(body, body)
	assert_float(jumped["peak"] - jumped["rest"]).is_greater(0.3)


## A press made in the air waits for the ground, but not through a return to the spawn point.
func test_a_press_held_through_a_return_to_spawn_does_not_jump() -> void:
	var host := await _begin_host(TestPorts.at(32734))
	var body := _own_body(host)
	var rest := body.head_pose.origin.y
	body.teleport(body.global_transform.translated(Vector3.UP * 3.0))
	await get_tree().physics_frame
	await get_tree().physics_frame
	TestButtons.press(body, RIGHT, "ax_button")
	await get_tree().physics_frame
	await get_tree().physics_frame
	host.lives.return_to_spawn(_id(host))
	await get_tree().physics_frame
	assert_int(await _take_offs(body, rest, 1.5)).is_equal(0)


func test_crouch_toggles_the_head_down_and_up_on_the_server() -> void:
	var ada := await _begin_client(TestPorts.at(32726))
	var body := _own_body(ada)
	var server_body := _server_body(ada)
	var standing := server_body.head_pose.origin.y
	var trusted := [true]
	var watch := func() -> void: trusted[0] = trusted[0] and server_body.reach_trusted()
	get_tree().physics_frame.connect(watch)
	TestButtons.tap(body, RIGHT, "by_button")
	assert_bool(await _head_rests_at(server_body, CROUCHED_HEAD)).is_true()
	assert_bool(_crouch(body).is_crouching()).is_true()
	TestButtons.tap(body, RIGHT, "by_button")
	assert_bool(await _head_rests_at(server_body, standing)).is_true()
	assert_bool(_crouch(body).is_crouching()).is_false()
	get_tree().physics_frame.disconnect(watch)
	assert_bool(trusted[0]).is_true()


## A cube on the floor is beyond a standing player's reach, and within a crouched one's.
func test_a_crouched_player_grabs_from_the_floor_at_once() -> void:
	var ada := await _begin_client(TestPorts.at(32727), &"test_room")
	var body := _own_body(ada)
	var server_item := _item(_server())
	# Half a metre behind the cube, a step too short to cost reach.
	body.teleport(Transform3D(Basis.IDENTITY, server_item.global_position * Vector3(1, 0, 1) + Vector3(0, 0, 0.5)))
	TestButtons.tap(body, RIGHT, "by_button")
	assert_bool(await _head_rests_at(_server_body(ada), CROUCHED_HEAD)).is_true()
	TestHands.place(body, RIGHT, server_item.global_position, false)
	assert_bool(await TestScenarios.server_hand_near(_server_body(ada), RIGHT, server_item.global_position)).is_true()
	TestHands.grabber(body, RIGHT).grip_pressed()
	await _poll(func() -> bool: return server_item.holder_peer == _id(ada))
	assert_int(server_item.holder_peer).is_equal(_id(ada))


func test_a_dead_player_cannot_jump_or_crouch() -> void:
	var ada := await _begin_client(TestPorts.at(32728))
	_server().config.respawn_delay = 30.0
	var body := _own_body(ada)
	assert_bool(_server().lives.damage(_id(ada), 100, _id(ada))).is_true()
	await _poll(func() -> bool: return not body.is_alive())
	# physics_frame comes before the step's _physics_process, where the body sees the death.
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(_jump(body).enabled).is_false()
	assert_bool(_crouch(body).enabled).is_false()
	var jumped := await TestScenarios.button_jump(body, body)
	assert_float(jumped["peak"] - jumped["rest"]).is_less(0.02)
	TestButtons.tap(body, RIGHT, "by_button")
	await _seconds(0.5)
	assert_bool(_crouch(body).is_crouching()).is_false()


func test_respawn_and_return_to_spawn_stand_the_player_up() -> void:
	var ada := await _begin_client(TestPorts.at(32729))
	_server().config.respawn_delay = 0.3
	var body := _own_body(ada)
	var server_body := _server_body(ada)
	var standing := server_body.head_pose.origin.y
	TestButtons.tap(body, RIGHT, "by_button")
	assert_bool(await _head_rests_at(server_body, CROUCHED_HEAD)).is_true()
	_server().lives.return_to_spawn(_id(ada))
	assert_bool(await _head_rests_at(server_body, standing)).is_true()
	assert_bool(_crouch(body).is_crouching()).is_false()

	TestButtons.tap(body, RIGHT, "by_button")
	assert_bool(await _head_rests_at(server_body, CROUCHED_HEAD)).is_true()
	assert_bool(_server().lives.damage(_id(ada), 100, _id(ada))).is_true()
	await _poll(func() -> bool: return not body.is_alive())
	await _poll(func() -> bool: return body.is_alive())
	assert_bool(await _head_rests_at(server_body, standing)).is_true()
	assert_bool(_crouch(body).is_crouching()).is_false()
	assert_bool(_jump(body).enabled).is_true()
	assert_bool(_crouch(body).enabled).is_true()


## Weapons hit the hurtboxes on the head and torso, which follow the head on every copy of a player.
func test_a_crouched_player_is_a_smaller_target() -> void:
	var ada := await _begin_client(TestPorts.at(32730))
	var body := _own_body(ada)
	var server_body := _server_body(ada)
	var z := server_body.head_pose.origin.z
	var id := _id(ada)
	for session: Node in [_server(), ada]:
		assert_int(await _hit_at(session, 1.4, z)).is_equal(id)
		assert_int(await _hit_at(session, 0.5, z)).is_equal(0)
	TestButtons.tap(body, RIGHT, "by_button")
	assert_bool(await _head_rests_at(server_body, CROUCHED_HEAD)).is_true()
	await _seconds(0.3)
	for session: Node in [_server(), ada]:
		assert_int(await _hit_at(session, 1.4, z)).is_equal(0)
		assert_int(await _hit_at(session, 0.5, z)).is_equal(id)


## The torso hangs below the head, but never through the floor under it.
func test_the_avatar_stays_above_the_floor() -> void:
	var ada := await _begin_client(TestPorts.at(32731))
	var body := _own_body(ada)
	var server_body := _server_body(ada)
	TestButtons.tap(body, RIGHT, "by_button")
	assert_bool(await _head_rests_at(server_body, CROUCHED_HEAD)).is_true()
	await _seconds(0.3)
	for each: Player in [body, server_body]:
		assert_float(each.torso().global_position.y - Player.TORSO_HALF_HEIGHT).is_greater_equal(-0.01)
		assert_float(each.torso().global_position.y).is_equal_approx(each.head().global_position.y - Player.TORSO_DROP, 0.01)
	# A person crouching low on their own, the rig held still to keep the head where it is put.
	_hold_rig_still(ada)
	var low := Vector3(server_body.head_pose.origin.x, 0.4, server_body.head_pose.origin.z)
	TestHands.place_head(body, low)
	assert_bool(await _head_rests_at(server_body, low.y)).is_true()
	await _seconds(0.3)
	for each: Player in [body, server_body]:
		assert_float(each.torso().global_position.y - Player.TORSO_HALF_HEIGHT).is_greater_equal(-0.01)
		assert_float(each.torso().global_position.y).is_less(each.head().global_position.y)
