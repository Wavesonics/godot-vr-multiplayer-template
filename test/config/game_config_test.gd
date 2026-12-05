extends GdUnitTestSuite

func test_default_config_values() -> void:
	var cfg := GameConfig.load_default()
	assert_int(cfg.protocol_version).is_equal(2)
	assert_int(cfg.default_port).is_equal(31000)
	assert_int(cfg.max_players).is_equal(8)
	assert_str(cfg.repository_url).is_empty()
	assert_float(cfg.respawn_delay).is_equal(3.0)
	assert_int(cfg.max_health).is_equal(100)
	assert_int(cfg.voice_bitrate).is_equal(24000)
	assert_float(cfg.voice_hearing_distance).is_equal(25.0)


func test_default_refresh_rate() -> void:
	assert_float(GameConfig.load_default().preferred_refresh_rate).is_equal(90.0)


func test_default_fall_damage_values() -> void:
	var cfg := GameConfig.load_default()
	assert_bool(cfg.fall_damage_enabled).is_true()
	assert_float(cfg.fall_safe_speed).is_equal(7.0)
	assert_float(cfg.fall_damage_per_speed).is_equal(12.0)


func test_default_jump_and_crouch_values() -> void:
	var cfg := GameConfig.load_default()
	assert_bool(cfg.jump_enabled).is_true()
	assert_float(cfg.jump_velocity).is_equal(3.0)
	assert_bool(cfg.crouch_enabled).is_true()
	assert_float(cfg.crouch_height).is_equal(1.0)
