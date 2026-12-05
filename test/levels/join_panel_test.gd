extends SessionHarness

## The join panel as a plain Control, and the console that shows it in the menu room.
const PANEL_SCENE := preload("res://levels/menu/join_panel.tscn")
const COUNTING_MENU := "res://test/levels/counting_menu.tscn"
const LOBBY := "res://levels/lobby/lobby.tscn"
const DEFAULT_PORT := 31555
var server_port := TestPorts.at(33180)
var dead_port := TestPorts.at(33181)
## Where the tests that save write; removed after every test.
const SETTINGS_DIR := "user://test_settings_join"
const CONSOLE_LEVEL := "res://test/levels/console_level.tscn"
const PLAYER_SCENE := preload("res://player/player.tscn")
const POINTER_SCENE := preload("res://addons/godot-xr-tools/functions/function_pointer.tscn")
const ADDON_SCREEN := "res://addons/godot-xr-tools/objects/viewport_2d_in_3d.tscn"
const CONSOLE_SCENE := "res://levels/menu/join_console.tscn"
## Where a standalone console's screen center is, from join_console.tscn.
const SCREEN_CENTER := Vector3(0, 1.17, 0)


func after_test() -> void:
	await super()
	for code: Key in [KEY_W, KEY_A]:
		var release := InputEventKey.new()
		release.keycode = code
		release.physical_keycode = code
		Input.parse_input_event(release)
	Input.flush_buffered_events()
	if DirAccess.dir_exists_absolute(SETTINGS_DIR):
		for file: String in DirAccess.get_files_at(SETTINGS_DIR):
			DirAccess.remove_absolute(SETTINGS_DIR.path_join(file))
		DirAccess.remove_absolute(SETTINGS_DIR)


func _panel(settings: UserSettings) -> JoinPanel:
	var panel: JoinPanel = auto_free(PANEL_SCENE.instantiate())
	add_child(panel)
	panel.setup(settings, DEFAULT_PORT)
	return panel


func _saved_settings() -> UserSettings:
	DirAccess.make_dir_recursive_absolute(SETTINGS_DIR)
	return UserSettings.load_from(SETTINGS_DIR.path_join("settings.cfg"))


## What `panel` emits when Join is pressed with `address` typed.
func _join(panel: JoinPanel, address: String) -> Array:
	var emitted: Array = []
	var record := func(host: String, port: int) -> void: emitted.append([host, port])
	panel.join_requested.connect(record)
	panel.address_field().text = address
	panel.join_button().pressed.emit()
	panel.join_requested.disconnect(record)
	return emitted


func _shown_recent(panel: JoinPanel) -> Array[String]:
	var shown: Array[String] = []
	for button: Button in panel.recent_buttons():
		if button.visible:
			shown.append(button.text)
	return shown


func test_bad_addresses_emit_nothing_and_say_so() -> void:
	var settings := _saved_settings()
	var panel := _panel(settings)
	for text: String in ["", "host:99999", "a b"]:
		panel.show_status("")
		assert_array(_join(panel, text)).override_failure_message("joined: %s" % text).is_empty()
		assert_str(panel.status_text()).is_equal(JoinPanel.BAD_ADDRESS_TEXT)
	assert_array(settings.recent_addresses).is_empty()
	assert_bool(FileAccess.file_exists(settings.path)).is_false()


func test_good_addresses_emit_host_and_port() -> void:
	var panel := _panel(_saved_settings())
	assert_array(_join(panel, " 10.0.0.5:4000 ")).is_equal([["10.0.0.5", 4000]])
	assert_array(_join(panel, "10.0.0.5")).is_equal([["10.0.0.5", DEFAULT_PORT]])
	assert_array(_join(panel, "[fe80::1]:4001")).is_equal([["fe80::1", 4001]])
	assert_str(panel.status_text()).is_not_equal(JoinPanel.BAD_ADDRESS_TEXT)


func test_join_saves_the_clean_name_and_the_address() -> void:
	var settings := _saved_settings()
	var panel := _panel(settings)
	panel.name_field().text = "[b]Ada[/b]\n"
	assert_array(_join(panel, " 10.0.0.5:4000 ")).has_size(1)
	assert_str(settings.player_name).is_equal(Handshake.sanitize_name("[b]Ada[/b]\n"))
	var loaded := UserSettings.load_from(settings.path)
	assert_str(loaded.player_name).is_equal(Handshake.sanitize_name("[b]Ada[/b]\n"))
	assert_array(loaded.recent_addresses).is_equal(["10.0.0.5:4000"])


func test_blank_name_stays_blank() -> void:
	var settings := _saved_settings()
	settings.player_name = "Old"
	var panel := _panel(settings)
	assert_str(panel.name_field().text).is_equal("Old")
	panel.name_field().text = "   "
	_join(panel, "10.0.0.5")
	assert_str(settings.player_name).is_empty()


## A name given at launch (--player) is the one used, so the field shows it, read-only, and says so;
## the saved name is left alone.
func test_launch_name_is_shown_read_only() -> void:
	var settings := _saved_settings()
	settings.player_name = "Ada"
	var panel: JoinPanel = auto_free(PANEL_SCENE.instantiate())
	add_child(panel)
	panel.setup(settings, DEFAULT_PORT, "Hal")
	assert_str(panel.name_field().text).is_equal("Hal")
	assert_bool(panel.name_field().editable).is_false()
	assert_bool(panel.name_note().visible).is_true()
	assert_str(panel.name_note().text).is_equal(JoinPanel.LAUNCH_NAME_TEXT)
	panel.name_field().focus_exited.emit()
	panel.name_field().text_submitted.emit("Hal")
	assert_array(_join(panel, "10.0.0.5")).has_size(1)
	assert_str(settings.player_name).is_equal("Ada")
	assert_str(UserSettings.load_from(settings.path).player_name).is_equal("Ada")


func test_without_a_launch_name_the_field_is_editable() -> void:
	var panel := _panel(UserSettings.new())
	assert_bool(panel.name_field().editable).is_true()
	assert_bool(panel.name_note().visible).is_false()


func test_console_shows_the_launch_name() -> void:
	var session := _new_session()
	session.local_player_name = "Hal"
	var registry := LevelRegistry.new()
	registry.entries.append(_entry(&"menu", COUNTING_MENU))
	session.level_registry = registry
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	var panel := _console(session).panel()
	assert_str(panel.name_field().text).is_equal("Hal")
	assert_bool(panel.name_field().editable).is_false()


func test_fields_cap_what_is_typed() -> void:
	var panel := _panel(UserSettings.new())
	assert_int(panel.name_field().max_length).is_equal(JoinPanel.NAME_MAX_LENGTH)
	assert_int(panel.address_field().max_length).is_equal(Address.MAX_LENGTH)
	assert_int(JoinPanel.NAME_MAX_LENGTH).is_equal(24)


func test_recent_buttons_reflect_fill_and_reorder() -> void:
	var settings := _saved_settings()
	for text: String in ["e.lan", "d.lan", "c.lan", "b.lan:4000", "a.lan"]:
		settings.remember_address(text)
	var panel := _panel(settings)
	assert_int(panel.recent_buttons().size()).is_equal(UserSettings.MAX_RECENT)
	assert_array(_shown_recent(panel)).is_equal(["a.lan", "b.lan:4000", "c.lan", "d.lan", "e.lan"])
	panel.recent_buttons()[1].pressed.emit()
	assert_str(panel.address_field().text).is_equal("b.lan:4000")
	panel.join_button().pressed.emit()
	assert_array(_shown_recent(panel)).is_equal(["b.lan:4000", "a.lan", "c.lan", "d.lan", "e.lan"])
	assert_array(_join(panel, "f.lan")).is_equal([["f.lan", DEFAULT_PORT]])
	assert_array(_shown_recent(panel)).is_equal(["f.lan", "b.lan:4000", "a.lan", "c.lan", "d.lan"])


func test_fewer_recent_addresses_hide_the_rest() -> void:
	var settings := UserSettings.new()
	settings.remember_address("10.0.0.7")
	var panel := _panel(settings)
	assert_array(_shown_recent(panel)).is_equal(["10.0.0.7"])
	assert_array(_shown_recent(_panel(UserSettings.new()))).is_empty()


func test_settings_with_a_blank_path_are_never_written() -> void:
	var settings := UserSettings.new()
	assert_str(settings.path).is_empty()
	var existed := FileAccess.file_exists(UserSettings.PATH)
	var modified := FileAccess.get_modified_time(UserSettings.PATH) if existed else 0
	var panel := _panel(settings)
	panel.name_field().text = "Ada"
	assert_array(_join(panel, "10.0.0.5:4000")).has_size(1)
	assert_str(settings.player_name).is_equal("Ada")
	assert_array(settings.recent_addresses).is_equal(["10.0.0.5:4000"])
	assert_bool(FileAccess.file_exists(UserSettings.PATH)).is_equal(existed)
	if existed:
		assert_int(FileAccess.get_modified_time(UserSettings.PATH)).is_equal(modified)
	assert_bool(FileAccess.file_exists(".tmp")).is_false()


func _entry(id: StringName, path: String) -> LevelEntry:
	var entry := LevelEntry.new()
	entry.id = id
	entry.scene_path = path
	return entry


func _menu(level: StringName = &"menu") -> Node:
	var session := _new_session()
	var registry := LevelRegistry.new()
	registry.entries.append(_entry(&"lobby", LOBBY))
	registry.entries.append(_entry(&"menu", COUNTING_MENU))
	registry.entries.append(_entry(&"console", CONSOLE_LEVEL))
	session.level_registry = registry
	session.menu_level = &"menu"
	assert_int(session.start_offline(level)).is_equal(OK)
	await _settle()
	_hold_rig_still(session)
	return session


func _console(session: Node) -> JoinConsole:
	return session.get_level().get_node("JoinConsoleSpot/JoinConsole") as JoinConsole


func test_console_joins_a_hosted_game_under_the_entered_name() -> void:
	var session := await _menu()
	var server := _new_session()
	assert_int(server.host(server_port, true)).is_equal(OK)
	var panel := _console(session).panel()
	assert_object(panel).is_not_null()
	assert_str(panel.status_text()).is_empty()
	panel.name_field().text = "Grace"
	panel.address_field().text = "127.0.0.1:%d" % server_port
	panel.join_button().pressed.emit()
	assert_str(session.connecting_address()).is_equal("127.0.0.1")
	assert_str(panel.status_text()).is_equal("Connecting to 127.0.0.1")
	var in_lobby := func() -> bool:
		return (session.is_active() and not session.is_offline() and session.current_level_id() == &"lobby"
				and server.get_player(_id(session)) != null)
	assert_bool(await _wait_seconds_for(in_lobby, 10.0)).is_true()
	assert_str(server.get_player(_id(session)).player_name).is_equal("Grace")


func test_console_shows_why_a_join_failed() -> void:
	var session := await _menu()
	var level: Level = session.get_level()
	var panel := _console(session).panel()
	panel.address_field().text = "127.0.0.1:%d" % dead_port
	panel.join_button().pressed.emit()
	var failed := func() -> bool: return panel.status_text() == GameSession.REASON_CONNECT_FAILED
	assert_bool(await _wait_seconds_for(failed, 10.0)).is_true()
	assert_object(session.get_level()).is_same(level)
	assert_array(session.settings.recent_addresses).is_equal(["127.0.0.1:%d" % dead_port])


## Where viewport point `at` sits on the console's screen, in world space.
func _screen_point(console: JoinConsole, at: Vector2) -> Vector3:
	var shape := console.get_node("Screen/StaticBody3D/CollisionShape3D") as Node3D
	var screen: XRToolsViewport2DIn3D = console.get_node("Screen")
	var uv := at / screen.viewport_size
	return shape.global_transform * Vector3((uv.x - 0.5) * screen.screen_size.x, (0.5 - uv.y) * screen.screen_size.y, 0.01)


func _on_screen(console: JoinConsole, control: Control) -> Vector3:
	return _screen_point(console, control.get_global_rect().get_center())


## A dummy pointer's full click at `at` on the console's screen, leaving it there.
func _click(console: JoinConsole, pointer: Node3D, at: Vector3) -> void:
	var body := console.get_node("Screen/StaticBody3D") as Node3D
	XRToolsPointerEvent.entered(pointer, body, at)
	XRToolsPointerEvent.moved(pointer, body, at, at)
	XRToolsPointerEvent.pressed(pointer, body, at)
	XRToolsPointerEvent.released(pointer, body, at)


func test_pointer_clicks_reach_the_panel() -> void:
	var session := await _menu()
	var console := _console(session)
	var panel := console.panel()
	var body := console.get_node("Screen/StaticBody3D") as Node3D
	var pointer: Node3D = auto_free(Node3D.new())
	var at := _on_screen(console, panel.join_button())
	XRToolsPointerEvent.entered(pointer, body, at)
	XRToolsPointerEvent.moved(pointer, body, at, at)
	XRToolsPointerEvent.pressed(pointer, body, at)
	XRToolsPointerEvent.released(pointer, body, at)
	await _settle(2)
	assert_str(panel.status_text()).is_equal(JoinPanel.BAD_ADDRESS_TEXT)
	assert_bool(session.is_connecting()).is_false()


## The virtual keyboard sends its keys through Input, which the screen passes into its viewport
## (XRToolsViewport2DIn3D.input_keyboard). The test runner does not deliver parsed input, so the keys
## are pushed into the viewport here as the screen would.
func test_keys_type_into_the_focused_field() -> void:
	var session := await _menu()
	var screen: XRToolsViewport2DIn3D = _console(session).get_node("Screen")
	var panel := _console(session).panel()
	assert_bool(screen.input_keyboard).is_true()
	assert_object(panel.get_node("Keyboard") as XRToolsVirtualKeyboard2D).is_not_null()
	assert_object(panel.get_viewport()).is_same(screen.get_node("Viewport"))
	panel.address_field().grab_focus()
	for key: Array in [[KEY_A, 97], [KEY_PERIOD, 46], [KEY_B, 98]]:
		var event := InputEventKey.new()
		event.keycode = key[0]
		event.physical_keycode = key[0]
		event.unicode = key[1]
		event.pressed = true
		panel.get_viewport().push_input(event)
	assert_str(panel.address_field().text).is_equal("a.b")
	assert_str(panel.name_field().text).is_empty()


func test_the_menu_loads_the_console_cleanly() -> void:
	var log := TestErrorLog.start()
	var session := await _menu()
	log.stop()
	assert_object(_console(session)).is_not_null()
	assert_bool(_console(session).is_in_group(Player.POINTER_PANELS)).is_true()
	assert_array(Array(log.errors())).is_empty()
	assert_array(Array(log.warnings())).is_empty()


## The menu has a console and the lobby none. The rig, which only the windowed runner has, follows.
func test_pointer_is_on_only_where_a_console_is() -> void:
	var session := await _menu()
	var body := _own_body(session)
	var has_rig := body.get_node_or_null("XROrigin3D") != null
	await _physics_frames(3)
	assert_bool(body.wants_pointer()).is_true()
	assert_bool(body.pointer_enabled()).is_equal(has_rig)
	assert_int(session.switch_to_host(server_port)).is_equal(OK)
	var hosting := func() -> bool: return session.current_level_id() == &"lobby" and _own_body(session) != null
	assert_bool(await _wait_seconds_for(hosting, 5.0)).is_true()
	await _physics_frames(3)
	assert_bool(_own_body(session).wants_pointer()).is_false()
	assert_bool(_own_body(session).pointer_enabled()).is_false()


func _physics_frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


## Puts hand `index` at `at` and waits until the session trusts the reach.
func _reach(body: Player, index: int, at: Vector3) -> void:
	TestHands.place(body, index, at)
	await _seconds(TestHands.LEAD)
	var there := func() -> bool: return body.hand(index).global_position.distance_to(at) < 0.01 and body.reach_trusted()
	assert_bool(await _wait_seconds_for(there, Player.EXPECTED_JUMP_WINDOW + PoseRules.JUMP_PENALTY + 1.0)).is_true()


func test_a_held_item_turns_the_pointer_off() -> void:
	var session := await _menu(&"console")
	var body := _own_body(session)
	var has_rig := body.get_node_or_null("XROrigin3D") != null
	var cube := _item(session)
	assert_bool(body.wants_pointer()).is_true()
	await _reach(body, 1, cube.global_position)
	cube.request_grab(1)
	await _poll(func() -> bool: return cube.is_held_by_local())
	assert_bool(cube.is_held_by_local()).is_true()
	await _physics_frames(3)
	assert_bool(body.wants_pointer()).is_false()
	assert_bool(body.pointer_enabled()).is_false()
	cube.request_release(Vector3.ZERO, Vector3.ZERO)
	await _physics_frames(3)
	assert_bool(body.wants_pointer()).is_true()
	assert_bool(body.pointer_enabled()).is_equal(has_rig)
	# The left hand does not block it.
	await _reach(body, 0, cube.global_position)
	cube.request_grab(0)
	await _poll(func() -> bool: return cube.is_held_by_local())
	assert_int(cube.holder_hand).is_equal(0)
	await _physics_frames(3)
	assert_bool(body.wants_pointer()).is_true()


func test_a_console_in_another_session_does_not_count() -> void:
	var menu := await _menu()
	var lobby := await _menu(&"lobby")
	assert_bool(_own_body(menu).wants_pointer()).is_true()
	assert_bool(_own_body(lobby).wants_pointer()).is_false()
	await _physics_frames(3)
	assert_bool(_own_body(lobby).pointer_enabled()).is_false()


## A standalone console at the origin, facing +Z, and a pointer configured as player.tscn configures
## the rig's, on a controller at `from` aiming at `to`.
func _pointer_scene(from: Vector3, to: Vector3) -> Array:
	var console: JoinConsole = auto_free(load("res://levels/menu/join_console.tscn").instantiate())
	add_child(console)
	var rig: Node = PLAYER_SCENE.instantiate()
	var configured := rig.get_node("XROrigin3D/RightController/FunctionPointer") as XRToolsFunctionPointer
	var pointer: XRToolsFunctionPointer = POINTER_SCENE.instantiate()
	for property: String in ["enabled", "distance", "show_laser", "laser_length", "collision_mask", "suppress_mask"]:
		pointer.set(property, configured.get(property))
	rig.free()
	# No aim-pose or ray offset, so the ray goes exactly where the controller points.
	pointer.hand_offset_mode = 4
	pointer.y_offset = 0.0
	var controller: XRController3D = auto_free(XRController3D.new())
	add_child(controller)
	controller.global_transform = Transform3D(Basis.looking_at(to - from), from)
	controller.add_child(pointer)
	var events: Array[int] = []
	(console.get_node("Screen") as XRToolsViewport2DIn3D).pointer_event.connect(
			func(event: XRToolsPointerEvent) -> void: events.append(event.event_type))
	return [console, pointer, controller, events]


## Steers the pointer as the rig does for a few frames.
func _steer(pointer: XRToolsFunctionPointer, frames: int = 4) -> void:
	for i: int in frames:
		await get_tree().physics_frame
		Player.steer_pointer(pointer, true)
		await get_tree().process_frame


func _wall(at: Vector3) -> StaticBody3D:
	var wall: StaticBody3D = auto_free(StaticBody3D.new())
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1, 1, 0.1)
	shape.shape = box
	wall.add_child(shape)
	add_child(wall)
	wall.global_position = at
	return wall


func _laser_shown(pointer: XRToolsFunctionPointer) -> bool:
	return (pointer.get_node("Laser") as Node3D).visible


func _trigger(controller: XRController3D) -> void:
	controller.button_pressed.emit("trigger_click")
	controller.button_released.emit("trigger_click")


func test_pointer_from_the_front_clicks_and_shows_its_laser() -> void:
	var parts := _pointer_scene(Vector3(0, 1.7, 1.2), SCREEN_CENTER)
	var console: JoinConsole = parts[0]
	var pointer: XRToolsFunctionPointer = parts[1]
	var controller: XRController3D = parts[2]
	var events: Array[int] = parts[3]
	assert_float(pointer.distance).is_less_equal(3.0)
	# The panel's containers lay out at the end of the frame.
	await get_tree().process_frame
	controller.global_transform = Transform3D(Basis.looking_at(_on_screen(console, console.panel().join_button()) - Vector3(0, 1.7, 1.2)), Vector3(0, 1.7, 1.2))
	await _steer(pointer)
	assert_bool(pointer.enabled).is_true()
	assert_bool(_laser_shown(pointer)).is_true()
	assert_bool(events.has(XRToolsPointerEvent.Type.ENTERED)).is_true()
	_trigger(controller)
	await _steer(pointer, 2)
	assert_str(console.panel().status_text()).is_equal(JoinPanel.BAD_ADDRESS_TEXT)


func test_a_wall_blocks_the_pointer() -> void:
	var parts := _pointer_scene(Vector3(0, 1.7, 1.2), SCREEN_CENTER)
	var console: JoinConsole = parts[0]
	var pointer: XRToolsFunctionPointer = parts[1]
	var controller: XRController3D = parts[2]
	var events: Array[int] = parts[3]
	_wall(Vector3(0, 1.45, 0.6))
	await _steer(pointer)
	assert_bool(_laser_shown(pointer)).is_false()
	_trigger(controller)
	await _steer(pointer, 2)
	assert_array(events).is_empty()
	assert_str(console.panel().status_text()).is_empty()


func test_aiming_at_a_wall_shows_no_laser() -> void:
	var parts := _pointer_scene(Vector3(0, 1.7, 1.2), Vector3(0, 1.7, -2))
	var pointer: XRToolsFunctionPointer = parts[1]
	_wall(Vector3(0, 1.7, 0))
	await _steer(pointer)
	assert_bool((pointer.get_node("RayCast") as RayCast3D).is_colliding()).is_true()
	assert_bool(_laser_shown(pointer)).is_false()


func test_the_console_cannot_be_clicked_from_behind() -> void:
	var parts := _pointer_scene(Vector3(0, 1.7, -1.0), SCREEN_CENTER)
	var console: JoinConsole = parts[0]
	var pointer: XRToolsFunctionPointer = parts[1]
	var controller: XRController3D = parts[2]
	var events: Array[int] = parts[3]
	await _steer(pointer)
	assert_bool(_laser_shown(pointer)).is_false()
	_trigger(controller)
	await _steer(pointer, 2)
	assert_array(events).is_empty()
	assert_str(console.panel().status_text()).is_empty()


func test_the_pointer_does_not_reach_past_its_range() -> void:
	var parts := _pointer_scene(Vector3(0, 1.7, 3.5), SCREEN_CENTER)
	var pointer: XRToolsFunctionPointer = parts[1]
	var events: Array[int] = parts[3]
	await _steer(pointer)
	assert_bool(_laser_shown(pointer)).is_false()
	assert_array(events).is_empty()


## A screen's back face, should a ray reach it, turns the pointer off rather than clicking mirrored.
func test_a_ray_on_the_back_of_a_screen_turns_the_pointer_off() -> void:
	var parts := _pointer_scene(Vector3(0, 1.7, -1.0), SCREEN_CENTER)
	var console: JoinConsole = parts[0]
	var pointer: XRToolsFunctionPointer = parts[1]
	(console.get_node("Stand") as StaticBody3D).collision_layer = 0
	await _steer(pointer)
	assert_object((pointer.get_node("RayCast") as RayCast3D).get_collider()).is_same(console.get_node("Screen/StaticBody3D"))
	assert_bool(pointer.enabled).is_false()
	assert_bool(_laser_shown(pointer)).is_false()


func test_a_virtual_key_is_released_after_its_press() -> void:
	var panel := _panel(UserSettings.new())
	var keyboard := panel.get_node("Keyboard") as XRToolsVirtualKeyboard2D
	keyboard.on_key_pressed("W", 119, false)
	Input.flush_buffered_events()
	# What the addon's keyboard leaves behind on its own.
	assert_bool(Input.is_key_pressed(KEY_W)).is_true()
	var key: XRToolsVirtualKeyChar = panel.get_node("Keyboard/Background/LowerCase/VirtualKeyLowerW")
	key.pressed.emit()
	Input.flush_buffered_events()
	assert_bool(Input.is_key_pressed(KEY_W)).is_false()
	assert_int(panel.virtual_keys().size()).is_greater(30)


## The whole path of a virtual key: pointer event, TouchScreenButton, Input.parse_input_event, the
## screen's _input, the focused field. Inside the test runner the window receives the parsed events
## (window_input fires once Input.flush_buffered_events() runs) but does not pass them on to nodes'
## _input, so the test hands what the window received to the screen's _input itself.
func test_a_pointed_virtual_key_types_into_the_focused_field() -> void:
	var session := await _menu()
	var console := _console(session)
	await _stand_at(console, session)
	var panel := console.panel()
	panel.address_field().grab_focus()
	var key: XRToolsVirtualKeyChar = panel.get_node("Keyboard/Background/LowerCase/VirtualKeyLowerA")
	var center := key.get_global_transform_with_canvas() * (key.key_size / 2.0)
	var pointer: Node3D = auto_free(Node3D.new())
	var seen: Array[InputEventKey] = []
	var record := func(event: InputEvent) -> void:
		if event is InputEventKey:
			seen.append(event)
	get_tree().root.window_input.connect(record)
	_click(console, pointer, _screen_point(console, center))
	Input.flush_buffered_events()
	await _settle(2)
	get_tree().root.window_input.disconnect(record)
	assert_int(seen.size()).is_equal(2)
	assert_bool(seen[0].pressed).is_true()
	assert_bool(seen[1].pressed).is_false()
	assert_int(seen[0].keycode).is_equal(KEY_A)
	var screen: XRToolsViewport2DIn3D = console.get_node("Screen")
	for event: InputEventKey in seen:
		screen._input(event)
	assert_str(panel.address_field().text).is_equal("a")
	assert_bool(Input.is_key_pressed(KEY_A)).is_false()


## Puts the local player's head in front of the console, within JoinConsole.FOCUS_RANGE, so the
## console keeps a field's focus.
func _stand_at(console: JoinConsole, session: Node) -> void:
	TestHands.place_head(_own_body(session), console.global_transform * Vector3(0, 1.6, 0.8))
	await _physics_frames(3)


func test_focus_is_released_when_the_pointer_leaves() -> void:
	var session := await _menu()
	var console := _console(session)
	await _stand_at(console, session)
	var panel := console.panel()
	var body := console.get_node("Screen/StaticBody3D") as Node3D
	var pointer: Node3D = auto_free(Node3D.new())
	var at := _on_screen(console, panel.address_field())
	_click(console, pointer, at)
	await _settle(2)
	assert_object(panel.get_viewport().gui_get_focus_owner()).is_same(panel.address_field())
	XRToolsPointerEvent.exited(pointer, body, at)
	assert_object(panel.get_viewport().gui_get_focus_owner()).is_null()


func test_focus_is_released_when_the_player_walks_away() -> void:
	var session := await _menu()
	var console := _console(session)
	var panel := console.panel()
	var body := _own_body(session)
	await _stand_at(console, session)
	panel.address_field().grab_focus()
	await _physics_frames(3)
	assert_object(panel.get_viewport().gui_get_focus_owner()).is_same(panel.address_field())
	TestHands.place_head(body, console.global_transform * Vector3(0, 1.6, 4.0))
	await _physics_frames(3)
	assert_object(panel.get_viewport().gui_get_focus_owner()).is_null()


## A field clicked from as far as the pointer reaches keeps its focus.
func test_focus_stays_within_the_pointer_range() -> void:
	var session := await _menu()
	var console := _console(session)
	var panel := console.panel()
	var pointer := _own_body(session).get_node_or_null("XROrigin3D/RightController/FunctionPointer") as XRToolsFunctionPointer
	var reach := pointer.distance if pointer != null else 3.0
	assert_float(JoinConsole.FOCUS_RANGE).is_greater(reach)
	TestHands.place_head(_own_body(session), console.global_transform * Vector3(0, 1.6, reach - 0.2))
	await _physics_frames(3)
	panel.address_field().grab_focus()
	await _physics_frames(3)
	assert_object(panel.get_viewport().gui_get_focus_owner()).is_same(panel.address_field())


func test_the_name_is_saved_when_submitted_or_left() -> void:
	var settings := _saved_settings()
	var panel := _panel(settings)
	panel.name_field().text = "[Bea]"
	panel.name_field().text_submitted.emit(panel.name_field().text)
	assert_str(settings.player_name).is_equal("Bea")
	assert_str(UserSettings.load_from(settings.path).player_name).is_equal("Bea")
	assert_bool(panel.address_field().has_focus()).is_true()
	panel.name_field().grab_focus()
	panel.name_field().text = "Cy"
	panel.name_field().release_focus()
	assert_str(settings.player_name).is_equal("Cy")
	assert_str(UserSettings.load_from(settings.path).player_name).is_equal("Cy")
	assert_array(settings.recent_addresses).is_empty()


## The console's Screen mirrors the addon's viewport_2d_in_3d.tscn (see join_console.gd): the same
## nodes, by path, with the same types and scripts, so an addon update that changes that scene fails
## here. Both scenes are read as text: loading the addon's logs engine errors.
func test_the_screen_mirrors_the_addon_scene() -> void:
	var addon := _scene_nodes(ADDON_SCREEN, ".")
	var console := _scene_nodes(CONSOLE_SCENE, "Screen")
	assert_int(addon.size()).is_equal(5)
	assert_dict(console).is_equal(addon)


## The nodes of the text scene at `path` at or below `root`, by path as from `root`: [type, script].
func _scene_nodes(path: String, root: String) -> Dictionary:
	var scripts := {}
	var nodes := {}
	var current := ""
	for line: String in FileAccess.get_file_as_string(path).split("\n"):
		if line.begins_with("[ext_resource") and _attribute(line, "type") == "Script":
			scripts[_attribute(line, "id")] = _attribute(line, "path")
		elif line.begins_with("[node "):
			var parent := _attribute(line, "parent")
			var node_name := _attribute(line, "name")
			var at := "." if not line.contains(" parent=") else (node_name if parent == "." else parent + "/" + node_name)
			current = ""
			if at == root:
				current = "."
			elif root == ".":
				current = at
			elif at.begins_with(root + "/"):
				current = at.trim_prefix(root + "/")
			if not current.is_empty():
				nodes[current] = [_attribute(line, "type"), ""]
		elif line.begins_with("["):
			current = ""
		elif not current.is_empty() and line.begins_with("script = ExtResource(\""):
			nodes[current][1] = scripts.get(line.get_slice("\"", 1), "?")
	return nodes


## The value of `key="value"` in a scene file's section header, or "".
func _attribute(line: String, key: String) -> String:
	var start := line.find(" %s=\"" % key)
	if start < 0:
		return ""
	start += key.length() + 3
	return line.substr(start, line.find("\"", start) - start)
