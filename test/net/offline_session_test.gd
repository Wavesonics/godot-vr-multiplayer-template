extends SessionHarness

## Above a button's center, where a request made in code puts the fingertip: in touch for the server,
## but clear of the hand toucher, which would otherwise ask as well (see touchable_test.gd).
const NEAR := Vector3(0, 0.12, 0)
## A join to an address nobody answers gives up within PeerLink's connect timeout.
const CONNECT_FAIL_SECONDS := 10.0
## Nobody listens here.
var dead_port := TestPorts.at(33039)


## A session with the menu to return to, and its player's name.
func _menu_session(player_name: String) -> Node:
	var session := _new_session()
	session.menu_level = &"menu"
	session.local_player_name = player_name
	return session


func _in_menu(session: Node) -> bool:
	return (session.is_active() and session.is_offline() and session.current_level_id() == &"menu"
			and session.get_body(1) != null)


func _online_host_in_lobby(session: Node) -> bool:
	return (session.is_active() and not session.is_offline() and session.is_server()
			and session.current_level_id() == &"lobby" and session.get_body(1) != null)


func _with_config(session: Node, max_players: int, protocol_version: int) -> void:
	var config := session.config.duplicate() as GameConfig
	config.max_players = max_players
	config.protocol_version = protocol_version
	session.config = config


func test_offline_session_has_a_player_a_level_and_a_body() -> void:
	var session := _new_session()
	session.local_player_name = "Ada"
	var started: Array[bool] = []
	session.session_started.connect(func() -> void: started.append(true))
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	assert_bool(session.is_active()).is_true()
	assert_bool(session.is_offline()).is_true()
	assert_bool(session.is_server()).is_true()
	assert_array(started).is_equal([true])
	var players: Array[PlayerInfo] = session.get_players()
	assert_int(players.size()).is_equal(1)
	assert_int(players[0].peer_id).is_equal(1)
	assert_str(players[0].player_name).is_equal("Ada")
	assert_bool(players[0].is_host).is_true()
	assert_str(String(session.current_level_id())).is_equal("menu")
	assert_object(session.get_body(1)).is_not_null()
	assert_bool(session.voice.is_active()).is_false()
	assert_int(session.start_offline(&"menu")).is_equal(ERR_ALREADY_IN_USE)
	await _settle()
	assert_bool(_in_menu(session)).is_true()
	session.leave()
	assert_bool(session.is_offline()).is_false()


func test_unknown_offline_level_fails() -> void:
	var session := _new_session()
	assert_int(session.start_offline(&"nope")).is_not_equal(OK)
	assert_bool(session.is_active()).is_false()
	assert_bool(session.is_offline()).is_false()
	assert_object(session.get_level()).is_null()


func test_grabbing_and_touching_work_offline() -> void:
	var session := _new_session()
	session.local_player_name = "Ada"
	assert_int(session.start_offline(&"test_room")).is_equal(OK)
	await _settle()
	_hold_rig_still(session)
	var cube := _item(session)
	await _put_hand_at(session, 0, cube.global_position + Vector3(0, 0.3, 0))
	cube.request_grab(0)
	await _poll(func() -> bool: return cube.holder_peer == 1)
	assert_int(cube.holder_peer).is_equal(1)
	assert_int(cube.holder_hand).is_equal(0)

	var button := session.get_level().get_node("TestButton") as PushButton
	var pressed: Array[int] = []
	button.pressed.connect(func(peer: int) -> void: pressed.append(peer))
	var at := button.touchable().global_position + NEAR - TouchRules.TIP_OFFSET
	var body := _own_body(session)
	TestHands.aim(body, 1, at, at + Vector3.FORWARD)
	await _seconds(TestHands.LEAD)
	await _poll(func() -> bool: return body.reach_trusted())
	button.touchable().request_touch(1)
	await _seconds(0.3)
	assert_array(pressed).is_equal([1])
	assert_int(cube.holder_peer).is_equal(1)


func test_ending_returns_to_the_menu() -> void:
	var host := _menu_session("Hal")
	assert_int(host.host(TestPorts.at(33000), false)).is_equal(OK)
	host.leave()
	await await_idle_frame()
	assert_bool(_in_menu(host)).is_true()
	assert_str(host.last_end_reason).is_equal("")
	assert_str(host.get_player(1).player_name).is_equal("Hal")

	var server := _new_session()
	assert_int(server.host(TestPorts.at(33001), true)).is_equal(OK)
	var client := _menu_session("Ada")
	assert_int(client.join("127.0.0.1", TestPorts.at(33001), "Ada")).is_equal(OK)
	await _poll(func() -> bool: return client.get_body(_id(client)) != null)
	assert_object(client.get_body(_id(client))).is_not_null()
	_forget_rig_of(client)
	server.leave()
	assert_bool(await _wait_seconds_for(func() -> bool: return _in_menu(client), 5.0)).is_true()
	assert_str(client.last_end_reason).is_equal(GameSession.REASON_HOST_ENDED)
	assert_str(client.get_player(1).player_name).is_equal("Ada")
	await _settle(5)
	assert_bool(_in_menu(client)).is_true()


func test_switch_to_host_and_back() -> void:
	var session := _menu_session("Hal")
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	var levels: Array[StringName] = []
	session.level_changed.connect(func(id: StringName) -> void: levels.append(id))
	var results: Array[Error] = []
	var offline_in_frame: Array[bool] = []
	var switch := func() -> void:
		results.append(session.switch_to_host(TestPorts.at(33010)))
		offline_in_frame.append(session.is_offline())
	get_tree().physics_frame.connect(switch, CONNECT_ONE_SHOT)
	await get_tree().physics_frame
	assert_array(results).is_equal([OK])
	assert_array(offline_in_frame).is_equal([true])
	await await_idle_frame()
	assert_bool(_online_host_in_lobby(session)).is_true()
	await _settle()
	assert_bool(_online_host_in_lobby(session)).is_true()
	assert_array(levels).is_equal([&"lobby"])
	assert_str(session.get_player(1).player_name).is_equal("Hal")
	assert_bool(session.get_player(1).is_host).is_true()

	var client := _new_session()
	assert_int(client.join("127.0.0.1", TestPorts.at(33010), "Ada")).is_equal(OK)
	await _poll(func() -> bool: return session.get_players().size() == 2 and client.get_body(_id(client)) != null)
	assert_int(session.get_players().size()).is_equal(2)
	assert_object(client.get_body(_id(client))).is_not_null()

	_forget_rig_of(client)
	client.leave()
	await _poll(func() -> bool: return session.get_players().size() == 1)
	session.leave()
	await await_idle_frame()
	assert_bool(_in_menu(session)).is_true()
	assert_str(session.last_end_reason).is_equal("")

	assert_int(session.switch_to_host(TestPorts.at(33010))).is_equal(OK)
	await await_idle_frame()
	assert_bool(_online_host_in_lobby(session)).is_true()
	await _settle()
	assert_bool(_online_host_in_lobby(session)).is_true()


## A leave queued in the same physics frame, or an end whose return to the menu is still pending,
## does not stop the switch, and the menu does not come back over it.
func test_switch_wins_over_a_pending_end() -> void:
	var session := _menu_session("Hal")
	assert_int(session.host(TestPorts.at(33020), false)).is_equal(OK)
	var results: Array[Error] = []
	var leave_then_switch := func() -> void:
		session.leave("gone")
		results.append(session.switch_to_host(TestPorts.at(33021)))
	get_tree().physics_frame.connect(leave_then_switch, CONNECT_ONE_SHOT)
	await get_tree().physics_frame
	assert_array(results).is_equal([OK])
	await _settle(3)
	assert_bool(_online_host_in_lobby(session)).is_true()
	# Cleared once the new session started.
	assert_str(session.last_end_reason).is_equal("")

	session.leave()
	assert_int(session.switch_to_host(TestPorts.at(33022))).is_equal(OK)
	await _settle(3)
	assert_bool(_online_host_in_lobby(session)).is_true()


## Watches `session` from now on: whether its level or own body ever changed or went away.
func _watch_menu(session: Node) -> Dictionary:
	var watch := {"level": session.get_level(), "body": session.get_body(1), "left": false}
	var check := func() -> void:
		if session.get_level() != watch.level or session.get_body(1) != watch.body:
			watch.left = true
	get_tree().process_frame.connect(check)
	get_tree().physics_frame.connect(check)
	watch.stop = func() -> void:
		get_tree().process_frame.disconnect(check)
		get_tree().physics_frame.disconnect(check)
	return watch


## Starts a join from the menu and waits until it gave up, checking the player never left the menu.
## A join to a live server is refused within a few frames; `slow` checks a dead address is still
## being tried after them.
func _join_fails_in_the_menu(session: Node, port: int, reason: String, slow: bool = false) -> void:
	var watch := _watch_menu(session)
	var changes: Array[bool] = []
	session.connecting_changed.connect(func(connecting: bool) -> void: changes.append(connecting))
	assert_int(session.switch_to_join("127.0.0.1", port, "Ada")).is_equal(OK)
	assert_bool(session.is_connecting()).is_true()
	assert_str(session.connecting_address()).is_equal("127.0.0.1")
	if slow:
		await _settle(3)
		assert_bool(session.is_connecting()).is_true()
	var done := func() -> bool: return not session.is_connecting()
	assert_bool(await _wait_seconds_for(done, CONNECT_FAIL_SECONDS)).is_true()
	await _settle(3)
	watch.stop.call()
	assert_bool(watch.left).is_false()
	assert_bool(_in_menu(session)).is_true()
	assert_str(session.last_end_reason).is_equal(reason)
	assert_array(changes).is_equal([true, false])


func test_failed_join_never_leaves_the_menu() -> void:
	var session := _menu_session("Ada")
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	await _join_fails_in_the_menu(session, dead_port, GameSession.REASON_CONNECT_FAILED, true)

	var full := _new_session()
	_with_config(full, 1, full.config.protocol_version)
	assert_int(full.host(TestPorts.at(33030), true)).is_equal(OK)
	var bob := _new_session()
	assert_int(bob.join("127.0.0.1", TestPorts.at(33030), "Bob")).is_equal(OK)
	await _poll(func() -> bool: return bob.get_body(_id(bob)) != null)
	await _join_fails_in_the_menu(session, TestPorts.at(33030), Handshake.REASON_FULL)
	assert_int(full.get_players().size()).is_equal(1)

	var newer := _new_session()
	var own: int = session.config.protocol_version
	_with_config(newer, 8, own + 1)
	assert_int(newer.host(TestPorts.at(33031), true)).is_equal(OK)
	await _join_fails_in_the_menu(session, TestPorts.at(33031), Handshake.REASON_VERSION % [own, own + 1])
	assert_array(newer.get_players()).is_empty()


func test_successful_join_ends_the_menu_once() -> void:
	var server := _new_session()
	assert_int(server.host(TestPorts.at(33032), true)).is_equal(OK)
	var session := _menu_session("Ada")
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	session.last_end_reason = "An old reason."
	var ended: Array[String] = []
	session.session_ended.connect(func(reason: String) -> void: ended.append(reason))
	var log := TestErrorLog.start()
	assert_int(session.switch_to_join("127.0.0.1", TestPorts.at(33032), "Ada")).is_equal(OK)
	var joined := func() -> bool:
		return (session.is_active() and not session.is_offline() and not session.is_server()
				and session.current_level_id() == &"lobby" and session.get_body(_id(session)) != null)
	assert_bool(await _wait_seconds_for(joined, 5.0)).is_true()
	await _settle()
	log.stop()
	assert_array(Array(log.errors())).is_empty()
	assert_bool(joined.call()).is_true()
	assert_bool(session.is_connecting()).is_false()
	assert_array(ended).is_equal([""])
	assert_str(session.last_end_reason).is_empty()
	assert_int(_id(session)).is_not_equal(1)
	assert_str(server.get_player(_id(session)).player_name).is_equal("Ada")
	assert_object(server.get_body(_id(session))).is_not_null()

	server.leave()
	assert_bool(await _wait_seconds_for(func() -> bool: return _in_menu(session), 5.0)).is_true()
	assert_str(session.last_end_reason).is_equal(GameSession.REASON_HOST_ENDED)


func test_host_cancels_a_pending_join() -> void:
	var session := _menu_session("Hal")
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	assert_int(session.switch_to_join("127.0.0.1", dead_port, "Hal")).is_equal(OK)
	await _settle(3)
	assert_int(session.switch_to_host(TestPorts.at(33033))).is_equal(OK)
	assert_bool(session.is_connecting()).is_false()
	await await_idle_frame()
	assert_bool(_online_host_in_lobby(session)).is_true()

	session.leave()
	await await_idle_frame()
	assert_bool(_in_menu(session)).is_true()
	assert_int(session.switch_to_join("127.0.0.1", dead_port, "Hal")).is_equal(OK)
	await _settle(3)
	var results: Array[Error] = []
	get_tree().physics_frame.connect(func() -> void: results.append(session.switch_to_host(TestPorts.at(33033))), CONNECT_ONE_SHOT)
	await get_tree().physics_frame
	assert_array(results).is_equal([OK])
	assert_bool(session.is_connecting()).is_false()
	await await_idle_frame()
	assert_bool(_online_host_in_lobby(session)).is_true()
	# Past the connect timeout: the cancelled join never reports back.
	await _seconds(PeerLink.CONNECT_TIMEOUT_MAX_MS / 1000.0 + 1.0)
	assert_bool(_online_host_in_lobby(session)).is_true()
	assert_str(session.last_end_reason).is_empty()


## A resolver that answers every lookup with `answer` and never queries DNS.
class FakeLookup:
	extends SessionSwitch.HostLookup

	var answer: IP.ResolverStatus = IP.RESOLVER_STATUS_ERROR
	var erased: Array[int] = []

	func start(_host_name: String) -> int:
		return 7

	func status(_id: int) -> IP.ResolverStatus:
		return answer

	func addresses(_id: int) -> Array:
		return []

	func erase(id: int) -> void:
		erased.append(id)


func _fake_lookup(session: Node, answer: IP.ResolverStatus) -> FakeLookup:
	var fake := FakeLookup.new()
	fake.answer = answer
	session._switch.lookup = fake
	return fake


func _notice_text(session: Node) -> String:
	return (session.get_level().get_node("Notice") as NoticeSign).text()


func _panel_status(session: Node) -> String:
	var console := session.get_level().get_node("JoinConsoleSpot/JoinConsole") as JoinConsole
	return console.panel().status_text()


func test_a_host_name_is_looked_up_without_blocking() -> void:
	var server := _new_session()
	assert_int(server.host(TestPorts.at(33043), true)).is_equal(OK)
	var session := _menu_session("Ada")
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	var start := Time.get_ticks_usec()
	assert_int(session.switch_to_join("localhost", TestPorts.at(33043), "Ada")).is_equal(OK)
	# Far below a blocking lookup's seconds, with room for a preempted thread on a loaded machine.
	assert_int(Time.get_ticks_usec() - start).is_less(250000)
	assert_bool(session.is_connecting()).is_true()
	assert_str(session.connecting_address()).is_equal("localhost")
	var joined := func() -> bool: return session.current_level_id() == &"lobby" and server.get_player(_id(session)) != null
	assert_bool(await _wait_seconds_for(joined, 10.0)).is_true()


func test_an_unknown_host_name_fails_in_the_menu() -> void:
	var session := _menu_session("Ada")
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	var level: Level = session.get_level()
	_fake_lookup(session, IP.RESOLVER_STATUS_ERROR)
	var start := Clock.now()
	assert_int(session.switch_to_join("no-such-host.invalid", TestPorts.at(33044), "Ada")).is_equal(OK)
	assert_str(_notice_text(session)).is_equal("Looking up no-such-host.invalid")
	assert_str(_panel_status(session)).is_equal("Looking up no-such-host.invalid")
	var failed := func() -> bool: return not session.is_connecting()
	assert_bool(await _wait_seconds_for(failed, 6.0)).is_true()
	assert_float(Clock.now() - start).is_less(6.0)
	assert_str(session.last_end_reason).is_equal(GameSession.REASON_CONNECT_FAILED)
	await _settle(3)
	assert_object(session.get_level()).is_same(level)
	assert_str(_notice_text(session)).is_equal(GameSession.REASON_CONNECT_FAILED)
	assert_str(_panel_status(session)).is_equal(GameSession.REASON_CONNECT_FAILED)


func test_host_cancels_a_pending_lookup() -> void:
	var session := _menu_session("Hal")
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	var fake := _fake_lookup(session, IP.RESOLVER_STATUS_WAITING)
	assert_int(session.switch_to_join("no-such-host.invalid", TestPorts.at(33045), "Hal")).is_equal(OK)
	assert_bool(session.is_connecting()).is_true()
	assert_int(session.switch_to_host(TestPorts.at(33046))).is_equal(OK)
	assert_bool(session.is_connecting()).is_false()
	assert_array(fake.erased).is_equal([7])
	await await_idle_frame()
	assert_bool(_online_host_in_lobby(session)).is_true()
	# Past the lookup limit: the dropped lookup never reports back.
	await _seconds(SessionSwitch.LOOKUP_TIMEOUT + 1.0)
	assert_bool(_online_host_in_lobby(session)).is_true()
	assert_str(session.last_end_reason).is_empty()


func test_a_lookup_that_never_answers_fails_after_its_limit() -> void:
	var session := _menu_session("Ada")
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	var fake := _fake_lookup(session, IP.RESOLVER_STATUS_WAITING)
	var start := Clock.now()
	assert_int(session.switch_to_join("slow.example", TestPorts.at(33047), "Ada")).is_equal(OK)
	assert_bool(await _wait_seconds_for(func() -> bool: return not session.is_connecting(), 7.0)).is_true()
	assert_float(Clock.now() - start).is_between(SessionSwitch.LOOKUP_TIMEOUT, SessionSwitch.LOOKUP_TIMEOUT + 1.0)
	assert_str(session.last_end_reason).is_equal(GameSession.REASON_CONNECT_FAILED)
	assert_array(fake.erased).is_equal([7])
	assert_bool(_in_menu(session)).is_true()


func test_a_lookup_prefers_an_ipv4_address() -> void:
	assert_str(SessionSwitch.pick_address(["::1", "127.0.0.1", "10.0.0.2"])).is_equal("127.0.0.1")
	assert_str(SessionSwitch.pick_address(["2001:db8::2", "::1"])).is_equal("2001:db8::2")
	assert_str(SessionSwitch.pick_address(["", "nonsense", "::1"])).is_equal("::1")
	assert_str(SessionSwitch.pick_address([])).is_empty()


## ENet cannot reach a link-local IPv6 address without a scope id, which a lookup does not give.
func test_a_lookup_skips_link_local_ipv6_addresses() -> void:
	assert_str(SessionSwitch.pick_address(["fe80::1", "::1"])).is_equal("::1")
	assert_str(SessionSwitch.pick_address(["FE80::1", "febf::2", "2001:db8::2"])).is_equal("2001:db8::2")
	assert_str(SessionSwitch.pick_address(["fe80::1", "fea0::1"])).is_empty()
	assert_str(SessionSwitch.pick_address(["fec0::1"])).is_equal("fec0::1")
	assert_str(SessionSwitch.pick_address(["fe80::1", "10.0.0.2"])).is_equal("10.0.0.2")


func test_join_requested_from_a_physics_frame() -> void:
	var server := _new_session()
	assert_int(server.host(TestPorts.at(33034), true)).is_equal(OK)
	var session := _menu_session("Ada")
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	var results: Array[Error] = []
	var join := func() -> void: results.append(session.switch_to_join("127.0.0.1", TestPorts.at(33034), "Ada"))
	get_tree().physics_frame.connect(join, CONNECT_ONE_SHOT)
	await get_tree().physics_frame
	assert_array(results).is_equal([OK])
	assert_bool(_in_menu(session)).is_true()
	var joined := func() -> bool: return session.current_level_id() == &"lobby" and session.get_body(_id(session)) != null
	assert_bool(await _wait_seconds_for(joined, 5.0)).is_true()


func test_immediate_connect_failure_keeps_the_menu() -> void:
	var session := _menu_session("Ada")
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	var level: Level = session.get_level()
	assert_int(session.switch_to_join("", TestPorts.at(33035), "Ada")).is_not_equal(OK)
	assert_bool(session.is_connecting()).is_false()
	assert_str(session.last_end_reason).is_equal(GameSession.REASON_CONNECT_FAILED)
	await _settle(3)
	assert_object(session.get_level()).is_same(level)


## A switch asked for while the old session ends, from a session_ended handler, is not lost.
func test_switch_from_a_session_ended_handler_runs() -> void:
	var session := _menu_session("Hal")
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	var results: Array[Error] = []
	session.session_ended.connect(func(_reason: String) -> void: results.append(session.switch_to_host(TestPorts.at(33037))),
			CONNECT_ONE_SHOT)
	assert_int(session.switch_to_host(TestPorts.at(33036))).is_equal(OK)
	await _settle(3)
	assert_array(results).is_equal([OK])
	assert_bool(_online_host_in_lobby(session)).is_true()
	var probe := ENetMultiplayerPeer.new()
	assert_int(probe.create_server(TestPorts.at(33036))).is_equal(OK)
	probe.close()
	assert_int(ENetMultiplayerPeer.new().create_server(TestPorts.at(33037))).is_not_equal(OK)


func test_last_of_two_switches_in_a_frame_wins() -> void:
	var session := _menu_session("Hal")
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	assert_int(session.switch_to_host(TestPorts.at(33041))).is_equal(OK)
	assert_int(session.switch_to_host(TestPorts.at(33042))).is_equal(OK)
	var probe := ENetMultiplayerPeer.new()
	assert_int(probe.create_server(TestPorts.at(33041))).is_equal(OK)
	probe.close()
	await _settle(3)
	assert_bool(_online_host_in_lobby(session)).is_true()
	assert_int(ENetMultiplayerPeer.new().create_server(TestPorts.at(33042))).is_not_equal(OK)


func test_host_port_in_use_returns_to_the_menu() -> void:
	var taken := ENetMultiplayerPeer.new()
	assert_int(taken.create_server(TestPorts.at(33040))).is_equal(OK)
	var session := _menu_session("Hal")
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	assert_int(session.switch_to_host(TestPorts.at(33040))).is_not_equal(OK)
	await await_idle_frame()
	assert_bool(_in_menu(session)).is_true()
	assert_str(session.last_end_reason).contains(str(TestPorts.at(33040)))
	taken.close()


func test_headless_default_has_no_menu() -> void:
	var session := _new_session()
	assert_int(session.host(TestPorts.at(33050), false)).is_equal(OK)
	session.leave()
	await _settle(3)
	assert_bool(session.is_active()).is_false()
	assert_bool(session.is_offline()).is_false()
	assert_object(session.get_level()).is_null()
