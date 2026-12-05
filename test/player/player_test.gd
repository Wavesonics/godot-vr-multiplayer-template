extends GdUnitTestSuite

const PLAYER_SCENE := preload("res://player/player.tscn")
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
	get_tree().set_multiplayer(SceneMultiplayer.new(), NodePath("%s/%s" % [get_path(), session.name]))
	add_child(session)
	_sessions.append(session)
	return session


func after_test() -> void:
	for session: Node in _sessions:
		session.leave()
	await await_idle_frame()
	for session: Node in _sessions:
		var path := session.get_path()
		session.free()
		get_tree().set_multiplayer(null, path)
	_sessions.clear()


## physics_frame is emitted before nodes run _physics_process, so two awaits span one full physics step.
func _physics_steps(count: int) -> void:
	for i: int in count + 1:
		await get_tree().physics_frame


func _settle(frames: int = 20) -> void:
	for i: int in frames:
		await await_idle_frame()


func _bodies(session: Node) -> Array[Player]:
	var bodies: Array[Player] = []
	for child: Node in session.get_node("Bodies").get_children():
		if child is Player and not child.is_queued_for_deletion():
			bodies.append(child)
	return bodies


## A player-hosted server holds a local rig too. Two rigs in one process share XR Tools movement
## providers (PlayerBody collects them by group), so tests that free bodies use a dedicated server.
func _join(server: Node, client: Node, port: int, dedicated: bool = false) -> void:
	server.local_player_name = "Hal"
	assert_int(server.host(port, dedicated)).is_equal(OK)
	assert_int(client.join("127.0.0.1", port, "Ada")).is_equal(OK)
	var id: int = client.multiplayer.get_unique_id()
	for i: int in 300:
		await await_idle_frame()
		if client.get_body(id) != null and (dedicated or client.get_body(1) != null):
			return
	fail("client never got its bodies")


## A headless game (a dedicated server, a load bot, a smoke instance) gives its own body no rig; only
## tests keep one, through Player.keep_rig_headless.
func test_headless_local_body_keeps_its_rig_only_when_asked() -> void:
	Player.keep_rig_headless = false
	var player: Player = PLAYER_SCENE.instantiate()
	player.peer_id = multiplayer.get_unique_id()
	add_child(player)
	auto_free(player)
	Player.keep_rig_headless = true
	assert_bool(player.is_local()).is_true()
	var headless := DisplayServer.get_name() == "headless"
	assert_bool(player.get_node_or_null("XROrigin3D") == null).is_equal(headless)


func test_remote_player_has_no_rig_and_snaps_head() -> void:
	var player: Player = PLAYER_SCENE.instantiate()
	player.peer_id = 999
	add_child(player)
	auto_free(player)
	assert_bool(player.is_local()).is_false()
	assert_array(player.find_children("*", "XROrigin3D", true, false)).is_empty()
	var target := Transform3D(Basis(Vector3.UP, 0.5), Vector3(5, 1.6, 0))
	player.head_pose = target
	await _physics_steps(1)
	assert_bool(player.head().global_transform.is_equal_approx(target)).is_true()


func test_remote_body_ignores_non_finite_poses() -> void:
	var player: Player = PLAYER_SCENE.instantiate()
	player.peer_id = 999
	add_child(player)
	auto_free(player)
	player.set_multiplayer_authority(999)
	var head := Transform3D(Basis.IDENTITY, Vector3(1, 1.6, 0))
	var left := Transform3D(Basis.IDENTITY, Vector3(0.8, 1.1, 0))
	var right := Transform3D(Basis.IDENTITY, Vector3(1.2, 1.1, 0))
	player.head_pose = head
	player.left_pose = left
	player.right_pose = right
	player.head_pose = Transform3D(Basis.IDENTITY, Vector3(NAN, 1.6, 0))
	player.left_pose = Transform3D(Basis(Vector3(INF, 0, 0), Vector3.UP, Vector3.BACK), Vector3.ZERO)
	player.right_pose = Transform3D(Basis.IDENTITY, Vector3(0, -INF, 0))
	assert_bool(player.head_pose == head).is_true()
	assert_bool(player.left_pose == left).is_true()
	assert_bool(player.right_pose == right).is_true()
	await _physics_steps(2)
	for node: Node3D in [player.head(), player.hand(0), player.hand(1)]:
		assert_bool(node.global_transform.is_finite()).is_true()


## A body owned by another peer at `feet`, as the server sees it; head_pose stands in for replication.
func _remote_body_at(feet: Vector3) -> Player:
	var player: Player = PLAYER_SCENE.instantiate()
	player.peer_id = 999
	player.transform = Transform3D(Basis.IDENTITY, feet)
	player.set_multiplayer_authority(999)
	add_child(player)
	auto_free(player)
	return player


func test_first_head_pose_near_the_spawn_is_trusted() -> void:
	var feet := Vector3(4, 0, 4)
	var player := _remote_body_at(feet)
	assert_bool(player.reach_trusted()).is_true()
	player.head_pose = Transform3D(Basis.IDENTITY, feet + Vector3(0.3, 1.6, -0.2))
	assert_bool(player.reach_trusted()).is_true()


func test_jump_to_the_expected_place_after_spawn_is_trusted() -> void:
	var feet := Vector3(4, 0, 4)
	var player := _remote_body_at(feet)
	player.head_pose = Transform3D(Basis.IDENTITY, feet + Vector3(2.4, 1.6, 0))
	assert_bool(player.reach_trusted()).is_true()


## Such a pose is one the owner sent from the body it had before a level change.
func test_jump_elsewhere_right_after_spawn_is_dropped() -> void:
	var feet := Vector3(4, 0, 4)
	var player := _remote_body_at(feet)
	var spawned_head := player.head_pose
	player.head_pose = Transform3D(Basis.IDENTITY, feet + Vector3(10, 1.6, 0))
	assert_bool(player.head_pose == spawned_head).is_true()
	assert_bool(player.reach_trusted()).is_true()
	await _physics_steps(1)
	assert_vector(player.head().global_position).is_equal_approx(spawned_head.origin, Vector3.ONE * 0.01)
	player.head_pose = Transform3D(Basis.IDENTITY, feet + Vector3(2.4, 1.6, 0))
	assert_bool(player.reach_trusted()).is_true()


func test_jump_elsewhere_after_the_window_is_not_trusted() -> void:
	var feet := Vector3(4, 0, 4)
	var player := _remote_body_at(feet)
	await get_tree().create_timer(Player.EXPECTED_JUMP_WINDOW + 0.1).timeout
	player.head_pose = Transform3D(Basis.IDENTITY, feet + Vector3(10, 1.6, 0))
	assert_bool(player.reach_trusted()).is_false()
	assert_vector(player.head_pose.origin).is_equal(feet + Vector3(10, 1.6, 0))


func test_first_pose_far_from_spawn_after_withholding_is_not_trusted() -> void:
	var feet := Vector3(4, 0, 4)
	var player := _remote_body_at(feet)
	await get_tree().create_timer(Player.EXPECTED_JUMP_WINDOW + 0.1).timeout
	player.head_pose = Transform3D(Basis.IDENTITY, feet + Vector3(2.4, 1.6, 0))
	assert_bool(player.reach_trusted()).is_false()


func test_hands_and_head_are_avatar_nodes() -> void:
	var player: Player = PLAYER_SCENE.instantiate()
	player.peer_id = 999
	add_child(player)
	auto_free(player)
	assert_str(player.hand(0).name).is_equal("LeftHand")
	assert_str(player.hand(1).name).is_equal("RightHand")
	assert_str(player.head().name).is_equal("Head")
	assert_object(player.info()).is_null()


func test_is_alive_without_info() -> void:
	var player: Player = PLAYER_SCENE.instantiate()
	player.peer_id = 999
	add_child(player)
	auto_free(player)
	assert_bool(player.is_alive()).is_true()


func test_hurtboxes_on_head_and_torso() -> void:
	var player: Player = PLAYER_SCENE.instantiate()
	player.peer_id = 999
	add_child(player)
	auto_free(player)
	for path: String in ["Avatar/Head/Hurtbox", "Avatar/Torso/Hurtbox"]:
		var hurtbox := player.get_node(path) as Hurtbox
		assert_object(hurtbox).is_not_null()
		assert_int(hurtbox.collision_layer).is_equal(Hurtbox.LAYER)
		assert_int(hurtbox.collision_mask).is_equal(0)
		assert_bool(hurtbox.monitoring).is_false()
		assert_bool(hurtbox.monitorable).is_true()
		assert_int(hurtbox.peer_id()).is_equal(999)
	var head_shape := (player.get_node("Avatar/Head/Hurtbox").get_child(0) as CollisionShape3D).shape as SphereShape3D
	assert_float(head_shape.radius).is_equal_approx(0.15, 0.001)
	var torso_shape := (player.get_node("Avatar/Torso/Hurtbox").get_child(0) as CollisionShape3D).shape as CapsuleShape3D
	assert_float(torso_shape.radius).is_equal_approx(0.2, 0.001)
	assert_float(torso_shape.height).is_equal_approx(0.7, 0.001)


func test_player_host_gets_body_at_first_spawn_point() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32140), false)).is_equal(OK)
	var body: Player = session.get_body(1)
	assert_object(body).is_not_null()
	assert_str(String(body.name)).is_equal("1")
	assert_int(body.get_multiplayer_authority()).is_equal(1)
	assert_bool(body.is_local()).is_true()
	assert_bool(body.global_transform.is_equal_approx(session.get_level().spawn_point(0))).is_true()


func test_dedicated_server_has_no_body() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(32141), true)).is_equal(OK)
	assert_array(_bodies(session)).is_empty()
	assert_object(session.get_body(1)).is_null()


func test_client_sees_one_body_per_player_with_owner_authority() -> void:
	var server := _new_session()
	var client := _new_session()
	await _join(server, client, TestPorts.at(32142))
	var id: int = client.multiplayer.get_unique_id()
	await _settle()
	for session: Node in [server, client]:
		assert_int(_bodies(session).size()).is_equal(2)
		assert_int(session.get_body(1).get_multiplayer_authority()).is_equal(1)
		assert_int(session.get_body(id).get_multiplayer_authority()).is_equal(id)
		assert_int(session.get_body(id).get_node("Synchronizer").get_multiplayer_authority()).is_equal(id)
	assert_bool(client.get_body(id).is_local()).is_true()
	assert_bool(client.get_body(1).is_local()).is_false()
	assert_bool(server.get_body(id).is_local()).is_false()
	assert_array(client.get_body(1).find_children("*", "XROrigin3D", true, false)).is_empty()
	assert_array(server.get_body(id).find_children("*", "XROrigin3D", true, false)).is_empty()
	assert_str(client.get_body(1).info().player_name).is_equal("Hal")
	assert_str(server.get_body(id).info().player_name).is_equal("Ada")
	var level: Level = client.get_level()
	assert_bool(client.get_body(id).global_transform.is_equal_approx(level.spawn_point(1))).is_true()


func test_bodies_respawn_after_level_change_and_go_on_leave() -> void:
	var server := _new_session()
	var client := _new_session()
	await _join(server, client, TestPorts.at(32143), true)
	var id: int = client.multiplayer.get_unique_id()
	await _settle()
	var old_body: Player = client.get_body(id)
	assert_bool(server.change_level(&"test_room")).is_true()
	await _settle()
	for session: Node in [server, client]:
		assert_int(_bodies(session).size()).is_equal(1)
		assert_int(session.get_body(id).get_multiplayer_authority()).is_equal(id)
	assert_object(client.get_body(id)).is_not_same(old_body)
	assert_bool(client.get_body(id).is_local()).is_true()
	var room_spawn: Transform3D = server.get_level().spawn_point(0)
	assert_bool(client.get_body(id).global_transform.is_equal_approx(room_spawn)).is_true()

	client.leave()
	await _settle()
	assert_array(_bodies(client)).is_empty()
	assert_array(_bodies(server)).is_empty()


func test_client_pose_reaches_server() -> void:
	var server := _new_session()
	var client := _new_session()
	await _join(server, client, TestPorts.at(32144))
	var id: int = client.multiplayer.get_unique_id()
	var own: Player = client.get_body(id)
	var start: Vector3 = server.get_body(id).head_pose.origin
	var camera := own.get_node_or_null("XROrigin3D/XRCamera3D") as Node3D
	if camera != null:
		camera.global_position += Vector3(1, 0, 0)
	else:
		own.head_pose = own.head_pose.translated(Vector3(1, 0, 0))
	await _physics_steps(2)
	var sent: Transform3D = own.head_pose
	assert_float(sent.origin.distance_to(start)).is_equal_approx(1.0, 0.05)
	# A loaded run can take many idle frames to deliver the pose.
	var arrived := func() -> bool:
		return server.get_body(id).head_pose.origin.distance_to(sent.origin) < 0.05
	var deadline := Clock.now() + 5.0
	while not arrived.call() and Clock.now() < deadline:
		await await_idle_frame()
	var seen: Transform3D = server.get_body(id).head_pose
	assert_vector(seen.origin).is_equal_approx(sent.origin, Vector3.ONE * 0.05)
	assert_float(seen.origin.distance_to(start)).is_equal_approx(1.0, 0.05)


## Players are added and removed through the server's own peer handlers, with made-up peer ids, so
## no body has a local rig (see _join for why several rigs in one process are avoided).
func test_new_joiner_takes_the_spawn_point_a_leaver_freed() -> void:
	var server := _new_session()
	assert_int(server.host(TestPorts.at(32145), true)).is_equal(OK)
	var level: Level = server.get_level()
	server._add_player(1001, "Ada")
	server._add_player(1002, "Bob")
	assert_bool(server.get_body(1001).global_transform.is_equal_approx(level.spawn_point(0))).is_true()
	assert_bool(server.get_body(1002).global_transform.is_equal_approx(level.spawn_point(1))).is_true()
	server._on_peer_disconnected(1001)
	server._add_player(1003, "Cid")
	assert_bool(server.get_body(1003).global_transform.is_equal_approx(level.spawn_point(0))).is_true()
	server._add_player(1004, "Dee")
	assert_bool(server.get_body(1004).global_transform.is_equal_approx(level.spawn_point(2))).is_true()


func test_remote_hand_is_clamped_to_arm_reach() -> void:
	var server := _new_session()
	var client := _new_session()
	await _join(server, client, TestPorts.at(32146), true)
	var id: int = client.multiplayer.get_unique_id()
	var own: Player = client.get_body(id)
	var body: Player = server.get_body(id)
	TestHands.place(own, 1, own.head_pose.origin + Vector3(10, 0, 0), false)
	for i: int in 300:
		await await_idle_frame()
		if body.right_pose.origin.distance_to(body.head_pose.origin) > 9.0:
			break
	await _physics_steps(2)
	assert_float(body.right_pose.origin.distance_to(body.head_pose.origin)).is_greater(9.0)
	assert_float(body.hand(1).global_position.distance_to(body.head().global_position)) \
			.is_less_equal(PoseRules.ARM_REACH + 0.01)


func test_level_change_respawns_every_body() -> void:
	var server := _new_session()
	assert_int(server.host(TestPorts.at(32147), true)).is_equal(OK)
	var ada := _new_session()
	var bob := _new_session()
	assert_int(ada.join("127.0.0.1", TestPorts.at(32147), "Ada")).is_equal(OK)
	assert_int(bob.join("127.0.0.1", TestPorts.at(32147), "Bob")).is_equal(OK)
	var all: Array[Node] = [server, ada, bob]
	for i: int in 300:
		await await_idle_frame()
		if all.all(func(s: Node) -> bool: return _bodies(s).size() == 2):
			break
	var ids: Array[int] = [ada.multiplayer.get_unique_id(), bob.multiplayer.get_unique_id()]
	var old_bodies: Array[Player] = []
	for session: Node in all:
		old_bodies.append_array(_bodies(session))
	SessionHarness._retire_rigs(get_tree(), old_bodies)
	assert_bool(server.change_level(&"test_room")).is_true()
	for i: int in 300:
		await await_idle_frame()
		if all.all(func(s: Node) -> bool: return _respawned(s, ids, old_bodies)):
			break
	await _settle()
	var room: Level = server.get_level()
	for session: Node in all:
		assert_int(_bodies(session).size()).is_equal(2)
		var spots: Array[Vector3] = []
		for id: int in ids:
			var body: Player = session.get_body(id)
			assert_object(body).is_not_null()
			assert_int(body.get_multiplayer_authority()).is_equal(id)
			spots.append(body.global_position)
		assert_float(spots[0].distance_to(spots[1])).is_greater(1.0)
		for spot: Vector3 in spots:
			assert_bool(_is_spawn_point(room, spot)).is_true()
	assert_bool(ada.get_body(ids[0]).is_local()).is_true()
	assert_bool(bob.get_body(ids[1]).is_local()).is_true()


func _respawned(session: Node, ids: Array[int], old_bodies: Array[Player]) -> bool:
	for id: int in ids:
		var body: Player = session.get_body(id)
		if body == null or old_bodies.has(body):
			return false
	return true


func _is_spawn_point(level: Level, at: Vector3) -> bool:
	for i: int in 4:
		if level.spawn_point(i).origin.distance_to(at) < 0.01:
			return true
	return false


## The floor that bounds the torso is level geometry only: a free item under a low head is ignored.
func test_the_torso_floor_ignores_free_items() -> void:
	var world := Node3D.new()
	add_child(world)
	auto_free(world)
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = BoxShape3D.new()
	(floor_shape.shape as BoxShape3D).size = Vector3(4, 0.2, 4)
	floor_body.add_child(floor_shape)
	floor_body.position = Vector3(0, -0.1, 0)
	world.add_child(floor_body)
	for height: float in [0.15, 0.45]:
		var cube: Grabbable = preload("res://interaction/grabbable.tscn").instantiate()
		cube.freeze = true
		var cube_shape := CollisionShape3D.new()
		cube_shape.shape = BoxShape3D.new()
		(cube_shape.shape as BoxShape3D).size = Vector3(0.3, 0.3, 0.3)
		cube.add_child(cube_shape)
		cube.position = Vector3(0, height, 0)
		world.add_child(cube)
	var player: Player = PLAYER_SCENE.instantiate()
	player.peer_id = 999
	world.add_child(player)
	await _physics_steps(2)
	player.head_pose = Transform3D(Basis.IDENTITY, Vector3(0, 0.7, 0))
	player._place_avatar(0.0)
	assert_float(player.torso().global_position.y).is_equal_approx(Player.TORSO_HALF_HEIGHT, 0.001)
