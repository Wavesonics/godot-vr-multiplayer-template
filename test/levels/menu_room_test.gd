extends SessionHarness

## The menu room, with its quit counted instead of made (see counting_menu.gd).
const COUNTING_MENU := "res://test/levels/counting_menu.tscn"
const LOBBY := "res://levels/lobby/lobby.tscn"
var host_port := TestPorts.at(33060)
## A dedicated server the name tests join.
var join_port := TestPorts.at(33065)
## Above the button's center: see touchable_test.gd.
const NEAR := Vector3(0, 0.12, 0)
## The right hand, 1 in Player.hand().
const HAND := 1
## Radians per second the hand is swung through a pull.
const PULL_SPEED := 1.0
## Where test_turn_button_switches_snap_turn saves; removed after every test.
const SETTINGS_DIR := "user://test_settings_menu"


func after_test() -> void:
	await super()
	for file: String in DirAccess.get_files_at(SETTINGS_DIR):
		DirAccess.remove_absolute(SETTINGS_DIR.path_join(file))
	DirAccess.remove_absolute(SETTINGS_DIR)


func _entry(id: StringName, path: String) -> LevelEntry:
	var entry := LevelEntry.new()
	entry.id = id
	entry.scene_path = path
	return entry


func _menu(player_name: String) -> Node:
	var session := _new_session()
	var registry := LevelRegistry.new()
	registry.entries.append(_entry(&"lobby", LOBBY))
	registry.entries.append(_entry(&"menu", COUNTING_MENU))
	session.level_registry = registry
	var config := session.config.duplicate() as GameConfig
	config.default_port = host_port
	session.config = config
	session.menu_level = &"menu"
	session.local_player_name = player_name
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	_hold_rig_still(session)
	return session


func _in_menu(session: Node) -> bool:
	return session.is_active() and session.is_offline() and session.current_level_id() == &"menu"


func _notice_text(session: Node) -> String:
	return (session.get_level().get_node("Notice/Label") as Label3D).text


## Puts the hand at `at` and the head above it, then waits until the session trusts the reach.
func _hand_settled(session: Node, at: Vector3, basis: Basis = Basis.IDENTITY) -> void:
	var body := _own_body(session)
	var controller := body.get_node_or_null("XROrigin3D/RightController") as Node3D
	if controller != null:
		controller.global_transform = Transform3D(basis, at)
	else:
		body.right_pose = Transform3D(basis, at)
	TestHands.place_head(body, at + TestHands.HEAD_ABOVE_HAND)
	await _seconds(TestHands.LEAD)
	var trusted := func() -> bool:
		return body.hand(HAND).global_position.distance_to(at) < 0.01 and body.reach_trusted()
	assert_bool(await _wait_seconds_for(trusted, Player.EXPECTED_JUMP_WINDOW + PoseRules.JUMP_PENALTY + 1.0)).is_true()


func test_the_room_has_its_controls() -> void:
	var session := await _menu("Hal")
	var level: Level = session.get_level()
	assert_bool(level.damage_enabled).is_false()
	assert_float(level.fall_damage_scale).is_equal(0.0)
	assert_str((level.get_node("HostButton") as PushButton).text).is_equal("Host a game")
	assert_object(level.get_node("QuitLever") as Lever).is_not_null()
	assert_str((level.get_node("QuitSign") as Label3D).text).is_equal("Quit")
	assert_object(level.get_node("Notice") as NoticeSign).is_not_null()
	assert_int(level.get_node("SpawnPoints").get_child_count()).is_equal(4)
	assert_array(Grabbable.all_in(level)).is_empty()
	assert_str(_notice_text(session)).is_empty()


func test_host_button_starts_a_hosted_session() -> void:
	var session := await _menu("Hal")
	var button := session.get_level().get_node("HostButton") as PushButton
	var at := button.touchable().global_position + NEAR - TouchRules.TIP_OFFSET
	await _hand_settled(session, at, Basis.looking_at(Vector3.FORWARD))
	button.touchable().request_touch(HAND)
	var hosting := func() -> bool:
		return (session.is_active() and not session.is_offline() and session.is_server()
				and session.current_level_id() == &"lobby")
	assert_bool(await _wait_seconds_for(hosting, 2.0)).is_true()
	assert_bool(session.multiplayer.multiplayer_peer is ENetMultiplayerPeer).is_true()
	assert_bool(session.get_player(1).is_host).is_true()


func test_quit_lever_quits_once() -> void:
	var session := await _menu("Hal")
	var level: Level = session.get_level()
	var lever := level.get_node("QuitLever") as Lever
	var handle_at := func(angle: float) -> Vector3:
		return lever.global_transform * LeverRules.tip(angle, lever.arm_length)
	await _hand_settled(session, handle_at.call(0.0))
	var body := _own_body(session)
	TestHands.toucher(body, HAND).grip_pressed()
	await _poll(func() -> bool: return lever.holder_peer == 1)
	assert_int(lever.holder_peer).is_equal(1)
	var angle := 0.0
	while angle < LeverRules.MAX_ANGLE:
		await get_tree().physics_frame
		angle = minf(LeverRules.MAX_ANGLE, angle + PULL_SPEED * get_physics_process_delta_time())
		TestHands.place(body, HAND, handle_at.call(angle), false)
	await _seconds(0.5)
	assert_int(level.get("quits") as int).is_equal(1)
	TestHands.toucher(body, HAND).grip_released()


## The rig's turning follows the setting, at once and in the next body.
func test_turn_button_switches_snap_turn() -> void:
	DirAccess.make_dir_recursive_absolute(SETTINGS_DIR)
	var path := SETTINGS_DIR.path_join("turn.cfg")
	var session := await _menu("Hal")
	session.settings.path = path
	var button := session.get_level().get_node("TurnButton") as PushButton
	var turn_mode := func() -> int:
		var turn := _own_body(session).get_node_or_null("XROrigin3D/RightController/MovementTurn") as XRToolsMovementTurn
		return turn.turn_mode if turn != null else -1
	var has_rig: bool = _own_body(session).get_node_or_null("XROrigin3D") != null
	var snap: int = XRToolsMovementTurn.TurnMode.SNAP if has_rig else -1
	var smooth: int = XRToolsMovementTurn.TurnMode.SMOOTH if has_rig else -1
	assert_bool(button.local_only).is_true()
	assert_bool(button.lit).is_true()
	assert_str(button.text).is_equal(MenuRoom.SNAP_TEXT)
	assert_int(turn_mode.call()).is_equal(snap)

	button.touchable().request_touch(HAND)
	assert_bool(session.settings.snap_turn).is_false()
	assert_bool(button.lit).is_false()
	assert_str(button.text).is_equal(MenuRoom.SMOOTH_TEXT)
	assert_int(turn_mode.call()).is_equal(smooth)
	assert_bool(UserSettings.load_from(path).snap_turn).is_false()

	session.leave()
	await await_idle_frame()
	assert_bool(_in_menu(session)).is_true()
	assert_int(turn_mode.call()).is_equal(smooth)
	button = session.get_level().get_node("TurnButton") as PushButton
	assert_bool(button.lit).is_false()
	button.touchable().request_touch(HAND)
	assert_bool(session.settings.snap_turn).is_true()
	assert_int(turn_mode.call()).is_equal(snap)
	assert_bool(UserSettings.load_from(path).snap_turn).is_true()


func test_notice_shows_why_the_last_session_ended() -> void:
	var session := await _menu("Ada")
	var full := _new_session()
	var config := full.config.duplicate() as GameConfig
	config.max_players = 1
	full.config = config
	assert_int(full.host(TestPorts.at(33061), true)).is_equal(OK)
	var bob := _new_session()
	assert_int(bob.join("127.0.0.1", TestPorts.at(33061), "Bob")).is_equal(OK)
	await _poll(func() -> bool: return bob.get_body(_id(bob)) != null)
	# Bob's rig would keep using the movement providers of each rig the switches below free.
	_hold_rig_still(bob)

	assert_int(session.switch_to_join("127.0.0.1", TestPorts.at(33061), "Ada")).is_equal(OK)
	assert_str(_notice_text(session)).is_equal("Connecting to 127.0.0.1")
	assert_bool(await _wait_seconds_for(func() -> bool: return not session.is_connecting(), 10.0)).is_true()
	assert_bool(_in_menu(session)).is_true()
	assert_str(_notice_text(session)).is_equal(Handshake.REASON_FULL)

	assert_int(session.switch_to_host(TestPorts.at(33062))).is_equal(OK)
	await await_idle_frame()
	assert_bool(session.is_offline()).is_false()
	session.leave()
	await await_idle_frame()
	assert_bool(_in_menu(session)).is_true()
	assert_str(_notice_text(session)).is_empty()

	session.xr_notice = "No headset found."
	session.leave()
	await await_idle_frame()
	assert_bool(_in_menu(session)).is_true()
	assert_str(_notice_text(session)).is_equal("No headset found.")


## A refused microphone permission (Android) is shown over the XR notice, and as soon as the answer comes.
func test_notice_says_the_microphone_is_off_when_permission_is_denied() -> void:
	var session := await _menu("Ada")
	session.xr_notice = "No headset found."
	session.mic_permission = GameSession.MIC_NOT_ASKED
	assert_str(_notice_text(session)).is_equal("No headset found.")
	session.mic_permission = GameSession.MIC_PENDING
	assert_str(_notice_text(session)).is_equal("No headset found.")
	session.mic_permission = GameSession.MIC_DENIED
	assert_str(_notice_text(session)).is_equal(MenuRoom.MIC_OFF_TEXT)
	assert_str(MenuRoom.MIC_OFF_TEXT).is_equal("Microphone is off: others cannot hear you")


func test_dead_address_shows_connecting_then_the_reason() -> void:
	var session := await _menu("Ada")
	var level: Level = session.get_level()
	assert_int(session.switch_to_join("127.0.0.1", TestPorts.at(33063), "Ada")).is_equal(OK)
	assert_str(_notice_text(session)).is_equal("Connecting to 127.0.0.1")
	var shown := func() -> bool: return _notice_text(session) == GameSession.REASON_CONNECT_FAILED
	assert_bool(await _wait_seconds_for(shown, 10.0)).is_true()
	assert_object(session.get_level()).is_same(level)


func test_notice_clamps_what_it_shows() -> void:
	var session := await _menu("Ada")
	var notice := session.get_level().get_node("Notice") as NoticeSign
	notice.show_text("a\nb" + "c".repeat(500))
	assert_int(_notice_text(session).length()).is_equal(NoticeSign.MAX_LENGTH)
	assert_str(_notice_text(session).left(3)).is_equal("a b")


## An online server in the menu level: a client's press on HostButton and a pull of QuitLever on the
## server do nothing.
func test_controls_do_nothing_online() -> void:
	var server := _new_session()
	var registry := LevelRegistry.new()
	registry.entries.append(_entry(&"menu", COUNTING_MENU))
	server.level_registry = registry
	server.start_level = &"menu"
	assert_int(server.host(TestPorts.at(33064), true)).is_equal(OK)
	var client := _new_session()
	client.level_registry = registry
	assert_int(client.join("127.0.0.1", TestPorts.at(33064), "Ada")).is_equal(OK)
	await _poll(func() -> bool: return client.get_body(_id(client)) != null and client.get_level() != null)
	_hold_rig_still(client)
	var pressed: Array[int] = []
	var server_button := server.get_level().get_node("HostButton") as PushButton
	server_button.pressed.connect(func(peer: int) -> void: pressed.append(peer))
	var button := client.get_level().get_node("HostButton") as PushButton
	var at := button.touchable().global_position + NEAR - TouchRules.TIP_OFFSET
	var body := _own_body(client)
	TestHands.aim(body, HAND, at, at + Vector3.FORWARD)
	TestHands.place_head(body, at + TestHands.HEAD_ABOVE_HAND)
	await _seconds(TestHands.LEAD)
	var server_body: Player = server.get_body(_id(client))
	var there := func() -> bool:
		return server_body.hand(HAND).global_position.distance_to(at) < 0.01 and server_body.reach_trusted()
	assert_bool(await _wait_seconds_for(there, Player.EXPECTED_JUMP_WINDOW + PoseRules.JUMP_PENALTY + 1.0)).is_true()
	button.touchable().request_touch(HAND)
	await _poll(func() -> bool: return not pressed.is_empty())
	assert_array(pressed).is_equal([_id(client)])
	var level: Level = server.get_level()
	(level.get_node("QuitLever") as Lever).pulled.emit(_id(client))
	await _settle(5)
	assert_int(level.get("quits") as int).is_equal(0)
	assert_object(server.get_level()).is_same(level)
	assert_bool(server.is_active() and not server.is_offline()).is_true()
	assert_bool(client.is_active()).is_true()
	assert_str(String(client.current_level_id())).is_equal("menu")


func _press_host(session: Node) -> void:
	var button := session.get_level().get_node("HostButton") as PushButton
	var at := button.touchable().global_position + NEAR - TouchRules.TIP_OFFSET
	await _hand_settled(session, at, Basis.looking_at(Vector3.FORWARD))
	button.touchable().request_touch(HAND)
	var hosting := func() -> bool:
		return session.is_active() and not session.is_offline() and session.get_player(1) != null
	assert_bool(await _wait_seconds_for(hosting, 2.0)).is_true()


func _back_to_menu(session: Node) -> void:
	session.leave()
	assert_bool(await _wait_seconds_for(func() -> bool: return _in_menu(session), 2.0)).is_true()
	await _settle()
	_hold_rig_still(session)


## Joins `server` on join_port and returns the name the server admitted.
func _joined_name(session: Node, server: Node) -> String:
	var joined := func() -> bool:
		return (session.is_active() and not session.is_offline() and session.current_level_id() == &"lobby"
				and server.get_player(_id(session)) != null)
	assert_bool(await _wait_seconds_for(joined, 10.0)).is_true()
	var info: PlayerInfo = server.get_player(_id(session))
	return info.player_name if info != null else ""


func _console_join(session: Node) -> void:
	var panel := (session.get_level().get_node("JoinConsoleSpot/JoinConsole") as JoinConsole).panel()
	panel.address_field().text = "127.0.0.1:%d" % join_port
	panel.join_button().pressed.emit()


func _board_join(session: Node) -> void:
	var board := session.get_level().get_node("ServerBoardWall/ServerBoard") as ServerBoard
	var info := ServerInfo.new()
	info.name = "Dedicated"
	info.ip = "127.0.0.1"
	info.port = join_port
	info.protocol = session.config.protocol_version
	info.max_players = 8
	board.show_rows([info] as Array[ServerInfo])
	board.row_button(0).touchable().request_touch(HAND)


## Without a launch name, the name typed on the console is the one a hosted game uses and advertises, and
## a join leaves it the one to use: a later change to it still counts.
func test_host_uses_the_name_typed_on_the_console() -> void:
	var session := await _menu("")
	var panel := (session.get_level().get_node("JoinConsoleSpot/JoinConsole") as JoinConsole).panel()
	panel.name_field().text = "Ada"
	panel.name_field().text_submitted.emit("Ada")
	assert_str(session.settings.player_name).is_equal("Ada")
	await _press_host(session)
	assert_str(session.get_player(1).player_name).is_equal("Ada")
	assert_str(LanAdvert.info_for(session).name).is_equal("Ada's game")

	await _back_to_menu(session)
	var server := _new_session()
	assert_int(server.host(join_port, true)).is_equal(OK)
	_board_join(session)
	assert_str(await _joined_name(session, server)).is_equal("Ada")
	await _back_to_menu(session)
	session.settings.player_name = "Bea"
	await _press_host(session)
	assert_str(session.get_player(1).player_name).is_equal("Bea")


## A launch name (--player) wins over the typed one, for hosting and for both kinds of join.
func test_launch_name_wins_for_host_and_joins() -> void:
	var session := await _menu("Hal")
	session.settings.player_name = "Ada"
	await _press_host(session)
	assert_str(session.get_player(1).player_name).is_equal("Hal")
	assert_str(LanAdvert.info_for(session).name).is_equal("Hal's game")

	await _back_to_menu(session)
	var server := _new_session()
	assert_int(server.host(join_port, true)).is_equal(OK)
	_console_join(session)
	assert_str(await _joined_name(session, server)).is_equal("Hal")
	await _back_to_menu(session)
	_board_join(session)
	assert_str(await _joined_name(session, server)).is_equal("Hal")


func test_no_name_at_all_is_player() -> void:
	var session := await _menu("")
	await _press_host(session)
	assert_str(session.get_player(1).player_name).is_equal("Player")
	assert_str(LanAdvert.info_for(session).name).is_equal("Player's game")
