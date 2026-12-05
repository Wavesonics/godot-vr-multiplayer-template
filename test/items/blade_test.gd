extends GdUnitTestSuite


func test_swing_counts() -> void:
	assert_bool(Blade.swing_counts(1.99)).is_false()
	assert_bool(Blade.swing_counts(2.0)).is_true()
	assert_bool(Blade.swing_counts(NAN)).is_false()
	assert_bool(Blade.swing_counts(INF)).is_false()
