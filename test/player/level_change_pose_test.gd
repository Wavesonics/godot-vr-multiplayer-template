extends SessionHarness

## A level change respawns every body under the same name, so head poses the owner sent from its old
## body can reach the new one.

## On the lobby floor, far from every spawn point of the arena.
const OLD_FEET := Vector3(-5, 0, -3)


## Ada stands far from every spawn point when the level changes. Her last old-level head pose is
## applied to the server's new body right after the change, as replication of a pose sent before she
## learned of the change would.
func test_stale_head_pose_after_a_level_change_is_dropped() -> void:
	var clients := await _start(TestPorts.at(32215), ["Ada", "Bob"] as Array[String], &"lobby")
	var server := _server()
	var ada: Node = clients[0]
	var bob: Node = clients[1]
	var ada_id := _id(ada)
	_own_body(ada).teleport(Transform3D(Basis.IDENTITY, OLD_FEET))
	var arrived := func() -> bool:
		var seen: Vector3 = server.get_body(ada_id).head().global_position
		return _flat(seen, OLD_FEET) < 0.3 and seen.distance_to(_own_body(ada).head_pose.origin) < 0.05
	await _poll(arrived)
	assert_bool(arrived.call()).is_true()
	var old_head: Vector3 = server.get_body(ada_id).head().global_position

	var old_bodies: Array[Player] = []
	for session: Node in _sessions:
		for child: Node in session.get_node("Bodies").get_children():
			if child is Player:
				old_bodies.append(child)
	_retire_rigs(get_tree(), old_bodies)
	var log := TestErrorLog.start()
	assert_bool(server.change_level(&"arena")).is_true()
	var new_body: Player = server.get_body(ada_id)
	assert_bool(old_bodies.has(new_body)).is_false()
	new_body.head_pose = Transform3D(Basis.IDENTITY, old_head)

	var closest: Array[float] = [INF]
	var watch := func() -> void:
		for session: Node in [server, bob]:
			var body: Player = session.get_body(ada_id)
			if body != null and not old_bodies.has(body):
				closest[0] = minf(closest[0], body.head().global_position.distance_to(old_head))
	get_tree().physics_frame.connect(watch)

	await _poll(func() -> bool:
		var own: Player = _own_body(ada)
		return own != null and not old_bodies.has(own))
	var spawn: Transform3D = server.spawn_transform_for(ada_id)
	var real_head := spawn.origin + Vector3(0.2, Player.HEAD_HEIGHT, 0)
	TestHands.place_head(_own_body(ada), real_head)
	await _poll(func() -> bool: return _flat(new_body.head_pose.origin, real_head) < 0.05)
	assert_float(_flat(new_body.head_pose.origin, real_head)).is_less(0.05)
	assert_bool(new_body.reach_trusted()).is_true()
	await _seconds(0.3)
	get_tree().physics_frame.disconnect(watch)
	log.stop()
	assert_float(closest[0]).is_greater(3.0)
	assert_array(log.errors_but_stale_sync()).is_empty()


## Cy's copy of Ada is spawned at her original spawn point, far from where she now stands.
func test_late_joiner_sees_players_where_they_are() -> void:
	var clients := await _start(TestPorts.at(32216), ["Ada"] as Array[String])
	var server := _server()
	var ada: Node = clients[0]
	var ada_id := _id(ada)
	var spawn_head: Vector3 = server.spawn_transform_for(ada_id).origin + Vector3(0, Player.HEAD_HEIGHT, 0)
	TestHands.place_head(_own_body(ada), spawn_head + Vector3(5, 0, 0))
	await _seconds(Player.EXPECTED_JUMP_WINDOW)
	# The windowed runner's rig may settle the head a little away from where it was placed.
	var real_head: Vector3 = _own_body(ada).head_pose.origin
	var arrived := func() -> bool:
		return server.get_body(ada_id).head().global_position.distance_to(real_head) < 0.05
	await _poll(arrived)
	assert_bool(arrived.call()).is_true()
	assert_float(real_head.distance_to(spawn_head)).is_greater(4.5)

	var cy := _new_session()
	assert_int(cy.join("127.0.0.1", TestPorts.at(32216), "Cy")).is_equal(OK)
	var spawned_at: Array[float] = [-1.0]
	var near_at: Array[float] = [-1.0]
	var frames_at_spawn: Array[int] = [0]
	var watch := func() -> void:
		var body: Player = cy.get_body(ada_id)
		if body == null:
			return
		if spawned_at[0] < 0.0:
			spawned_at[0] = Clock.now()
		var shown := body.head().global_position
		if body.head_pose.origin.distance_to(real_head) < 0.3 and shown.distance_to(spawn_head) < 0.5:
			frames_at_spawn[0] += 1
		if near_at[0] < 0.0 and shown.distance_to(real_head) < 0.3:
			near_at[0] = Clock.now()
	get_tree().physics_frame.connect(watch)
	await _poll(func() -> bool: return near_at[0] >= 0.0)
	await _seconds(0.3)
	get_tree().physics_frame.disconnect(watch)
	assert_float(spawned_at[0]).is_greater_equal(0.0)
	assert_float(near_at[0]).is_greater_equal(0.0)
	assert_float(near_at[0] - spawned_at[0]).is_less_equal(0.3)
	assert_int(frames_at_spawn[0]).is_less_equal(1)


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
