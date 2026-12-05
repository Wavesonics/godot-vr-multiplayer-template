extends GdUnitTestSuite


func test_packet_ok() -> void:
	assert_bool(VoiceRules.packet_ok(PackedByteArray())).is_false()
	var packet := PackedByteArray()
	packet.resize(400)
	assert_bool(VoiceRules.packet_ok(packet)).is_true()
	packet.resize(401)
	assert_bool(VoiceRules.packet_ok(packet)).is_false()


func test_peak() -> void:
	assert_float(VoiceRules.peak(PackedVector2Array())).is_equal(0.0)
	assert_float(VoiceRules.peak(PackedVector2Array([Vector2(0.1, -0.5), Vector2(0.2, 0.0)]))).is_equal(0.5)


func test_is_newer_with_wrap() -> void:
	assert_bool(VoiceRules.is_newer(11, 10)).is_true()
	assert_bool(VoiceRules.is_newer(10, 11)).is_false()
	assert_bool(VoiceRules.is_newer(10, 10)).is_false()
	assert_bool(VoiceRules.is_newer(2, 65530)).is_true()
	assert_bool(VoiceRules.is_newer(65530, 2)).is_false()


func test_listeners() -> void:
	var positions: Dictionary[int, Vector3] = {
		2: Vector3.ZERO, 3: Vector3(0, 0, 25), 4: Vector3(0, 0, 25.1), 5: Vector3(NAN, 0, 0),
	}
	assert_array(VoiceRules.listeners(2, positions, 25.0)).is_equal([3])
	assert_array(VoiceRules.listeners(9, positions, 25.0)).is_empty()
	assert_array(VoiceRules.listeners(5, positions, 25.0)).is_empty()
