extends SessionHarness

## The menu room, with its quit counted instead of made (see counting_menu.gd).
const COUNTING_MENU := "res://test/levels/counting_menu.tscn"
const LOBBY := "res://levels/lobby/lobby.tscn"
var server_port := TestPorts.at(33170)
var dead_port := TestPorts.at(33171)
## Never ServerAdvertiser.DEFAULT_PORT.
var lan_port := TestPorts.at(33172)
const HAND := 1


func _entry(id: StringName, path: String) -> LevelEntry:
	var entry := LevelEntry.new()
	entry.id = id
	entry.scene_path = path
	return entry


## With `lan`, the session uses the LAN on lan_port, so the board runs a browser there.
func _menu(lan: bool = false) -> Node:
	var session := _new_session()
	if lan:
		session.advertise_lan = true
		session.lan_port = lan_port
	var registry := LevelRegistry.new()
	registry.entries.append(_entry(&"lobby", LOBBY))
	registry.entries.append(_entry(&"menu", COUNTING_MENU))
	session.level_registry = registry
	session.menu_level = &"menu"
	session.settings.player_name = "Ada"
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	_hold_rig_still(session)
	return session


func _board(session: Node) -> ServerBoard:
	return session.get_level().get_node("ServerBoardWall/ServerBoard") as ServerBoard


func _info(server_name: String, port: int = server_port, players: int = 0, max_players: int = 8,
		protocol: int = -1) -> ServerInfo:
	var info := ServerInfo.new()
	info.name = server_name
	info.ip = "127.0.0.1"
	info.port = port
	info.protocol = protocol if protocol >= 0 else _own_protocol()
	info.players = players
	info.max_players = max_players
	return info


func _browser(port: int = lan_port) -> LanBrowser:
	var browser := LanBrowser.new()
	browser.listen_port = port
	add_child(browser)
	return auto_free(browser)


func _raw(server_name: String = "Hal's game", port: int = server_port) -> Dictionary:
	return {"name": server_name, "port": port, "protocol": _own_protocol(), "players": 1, "max_players": 8}


func _own_protocol() -> int:
	return GameConfig.load_default().protocol_version


## Puts the right fingertip at `tip`, the hand pointing at the board.
func _tip_at(session: Node, tip: Vector3) -> void:
	var at := tip - TouchRules.TIP_OFFSET
	var body := _own_body(session)
	TestHands.aim(body, HAND, at, at + Vector3.FORWARD)
	TestHands.place_head(body, at + TestHands.HEAD_ABOVE_HAND)


## Joins the board asks for, by key.
func _joins(board: ServerBoard) -> Array[String]:
	var joins: Array[String] = []
	board.join_pressed.connect(func(info: ServerInfo) -> void: joins.append(info.key()))
	return joins


func _row_spot(board: ServerBoard) -> Vector3:
	return board.row_button(0).touchable().global_position


func test_empty_board_says_it_is_looking() -> void:
	var session := await _menu(true)
	var board := _board(session)
	assert_object(board).is_not_null()
	assert_str(board.status_text()).is_equal(ServerBoard.LOOKING_TEXT)
	assert_array(board.shown_names()).is_empty()
	assert_bool(board.page_down_button().visible).is_false()
	assert_bool(board.page_up_button().visible).is_false()


## A Quest on a network that filters broadcasts hears nothing, so after a while the board says so.
func test_empty_board_points_to_join_by_address_after_a_while() -> void:
	assert_float(ServerBoard.NOTHING_FOUND_SECONDS).is_equal(5.0)
	var session := await _menu(true)
	var board := _board(session)
	board.nothing_found_seconds = 0.5
	assert_str(board.status_text()).is_equal(ServerBoard.LOOKING_TEXT)
	var hint := func() -> bool: return board.status_text() == ServerBoard.NOTHING_FOUND_TEXT
	assert_bool(await _wait_seconds_for(hint, 2.0)).is_true()
	assert_str(ServerBoard.NOTHING_FOUND_TEXT).is_equal("No LAN games found. Join by address.")
	board.show_rows([_info("Hal's game")] as Array[ServerInfo])
	assert_array(board.shown_names()).is_equal(["Hal's game"])
	assert_str(board.status_text()).is_equal("1 game found. Touch a green button to join.")
	# Once the last game goes, the board looks again for the whole wait before it gives the hint.
	await _seconds(0.6)
	board.show_rows([] as Array[ServerInfo])
	var emptied_at := Clock.now()
	assert_str(board.status_text()).is_equal(ServerBoard.LOOKING_TEXT)
	assert_bool(await _wait_seconds_for(hint, 2.0)).is_true()
	assert_float(Clock.now() - emptied_at).is_greater_equal(board.nothing_found_seconds)


func test_only_joinable_rows_can_be_touched() -> void:
	var session := await _menu()
	var board := _board(session)
	board.show_rows([_info("Open"), _info("Packed", server_port, 8, 8), _info("Future", server_port, 0, 8, _own_protocol() + 1)] as Array[ServerInfo])
	assert_array(board.shown_names()).is_equal(["Open", "Packed", "Future"])
	assert_bool(board.row_button(0).enabled).is_true()
	assert_bool(board.row_button(1).enabled).is_false()
	assert_bool(board.row_button(2).enabled).is_false()
	assert_str(board.row_detail(0)).is_equal("LAN  0/8")
	assert_str(board.row_detail(1)).is_equal("LAN  8/8  Full")
	assert_str(board.row_detail(2)).is_equal("LAN  0/8  Other version")
	assert_str(board.status_text()).is_not_equal(ServerBoard.LOOKING_TEXT)


func test_touching_a_row_joins_that_game() -> void:
	var session := await _menu()
	var server := _new_session()
	assert_int(server.host(server_port, true)).is_equal(OK)
	var board := _board(session)
	board.show_rows([_info("Hal's game")] as Array[ServerInfo])
	board.row_button(0).touchable().request_touch(HAND)
	assert_str(session.connecting_address()).is_equal("127.0.0.1")
	assert_array(session.settings.recent_addresses).is_equal(["127.0.0.1:%d" % server_port])
	var in_lobby := func() -> bool:
		return (session.is_active() and not session.is_offline() and session.current_level_id() == &"lobby"
				and server.get_player(_id(session)) != null)
	assert_bool(await _wait_seconds_for(in_lobby, 10.0)).is_true()
	assert_str(server.get_player(_id(session)).player_name).is_equal("Ada")


func test_touching_a_gone_game_shows_why_in_the_menu() -> void:
	var session := await _menu()
	var level: Level = session.get_level()
	_board(session).show_rows([_info("Gone", dead_port)] as Array[ServerInfo])
	_board(session).row_button(0).touchable().request_touch(HAND)
	var notice := func() -> String: return (session.get_level().get_node("Notice/Label") as Label3D).text
	var failed := func() -> bool: return notice.call() == GameSession.REASON_CONNECT_FAILED
	assert_bool(await _wait_seconds_for(failed, 10.0)).is_true()
	assert_bool(session.is_offline()).is_true()
	assert_object(session.get_level()).is_same(level)


func test_fourteen_rows_page_by_six() -> void:
	var session := await _menu()
	var board := _board(session)
	var rows: Array[ServerInfo] = []
	var names: Array[String] = []
	for i: int in 14:
		rows.append(_info("Game %02d" % i, 40000 + i))
		names.append("Game %02d" % i)
	board.show_rows(rows)
	var down := board.page_down_button()
	var up := board.page_up_button()
	assert_bool(down.visible and up.visible).is_true()
	assert_array(board.shown_names()).is_equal(names.slice(0, 6))
	assert_bool(up.enabled).is_false()
	assert_bool(down.enabled).is_true()
	# Page turns are deferred to the end of the frame.
	down.touchable().request_touch(HAND)
	await await_idle_frame()
	assert_array(board.shown_names()).is_equal(names.slice(6, 12))
	assert_bool(up.enabled).is_true()
	await _seconds(down.touchable().cooldown + 0.05)
	down.touchable().request_touch(HAND)
	await await_idle_frame()
	assert_array(board.shown_names()).is_equal(names.slice(12, 14))
	assert_bool(down.enabled).is_false()
	await _seconds(down.touchable().cooldown + 0.05)
	down.touchable().request_touch(HAND)
	await await_idle_frame()
	assert_array(board.shown_names()).is_equal(names.slice(12, 14))
	up.touchable().request_touch(HAND)
	await await_idle_frame()
	assert_array(board.shown_names()).is_equal(names.slice(6, 12))
	assert_str(up.text).is_equal("Up")
	assert_str(down.text).is_equal("Down")
	# A smaller list keeps the page in range.
	board.show_rows(rows.slice(0, 3))
	assert_array(board.shown_names()).is_equal(names.slice(0, 3))
	assert_bool(down.visible or up.visible).is_false()


func test_browser_drops_garbage_quietly() -> void:
	var browser := _browser()
	var log := TestErrorLog.start()
	var hostile := _raw()
	hostile["name"] = 12
	var garbage: Array = ["a string", [1, 2, 3], null, 5, hostile, {"name": "x", "port": -1},
			{"name": "y".repeat(100000), "port": 1e300, "protocol": "1", "players": NAN, "max_players": INF}]
	for raw: Variant in garbage:
		browser.feed(raw, "10.0.0.1")
	browser.feed(_raw(), "not an ip!")
	log.stop()
	assert_array(browser.servers()).is_empty()
	assert_array(Array(log.errors())).is_empty()


func test_fed_server_is_forgotten_after_three_quiet_seconds() -> void:
	var browser := _browser()
	var changes: Array[int] = [0]
	browser.changed.connect(func() -> void: changes[0] += 1)
	browser.feed(_raw(), "10.0.0.1")
	assert_int(browser.servers().size()).is_equal(1)
	assert_str(browser.servers()[0].key()).is_equal("10.0.0.1:%d" % server_port)
	await await_idle_frame()
	assert_int(changes[0]).is_equal(1)
	browser.feed(_raw(), "10.0.0.1")
	await await_idle_frame()
	assert_int(changes[0]).is_equal(1)
	# Changes within a frame are told once.
	var fuller := _raw()
	for players: int in [2, 3, 2]:
		fuller["players"] = players
		browser.feed(fuller, "10.0.0.1")
	await await_idle_frame()
	assert_int(changes[0]).is_equal(2)
	assert_int(browser.servers()[0].players).is_equal(2)
	await _seconds(LanBrowser.FORGET_SECONDS - 1.0)
	assert_int(browser.servers().size()).is_equal(1)
	await _seconds(1.5)
	assert_array(browser.servers()).is_empty()
	assert_int(changes[0]).is_equal(3)


func test_browser_lists_only_valid_announcements_from_the_network() -> void:
	var browser := _browser()
	var sender := PacketPeerUDP.new()
	sender.set_dest_address("127.0.0.1", lan_port)
	var log := TestErrorLog.start()
	var garbage := PackedByteArray()
	garbage.resize(5000)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i: int in garbage.size():
		garbage[i] = rng.randi() % 256
	var hostile := {"name": 12, "port": 1e300, "protocol": "1", "players": NAN, "max_players": INF,
			"ip": "6.6.6.6", "extra": "z".repeat(1000)}
	for packet: PackedByteArray in [var_to_bytes("a string"), var_to_bytes([1, 2, 3]), var_to_bytes(31000), garbage,
			var_to_bytes(hostile), PackedByteArray([1, 2, 3])]:
		sender.put_packet(packet)
	await _seconds(0.5)
	assert_array(browser.servers()).is_empty()
	sender.put_packet(var_to_bytes(_raw("Over the wire")))
	assert_bool(await _wait_seconds_for(func() -> bool: return browser.servers().size() == 1, 2.0)).is_true()
	var fuller := _raw("Over the wire")
	fuller["players"] = 3
	sender.put_packet(var_to_bytes(fuller))
	assert_bool(await _wait_seconds_for(func() -> bool: return browser.servers()[0].players == 3, 2.0)).is_true()
	log.stop()
	sender.close()
	assert_int(browser.servers().size()).is_equal(1)
	assert_str(browser.servers()[0].name).is_equal("Over the wire")
	assert_str(browser.servers()[0].ip).is_equal("127.0.0.1")
	assert_array(Array(log.errors())).is_empty()
	# The listener removes a game some time after the cleanup threshold, checked once a second.
	var gone := func() -> bool: return browser.servers().is_empty()
	assert_bool(await _wait_seconds_for(gone, LanBrowser.FORGET_SECONDS + 2.0)).is_true()


func test_a_second_browser_on_the_port_warns_once_and_stays_empty() -> void:
	_browser()
	var log := TestErrorLog.start()
	var second := _browser()
	await _settle(5)
	log.stop()
	assert_array(second.servers()).is_empty()
	assert_array(Array(log.errors())).is_empty()
	assert_int(log.warnings().size()).is_equal(1)
	assert_array(Array(log.messages()).filter(func(line: String) -> bool: return line.contains("Error listening"))).is_empty()


## A browser that could not take the port keeps trying, warning only once, and listens once the
## first one is gone; its board then says it is looking.
func test_a_second_browser_listens_once_the_first_is_gone() -> void:
	var first := LanBrowser.new()
	first.listen_port = lan_port
	add_child(first)
	var log := TestErrorLog.start()
	var session := await _menu(true)
	var board := _board(session)
	assert_str(board.status_text()).is_equal(ServerBoard.PORT_IN_USE_TEXT)
	await _seconds(LanBrowser.RETRY_SECONDS * 2.0 + 0.5)
	log.stop()
	assert_int(log.warnings().size()).is_equal(1)
	# The listener addon prints a line for every port it fails to take; it is never asked to.
	assert_array(Array(log.messages()).filter(func(line: String) -> bool: return line.contains("Error listening"))).is_empty()
	assert_str(board.status_text()).is_equal(ServerBoard.PORT_IN_USE_TEXT)

	first.free()
	var looking := func() -> bool: return board.status_text() == ServerBoard.LOOKING_TEXT
	assert_bool(await _wait_seconds_for(looking, LanBrowser.RETRY_SECONDS + 1.0)).is_true()


func test_board_says_when_it_is_not_looking() -> void:
	var session := await _menu()
	assert_str(_board(session).status_text()).is_equal(ServerBoard.LAN_OFF_TEXT)
	session.leave()
	await await_idle_frame()
	_browser()
	session.advertise_lan = true
	session.lan_port = lan_port
	session.leave()
	await await_idle_frame()
	assert_str(_board(session).status_text()).is_equal(ServerBoard.PORT_IN_USE_TEXT)


## A finger resting on a row whose plate is disabled does not join the game that later becomes
## joinable there. Leaving and touching again does.
func test_resting_finger_on_a_disabled_row_joins_nothing() -> void:
	var session := await _menu()
	var board := _board(session)
	TestHands.toucher(_own_body(session), HAND)
	var joins := _joins(board)
	board.show_rows([_info("Packed", dead_port, 8, 8)] as Array[ServerInfo])
	var spot := _row_spot(board)
	# Past HandToucher.SETTLE_SECONDS, so the hand's contact keeps asking.
	await _seconds(0.5)
	_tip_at(session, spot)
	await _seconds(0.5)
	board.show_rows([_info("Packed", dead_port, 7, 8)] as Array[ServerInfo])
	await _seconds(1.0)
	assert_array(joins).is_empty()

	_tip_at(session, spot + Vector3(0, 0, 0.25))
	await _seconds(0.3)
	_tip_at(session, spot)
	await _seconds(0.3)
	assert_array(joins).is_equal(["127.0.0.1:%d" % dead_port])


func test_resting_finger_on_an_empty_row_joins_nothing() -> void:
	var session := await _menu()
	var board := _board(session)
	TestHands.toucher(_own_body(session), HAND)
	var joins := _joins(board)
	board.show_rows([_info("Spot", dead_port, 8, 8)] as Array[ServerInfo])
	var spot := _row_spot(board)
	await _seconds(0.5)
	board.show_rows([] as Array[ServerInfo])
	_tip_at(session, spot)
	await _seconds(0.5)
	board.show_rows([_info("Arrives", dead_port)] as Array[ServerInfo])
	await _seconds(1.0)
	assert_array(joins).is_empty()


## A press lands only on the game shown when the finger went down, not on one sorted in under it.
func test_rows_reordering_under_a_finger_join_nothing_new() -> void:
	var session := await _menu()
	var board := _board(session)
	TestHands.toucher(_own_body(session), HAND)
	var joins := _joins(board)
	board.show_rows([_info("Mine", dead_port)] as Array[ServerInfo])
	var spot := _row_spot(board)
	# Past HandToucher.SETTLE_SECONDS, so the new button takes a touch.
	await _seconds(0.5)
	_tip_at(session, spot)
	assert_bool(await _wait_seconds_for(func() -> bool: return joins.size() == 1, 1.0)).is_true()
	board.show_rows([_info("Another", dead_port + 1), _info("Mine", dead_port)] as Array[ServerInfo])
	await _seconds(1.0)
	assert_array(joins).is_equal(["127.0.0.1:%d" % dead_port])
