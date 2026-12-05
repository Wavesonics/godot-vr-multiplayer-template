extends GdUnitTestSuite


func test_leader() -> void:
	assert_int(RoundRules.leader({})).is_equal(0)
	assert_int(RoundRules.leader({2: 3, 5: 1})).is_equal(2)
	assert_int(RoundRules.leader({2: 3, 5: 3})).is_equal(0)
	assert_int(RoundRules.leader({2: 0})).is_equal(2)


func test_is_over() -> void:
	assert_bool(RoundRules.is_over({2: 4}, 5, 100)).is_false()
	assert_bool(RoundRules.is_over({2: 5}, 5, 100)).is_true()
	assert_bool(RoundRules.is_over({2: 0}, 5, 0)).is_true()
	assert_bool(RoundRules.is_over({}, 5, 10)).is_false()


func test_negative_seconds_left_is_no_clock() -> void:
	assert_bool(RoundRules.is_over({2: 4}, 5, -1)).is_false()
	assert_bool(RoundRules.is_over({}, 5, -1)).is_false()
	assert_bool(RoundRules.is_over({2: 9}, 0, -1)).is_false()
	assert_bool(RoundRules.is_over({2: 5}, 5, -1)).is_true()
