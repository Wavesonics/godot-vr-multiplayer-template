extends SessionHarness

## ENet's packet throttle drops unreliable packets (poses, item sync, voice) at random while it reads
## a link as congested, and a peer that stalls (loading a level, or on a loaded CPU) acks late, which
## reads as congestion. The session never lets the throttle close.

const STALL_SECONDS := 0.25


func _packet_peer(session: Node, peer_id: int) -> ENetPacketPeer:
	var enet := session.multiplayer.multiplayer_peer as ENetMultiplayerPeer
	return enet.get_peer(peer_id) if enet != null else null


func _throttle(session: Node, peer_id: int) -> Array[float]:
	var peer := _packet_peer(session, peer_id)
	return [peer.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_ACCELERATION),
			peer.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_DECELERATION),
			peer.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_INTERVAL)]


func _expected() -> Array[float]:
	return [float(ENetPacketPeer.PACKET_THROTTLE_SCALE), float(PeerLink.THROTTLE_DECELERATION),
			float(PeerLink.THROTTLE_INTERVAL_MS)]


func _assert_both_ends(server: Node, client: Node) -> void:
	assert_array(_throttle(client, 1)).is_equal(_expected())
	assert_array(_throttle(server, _id(client))).is_equal(_expected())


## The throttle a peer has now on its link to `peer_id`, or the maximum before the link exists.
func _now(session: Node, peer_id: int) -> float:
	var peer := _packet_peer(session, peer_id)
	if peer == null or peer.get_state() != ENetPacketPeer.STATE_CONNECTED:
		return float(ENetPacketPeer.PACKET_THROTTLE_SCALE)
	return peer.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE)


func test_both_ends_of_every_link_use_the_session_throttle() -> void:
	var clients := await _start(TestPorts.at(32510), ["Ada"] as Array[String])
	var late := _new_session()
	assert_int(late.join("127.0.0.1", TestPorts.at(32510), "Bob")).is_equal(OK)
	await _poll(func() -> bool: return _server().get_body(_id(late)) != null and late.get_body(_id(late)) != null)
	clients.append(late)
	assert_int(PeerLink.THROTTLE_DECELERATION).is_equal(0)
	for client: Node in clients:
		_assert_both_ends(_server(), client)


## A join from the menu connects on a pending SceneMultiplayer that the session adopts once admitted.
func test_a_join_from_the_menu_uses_the_session_throttle() -> void:
	var server := _new_session()
	assert_int(server.host(TestPorts.at(32512), true)).is_equal(OK)
	var session := _new_session()
	session.menu_level = &"menu"
	assert_int(session.start_offline(&"menu")).is_equal(OK)
	await _settle()
	assert_int(session.switch_to_join("127.0.0.1", TestPorts.at(32512), "Ada")).is_equal(OK)
	var joined := func() -> bool: return not session.is_offline() and session.get_body(_id(session)) != null
	assert_bool(await _wait_seconds_for(joined, 5.0)).is_true()
	_assert_both_ends(server, session)


func test_a_host_from_the_menu_uses_the_session_throttle() -> void:
	var host := _new_session()
	host.menu_level = &"menu"
	assert_int(host.start_offline(&"menu")).is_equal(OK)
	await _settle()
	assert_int(host.switch_to_host(TestPorts.at(32513))).is_equal(OK)
	assert_bool(await _wait_seconds_for(func() -> bool: return not host.is_offline(), 2.0)).is_true()
	var client := _new_session()
	assert_int(client.join("127.0.0.1", TestPorts.at(32513), "Ada")).is_equal(OK)
	assert_bool(await _wait_seconds_for(func() -> bool: return client.get_body(_id(client)) != null, 5.0)).is_true()
	_assert_both_ends(host, client)


## A client that stalls again and again, from its connect on, while the server goes on: its acks
## arrive late on the server and the server's late on it. Neither end throttles, and a pose sent
## right after the stalls arrives.
func test_stalls_never_throttle_unreliable_packets() -> void:
	var server := _new_session()
	assert_int(server.host(TestPorts.at(32511), true)).is_equal(OK)
	var client := _new_session()
	assert_int(client.join("127.0.0.1", TestPorts.at(32511), "Ada")).is_equal(OK)
	var lowest := float(ENetPacketPeer.PACKET_THROTTLE_SCALE)
	var stalls_end := Clock.now() + 8.0
	while Clock.now() < stalls_end:
		get_tree().multiplayer_poll = false
		var stall_end := Clock.now() + STALL_SECONDS
		while Clock.now() < stall_end:
			server.multiplayer.poll()
			await await_idle_frame()
		get_tree().multiplayer_poll = true
		for i: int in 3:
			await await_idle_frame()
			lowest = minf(lowest, minf(_now(client, 1), _now(server, _id(client))))
	assert_float(lowest).is_equal(float(ENetPacketPeer.PACKET_THROTTLE_SCALE))

	var id := _id(client)
	assert_bool(await _wait_seconds_for(func() -> bool: return server.get_body(id) != null and client.get_body(id) != null, 3.0)).is_true()
	var at: Vector3 = server.get_body(id).head_pose.origin + Vector3(1, 0, 0)
	TestHands.place_head(client.get_body(id), at)
	var arrived := func() -> bool: return server.get_body(id).head_pose.origin.distance_to(at) < 0.05
	assert_bool(await _wait_seconds_for(arrived, 1.0)).is_true()
