extends GdUnitTestSuite


func test_clamp_hand() -> void:
	var head := Vector3(0, 1.6, 0)
	assert_vector(PoseRules.clamp_hand(head, Vector3(0.3, 1.2, -0.4))).is_equal(Vector3(0.3, 1.2, -0.4))
	var far := PoseRules.clamp_hand(head, Vector3(10, 1.6, 0))
	assert_vector(far).is_equal_approx(Vector3(1.2, 1.6, 0), Vector3.ONE * 0.001)
	assert_vector(PoseRules.clamp_hand(head, Vector3(NAN, 0, 0))).is_equal(head)


func test_is_jump() -> void:
	assert_bool(PoseRules.is_jump(Vector3.ZERO, Vector3(0, 0, 2.0))).is_false()
	assert_bool(PoseRules.is_jump(Vector3.ZERO, Vector3(0, 0, 2.1))).is_true()
	assert_bool(PoseRules.is_jump(Vector3.ZERO, Vector3(INF, 0, 0))).is_true()


func test_lands_near() -> void:
	var feet := Vector3(0, 0, 2)
	assert_bool(PoseRules.lands_near(feet + Vector3(0, 1.6, 0), feet)).is_true()
	assert_bool(PoseRules.lands_near(feet + Vector3(0, 0, PoseRules.MAX_HEAD_STEP + PoseRules.LANDING_SLACK), feet)).is_true()
	assert_bool(PoseRules.lands_near(feet + Vector3(0, 0, PoseRules.MAX_HEAD_STEP + PoseRules.LANDING_SLACK + 0.1), feet)).is_false()
	assert_bool(PoseRules.lands_near(Vector3(NAN, 0, 0), feet)).is_false()


func _assert_rotation(basis: Basis) -> void:
	assert_float(basis.determinant()).is_equal_approx(1.0, 0.001)
	assert_bool(basis.is_equal_approx(basis.orthonormalized())).is_true()


func test_clean_pose() -> void:
	var at := Vector3(1, 2, 3)
	var turned := Basis(Vector3.UP, 0.7)
	var clean := PoseRules.clean_pose(Transform3D(turned.scaled(Vector3.ONE * 50.0), at))
	assert_vector(clean.origin).is_equal(at)
	_assert_rotation(clean.basis)
	assert_bool(clean.basis.is_equal_approx(turned)).is_true()
	var sheared := Basis(Vector3(1, 0, 0), Vector3(0.8, 1, 0), Vector3(0, 0, 1))
	_assert_rotation(PoseRules.clean_pose(Transform3D(sheared, at)).basis)
	var mirrored := Basis(Vector3(-1, 0, 0), Vector3.UP, Vector3.BACK)
	_assert_rotation(PoseRules.clean_pose(Transform3D(mirrored, at)).basis)
	for flat: Basis in [Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Basis(Vector3.RIGHT, Vector3.RIGHT, Vector3.BACK),
			Basis(Vector3(INF, 0, 0), Vector3.UP, Vector3.BACK)]:
		assert_bool(PoseRules.clean_pose(Transform3D(flat, at)) == Transform3D(Basis.IDENTITY, at)).is_true()
	assert_bool(PoseRules.clean_pose(Transform3D(Basis.IDENTITY, at)) == Transform3D(Basis.IDENTITY, at)).is_true()


## A basis nearly flat at a moderate scale, and one with an axis whose squared length overflows.
const NEAR_FLAT := Basis(Vector3(700, 0, 0), Vector3(0, 700, 0), Vector3(1, 1, 0.0105))
const HUGE_AXIS := Basis(Vector3(2e19, 0, 0), Vector3.UP, Vector3.BACK)


## Axes of 700, the third just steep enough out of the plane of the other two to be kept.
func test_a_basis_just_steep_enough_is_cleaned_quietly() -> void:
	var flatness := PoseRules.MIN_UNIT_DETERMINANT * 1.1
	var slant := sqrt(1.0 - flatness * flatness) / sqrt(2.0)
	var turn := Basis(Vector3.UP, 0.5)
	var basis := turn * Basis(Vector3(700, 0, 0), Vector3(0, 700, 0), Vector3(slant, slant, flatness) * 700.0)
	var log := TestErrorLog.start()
	var clean := PoseRules.clean_pose(Transform3D(basis, Vector3.ZERO))
	log.stop()
	assert_bool(clean.is_finite()).is_true()
	assert_float(clean.basis.determinant()).is_equal_approx(1.0, 0.01)
	# Kept, not replaced by the identity: Gram-Schmidt keeps the first two axes as they are.
	assert_bool(clean.basis.is_equal_approx(turn)).is_true()
	assert_array(log.errors()).is_empty()


func test_crafted_bases_become_the_identity_quietly() -> void:
	var at := Vector3(1, 2, 3)
	var log := TestErrorLog.start()
	for crafted: Basis in [NEAR_FLAT, HUGE_AXIS]:
		assert_bool(PoseRules.clean_pose(Transform3D(crafted, at)) == Transform3D(Basis.IDENTITY, at)).is_true()
	log.stop()
	assert_array(log.errors()).is_empty()


func _fuzz_component(rng: RandomNumberGenerator) -> float:
	var roll := rng.randi_range(0, 19)
	if roll == 0:
		return NAN
	if roll == 1:
		return INF if rng.randi_range(0, 1) == 0 else -INF
	if roll == 2:
		return 0.0
	var sign := 1.0 if rng.randi_range(0, 1) == 0 else -1.0
	return sign * pow(10.0, rng.randf_range(-20.0, 20.0))


func test_random_bases_clean_quietly() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261203
	var bad: Array[String] = []
	var log := TestErrorLog.start()
	for i: int in 4000:
		var axes: Array[Vector3] = []
		# Some bases near a rotation at a random scale, the rest anything at all.
		var scale := pow(10.0, rng.randf_range(-20.0, 20.0))
		for a: int in 3:
			var axis := Vector3(_fuzz_component(rng), _fuzz_component(rng), _fuzz_component(rng))
			if i % 2 == 0:
				axis = (Basis.IDENTITY[a] + Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 0.5) * scale
			axes.append(axis)
		var clean := PoseRules.clean_pose(Transform3D(Basis(axes[0], axes[1], axes[2]), Vector3.ZERO))
		if not clean.is_finite() or absf(clean.basis.determinant() - 1.0) > 0.01:
			bad.append(str(axes))
	# Bases whose axes, scaled to unit length, are from half to twice as flat as the limit allows.
	for i: int in 4000:
		var flatness := PoseRules.MIN_UNIT_DETERMINANT * rng.randf_range(0.5, 2.0)
		var angle := rng.randf_range(0.0, TAU)
		var slant := sqrt(1.0 - flatness * flatness)
		var unit := Basis(Vector3.RIGHT, Vector3.UP, Vector3(slant * cos(angle), slant * sin(angle), flatness))
		var turn := Basis(Quaternion(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized(),
				rng.randf_range(0.0, TAU)))
		var scales := Vector3(pow(10.0, rng.randf_range(-5.0, 5.0)), pow(10.0, rng.randf_range(-5.0, 5.0)),
				pow(10.0, rng.randf_range(-5.0, 5.0)))
		var basis := turn * Basis(unit.x * scales.x, unit.y * scales.y, unit.z * scales.z)
		var clean := PoseRules.clean_pose(Transform3D(basis, Vector3.ZERO))
		if not clean.is_finite() or absf(clean.basis.determinant() - 1.0) > 0.01:
			bad.append(str(basis))
	log.stop()
	assert_array(bad).is_empty()
	assert_array(log.errors()).is_empty()


## A button crouch takes the head to about 0.9 m and a jump to about 2.05 m. Poses carry no height
## limit: a crouched head, a jump's peak and a head lying on the floor are all kept where they are.
func test_crouched_and_jumping_heads_are_kept() -> void:
	for height: float in [0.0, 0.5, 0.9, 1.6, 2.05, 3.0]:
		var at := Vector3(1, height, 2)
		assert_vector(PoseRules.clean_pose(Transform3D(Basis.IDENTITY, at)).origin).is_equal(at)


## No pose of a crouch or a jump is a head jump, at the slowest headset rate or between two network
## updates: a jump's fastest head speed is its take-off speed, and a crouch slews the body's height.
func test_crouch_and_jump_steps_are_not_head_jumps() -> void:
	var take_off := 3.0
	for gap: float in [1.0 / 72.0, 0.05, 0.1]:
		var from := Vector3(0, 1.6, 0)
		assert_bool(PoseRules.is_jump(from, from + Vector3.UP * take_off * gap)).is_false()
		assert_bool(PoseRules.is_jump(from, from + Vector3.DOWN * take_off * gap)).is_false()
	assert_bool(PoseRules.is_jump(Vector3(0, 1.6, 0), Vector3(0, 0.9, 0))).is_false()
