extends GdUnitTestSuite


func test_in_touch_up_to_radius_plus_reach() -> void:
	assert_bool(TouchRules.in_touch(Vector3.ZERO, Vector3(0.19, 0, 0), 0.05)).is_true()
	assert_bool(TouchRules.in_touch(Vector3.ZERO, Vector3(0.21, 0, 0), 0.05)).is_false()


func test_not_in_touch_when_not_finite() -> void:
	assert_bool(TouchRules.in_touch(Vector3.INF, Vector3.ZERO, 0.05)).is_false()
	assert_bool(TouchRules.in_touch(Vector3(NAN, 0, 0), Vector3.ZERO, 0.05)).is_false()
	assert_bool(TouchRules.in_touch(Vector3.ZERO, Vector3(0, -INF, 0), 0.05)).is_false()
	assert_bool(TouchRules.in_touch(Vector3.ZERO, Vector3(0, 0, NAN), 0.05)).is_false()


func test_tip_in_touch_measures_from_the_fingertip() -> void:
	var hand := Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.08))
	# The tip is at the origin, so the budget is 0.05 + TIP_RADIUS + REACH = 0.23 from it.
	assert_bool(TouchRules.tip_in_touch(hand, Vector3(0.22, 0, 0), 0.05)).is_true()
	assert_bool(TouchRules.tip_in_touch(hand, Vector3(0.24, 0, 0), 0.05)).is_false()
	var turned := Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -0.08))
	assert_bool(TouchRules.tip_in_touch(turned, Vector3(0, 0, 0.22), 0.05)).is_true()
	assert_bool(TouchRules.tip_in_touch(Transform3D(Basis.IDENTITY, Vector3.INF), Vector3.ZERO, 0.05)).is_false()


## Only the hand's rotation places the fingertip: a client could otherwise scale or shear its hand
## pose to put the tip anywhere.
func test_tip_ignores_scale_and_shear() -> void:
	var scaled := Transform3D(Basis.IDENTITY.scaled(Vector3(50, 50, 50)), Vector3(0, 0, 0.08))
	assert_bool(TouchRules.tip_in_touch(scaled, Vector3(0.22, 0, 0), 0.05)).is_true()
	assert_bool(TouchRules.tip_in_touch(scaled, scaled * TouchRules.TIP_OFFSET, 0.05)).is_false()
	var sheared := Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 5, 1)), Vector3.ZERO)
	assert_bool(TouchRules.tip_in_touch(sheared, sheared * TouchRules.TIP_OFFSET, 0.05)).is_false()
	assert_bool(TouchRules.tip_in_touch(sheared, Vector3(0, 0, -0.08), 0.05)).is_true()


## A basis with no rotation to recover measures from the hand itself.
func test_tip_of_a_zero_basis_is_the_hand() -> void:
	var flat := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)
	assert_bool(TouchRules.tip_in_touch(flat, Vector3(0.22, 0, 0), 0.05)).is_true()
	assert_bool(TouchRules.tip_in_touch(flat, Vector3(0.24, 0, 0), 0.05)).is_false()
	var nan := Transform3D(Basis(Vector3(NAN, 0, 0), Vector3.UP, Vector3.BACK), Vector3.ZERO)
	assert_bool(TouchRules.tip_in_touch(nan, Vector3(0.22, 0, 0), 0.05)).is_true()
