extends SessionHarness

## On a dedicated server, so the host role is the first player in. A player stands at the station
## with the left fingertip just above the first button and the right hand on the lever's handle.

## Above the button's center, where a fingertip is for a request made in code: in touch for the
## server, but clear of the rig's hand toucher, which would otherwise ask as well.
const NEAR := Vector3(0, 0.12, 0)
## Radians per second the hand is swung through a pull.
const PULL_SPEED := 2.0
const LEFT := 0
const RIGHT := 1

## When set, every session made after uses it instead of the default registry.
var _registry: LevelRegistry = null
var _host: Node = null
var _guest: Node = null
var _all: Array[Node] = []
## Per session, the peers each `denied` carried.
var _denied: Dictionary[Node, Array] = {}


func _new_session() -> Node:
	var session := super()
	if _registry != null:
		session.level_registry = _registry
	return session


func _begin(port: int) -> void:
	var clients := await _start(port, ["Ada", "Bob"] as Array[String])
	var host_id: int = _server().host_peer_id()
	assert_int(host_id).is_not_equal(0)
	_host = clients[0] if _id(clients[0]) == host_id else clients[1]
	_guest = clients[1] if _host == clients[0] else clients[0]
	_all = [_server()]
	_all.append_array(clients)
	for session: Node in _all:
		_record(session)
		_hold_rig_still(session)


func _record(session: Node) -> void:
	_denied[session] = []
	_station(session).denied.connect(func(peer: int) -> void: _denied[session].append(peer))


func _station(session: Node) -> LevelStation:
	return session.get_level().get_node("Station") as LevelStation


func _button(session: Node) -> PushButton:
	return _station(session).buttons()[0]


func _lever(session: Node) -> Lever:
	return _station(session).get_node("StartLever") as Lever


func _handle_at(angle: float) -> Vector3:
	var lever := _lever(_server())
	return lever.global_transform * LeverRules.tip(angle, lever.arm_length)


## Where the left hand goes so that its fingertip, pointing along -Z, is NEAR the first button.
func _press_pose() -> Vector3:
	return _button(_server()).touchable().global_position + NEAR - TouchRules.TIP_OFFSET


## Puts `session`'s left hand at the first button and right hand on the lever's handle, its head
## above and in front of them, then waits until the server sees both hands there and trusts its reach.
func _reach_station(session: Node) -> void:
	var body := _own_body(session)
	var press := _press_pose()
	var handle := _handle_at(0.0)
	TestHands.aim(body, LEFT, press, press + Vector3.FORWARD)
	TestHands.place(body, RIGHT, handle, false)
	TestHands.place_head(body, (press + handle) / 2.0 + Vector3(0, 0.4, 0.3))
	await _seconds(TestHands.LEAD)
	var server_body: Player = _server().get_body(_id(session))
	var there := func() -> bool:
		return server_body.hand(LEFT).global_position.distance_to(press) < 0.01 \
				and server_body.hand(RIGHT).global_position.distance_to(handle) < 0.01 \
				and server_body.reach_trusted()
	var deadline := Clock.now() + Player.EXPECTED_JUMP_WINDOW + PoseRules.JUMP_PENALTY + 1.0
	while not there.call() and Clock.now() < deadline:
		await await_idle_frame()
	assert_bool(there.call()).is_true()


func _press(session: Node) -> void:
	_button(session).touchable().request_touch(LEFT)
	await _seconds(0.3)


## Grips the lever with `session`'s right hand, swings it through a pull and lets go.
func _pull(session: Node) -> void:
	var toucher := TestHands.toucher(_own_body(session), RIGHT)
	var peer := _id(session)
	toucher.grip_pressed()
	await _poll(func() -> bool: return _lever(_server()).holder_peer == peer and _lever(session).holder_peer == peer)
	assert_int(_lever(_server()).holder_peer).is_equal(peer)
	var angle := 0.0
	while angle < LeverRules.MAX_ANGLE:
		await get_tree().physics_frame
		angle = minf(LeverRules.MAX_ANGLE, angle + PULL_SPEED * get_physics_process_delta_time())
		TestHands.place(_own_body(session), RIGHT, _handle_at(angle), false)
	await _seconds(0.3)
	toucher.grip_released()
	TestHands.place(_own_body(session), RIGHT, _handle_at(0.0), false)
	await _poll(func() -> bool: return _lever(_server()).holder_peer == 0)


func _levels() -> Array[String]:
	var ids: Array[String] = []
	for session: Node in _all:
		ids.append(String(session.current_level_id()))
	return ids


func _all_in(level: String) -> bool:
	return _levels().all(func(id: String) -> bool: return id == level)


func _selections() -> Array[StringName]:
	var result: Array[StringName] = []
	for session: Node in _all:
		result.append(_station(session).selected)
	return result


func _countdowns() -> Array[int]:
	var result: Array[int] = []
	for session: Node in _all:
		result.append(_station(session).countdown)
	return result


func _lit() -> Array[bool]:
	var result: Array[bool] = []
	for session: Node in _all:
		result.append(_button(session).lit)
	return result


func _statuses() -> Array[String]:
	var result: Array[String] = []
	for session: Node in _all:
		result.append(_station(session).status_text())
	return result


func _repeat(value: Variant, count: int) -> Array:
	var result: Array = []
	for i: int in count:
		result.append(value)
	return result


func _retire_all() -> void:
	var bodies: Array[Player] = []
	for session: Node in _all:
		for child: Node in session.get_node("Bodies").get_children():
			if child is Player:
				bodies.append(child)
	_retire_rigs(get_tree(), bodies)


func test_station_lists_the_selectable_levels() -> void:
	await _begin(TestPorts.at(32630))
	for session: Node in _all:
		var station := _station(session)
		assert_int(station.buttons().size()).is_equal(1)
		assert_array(station.sign_texts()).is_equal(["Arena"])
		assert_object(station.get_node("StartLever") as Lever).is_not_null()
		assert_object(station.get_node("Status") as Label3D).is_not_null()
	assert_array(_selections()).is_equal(_repeat(&"", 3))
	assert_array(_countdowns()).is_equal(_repeat(-1, 3))
	assert_array(_lit()).is_equal(_repeat(false, 3))


func test_host_selects_and_starts() -> void:
	await _begin(TestPorts.at(32631))
	_station(_server()).countdown_seconds = 2
	await _reach_station(_host)
	await _press(_host)
	await _wait_seconds_for(func() -> bool: return _selections() == _repeat(&"arena", 3), 2.0)
	assert_array(_selections()).is_equal(_repeat(&"arena", 3))
	await _wait_seconds_for(func() -> bool: return _lit() == _repeat(true, 3), 1.0)
	assert_array(_lit()).is_equal(_repeat(true, 3))
	assert_array(_countdowns()).is_equal(_repeat(-1, 3))

	_retire_all()
	await _pull(_host)
	var seen: Dictionary[Node, Array] = {}
	for session: Node in _all:
		seen[session] = []
	var deadline := Clock.now() + 6.0
	while not _all_in("arena") and Clock.now() < deadline:
		for session: Node in _all:
			if session.current_level_id() == &"lobby" and session.get_level() != null:
				var value := _station(session).countdown
				if value > 0 and not seen[session].has(value):
					seen[session].append(value)
		await await_idle_frame()
	assert_array(_levels()).is_equal(["arena", "arena", "arena"])
	for session: Node in _all:
		assert_array(seen[session]).is_equal([2, 1])


func test_non_host_is_denied() -> void:
	await _begin(TestPorts.at(32632))
	var guest := _id(_guest)
	await _reach_station(_guest)
	await _press(_guest)
	await _wait_seconds_for(func() -> bool: return _all.all(func(s: Node) -> bool: return _denied[s].size() == 1), 2.0)
	for session: Node in _all:
		assert_array(_denied[session]).is_equal([guest])
	assert_array(_statuses()).is_equal(_repeat("Host only", 3))
	assert_array(_selections()).is_equal(_repeat(&"", 3))

	var toucher := TestHands.toucher(_own_body(_guest), RIGHT)
	toucher.grip_pressed()
	await _wait_seconds_for(func() -> bool: return _all.all(func(s: Node) -> bool: return _denied[s].size() >= 2), 2.0)
	toucher.grip_released()
	for session: Node in _all:
		assert_bool(_denied[session].size() >= 2).is_true()
		assert_bool(_denied[session].all(func(peer: int) -> bool: return peer == guest)).is_true()
		assert_int(_lever(session).holder_peer).is_equal(0)
	await _seconds(1.0)
	assert_array(_selections()).is_equal(_repeat(&"", 3))
	assert_array(_countdowns()).is_equal(_repeat(-1, 3))
	assert_array(_levels()).is_equal(["lobby", "lobby", "lobby"])
	await _seconds(LevelStation.NOTICE_SECONDS)
	assert_array(_statuses()).is_equal(_repeat("", 3))


## The guest's hand stays closed on the handle, refused on every retry, and never blocks the host.
func test_guest_cannot_hold_the_lever() -> void:
	await _begin(TestPorts.at(32640))
	_station(_server()).countdown_seconds = 1
	var guest := _id(_guest)
	await _reach_station(_guest)
	var toucher := TestHands.toucher(_own_body(_guest), RIGHT)
	toucher.grip_pressed()
	await _wait_seconds_for(func() -> bool: return _all.all(func(s: Node) -> bool: return not _denied[s].is_empty()), 2.0)
	for session: Node in _all:
		assert_array(_denied[session]).is_not_empty()
		assert_bool(_denied[session].all(func(peer: int) -> bool: return peer == guest)).is_true()
	await _seconds(0.3)
	for session: Node in _all:
		assert_int(_lever(session).holder_peer).is_equal(0)

	await _reach_station(_host)
	await _press(_host)
	_retire_all()
	await _pull(_host)
	await _wait_seconds_for(func() -> bool: return _all_in("arena"), 4.0)
	assert_array(_levels()).is_equal(["arena", "arena", "arena"])


## A guest's press during the countdown shows "Host only" under the count, not instead of it.
func test_notice_does_not_hide_the_countdown() -> void:
	await _begin(TestPorts.at(32641))
	_station(_server()).countdown_seconds = 5
	await _reach_station(_host)
	await _press(_host)
	await _pull(_host)
	await _wait_seconds_for(func() -> bool: return _countdowns().all(func(c: int) -> bool: return c > 0), 1.0)
	await _reach_station(_guest)
	await _press(_guest)
	await _wait_seconds_for(func() -> bool: return _all.all(func(s: Node) -> bool: return not _denied[s].is_empty()), 2.0)
	for session: Node in _all:
		var station := _station(session)
		assert_bool(station.is_counting()).is_true()
		assert_str(station.status_text()).is_equal("%d\n%s" % [station.countdown, LevelStation.HOST_ONLY])


func test_lever_with_nothing_selected() -> void:
	await _begin(TestPorts.at(32633))
	_station(_server()).countdown_seconds = 1
	await _reach_station(_host)
	await _pull(_host)
	await _wait_seconds_for(func() -> bool: return _statuses() == _repeat("Pick a level", 3), 1.0)
	assert_array(_statuses()).is_equal(_repeat("Pick a level", 3))
	await _seconds(1.5)
	assert_array(_countdowns()).is_equal(_repeat(-1, 3))
	assert_array(_levels()).is_equal(["lobby", "lobby", "lobby"])
	for session: Node in _all:
		assert_array(_denied[session]).is_empty()


func test_countdown_cancels_when_the_host_presses_a_button() -> void:
	await _begin(TestPorts.at(32634))
	var station := _station(_server())
	station.countdown_seconds = 3
	await _reach_station(_host)
	await _press(_host)
	await _pull(_host)
	await _wait_seconds_for(func() -> bool: return _countdowns().all(func(c: int) -> bool: return c > 0), 1.0)
	assert_bool(_countdowns().all(func(c: int) -> bool: return c > 0)).is_true()
	await _press(_host)
	await _wait_seconds_for(func() -> bool: return _countdowns() == _repeat(-1, 3), 1.0)
	assert_array(_countdowns()).is_equal(_repeat(-1, 3))
	assert_array(_selections()).is_equal(_repeat(&"arena", 3))
	await _seconds(3.5)
	assert_array(_levels()).is_equal(["lobby", "lobby", "lobby"])
	assert_array(_countdowns()).is_equal(_repeat(-1, 3))


func test_countdown_cancels_when_the_host_leaves() -> void:
	await _begin(TestPorts.at(32635))
	var station := _station(_server())
	station.countdown_seconds = 3
	await _reach_station(_host)
	await _press(_host)
	await _pull(_host)
	await _wait_seconds_for(func() -> bool: return _countdowns().all(func(c: int) -> bool: return c > 0), 1.0)
	_forget_rig_of(_host)
	_host.leave()
	_all = [_server(), _guest]
	await _wait_seconds_for(func() -> bool: return _countdowns() == _repeat(-1, 2), 1.0)
	assert_array(_countdowns()).is_equal(_repeat(-1, 2))
	assert_int(_server().host_peer_id()).is_equal(_id(_guest))
	await _seconds(3.5)
	assert_array(_levels()).is_equal(["lobby", "lobby"])

	station.countdown_seconds = 1
	await _reach_station(_guest)
	await _press(_guest)
	_retire_all()
	await _pull(_guest)
	await _wait_seconds_for(func() -> bool: return _all_in("arena"), 4.0)
	assert_array(_levels()).is_equal(["arena", "arena"])


func test_late_joiner_sees_selection_and_countdown() -> void:
	await _begin(TestPorts.at(32636))
	_station(_server()).countdown_seconds = 30
	await _reach_station(_host)
	await _press(_host)
	await _pull(_host)
	var cy := _new_session()
	assert_int(cy.join("127.0.0.1", TestPorts.at(32636), "Cy")).is_equal(OK)
	await _wait_seconds_for(func() -> bool:
		return cy.get_level() != null and _station(cy).selected == &"arena" and _station(cy).countdown > 0, 5.0)
	var station := _station(cy)
	assert_str(String(station.selected)).is_equal("arena")
	assert_int(station.countdown).is_between(1, 30)
	assert_bool(station.buttons()[0].lit).is_true()
	assert_str(station.status_text()).is_equal(str(station.countdown))


func test_client_cannot_write_station_state() -> void:
	await _begin(TestPorts.at(32637))
	_station(_server()).countdown_seconds = 1
	var station := _station(_guest)
	station.selected = &"arena"
	station.countdown = 0
	await _seconds(1.5)
	assert_str(String(_station(_server()).selected)).is_equal("")
	assert_int(_station(_server()).countdown).is_equal(-1)
	assert_str(String(_station(_host).selected)).is_equal("")
	assert_int(_station(_host).countdown).is_equal(-1)
	assert_array(_levels()).is_equal(["lobby", "lobby", "lobby"])


func test_station_works_for_a_player_host() -> void:
	var host := _new_session()
	host.local_player_name = "Hal"
	assert_int(host.host(TestPorts.at(32638), false)).is_equal(OK)
	var ada := _new_session()
	assert_int(ada.join("127.0.0.1", TestPorts.at(32638), "Ada")).is_equal(OK)
	await _wait_seconds_for(func() -> bool: return ada.get_body(_id(ada)) != null and host.get_body(_id(ada)) != null, 5.0)
	await _settle()
	_all = [host, ada]
	assert_int(host.host_peer_id()).is_equal(1)
	for session: Node in _all:
		_record(session)
		_hold_rig_still(session)
	_station(host).countdown_seconds = 1
	await _reach_station(host)
	await _press(host)
	await _wait_seconds_for(func() -> bool: return _station(ada).selected == &"arena", 2.0)
	assert_array(_selections()).is_equal(_repeat(&"arena", 2))
	_retire_all()
	await _pull(host)
	await _wait_seconds_for(func() -> bool: return _all_in("arena"), 4.0)
	assert_array(_levels()).is_equal(["arena", "arena"])
	for session: Node in _all:
		assert_array(_denied[session]).is_empty()


func test_level_that_cannot_load_returns_to_idle() -> void:
	_registry = LevelRegistry.new()
	for pair: Array in [[&"lobby", "res://levels/lobby/lobby.tscn"], [&"broken", "res://test/levels/not_a_level.tscn"]]:
		var entry := LevelEntry.new()
		entry.id = pair[0]
		entry.display_name = String(pair[0]).capitalize()
		entry.scene_path = pair[1]
		entry.selectable = pair[0] != &"lobby"
		_registry.entries.append(entry)
	await _begin(TestPorts.at(32639))
	assert_array(_station(_host).sign_texts()).is_equal(["Broken"])
	_station(_server()).countdown_seconds = 1
	await _reach_station(_host)
	await _press(_host)
	var log := TestErrorLog.start()
	await _pull(_host)
	await _wait_seconds_for(func() -> bool: return _countdowns() == _repeat(-1, 3) and _station(_server()).countdown == -1, 1.0)
	await _seconds(1.5)
	log.stop()
	assert_array(_countdowns()).is_equal(_repeat(-1, 3))
	assert_array(_levels()).is_equal(["lobby", "lobby", "lobby"])
	var station_warnings := Array(log.warnings()).filter(func(w: String) -> bool: return w.contains("Could not start level"))
	assert_int(station_warnings.size()).is_equal(1)
	assert_str(station_warnings[0]).contains("broken")


## A guest's hand closed on the handle is refused on every retry, but "Host only" is announced at most
## once every NOTICE_SECONDS.
func test_refused_grip_is_announced_at_most_once_a_notice() -> void:
	await _begin(TestPorts.at(32642))
	await _reach_station(_guest)
	var toucher := TestHands.toucher(_own_body(_guest), RIGHT)
	# Timed on the server, which decides; every peer then shows each of its notices.
	var times: Array[float] = []
	_station(_server()).denied.connect(func(_peer: int) -> void: times.append(Clock.now()))
	toucher.grip_pressed()
	await _wait_seconds_for(func() -> bool: return not times.is_empty(), 2.0)
	assert_bool(times.is_empty()).is_false()
	await _wait_seconds_for(func() -> bool: return times.size() >= 2, LevelStation.NOTICE_SECONDS + 2.0)
	await _seconds(times[0] + LevelStation.NOTICE_SECONDS + 0.4 - Clock.now())
	toucher.grip_released()
	assert_int(times.size()).is_greater_equal(2)
	# Timed in the signal handler, a moment after the server read its clock for the check.
	for i: int in range(1, times.size()):
		assert_float(times[i] - times[i - 1]).is_greater_equal(LevelStation.NOTICE_SECONDS - 0.01)
	var count := times.size()
	await _wait_seconds_for(func() -> bool: return _all.all(func(s: Node) -> bool: return _denied[s].size() >= count), 2.0)
	for session: Node in _all:
		assert_int(_denied[session].size()).is_equal(count)


## A dedicated server keeps its level running with nobody in it; the next players find no selection.
func test_selection_clears_when_the_last_player_leaves() -> void:
	await _begin(TestPorts.at(32643))
	_station(_server()).countdown_seconds = 30
	await _reach_station(_host)
	await _press(_host)
	await _pull(_host)
	await _wait_seconds_for(func() -> bool: return _station(_server()).is_counting(), 1.0)
	var picked := _station(_server()).selected
	assert_str(String(picked)).is_not_empty()
	_forget_rig_of(_guest)
	_guest.leave()
	await _seconds(0.3)
	assert_str(String(_station(_server()).selected)).is_equal(String(picked))
	_forget_rig_of(_host)
	_host.leave()
	await _wait_seconds_for(func() -> bool: return _server().get_players().is_empty(), 2.0)
	await await_idle_frame()
	assert_str(String(_station(_server()).selected)).is_equal("")
	assert_bool(_station(_server()).is_counting()).is_false()
