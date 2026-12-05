extends GdUnitTestSuite


func _ok(attacker := 2, victim := 3, holds := true, a_alive := true, v_alive := true,
		enabled := true, distance := 5.0, max_range := 50.0) -> bool:
	return HitRules.validate(attacker, victim, holds, a_alive, v_alive, enabled, distance, max_range)


func test_valid_hit() -> void:
	assert_bool(_ok()).is_true()


func test_each_reason_to_refuse() -> void:
	assert_bool(_ok(2, 2)).is_false()
	assert_bool(_ok(0, 3)).is_false()
	assert_bool(_ok(2, 0)).is_false()
	assert_bool(_ok(2, 3, false)).is_false()
	assert_bool(_ok(2, 3, true, false)).is_false()
	assert_bool(_ok(2, 3, true, true, false)).is_false()
	assert_bool(_ok(2, 3, true, true, true, false)).is_false()


func test_hitting_oneself_needs_hits_holder() -> void:
	assert_bool(HitRules.validate(2, 2, true, true, true, true, 0.5, 50.0, true)).is_true()
	assert_bool(HitRules.validate(2, 3, true, true, true, true, 0.5, 50.0, true)).is_true()
	# Every other check still applies.
	assert_bool(HitRules.validate(2, 2, false, true, true, true, 0.5, 50.0, true)).is_false()
	assert_bool(HitRules.validate(2, 2, true, false, false, true, 0.5, 50.0, true)).is_false()
	assert_bool(HitRules.validate(2, 2, true, true, true, false, 0.5, 50.0, true)).is_false()
	assert_bool(HitRules.validate(2, 2, true, true, true, true, 60.0, 50.0, true)).is_false()
	assert_bool(HitRules.validate(0, 0, true, true, true, true, 0.5, 50.0, true)).is_false()


func test_range_has_slack_and_rejects_non_finite() -> void:
	assert_bool(_ok(2, 3, true, true, true, true, 3.5, 2.0)).is_true()
	assert_bool(_ok(2, 3, true, true, true, true, 3.6, 2.0)).is_false()
	assert_bool(_ok(2, 3, true, true, true, true, NAN, 2.0)).is_false()


func test_apply() -> void:
	assert_int(HitRules.apply(100, 25)).is_equal(75)
	assert_int(HitRules.apply(10, 25)).is_equal(0)
	assert_int(HitRules.apply(50, 0)).is_equal(50)
	assert_int(HitRules.apply(50, -5)).is_equal(50)
