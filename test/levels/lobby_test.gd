extends GdUnitTestSuite

const LOBBY_SCENE := preload("res://levels/lobby/lobby.tscn")
## One grip takes an item and a lever both within reach, so items rest at least this far from the
## lever's handle.
const ITEM_CLEARANCE := 0.6
## Meters from the first spawn's body to the south wall.
const SPAWN_WALL_CLEARANCE := 0.4
## Moves a player away from a spawn, as LIVES_TEST does.
const LIVES_TEST := preload("res://test/player/lives_test.gd")

var _lobby: Level = null


func before_test() -> void:
	var world := SubViewport.new()
	world.own_world_3d = true
	add_child(world)
	_lobby = LOBBY_SCENE.instantiate()
	world.add_child(_lobby)
	await get_tree().physics_frame
	await get_tree().physics_frame


func after_test() -> void:
	_lobby.get_parent().free()


func _space() -> PhysicsDirectSpaceState3D:
	return _lobby.get_world_3d().direct_space_state


func _body_query(at: Vector3) -> PhysicsShapeQueryParameters3D:
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 2.0
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.transform = Transform3D(Basis.IDENTITY, at)
	return query


func test_spawn_points_are_clear() -> void:
	assert_int(_lobby.get_node("SpawnPoints").get_child_count()).is_greater_equal(4)
	# The check does see the station.
	assert_array(_space().intersect_shape(_body_query(Vector3(0, 1.05, 0)))).is_not_empty()
	for marker: Node3D in _lobby.get_node("SpawnPoints").get_children():
		# Just clear of the floor.
		var query := _body_query(marker.global_position + Vector3(0, 1.05, 0))
		assert_array(_space().intersect_shape(query)).override_failure_message("%s is blocked" % marker.name).is_empty()


func test_room_is_closed() -> void:
	for direction: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var query := PhysicsRayQueryParameters3D.create(Vector3(0, 1.5, 0), Vector3(0, 1.5, 0) + direction * 20.0)
		query.exclude = [(_lobby.get_node("Station/Console") as CollisionObject3D).get_rid()]
		var hit := _space().intersect_ray(query)
		assert_bool(hit.is_empty()).override_failure_message("open toward %s" % direction).is_false()


func test_items_rest_clear_of_the_lever() -> void:
	var handle: Vector3 = (_lobby.get_node("Station/StartLever") as Lever).handle_position()
	for item: Grabbable in Grabbable.all_in(_lobby):
		assert_float(item.global_position.distance_to(handle)).override_failure_message(
				"%s is in reach of the lever" % item.name).is_greater_equal(ITEM_CLEARANCE)


## The lock faces the main room, where the key is, and the reward cube waits behind the door.
func test_door_separates_the_side_room() -> void:
	var wall := _lobby.get_node("Wall") as Node3D
	var lock := _lobby.get_node("Wall/Door/Lock") as Node3D
	var side := func(point: Vector3) -> float: return (wall.global_transform.affine_inverse() * point).z
	assert_float(side.call(lock.global_position)).is_greater(0.0)
	assert_float(side.call((_lobby.get_node("Key") as Node3D).global_position)).is_greater(0.0)
	assert_float(side.call((_lobby.get_node("Station") as Node3D).global_position)).is_greater(0.0)
	assert_float(side.call((_lobby.get_node("Cube2") as Node3D).global_position)).is_less(0.0)
	for marker: Node3D in _lobby.get_node("SpawnPoints").get_children():
		assert_float(side.call(marker.global_position)).is_greater(0.0)


## Soon after a spawn the server drops a head jump that lands far from the spawn point (see
## Player.expect_jump()), so the first two players in can reach every item on the table from where
## they spawn. Their hands rest out of grab reach of the items, so a grab is always one they reach for.
func test_table_items_are_in_reach_of_the_first_spawns() -> void:
	var table := (_lobby.get_node("Table") as Node3D).global_position
	for marker_name: String in ["Spawn0", "Spawn1"]:
		var feet := (_lobby.get_node("SpawnPoints/" + marker_name) as Node3D).global_position
		for item: Grabbable in Grabbable.all_in(_lobby):
			if Vector2(item.global_position.x - table.x, item.global_position.z - table.z).length() > 1.0:
				continue
			var above := item.global_position + Vector3(0, 0.3, 0)
			var head := above + TestHands.HEAD_ABOVE_HAND
			assert_float(head.distance_to(feet)).override_failure_message(
					"%s is out of reach of %s" % [item.name, marker_name]).is_less(PoseRules.MAX_HEAD_STEP + PoseRules.LANDING_SLACK - 0.1)
			var spawn := (_lobby.get_node("SpawnPoints/" + marker_name) as Node3D).global_transform
			for hand: Vector3 in [Player.HAND_OFFSET, Player.HAND_OFFSET * Vector3(-1, 1, 1)]:
				assert_float((spawn * hand).distance_to(above)).override_failure_message(
						"%s rests in reach of a hand at %s" % [item.name, marker_name]).is_greater(GrabRules.REACH)


## The floor ends at the outside of the walls: nothing stands outside the room.
func test_floor_ends_at_the_walls() -> void:
	var floor_box := _box_of(_lobby.get_node("Floor/CollisionShape3D") as CollisionShape3D)
	var walls := AABB()
	for wall: Node in _lobby.get_node("Walls").get_children():
		var box := _box_of(wall.get_node("CollisionShape3D") as CollisionShape3D)
		walls = box if walls.size == Vector3.ZERO else walls.merge(box)
	assert_float(floor_box.position.x).is_greater_equal(walls.position.x - 0.01)
	assert_float(floor_box.position.z).is_greater_equal(walls.position.z - 0.01)
	assert_float(floor_box.end.x).is_less_equal(walls.end.x + 0.01)
	assert_float(floor_box.end.z).is_less_equal(walls.end.z + 0.01)
	# And covers the room.
	assert_float(floor_box.position.x).is_less_equal(walls.position.x + 0.21)
	assert_float(floor_box.end.z).is_greater_equal(walls.end.z - 0.21)


func test_first_spawn_stands_clear_of_the_south_wall() -> void:
	var spawn := (_lobby.get_node("SpawnPoints/Spawn0") as Node3D).global_position
	var wall := _box_of(_lobby.get_node("Walls/South/CollisionShape3D") as CollisionShape3D)
	assert_float(wall.position.z - spawn.z - 0.3).is_greater_equal(SPAWN_WALL_CLEARANCE - 0.001)


## Where lives_test moves the first two players: on the floor, inside the walls and clear.
func test_the_spot_beside_the_first_spawns_is_open_floor() -> void:
	var walls := AABB()
	for wall: Node in _lobby.get_node("Walls").get_children():
		var box := _box_of(wall.get_node("CollisionShape3D") as CollisionShape3D)
		walls = box if walls.size == Vector3.ZERO else walls.merge(box)
	for marker_name: String in ["Spawn0", "Spawn1"]:
		var spawn := (_lobby.get_node("SpawnPoints/" + marker_name) as Node3D).global_transform
		var at: Vector3 = LIVES_TEST.aside_of(spawn)
		assert_bool(walls.grow(-0.2).has_point(Vector3(at.x, walls.get_center().y, at.z))).override_failure_message(
				"beside %s is outside the room" % marker_name).is_true()
		assert_array(_space().intersect_shape(_body_query(at + Vector3(0, 1.05, 0)))).override_failure_message(
				"beside %s is blocked" % marker_name).is_empty()
		var ray := PhysicsRayQueryParameters3D.create(at + Vector3(0, 0.5, 0), at + Vector3(0, -0.5, 0))
		assert_bool(_space().intersect_ray(ray).is_empty()).override_failure_message(
				"no floor beside %s" % marker_name).is_false()


func _box_of(holder: CollisionShape3D) -> AABB:
	var size := (holder.shape as BoxShape3D).size
	return holder.global_transform * AABB(-size / 2.0, size)
