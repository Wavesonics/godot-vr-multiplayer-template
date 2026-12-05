extends GdUnitTestSuite


func _entry(id: StringName, path: String = "res://levels/arena/arena.tscn", selectable: bool = true) -> LevelEntry:
	var entry := LevelEntry.new()
	entry.id = id
	entry.scene_path = path
	entry.selectable = selectable
	return entry


func _ids(entries: Array[LevelEntry]) -> Array[StringName]:
	var ids: Array[StringName] = []
	for entry: LevelEntry in entries:
		ids.append(entry.id)
	return ids


func test_offered_drops_unselectable_and_incomplete_entries() -> void:
	var entries: Array[LevelEntry] = [
		_entry(&"a"),
		_entry(&"hidden", "res://levels/arena/arena.tscn", false),
		_entry(&""),
		_entry(&"no_scene", ""),
		_entry(&"b"),
	]
	assert_array(_ids(StationRules.offered(entries))).is_equal([&"a", &"b"])


func test_offered_stops_at_the_sixth() -> void:
	var entries: Array[LevelEntry] = [_entry(&"hidden", "res://levels/arena/arena.tscn", false)]
	for i: int in 8:
		entries.append(_entry(StringName("level%d" % i)))
	var offered := StationRules.offered(entries)
	assert_int(offered.size()).is_equal(StationRules.MAX_LEVELS)
	assert_array(_ids(offered)).is_equal([&"level0", &"level1", &"level2", &"level3", &"level4", &"level5"])


func test_offered_of_nothing_is_empty() -> void:
	assert_array(StationRules.offered([] as Array[LevelEntry])).is_empty()


func test_may_start() -> void:
	var offered: Array[StringName] = [&"arena"]
	assert_bool(StationRules.may_start(&"arena", false, offered)).is_true()
	assert_bool(StationRules.may_start(&"", false, offered)).is_false()
	assert_bool(StationRules.may_start(&"arena", true, offered)).is_false()
	assert_bool(StationRules.may_start(&"lobby", false, offered)).is_false()


func test_beep() -> void:
	var stream := BeepSound.make()
	assert_int(stream.format).is_equal(AudioStreamWAV.FORMAT_16_BITS)
	assert_bool(stream.stereo).is_false()
	assert_float(stream.get_length()).is_equal_approx(0.1, 0.001)
	# 880 Hz: the wave crosses zero upward 88 times in 0.1 s.
	var data := stream.data
	var rising := 0
	for i: int in range(1, data.size() / 2):
		if data.decode_s16((i - 1) * 2) < 0 and data.decode_s16(i * 2) >= 0:
			rising += 1
	assert_int(rising).is_between(86, 89)
