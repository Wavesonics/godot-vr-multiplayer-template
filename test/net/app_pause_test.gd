extends SessionHarness

## A client paused (a headset taken off) may have been dropped by the server. Past the server's longest
## wait for a silent peer it goes back to the menu room with the reason as soon as it resumes; past the
## shortest it probes the link with short timeouts, and stays if the server answers.

## Seconds between the shortest and the longest wait.
const MEDIUM_PAUSE := (PeerLink.PEER_TIMEOUT_MIN_MS + PeerLink.PEER_TIMEOUT_MAX_MS) / 2000.0
const LONG_PAUSE := PeerLink.PEER_TIMEOUT_MAX_MS / 1000.0 + 1.0
const SHORT_PAUSE := PeerLink.PEER_TIMEOUT_MIN_MS / 1000.0 - 1.0

var _server_session: Node = null


## Probe timeouts of `probe_ms` for `probe_seconds`, both far below the normal 10 to 20 s. A live
## link must answer within `probe_ms`, so a loaded machine needs it longer; a dead one is found at
## ENet's first resend after it, which a loaded machine delays, so the probe lasts well past it.
func _menu_client(port: int, probe_ms: int = 2500, probe_seconds: float = 5.0) -> Node:
	_server_session = _new_session()
	assert_int(_server_session.host(port, true)).is_equal(OK)
	var client := _new_session()
	client.menu_level = &"menu"
	assert_int(client.join("127.0.0.1", port, "Ada")).is_equal(OK)
	await _poll(func() -> bool: return client.get_level() != null and client.get_body(_id(client)) != null)
	assert_object(client.get_body(_id(client))).is_not_null()
	# A client still on the loading timeouts after its level arrived does not probe.
	var loaded := func() -> bool: return not client._link.is_loading(GameSession.SERVER)
	assert_bool(await _wait_seconds_for(loaded, PeerLink.LEVEL_ARRIVED_GRACE + 1.0)).is_true()
	client._link.probe_timeout_ms = probe_ms
	client._link.probe_seconds = probe_seconds
	return client


func _in_menu(session: Node) -> bool:
	return (session.is_active() and session.is_offline() and session.current_level_id() == &"menu"
			and session.get_body(1) != null)


func _in_game(session: Node) -> bool:
	return session.is_active() and not session.is_offline() and session.last_end_reason.is_empty()


## A pause as the OS reports it, measured with the session's wall clock.
func _pause(session: Node, seconds: float) -> void:
	var now: Array[float] = [1000.0]
	session.wall_clock = func() -> float: return now[0]
	session.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	now[0] += seconds
	session.notification(Node.NOTIFICATION_APPLICATION_RESUMED)


func test_the_pause_is_measured_with_the_wall_clock() -> void:
	var session := _new_session()
	assert_bool(session.wall_clock == Time.get_unix_time_from_system).is_true()


func test_a_pause_past_the_longest_wait_returns_to_the_menu_at_once() -> void:
	var client := await _menu_client(TestPorts.at(34920))
	var ended: Array[String] = []
	client.session_ended.connect(func(reason: String) -> void: ended.append(reason))
	_pause(client, LONG_PAUSE)
	assert_bool(await _wait_seconds_for(func() -> bool: return _in_menu(client), 1.0)).is_true()
	assert_array(ended).is_equal([GameSession.REASON_PAUSED_TOO_LONG])
	assert_str(client.last_end_reason).is_equal(GameSession.REASON_PAUSED_TOO_LONG)


func test_a_short_pause_changes_nothing() -> void:
	var client := await _menu_client(TestPorts.at(34921))
	_pause(client, SHORT_PAUSE)
	assert_bool(client._link.is_probing(GameSession.SERVER)).is_false()
	await _seconds(0.5)
	assert_bool(_in_game(client)).is_true()


## The server still has the client: it answers within the probe, and the normal timeouts come back.
func test_a_medium_pause_with_a_live_server_carries_on() -> void:
	var client := await _menu_client(TestPorts.at(34923))
	_pause(client, MEDIUM_PAUSE)
	assert_bool(client._link.is_probing(GameSession.SERVER)).is_true()
	await _seconds(client._link.probe_seconds + 0.5)
	assert_bool(client._link.is_probing(GameSession.SERVER)).is_false()
	assert_bool(_in_game(client)).is_true()
	assert_object(_server_session.get_player(_id(client))).is_not_null()


## The server dropped the client while it was paused (a reset peer sends nothing): the probe finds the
## dead link within its short timeout and gives the paused reason.
func test_a_medium_pause_after_the_server_dropped_the_client_returns_to_the_menu() -> void:
	var client := await _menu_client(TestPorts.at(34924), 1000, 4.0)
	var enet := _server_session.multiplayer.multiplayer_peer as ENetMultiplayerPeer
	enet.get_peer(_id(client)).reset()
	_pause(client, MEDIUM_PAUSE)
	var start := Clock.now()
	assert_bool(await _wait_seconds_for(func() -> bool: return _in_menu(client), 5.0)).is_true()
	assert_float(Clock.now() - start).is_less(client._link.probe_seconds)
	assert_str(client.last_end_reason).is_equal(GameSession.REASON_PAUSED_TOO_LONG)


## A host has no server to be dropped by: its clients are the ones that time out.
func test_a_host_and_the_menu_room_stay_after_a_long_pause() -> void:
	var host := _new_session()
	assert_int(host.host(TestPorts.at(34922), false)).is_equal(OK)
	var menu := _new_session()
	menu.menu_level = &"menu"
	assert_int(menu.start_offline(&"menu")).is_equal(OK)
	await _settle()
	for session: Node in [host, menu]:
		_pause(session, LONG_PAUSE)
	await _settle()
	assert_bool(host.is_active()).is_true()
	assert_bool(host.is_offline()).is_false()
	assert_bool(_in_menu(menu)).is_true()


## A client that resumes while its level loads keeps the loading timeouts, which already cover a
## silent server for longer than a probe would.
func test_a_medium_pause_while_loading_keeps_the_loading_timeouts() -> void:
	var client := await _menu_client(TestPorts.at(34925))
	var link: PeerLink = client._link
	link.raise_timeout_for(GameSession.SERVER, 60.0)
	_pause(client, MEDIUM_PAUSE)
	assert_bool(link.is_probing(GameSession.SERVER)).is_false()
	assert_bool(link.is_loading(GameSession.SERVER)).is_true()
	await _seconds(link.probe_seconds + 0.5)
	assert_bool(link.is_loading(GameSession.SERVER)).is_true()
	assert_bool(_in_game(client)).is_true()


## A level that has arrived ends the client's load even while the loading timeouts last out their
## short grace, so a pause resumed in that grace still probes the link.
func test_a_medium_pause_just_after_a_level_arrives_probes() -> void:
	var client := await _menu_client(TestPorts.at(34926))
	var link: PeerLink = client._link
	var arrived := [false]
	client.level_changed.connect(func(_id: StringName) -> void: arrived[0] = true, CONNECT_ONE_SHOT)
	assert_bool(_server_session.change_level(&"lobby")).is_true()
	await _poll(func() -> bool: return arrived[0])
	assert_bool(arrived[0]).is_true()
	assert_bool(link.is_loading(GameSession.SERVER)).is_true()
	_pause(client, MEDIUM_PAUSE)
	assert_bool(link.is_probing(GameSession.SERVER)).is_true()
	assert_bool(link.is_loading(GameSession.SERVER)).is_false()
	await _seconds(link.probe_seconds + 0.5)
	assert_bool(link.is_probing(GameSession.SERVER)).is_false()
	assert_bool(_in_game(client)).is_true()
