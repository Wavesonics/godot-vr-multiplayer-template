extends GdUnitTestSuite


func test_in_reach_up_to_one_metre() -> void:
	assert_bool(GrabRules.in_reach(Vector3(0, 1, 0), Vector3(0, 1, 0.99))).is_true()
	assert_bool(GrabRules.in_reach(Vector3(0, 1, 0), Vector3(0, 1, 1.01))).is_false()


func test_not_in_reach_when_not_finite() -> void:
	assert_bool(GrabRules.in_reach(Vector3.INF, Vector3.ZERO)).is_false()
	assert_bool(GrabRules.in_reach(Vector3.ZERO, Vector3(NAN, 0, 0))).is_false()


func test_release_transform_near_hand_is_accepted() -> void:
	var reported := Transform3D(Basis(Vector3.UP, 0.4), Vector3(0.5, 1, 0))
	var fallback := Transform3D(Basis.IDENTITY, Vector3(9, 9, 9))
	var result := GrabRules.release_transform(reported, Vector3(0.4, 1, 0), fallback)
	assert_bool(result.is_equal_approx(reported)).is_true()


func test_release_transform_far_from_hand_uses_fallback() -> void:
	var reported := Transform3D(Basis.IDENTITY, Vector3(50, 1, 0))
	var fallback := Transform3D(Basis.IDENTITY, Vector3(0.4, 1, 0))
	var result := GrabRules.release_transform(reported, Vector3(0.4, 1, 0), fallback)
	assert_bool(result.is_equal_approx(fallback)).is_true()


func test_release_transform_not_finite_uses_fallback() -> void:
	var reported := Transform3D(Basis.IDENTITY, Vector3(NAN, 1, 0))
	var fallback := Transform3D(Basis.IDENTITY, Vector3(0.4, 1, 0))
	assert_bool(GrabRules.release_transform(reported, Vector3(0.4, 1, 0), fallback).is_equal_approx(fallback)).is_true()


func test_release_transform_drops_scale() -> void:
	var reported := Transform3D(Basis.IDENTITY.scaled(Vector3(5, 5, 5)), Vector3(0.4, 1, 0))
	var result := GrabRules.release_transform(reported, Vector3(0.4, 1, 0), Transform3D.IDENTITY)
	assert_vector(result.basis.get_scale()).is_equal_approx(Vector3.ONE, Vector3.ONE * 0.001)
	assert_vector(result.origin).is_equal(Vector3(0.4, 1, 0))


func test_clamp_speed_limits_length_and_keeps_direction() -> void:
	var v := GrabRules.clamp_speed(Vector3(100, 0, 0), GrabRules.MAX_LINEAR_SPEED)
	assert_vector(v).is_equal_approx(Vector3(20, 0, 0), Vector3.ONE * 0.001)
	assert_vector(GrabRules.clamp_speed(Vector3(1, 2, 3), 20.0)).is_equal(Vector3(1, 2, 3))


func test_clamp_speed_not_finite_is_zero() -> void:
	assert_vector(GrabRules.clamp_speed(Vector3(INF, 0, 0), 20.0)).is_equal(Vector3.ZERO)
	assert_vector(GrabRules.clamp_speed(Vector3(NAN, 0, 0), 30.0)).is_equal(Vector3.ZERO)


func test_limits() -> void:
	assert_float(GrabRules.REACH).is_equal(1.0)
	assert_float(GrabRules.MAX_LINEAR_SPEED).is_equal(20.0)
	assert_float(GrabRules.MAX_ANGULAR_SPEED).is_equal(30.0)


func test_release_transform_degenerate_or_mirrored_uses_fallback() -> void:
	var fallback := Transform3D(Basis.IDENTITY, Vector3(0.4, 1, 0))
	var flat := Transform3D(Basis(Vector3.ZERO, Vector3.UP, Vector3.BACK), Vector3(0.4, 1, 0))
	var mirrored := Transform3D(Basis.IDENTITY.scaled(Vector3(-1, 1, 1)), Vector3(0.4, 1, 0))
	assert_bool(GrabRules.release_transform(flat, Vector3(0.4, 1, 0), fallback).is_equal_approx(fallback)).is_true()
	assert_bool(GrabRules.release_transform(mirrored, Vector3(0.4, 1, 0), fallback).is_equal_approx(fallback)).is_true()

