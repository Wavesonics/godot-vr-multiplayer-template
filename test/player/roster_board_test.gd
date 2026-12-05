extends SessionHarness

## Each peer gets a board added to its copy of the test room, as a level would hold one.

const BOARD_SCENE := preload("res://player/roster_board.tscn")
## The right hand, 1 in Player.hand().
const HAND := 1

var _ada: Node = null
var _bob: Node = null


func _begin(port: int, names: Array[String] = ["Ada", "Bob"] as Array[String]) -> Array[Node]:
	var clients := await _start(port, names, &"test_room")
	_ada = clients[0]
	_bob = clients[1]
	return clients


func _board(session: Node) -> RosterBoard:
	var level: Level = session.get_level()
	var board := level.get_node_or_null("TestRosterBoard") as RosterBoard
	if board == null:
		board = BOARD_SCENE.instantiate()
		board.name = "TestRosterBoard"
		level.add_child(board)
	return board


func _names_everywhere(sessions: Array[Node]) -> Array:
	return sessions.map(func(s: Node) -> Array[String]: return _board(s).shown_names())


func _repeat(value: Variant, count: int) -> Array:
	var result: Array = []
	for i: int in count:
		result.append(value)
	return result


## One packet every 20 ms, as a microphone sends them.
func _send(session: Node, count: int) -> void:
	for i: int in count:
		session.voice.send_packet(PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8]))
		await _seconds(0.02)


func _heard(listener: Node, speaker: Node) -> int:
	return listener.voice.received.get(_id(speaker), 0)


func test_rows_follow_joins_and_leaves() -> void:
	await _begin(TestPorts.at(33410))
	var all: Array[Node] = [_server(), _ada, _bob]
	await _wait_seconds_for(func() -> bool: return _names_everywhere(all) == _repeat(["Ada", "Bob"], 3), 2.0)
	assert_array(_names_everywhere(all)).is_equal(_repeat(["Ada", "Bob"], 3))

	var cy := _new_session()
	assert_int(cy.join("127.0.0.1", TestPorts.at(33410), "Cy")).is_equal(OK)
	await _poll(func() -> bool: return cy.get_level() != null and cy.get_body(_id(cy)) != null)
	all.append(cy)
	await _wait_seconds_for(func() -> bool: return _names_everywhere(all) == _repeat(["Ada", "Bob", "Cy"], 4), 2.0)
	assert_array(_names_everywhere(all)).is_equal(_repeat(["Ada", "Bob", "Cy"], 4))
	assert_array(_board(cy).shown_peers()).is_equal([_id(_ada), _id(_bob), _id(cy)])
	for session: Node in all:
		var rows := _board(session).get_node("Rows").get_children().map(func(n: Node) -> String: return String(n.name))
		assert_array(rows).is_equal(["Row0", "Row1", "Row2"])

	_forget_rig_of(_bob)
	_bob.leave()
	all = [_server(), _ada, cy]
	await _wait_seconds_for(func() -> bool: return _names_everywhere(all) == _repeat(["Ada", "Cy"], 3), 2.0)
	assert_array(_names_everywhere(all)).is_equal(_repeat(["Ada", "Cy"], 3))


func test_mute_button_mutes_a_player_for_the_local_player_only() -> void:
	var clients := await _begin(TestPorts.at(33411), ["Ada", "Bob", "Cy"] as Array[String])
	var cy: Node = clients[2]
	var bob_id := _id(_bob)
	var board := _board(_ada)
	await _wait_seconds_for(func() -> bool: return board.shown_peers().size() == 3, 2.0)

	await _send(_bob, 5)
	await _wait_seconds_for(func() -> bool: return _heard(_ada, _bob) >= 5 and _heard(cy, _bob) >= 5, 2.0)
	board.refresh()
	assert_bool(board.shown_speaking(bob_id)).is_true()
	assert_bool(board.shown_speaking(_id(cy))).is_false()

	var button := board.mute_button_for(bob_id)
	assert_object(button).is_not_null()
	assert_bool(button.lit).is_false()
	button.touchable().request_touch(HAND)
	assert_bool(_ada.voice.is_peer_muted(bob_id)).is_true()
	assert_bool(button.lit).is_true()
	assert_bool(cy.voice.is_peer_muted(bob_id)).is_false()
	assert_bool(_board(cy).mute_button_for(bob_id).lit).is_false()
	assert_bool(_server().voice.is_peer_muted(bob_id)).is_false()

	var ada_before := _heard(_ada, _bob)
	var cy_before := _heard(cy, _bob)
	await _send(_bob, 5)
	await _wait_seconds_for(func() -> bool: return _heard(cy, _bob) >= cy_before + 5, 2.0)
	await _seconds(0.2)
	assert_int(_heard(cy, _bob)).is_equal(cy_before + 5)
	assert_int(_heard(_ada, _bob)).is_equal(ada_before)

	await _seconds(button.touchable().cooldown + 0.05)
	button.touchable().request_touch(HAND)
	assert_bool(_ada.voice.is_peer_muted(bob_id)).is_false()
	assert_bool(button.lit).is_false()
	await _send(_bob, 5)
	await _wait_seconds_for(func() -> bool: return _heard(_ada, _bob) >= ada_before + 5, 2.0)
	assert_int(_heard(_ada, _bob)).is_equal(ada_before + 5)


## A mute press comes from the toucher's physics callback, so it lights its own button at once but
## leaves any rebuild of the rows to the end of the frame.
func test_mute_press_rebuilds_rows_only_after_the_frame() -> void:
	var clients := await _begin(TestPorts.at(33414), ["Ada", "Bob", "Cy"] as Array[String])
	var cy_id := _id(clients[2])
	var bob_id := _id(_bob)
	var board := _board(_ada)
	await _wait_seconds_for(func() -> bool: return board.shown_peers().size() == 3, 2.0)
	var cy_button := board.mute_button_for(cy_id)
	var button := board.mute_button_for(bob_id)
	_ada.get_player(cy_id).player_name = "Cyd"
	button.touchable().request_touch(HAND)
	assert_bool(_ada.voice.is_peer_muted(bob_id)).is_true()
	assert_bool(button.lit).is_true()
	assert_object(board.mute_button_for(cy_id)).is_same(cy_button)
	await await_idle_frame()
	assert_object(board.mute_button_for(cy_id)).is_not_same(cy_button)
	assert_bool(board.mute_button_for(bob_id).lit).is_true()


func test_own_row_has_no_button() -> void:
	await _begin(TestPorts.at(33412))
	var board := _board(_ada)
	await _wait_seconds_for(func() -> bool: return board.shown_peers().size() == 2, 2.0)
	assert_object(board.mute_button_for(_id(_ada))).is_null()
	assert_object(board.mute_button_for(_id(_bob))).is_not_null()
	assert_bool(board.mute_button_for(_id(_bob)).local_only).is_true()


## A dedicated server has no player of its own, so its board shows rows and no buttons.
func test_dedicated_server_board_builds_without_errors() -> void:
	var log := TestErrorLog.start()
	await _begin(TestPorts.at(33413))
	var board := _board(_server())
	await _wait_seconds_for(func() -> bool: return board.shown_peers().size() == 2, 2.0)
	await _seconds(0.5)
	log.stop()
	assert_array(board.shown_names()).is_equal(["Ada", "Bob"])
	assert_object(board.mute_button_for(_id(_ada))).is_null()
	assert_object(board.mute_button_for(_id(_bob))).is_null()
	assert_array(log.errors()).is_empty()


func test_lobby_and_arena_have_a_board() -> void:
	for path: String in ["res://levels/lobby/lobby.tscn", "res://levels/arena/arena.tscn"]:
		var level: Node = (load(path) as PackedScene).instantiate()
		var board := level.get_node_or_null("RosterBoard")
		assert_object(board).is_instanceof(RosterBoard)
		level.free()
