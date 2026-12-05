extends GdUnitTestSuite


func test_snaps_when_far_apart() -> void:
	var target := Transform3D(Basis(Vector3.UP, 1.0), Vector3(3, 0, 0))
	var result := PoseInterpolator.step(Transform3D.IDENTITY, target, 0.016)
	assert_bool(result == target).is_true()


func test_moves_closer_but_not_all_the_way() -> void:
	var target := Transform3D(Basis.IDENTITY, Vector3(0.1, 0, 0))
	var result := PoseInterpolator.step(Transform3D.IDENTITY, target, 0.016)
	var before := target.origin.length()
	var after := result.origin.distance_to(target.origin)
	assert_float(after).is_less(before)
	assert_float(after).is_greater(0.0)


func test_rotates_toward_target() -> void:
	var target := Transform3D(Basis(Vector3.UP, 1.0), Vector3.ZERO)
	var result := PoseInterpolator.step(Transform3D.IDENTITY, target, 0.016)
	var angle := result.basis.get_rotation_quaternion().angle_to(target.basis.get_rotation_quaternion())
	assert_float(angle).is_less(1.0)
	assert_float(angle).is_greater(0.0)


func test_converges_after_many_steps() -> void:
	var target := Transform3D(Basis(Vector3.UP, 1.0), Vector3(0.1, 0.2, -0.3))
	var current := Transform3D.IDENTITY
	for i: int in 120:
		current = PoseInterpolator.step(current, target, 0.016)
	assert_vector(current.origin).is_equal_approx(target.origin, Vector3.ONE * 0.001)
	var angle := current.basis.get_rotation_quaternion().angle_to(target.basis.get_rotation_quaternion())
	assert_float(angle).is_less(0.001)


func test_non_finite_current_jumps_to_target() -> void:
	var target := Transform3D(Basis.IDENTITY, Vector3(0.1, 0, 0))
	var current := Transform3D(Basis.IDENTITY, Vector3(NAN, 0, 0))
	assert_bool(PoseInterpolator.step(current, target, 0.016) == target).is_true()
	current = Transform3D(Basis(Vector3(INF, 0, 0), Vector3.UP, Vector3.BACK), Vector3.ZERO)
	assert_bool(PoseInterpolator.step(current, target, 0.016) == target).is_true()


func test_non_finite_target_keeps_current() -> void:
	var current := Transform3D(Basis(Vector3.UP, 0.3), Vector3(0.1, 0.2, 0))
	for target: Transform3D in [Transform3D(Basis.IDENTITY, Vector3(NAN, 0, 0)),
			Transform3D(Basis(Vector3(NAN, 0, 0), Vector3.UP, Vector3.BACK), Vector3.ZERO),
			Transform3D(Basis.IDENTITY, Vector3(0, -INF, 0))]:
		assert_bool(PoseInterpolator.step(current, target, 0.016) == current).is_true()
