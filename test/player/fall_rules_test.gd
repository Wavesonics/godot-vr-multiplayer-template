extends GdUnitTestSuite

func test_damage() -> void:
	assert_int(FallRules.damage(7.0, 7.0, 12.0, 1.0)).is_equal(0)
	assert_int(FallRules.damage(8.0, 7.0, 12.0, 1.0)).is_equal(12)
	assert_int(FallRules.damage(8.0, 7.0, 12.0, 0.5)).is_equal(6)
	assert_int(FallRules.damage(15.4, 7.0, 12.0, 1.0)).is_equal(101)
	assert_int(FallRules.damage(3.0, 7.0, 12.0, 1.0)).is_equal(0)

func test_off_and_bad_input() -> void:
	assert_int(FallRules.damage(20.0, 7.0, 12.0, 0.0)).is_equal(0)
	assert_int(FallRules.damage(20.0, 7.0, 0.0, 1.0)).is_equal(0)
	assert_int(FallRules.damage(NAN, 7.0, 12.0, 1.0)).is_equal(0)
	assert_int(FallRules.damage(INF, 7.0, 12.0, 1.0)).is_equal(0)
	assert_int(FallRules.damage(-20.0, 7.0, 12.0, 1.0)).is_equal(0)
