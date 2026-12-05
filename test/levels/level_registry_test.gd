extends GdUnitTestSuite


func test_find_lobby() -> void:
	var entry := LevelRegistry.load_default().find(&"lobby")
	assert_object(entry).is_not_null()
	assert_bool(ResourceLoader.exists(entry.scene_path)).is_true()


func test_find_unknown_is_null() -> void:
	assert_object(LevelRegistry.load_default().find(&"nope")).is_null()


func test_default_id_is_lobby() -> void:
	assert_str(String(LevelRegistry.load_default().default_id())).is_equal("lobby")


func test_entries_in_order() -> void:
	var ids: Array[String] = []
	for entry: LevelEntry in LevelRegistry.load_default().entries:
		ids.append(String(entry.id))
	assert_array(ids).contains_exactly(["lobby", "test_room", "arena", "menu"])


func test_every_entry_instantiates_as_level() -> void:
	for entry: LevelEntry in LevelRegistry.load_default().entries:
		var node: Node = (load(entry.scene_path) as PackedScene).instantiate()
		assert_bool(node is Level).override_failure_message("%s is not a Level" % entry.id).is_true()
		node.free()


func test_only_the_arena_is_selectable() -> void:
	var ids: Array[String] = []
	for entry: LevelEntry in LevelRegistry.load_default().selectable():
		ids.append(String(entry.id))
	assert_array(ids).contains_exactly(["arena"])


func test_menu_is_named_menu() -> void:
	assert_str(LevelRegistry.load_default().find(&"menu").display_name).is_equal("Menu")
