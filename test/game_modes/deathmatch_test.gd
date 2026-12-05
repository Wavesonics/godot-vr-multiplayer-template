extends SessionHarness

const RESPAWN_DELAY := 0.2

var _registry: LevelRegistry = null
var _ada: Node = null
var _bob: Node = null
var _ada_id: int = 0
var _bob_id: int = 0
var _all: Array[Node] = []
var _ended: Dictionary[Node, Array] = {}


func _new_session() -> Node:
	var session := super()
	session.level_registry = _registry
	return session


func before_test() -> void:
	_registry = LevelRegistry.new()
	for pair: Array in [[&"lobby", "res://levels/lobby/lobby.tscn"],
			[&"dm", "res://test/game_modes/deathmatch_level.tscn"],
			[&"dm_timed", "res://test/game_modes/deathmatch_timed_level.tscn"],
			[&"dm_untimed", "res://test/game_modes/deathmatch_untimed_level.tscn"],
			[&"counting", "res://test/game_modes/counting_level.tscn"]]:
		var entry := LevelEntry.new()
		entry.id = pair[0]
		entry.scene_path = pair[1]
		_registry.entries.append(entry)
	_ended.clear()


func _begin(port: int, level: StringName = &"dm") -> void:
	var clients := await _start(port, ["Ada", "Bob"] as Array[String], level)
	var server := _server()
	server.config = server.config.duplicate()
	server.config.respawn_delay = RESPAWN_DELAY
	_ada = clients[0]
	_bob = clients[1]
	_ada_id = _id(_ada)
	_bob_id = _id(_bob)
	_all = [server, _ada, _bob]
	for session: Node in _all:
		_count_ended(session)
	if _mode(server) != null:
		_mode(server).round_ended.connect(func(_w: int, _t: String) -> void: _retire_all())


func _mode(session: Node) -> GameMode:
	var level: Level = session.get_level()
	return level.game_mode() if level != null else null


## Counts round_ended on whatever game mode `session` loads, now or later.
func _count_ended(session: Node) -> void:
	_ended[session] = []
	var hook := func() -> void:
		var mode := _mode(session)
		if mode != null and not mode.has_meta(&"counted"):
			mode.set_meta(&"counted", true)
			mode.round_ended.connect(_on_ended.bind(session))
	session.level_changed.connect(hook.unbind(1))
	hook.call()


func _on_ended(winner: int, text: String, session: Node) -> void:
	_ended[session].append([winner, text])


func _retire_all() -> void:
	var bodies: Array[Player] = []
	for session: Node in _sessions:
		for child: Node in session.get_node("Bodies").get_children():
			if child is Player:
				bodies.append(child)
	_retire_rigs(get_tree(), bodies)


func _kill(victim: int, killer: int) -> void:
	assert_bool(_server().lives.damage(victim, 100, killer)).is_true()


## Waits for `victim` to respawn and its spawn protection to pass, then kills it again.
func _kill_again(victim: int, killer: int) -> void:
	await _wait_seconds_for(func() -> bool: return _server().get_player(victim).alive, 5.0)
	await _seconds(Lives.SPAWN_PROTECTION + 0.1)
	_kill(victim, killer)


func _ended_everywhere(sessions: Array[Node]) -> bool:
	return sessions.all(func(s: Node) -> bool:
		return _mode(s) != null and _mode(s).state == GameMode.State.ENDED)


func _in_lobby(session: Node) -> bool:
	return session.current_level_id() == &"lobby" and session.get_level() != null and _mode(session) == null


func _all_in_lobby(sessions: Array[Node]) -> bool:
	return sessions.all(_in_lobby)


func test_kill_limit_ends_the_round_for_everyone() -> void:
	await _begin(TestPorts.at(32600))
	_kill(_bob_id, _ada_id)
	await _settle()
	for session: Node in _all:
		assert_int(_mode(session).state).is_equal(GameMode.State.PLAYING)
	await _kill_again(_bob_id, _ada_id)
	await _wait_seconds_for(_ended_everywhere.bind(_all), 5.0)
	await _settle(5)
	for session: Node in _all:
		var mode := _mode(session)
		assert_int(mode.state).is_equal(GameMode.State.ENDED)
		assert_int(mode.winner_peer).is_equal(_ada_id)
		assert_str(mode.result_text).is_equal("Ada wins")
		assert_array(_ended[session]).is_equal([[_ada_id, "Ada wins"]])


func test_round_returns_to_the_lobby() -> void:
	await _begin(TestPorts.at(32601))
	_kill(_bob_id, _ada_id)
	await _kill_again(_bob_id, _ada_id)
	assert_int(_mode(_server()).state).is_equal(GameMode.State.ENDED)
	# result_seconds is 0.5 in this level.
	await _wait_seconds_for(_all_in_lobby.bind(_all), 1.5)
	assert_bool(_all_in_lobby(_all)).is_true()
	await _settle()
	for session: Node in _all:
		assert_bool(_in_lobby(session)).is_true()
		for id: int in [_ada_id, _bob_id]:
			var info: PlayerInfo = session.get_player(id)
			assert_bool(info.alive).is_true()
			assert_int(info.kills).is_equal(0)
			assert_int(info.deaths).is_equal(0)


func test_unknown_return_level_falls_back_to_the_lobby() -> void:
	await _begin(TestPorts.at(32610))
	_mode(_server()).return_level = &"nope"
	var log := TestErrorLog.start()
	_kill(_bob_id, _ada_id)
	await _kill_again(_bob_id, _ada_id)
	await _wait_seconds_for(_all_in_lobby.bind(_all), 5.0)
	await _settle()
	log.stop()
	assert_bool(_all_in_lobby(_all)).is_true()
	assert_array(log.errors_but_stale_sync()).is_empty()
	assert_int(log.warnings().size()).is_equal(1)
	assert_str(log.warnings()[0]).contains("nope")


func test_no_damage_after_the_round_ends() -> void:
	await _begin(TestPorts.at(32602))
	_kill(_bob_id, _ada_id)
	await _kill_again(_bob_id, _ada_id)
	assert_int(_mode(_server()).state).is_equal(GameMode.State.ENDED)
	assert_bool(_server().get_level().damage_enabled).is_false()
	assert_bool(_server().lives.damage(_ada_id, 10, _bob_id)).is_false()
	assert_int(_server().get_player(_ada_id).health).is_equal(100)


func test_time_limit_picks_the_leader() -> void:
	await _begin(TestPorts.at(32603), &"dm_timed")
	_kill(_bob_id, _ada_id)
	await _wait_seconds_for(_ended_everywhere.bind(_all), 5.0)
	await _settle(5)
	for session: Node in _all:
		assert_int(_mode(session).winner_peer).is_equal(_ada_id)
		assert_str(_mode(session).result_text).is_equal("Ada wins")


func test_time_limit_without_kills_is_a_draw() -> void:
	await _begin(TestPorts.at(32604), &"dm_timed")
	await _wait_seconds_for(_ended_everywhere.bind(_all), 5.0)
	await _settle(5)
	for session: Node in _all:
		assert_int(_mode(session).winner_peer).is_equal(0)
		assert_str(_mode(session).result_text).is_equal("Draw")
		assert_array(_ended[session]).is_equal([[0, "Draw"]])


## A peer whose first sight of the round is already ENDED still gets round_ended once, and its
## scoreboard shows the result.
func test_late_joiner_mid_round_and_after_the_end() -> void:
	await _begin(TestPorts.at(32605))
	_mode(_server()).result_seconds = 3.0
	_kill(_bob_id, _ada_id)
	await _settle()

	var cy := _new_session()
	_count_ended(cy)
	assert_int(cy.join("127.0.0.1", TestPorts.at(32605), "Cy")).is_equal(OK)
	await _wait_seconds_for(func() -> bool: return _mode(cy) != null and cy.get_body(_id(cy)) != null, 5.0)
	await _settle()
	assert_int(_mode(cy).state).is_equal(GameMode.State.PLAYING)
	assert_int(cy.get_player(_ada_id).kills).is_equal(1)
	assert_int(absi(_mode(cy).seconds_left - _mode(_server()).seconds_left)).is_less_equal(2)

	await _kill_again(_bob_id, _ada_id)
	assert_int(_mode(_server()).state).is_equal(GameMode.State.ENDED)
	var dee := _new_session()
	_count_ended(dee)
	assert_int(dee.join("127.0.0.1", TestPorts.at(32605), "Dee")).is_equal(OK)
	await _wait_seconds_for(func() -> bool: return _mode(dee) != null and dee.get_body(_id(dee)) != null, 5.0)
	await _wait_seconds_for(func() -> bool: return _mode(dee).state == GameMode.State.ENDED, 5.0)
	await _settle(5)
	assert_int(_mode(dee).state).is_equal(GameMode.State.ENDED)
	assert_str(_mode(dee).result_text).is_equal("Ada wins")
	assert_array(_ended[dee]).is_equal([[_ada_id, "Ada wins"]])
	var board := dee.get_level().get_node("Scoreboard") as Scoreboard
	board.refresh()
	assert_str(board.shown_text()).contains("Ada wins").contains("You lose")

	var everyone: Array[Node] = [_server(), _ada, _bob, cy, dee]
	await _wait_seconds_for(_all_in_lobby.bind(everyone), 5.0)
	assert_bool(_all_in_lobby(everyone)).is_true()
	for session: Node in everyone:
		assert_array(_ended[session]).is_equal([[_ada_id, "Ada wins"]])


func test_player_dead_when_the_round_ends_is_alive_in_the_lobby() -> void:
	await _begin(TestPorts.at(32606))
	_kill(_bob_id, _ada_id)
	await _wait_seconds_for(func() -> bool: return _server().get_player(_bob_id).alive, 5.0)
	_server().config.respawn_delay = 5.0
	await _kill_again(_bob_id, _ada_id)
	await _settle()
	for session: Node in _all:
		assert_bool(session.get_player(_bob_id).alive).is_false()
	await _wait_seconds_for(_all_in_lobby.bind(_all), 5.0)
	await _settle()
	for session: Node in _all:
		assert_bool(session.get_player(_bob_id).alive).is_true()
		assert_int(session.get_player(_bob_id).health).is_equal(100)


func test_winner_leaving_before_the_return() -> void:
	await _begin(TestPorts.at(32607))
	_mode(_server()).result_seconds = 1.0
	_kill(_bob_id, _ada_id)
	await _kill_again(_bob_id, _ada_id)
	var log := TestErrorLog.start()
	_forget_rig_of(_ada)
	_ada.leave()
	var rest: Array[Node] = [_server(), _bob]
	await _wait_seconds_for(_all_in_lobby.bind(rest), 5.0)
	await _settle()
	log.stop()
	assert_bool(_all_in_lobby(rest)).is_true()
	assert_array(_server().get_players().map(func(i: PlayerInfo) -> int: return i.peer_id)).is_equal([_bob_id])
	assert_array(log.errors_but_stale_sync()).is_empty()


func test_end_round_twice_and_from_a_client() -> void:
	await _begin(TestPorts.at(32608))
	_mode(_ada).end_round(_ada_id, "Ada wins")
	await _settle()
	for session: Node in _all:
		assert_int(_mode(session).state).is_equal(GameMode.State.PLAYING)
		assert_str(_mode(session).result_text).is_equal("")
		assert_array(_ended[session]).is_empty()
	assert_bool(_server().get_level().damage_enabled).is_true()

	_mode(_server()).end_round(_bob_id, "Bob wins")
	_mode(_server()).end_round(_ada_id, "Ada wins")
	await _wait_seconds_for(_ended_everywhere.bind(_all), 5.0)
	await _settle(5)
	for session: Node in _all:
		assert_int(_mode(session).winner_peer).is_equal(_bob_id)
		assert_str(_mode(session).result_text).is_equal("Bob wins")
		assert_array(_ended[session]).is_equal([[_bob_id, "Bob wins"]])


func test_hooks_run_on_the_server_only() -> void:
	await _begin(TestPorts.at(32609), &"lobby")
	_retire_all()
	assert_bool(_server().change_level(&"counting")).is_true()
	await _wait_seconds_for(func() -> bool: return _all.all(func(s: Node) -> bool:
		return _mode(s) != null and s.get_body(_ada_id) != null and s.get_body(_bob_id) != null), 5.0)
	await _settle()
	var cy := _new_session()
	assert_int(cy.join("127.0.0.1", TestPorts.at(32609), "Cy")).is_equal(OK)
	await _wait_seconds_for(func() -> bool: return _mode(cy) != null and cy.get_body(_id(cy)) != null, 5.0)
	await _settle()
	_kill(_bob_id, _ada_id)
	await _settle()

	var server_mode := _mode(_server())
	assert_int(server_mode.round_started_calls).is_equal(1)
	assert_int(server_mode.player_joined_calls).is_equal(1)
	assert_int(server_mode.player_died_calls).is_equal(1)
	assert_int(server_mode.tick_calls).is_greater(0)
	for client: Node in [_ada, _bob, cy]:
		var mode := _mode(client)
		assert_int(mode.round_started_calls).is_equal(0)
		assert_int(mode.player_joined_calls).is_equal(0)
		assert_int(mode.player_died_calls).is_equal(0)
		assert_int(mode.tick_calls).is_equal(0)


func _board_lines(session: Node) -> PackedStringArray:
	var board := session.get_level().get_node("Scoreboard") as Scoreboard
	board.refresh()
	return board.shown_text().split("\n")


func test_scoreboard_shows_the_clock() -> void:
	await _begin(TestPorts.at(32611))
	await _wait_seconds_for(func() -> bool: return _all.all(func(s: Node) -> bool: return _mode(s).has_clock()), 5.0)
	for session: Node in _all:
		assert_str(_board_lines(session)[0]).is_equal(Scoreboard.clock(_mode(session).seconds_left))
		assert_str(_board_lines(session)[0]).contains(":")


## round_seconds of 0 means no time limit: the round goes on, the kill limit still ends it, and the
## scoreboard shows no clock.
func test_round_without_a_time_limit() -> void:
	await _begin(TestPorts.at(32612), &"dm_untimed")
	await _seconds(1.5)
	for session: Node in _all:
		assert_int(_mode(session).state).is_equal(GameMode.State.PLAYING)
		assert_int(_mode(session).seconds_left).is_equal(GameMode.NO_CLOCK)
		assert_bool(_mode(session).has_clock()).is_false()
		assert_str(_board_lines(session)[0]).starts_with("Ada")
		assert_str(_board_lines(session)[0]).not_contains("0:00")
	_kill(_bob_id, _ada_id)
	await _kill_again(_bob_id, _ada_id)
	await _wait_seconds_for(_ended_everywhere.bind(_all), 5.0)
	assert_bool(_ended_everywhere(_all)).is_true()


func test_late_joiner_sees_a_dead_player_hidden() -> void:
	await _begin(TestPorts.at(32613))
	_server().config.respawn_delay = 5.0
	_kill(_bob_id, _ada_id)
	await _settle()
	var cy := _new_session()
	assert_int(cy.join("127.0.0.1", TestPorts.at(32613), "Cy")).is_equal(OK)
	await _wait_seconds_for(func() -> bool: return cy.get_body(_id(cy)) != null and cy.get_body(_bob_id) != null, 5.0)
	var hidden := func() -> bool: return not cy.get_body(_bob_id).get_node("Avatar").visible
	await _wait_seconds_for(hidden, 2.0)
	var bob: Player = cy.get_body(_bob_id)
	assert_bool(cy.get_player(_bob_id).alive).is_false()
	assert_bool(bob.get_node("Avatar").visible).is_false()
	for hurtbox: Hurtbox in bob.find_children("*", "Hurtbox", true, false):
		assert_bool(hurtbox.monitorable).is_false()
		assert_int(hurtbox.collision_layer).is_equal(0)
	assert_bool(cy.get_body(_ada_id).get_node("Avatar").visible).is_true()
