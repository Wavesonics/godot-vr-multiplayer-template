extends GdUnitTestSuite


func test_angle_follows_the_hand_and_is_clamped() -> void:
	assert_float(LeverRules.angle_for(Vector3(0, 0.35, 0))).is_equal_approx(0.0, 0.001)
	assert_float(LeverRules.angle_for(Vector3(0, 0.3, 0.3))).is_equal_approx(PI / 4.0, 0.001)
	assert_float(LeverRules.angle_for(Vector3(0, -0.3, 0.3))).is_equal_approx(LeverRules.MAX_ANGLE, 0.001)
	assert_float(LeverRules.angle_for(Vector3(0, 0.3, -0.3))).is_equal_approx(0.0, 0.001)
	assert_float(LeverRules.angle_for(Vector3(NAN, 0, 0))).is_equal(0.0)


func test_tip_and_grip() -> void:
	assert_vector(LeverRules.tip(0.0, 0.35)).is_equal_approx(Vector3(0, 0.35, 0), Vector3.ONE * 0.001)
	assert_vector(LeverRules.tip(PI / 2.0, 0.35)).is_equal_approx(Vector3(0, 0, 0.35), Vector3.ONE * 0.001)
	assert_bool(LeverRules.still_gripping(Vector3(0, 0.35, 0.1), 0.0, 0.35)).is_true()
	assert_bool(LeverRules.still_gripping(Vector3(0, 0.35, 0.4), 0.0, 0.35)).is_false()
	assert_bool(LeverRules.still_gripping(Vector3(INF, 0, 0), 0.0, 0.35)).is_false()
