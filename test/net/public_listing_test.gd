extends SessionHarness

## Only this suite and server_repository_client_test give sessions a repository url: a FakeRepository
## on 127.0.0.1.

const COUNTING_MENU := "res://test/levels/counting_menu.tscn"
const LOBBY := "res://levels/lobby/lobby.tscn"
var repository_port := TestPorts.at(33231)
var test_port := TestPorts.at(33232)
var other_port := TestPorts.at(33233)
## Never ServerAdvertiser.DEFAULT_PORT.
var lan_port := TestPorts.at(33234)
var _protocol: int = GameConfig.load_default().protocol_version

var _fake: FakeRepository = null


func before_test() -> void:
	_fake = FakeRepository.new()
	assert_int(_fake.listen(repository_port)).is_equal(OK)
	add_child(_fake)


func after_test() -> void:
	await super()
	_fake.stop()
	_fake.free()


func _with_repository(session: Node, url: String) -> void:
	var config := (session.config as GameConfig).duplicate() as GameConfig
	config.repository_url = url
	session.config = config


func _public_session() -> Node:
	var session := _new_session()
	_with_repository(session, _fake.url())
	session.list_publicly = true
	return session


func _entry(id: StringName, path: String) -> LevelEntry:
	var entry := LevelEntry.new()
	entry.id = id
	entry.scene_path = path
	return entry


func _menu(url: String, lan: bool = false) -> Node:
	var session := _new_session()
	_with_repository(session, url)
	if lan:
		session.advertise_lan = true
		session.lan_port = lan_port
	var registry := LevelRegistry.new()
	registry.entries.append(_entry(&"lobby", LOBBY))
	registry.entries.append(_entry(&"menu", COUNTING_MENU))
	session.level_registry = registry
	session.menu_level = &"menu"
	session.local_player_name = "Hal"
	session.settings.player_name = "Hal"
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	_hold_rig_still(session)
	return session


func _board(session: Node) -> ServerBoard:
	return session.get_level().get_node("ServerBoardWall/ServerBoard") as ServerBoard


func _raw(server_name: String, ip: String = "203.0.113.5", port: int = 31000) -> Dictionary:
	return {"ip": ip, "name": server_name, "port": port, "protocol": _protocol, "players": 1, "max_players": 8}


func test_a_public_host_registers_updates_on_a_join_and_unregisters_on_leave() -> void:
	var server := _public_session()
	assert_int(server.host(test_port, true)).is_equal(OK)
	assert_bool(await _wait_seconds_for(func() -> bool: return _fake.requests.size() == 1, 3.0)).is_true()
	var post: Dictionary = _fake.requests[0]
	assert_str(post.method).is_equal("POST")
	assert_dict(post.body).is_equal({"name": server.config.game_name, "port": test_port,
			"protocol": server.config.protocol_version, "players": 0, "max_players": server.config.max_players})

	var client := _new_session()
	assert_int(client.join("127.0.0.1", test_port, "Ada")).is_equal(OK)
	assert_bool(await _wait_seconds_for(func() -> bool: return _fake.requests_with("PUT").size() == 1, 3.0)).is_true()
	var put: Dictionary = _fake.requests_with("PUT")[0]
	assert_str(put.path).is_equal("/servers/s1")
	assert_int(put.body.players).is_equal(1)
	assert_bool(JSON.stringify(_fake.requests).contains("Ada")).is_false()

	server.leave()
	assert_bool(await _wait_seconds_for(func() -> bool: return _fake.requests_with("DELETE").size() == 1, 3.0)).is_true()
	assert_str(_fake.requests_with("DELETE")[0].path).is_equal("/servers/s1")
	assert_int(_fake.requests_with("POST").size()).is_equal(1)


func test_quiet_sessions_make_no_request() -> void:
	var offline := _public_session()
	assert_int(offline.start_offline(&"lobby")).is_equal(OK)

	var unlisted := _new_session()
	_with_repository(unlisted, _fake.url())
	assert_bool(unlisted.list_publicly).is_false()
	assert_int(unlisted.host(test_port, true)).is_equal(OK)

	var blank := _new_session()
	blank.list_publicly = true
	assert_str(blank.config.repository_url).is_empty()
	assert_int(blank.host(other_port, true)).is_equal(OK)

	var client := _public_session()
	assert_int(client.join("127.0.0.1", test_port, "Ada")).is_equal(OK)
	assert_bool(await _wait_seconds_for(func() -> bool: return unlisted.get_player(_id(client)) != null, 3.0)).is_true()
	await _seconds(0.5)
	assert_int(_fake.connections).is_equal(0)


func test_a_game_too_large_to_list_is_not_listed() -> void:
	var server := _public_session()
	var config := server.config.duplicate() as GameConfig
	config.max_players = ServerInfo.MAX_ADVERTISED_PLAYERS + 1
	server.config = config
	var log := TestErrorLog.start()
	assert_int(server.host(test_port, true)).is_equal(OK)
	log.stop()
	assert_int(log.warnings().size()).is_equal(1)
	assert_str(log.warnings()[0]).contains("max_players")
	await _seconds(0.3)
	assert_int(_fake.connections).is_equal(0)


func test_hosting_from_the_menu_with_the_public_button_on_lists_the_game() -> void:
	var session: Node = await _menu(_fake.url())
	var level: Level = session.get_level()
	var button := level.get_node("PublicButton") as PushButton
	assert_str(button.text).is_equal("List publicly")
	assert_bool(button.lit).is_false()
	button.pressed.emit(1)
	assert_bool(session.list_publicly).is_true()
	assert_bool(button.lit).is_true()
	button.pressed.emit(1)
	assert_bool(session.list_publicly).is_false()
	assert_bool(button.lit).is_false()
	button.pressed.emit(1)
	assert_int(session.switch_to_host(test_port)).is_equal(OK)
	assert_bool(await _wait_seconds_for(func() -> bool: return _fake.requests_with("POST").size() == 1, 3.0)).is_true()
	assert_str(_fake.requests_with("POST")[0].body.name).is_equal("Hal's game")


func test_the_board_shows_valid_public_games_only() -> void:
	var long_name := "x".repeat(10000)
	var wrong_types := _raw("Typed")
	wrong_types.port = "31000"
	_fake.servers = [
		_raw("Far game"),
		wrong_types,
		_raw("Portless", "203.0.113.6", 0),
		_raw(long_name, "203.0.113.7"),
		_raw("No address", ""),
		_raw("Named host", "repo.example.com"),
		_raw("Local name", "localhost"),
		_raw("Address with port", "203.0.113.8:31000"),
		_raw("Loopback", "127.0.0.1"),
		_raw("Loopback v6", "::1"),
		_raw("Unspecified", "0.0.0.0"),
		_raw("Unspecified v6", "::"),
		_raw("Broadcast", "255.255.255.255"),
		{"name": "No ip", "port": 31000, "protocol": _protocol, "players": 1, "max_players": 8},
		5,
	]
	var session: Node = await _menu(_fake.url())
	var board := _board(session)
	assert_bool(await _wait_seconds_for(func() -> bool: return board.shown_names().size() == 2, 3.0)).is_true()
	await _seconds(0.2)
	var names := board.shown_names()
	assert_int(names.size()).is_equal(2)
	assert_bool(names.has("Far game")).is_true()
	assert_bool(names.has("x".repeat(ServerInfo.MAX_NAME))).is_true()
	assert_bool(board.row_button(names.find("Far game")).enabled).is_true()
	assert_str(board.row_detail(names.find("Far game"))).is_equal("Public  1/8")
	assert_str(_fake.requests[0].method).is_equal("GET")


func test_the_board_fetches_again_after_the_refresh_interval() -> void:
	var session: Node = await _menu(_fake.url())
	var board := _board(session)
	assert_bool(await _wait_seconds_for(func() -> bool: return _fake.requests.size() == 1, 3.0)).is_true()
	board.public_refresh_seconds = 0.3
	assert_bool(await _wait_seconds_for(func() -> bool: return _fake.requests.size() >= 2, 3.0)).is_true()
	session.menu_level = &""
	session.leave()
	await _settle()
	var count := _fake.requests.size()
	await _seconds(0.8)
	assert_int(_fake.requests.size()).is_equal(count)


## Counts the failed fetches of `board`'s repository client.
func _count_failures(board: ServerBoard) -> Array[int]:
	var failures: Array[int] = [0]
	var client := board.get_node("RepositoryClient") as ServerRepositoryClient
	client.failed.connect(func(_message: String) -> void: failures[0] += 1)
	return failures


func test_the_board_keeps_lan_games_when_the_repository_fails() -> void:
	_fake.mode = FakeRepository.Mode.ERROR_500
	var session: Node = await _menu(_fake.url(), true)
	var board := _board(session)
	var failures := _count_failures(board)
	var browser := board.get_node("LanBrowser") as LanBrowser
	browser.feed({"name": "Near game", "port": 31000, "protocol": _protocol, "players": 0, "max_players": 8}, "192.168.1.9")
	board.public_refresh_seconds = 0.3
	assert_bool(await _wait_seconds_for(func() -> bool: return failures[0] >= 2, 3.0)).is_true()
	await _settle()
	assert_array(board.shown_names()).contains_exactly(["Near game"])
	assert_str(board.row_detail(0)).is_equal("LAN  0/8")


func test_public_rows_last_through_one_failed_fetch_only() -> void:
	_fake.servers = [_raw("Far game")]
	var session: Node = await _menu(_fake.url())
	var board := _board(session)
	var failures := _count_failures(board)
	assert_bool(await _wait_seconds_for(func() -> bool: return board.shown_names().size() == 1, 3.0)).is_true()
	_fake.mode = FakeRepository.Mode.ERROR_500
	board.public_refresh_seconds = 0.3
	assert_bool(await _wait_seconds_for(func() -> bool: return failures[0] == 1, 3.0)).is_true()
	await await_idle_frame()
	assert_array(board.shown_names()).contains_exactly(["Far game"])
	assert_bool(await _wait_seconds_for(func() -> bool: return failures[0] == 2, 3.0)).is_true()
	await await_idle_frame()
	assert_array(board.shown_names()).is_empty()


func test_a_lan_game_and_a_public_one_are_marked_and_lan_comes_first() -> void:
	_fake.servers = [_raw("A public game")]
	var session: Node = await _menu(_fake.url(), true)
	var board := _board(session)
	var browser := board.get_node("LanBrowser") as LanBrowser
	browser.feed({"name": "Z near game", "port": 31000, "protocol": _protocol, "players": 0, "max_players": 8}, "192.168.1.9")
	assert_bool(await _wait_seconds_for(func() -> bool: return board.shown_names().size() == 2, 3.0)).is_true()
	assert_array(board.shown_names()).is_equal(["Z near game", "A public game"] as Array[String])
	assert_str(board.row_detail(0)).is_equal("LAN  0/8")
	assert_str(board.row_detail(1)).is_equal("Public  1/8")


func test_a_blank_url_means_no_public_list_in_the_menu() -> void:
	var session: Node = await _menu("")
	var level: Level = session.get_level()
	assert_object(level.get_node_or_null("PublicButton")).is_null()
	assert_object(level.get_node_or_null("PublicStand")).is_null()
	assert_object(_board(session).get_node_or_null("RepositoryClient")).is_null()
	await _seconds(0.5)
	assert_int(_fake.connections).is_equal(0)


func test_harness_sessions_have_no_public_listing() -> void:
	var session := _new_session()
	assert_bool(session.list_publicly).is_false()
	assert_str(session.config.repository_url).is_empty()
