extends GdUnitTestSuite

const ARENA_SCENE := preload("res://levels/arena/arena.tscn")

var _arena: Level = null


func before_test() -> void:
	var world := SubViewport.new()
	world.own_world_3d = true
	add_child(world)
	_arena = ARENA_SCENE.instantiate()
	world.add_child(_arena)
	await get_tree().physics_frame
	await get_tree().physics_frame


func after_test() -> void:
	_arena.get_parent().free()


func _ground_at(x: float, z: float) -> float:
	var query := PhysicsRayQueryParameters3D.create(Vector3(x, 20, z), Vector3(x, -1, z))
	var hit := _arena.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.position.y if not hit.is_empty() else NAN


func test_lookout_platform_and_ramp() -> void:
	assert_float(_ground_at(6.2, -2.4)).is_equal_approx(4.0, 0.01)
	# The ramp climbs at 25 degrees from its foot at z = 7.4 up to the platform.
	for z: float in [7.0, 3.0, -0.5]:
		assert_float(_ground_at(7.2, z)).is_equal_approx((7.4 - z) * tan(deg_to_rad(25.0)), 0.02)


func test_spawn_points_are_clear() -> void:
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 2.0
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	var space := _arena.get_world_3d().direct_space_state
	# The check does see the lookout.
	query.transform = Transform3D(Basis.IDENTITY, Vector3(6.8, 1.05, -2.4))
	assert_array(space.intersect_shape(query)).is_not_empty()
	for marker: Node3D in _arena.get_node("SpawnPoints").get_children():
		# Just clear of the floor.
		query.transform = Transform3D(Basis.IDENTITY, marker.global_position + Vector3(0, 1.05, 0))
		assert_array(space.intersect_shape(query)).override_failure_message("%s is blocked" % marker.name).is_empty()
