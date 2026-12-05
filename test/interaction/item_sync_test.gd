extends SessionHarness

## A free item at rest sends nothing; a moving one reaches clients and is smoothed there.

## 90 Hz is the rate the game asks a Quest for.
const RATES := [[60], [72], [90], [120]]
## Seconds a cube may take to come to rest on the server.
const REST_TIMEOUT := 5.0
## Seconds for syncs already on the way when an item comes to rest.
const IN_FLIGHT := 0.2
## Network polls of a silent synchronizer after which a uint16 sync clock has wrapped past half range.
const LONG_REST := 40000
## Seconds of real frames given to each heartbeat, so the synchronizer's interval lets it out.
const HEARTBEAT_WAIT := 0.06
## How far under the floor, and back against the throw, a thrown copy may go as it lands.
const LANDING_DIP := 0.05
const LANDING_BACK := 0.0001
## Metres a skidding copy may travel back against the throw beyond what the server's cube does.
const SKID_BACK := 0.002
## Metres a woken copy must move, and seconds it may take to start: a deadline, not a window.
const WAKE_MOVE := 0.05
const WAKE_DEADLINE := 2.0

var _rate: int = 0


func before_test() -> void:
	_rate = Engine.physics_ticks_per_second


func after_test() -> void:
	Engine.physics_ticks_per_second = _rate
	await super()


func _syncs_of(item: Grabbable) -> Array[int]:
	var count: Array[int] = [0]
	item.get_node("Synchronizer").synchronized.connect(func() -> void: count[0] += 1)
	return count


func _wait_resting(item: Grabbable) -> void:
	var deadline := Clock.now() + REST_TIMEOUT
	while not item.is_resting() and Clock.now() < deadline:
		await get_tree().physics_frame
	assert_bool(item.is_resting()).is_true()


func _join(port: int, player_name: String) -> Node:
	var session := _new_session()
	assert_int(session.join("127.0.0.1", port, player_name)).is_equal(OK)
	await _poll(func() -> bool: return session.get_level() != null and session.get_body(_id(session)) != null)
	assert_object(session.get_level()).is_not_null()
	await _settle()
	return session


func test_resting_item_sends_nothing() -> void:
	var clients := await _start(TestPorts.at(34700), ["Ada"] as Array[String], &"test_room")
	var server_item := _item(_server())
	await _wait_resting(server_item)
	await _seconds(IN_FLIGHT)
	var received := _syncs_of(_item(clients[0]))
	await _seconds(1.0)
	assert_int(received[0]).is_equal(0)
	assert_bool(_item(clients[0]).is_resting()).is_true()
	assert_vector(_item(clients[0]).global_position).is_equal_approx(server_item.global_position, Vector3.ONE * 0.001)


## Only the server watches rests, so only its copies take a frame step.
func test_only_the_server_steps_items_each_frame() -> void:
	var clients := await _start(TestPorts.at(34705), ["Ada"] as Array[String], &"test_room")
	for item: Grabbable in Grabbable.all_in(_server().get_level()):
		assert_bool(item.is_processing()).is_true()
	for item: Grabbable in Grabbable.all_in(clients[0].get_level()):
		assert_bool(item.is_processing()).is_false()


## A free item takes its syncs from the server only. One from a former holder, whose own serial can be
## far ahead of the server's, would otherwise make the copy ignore every later sync.
func test_a_free_item_takes_syncs_only_from_the_server() -> void:
	var clients := await _start(TestPorts.at(34706), ["Ada", "Bob"] as Array[String], &"test_room")
	var item := _item(clients[1])
	await _wait_resting(_item(_server()))
	var serial: int = item._follower.serial
	var at := item.transform
	item.set_multiplayer_authority(_id(clients[0]))
	item.net_rest = serial + 100000
	item.net_transform = at.translated(Vector3.UP)
	item.set_multiplayer_authority(GameSession.SERVER)
	assert_int(item._follower.serial).is_equal(serial)
	assert_vector(item.transform.origin).is_equal_approx(at.origin, Vector3.ONE * 0.001)


func test_item_wakes_and_moves_for_everyone() -> void:
	var clients := await _start(TestPorts.at(34701), ["Ada", "Bob"] as Array[String], &"test_room")
	var server_item := _item(_server())
	await _wait_resting(server_item)
	var counts: Array[Array] = []
	var starts: Array[Vector3] = []
	for client: Node in clients:
		counts.append(_syncs_of(_item(client)))
		starts.append(_item(client).global_position)
	server_item.apply_central_impulse(Vector3(0.6, 1.0, 0))
	var all_moved := func() -> bool:
		for i: int in clients.size():
			if counts[i][0] == 0 or _item(clients[i]).global_position.distance_to(starts[i]) <= WAKE_MOVE:
				return false
		return true
	assert_bool(await _wait_seconds_for(all_moved, WAKE_DEADLINE)).is_true()
	for i: int in clients.size():
		assert_int(counts[i][0]).is_greater(0)
		assert_float(_item(clients[i]).global_position.distance_to(starts[i])).is_greater(WAKE_MOVE)
		assert_bool(_item(clients[i]).is_resting()).is_false()

	await _wait_resting(server_item)
	await _seconds(IN_FLIGHT)
	var after: Array[Array] = []
	for client: Node in clients:
		after.append(_syncs_of(_item(client)))
	await _seconds(0.5)
	for i: int in clients.size():
		assert_int(after[i][0]).is_equal(0)
		assert_vector(_item(clients[i]).global_position).is_equal_approx(server_item.global_position, Vector3.ONE * 0.001)


func test_late_joiner_sees_resting_items() -> void:
	await _start(TestPorts.at(34702), ["Ada"] as Array[String], &"test_room")
	var server_item := _item(_server())
	server_item.global_position = Vector3(4.0, 0.3, 4.0)
	server_item.linear_velocity = Vector3(0.5, 0, 0.5)
	await _seconds(0.2)
	await _wait_resting(server_item)
	assert_float(server_item.global_position.distance_to(Vector3(4.0, 0.075, 4.0))).is_less(1.0)
	var cy := await _join(TestPorts.at(34702), "Cy")
	var shown := func() -> bool: return _item(cy).global_position.distance_to(server_item.global_position) < 0.05
	assert_bool(await _wait_seconds_for(shown, WAKE_DEADLINE)).is_true()
	assert_float(_item(cy).global_position.distance_to(server_item.global_position)).is_less(0.05)
	assert_bool(_item(cy).is_resting()).is_true()


## Without gravity or damping the server's cube rises at a steady speed, so a smooth copy moves the
## same distance every physics frame; a copy that jumped at each 20 Hz update would not.
func test_moving_item_is_smooth_on_clients(rate: int, test_parameters := RATES) -> void:
	Engine.physics_ticks_per_second = rate
	await get_tree().physics_frame
	var clients := await _start(TestPorts.at(35000) + rate, ["Ada"] as Array[String], &"test_room")
	var server_item := _item(_server())
	var copy := _item(clients[0])
	await _wait_resting(server_item)
	server_item.gravity_scale = 0.0
	server_item.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	server_item.linear_damp = 0.0
	server_item.linear_velocity = Vector3(0, 1.0, 0)
	# Judged once the copy moves, past the first updates, which start it moving.
	var start := copy.global_position
	var moving := func() -> bool: return copy.global_position.distance_to(start) > 0.02
	assert_bool(await _wait_seconds_for(moving, WAKE_DEADLINE)).is_true()
	await _seconds(0.15)
	var steps: Array[float] = []
	var last := copy.global_position
	var until := Clock.now() + 0.6
	while Clock.now() < until:
		await get_tree().physics_frame
		steps.append(copy.global_position.distance_to(last))
		last = copy.global_position
	var average := 0.0
	for step: float in steps:
		average += step
	average /= steps.size()
	assert_float(average).is_greater(0.5 / rate)
	assert_float(steps.max()).is_less_equal(1.5 * average)

	server_item.gravity_scale = 1.0
	await _seconds(0.5)
	await _wait_resting(server_item)
	await _seconds(IN_FLIGHT)
	assert_float(copy.global_position.distance_to(server_item.global_position)).is_less(0.05)


## Ada's copy, which sends the held item's transform, is made to send NaN.
func test_non_finite_item_transform_never_reaches_the_body() -> void:
	var clients := await _start(TestPorts.at(34704), ["Ada", "Bob"] as Array[String], &"test_room")
	var ada: Node = clients[0]
	var bob: Node = clients[1]
	var ada_id := _id(ada)
	await _put_hand_at(ada, 1, _item(_server()).global_position + Vector3(0, 0.3, 0))
	_item(ada).request_grab(1)
	await _settle()
	assert_int(_item(_server()).holder_peer).is_equal(ada_id)
	assert_int(_item(bob).holder_peer).is_equal(ada_id)

	var watched: Array[Grabbable] = [_item(_server()), _item(bob)]
	var bad: Array[int] = [0, 0]
	var frames: Array[int] = [0]
	var check := func() -> void:
		frames[0] += 1
		for i: int in watched.size():
			if not watched[i].global_transform.is_finite():
				bad[i] += 1
	get_tree().physics_frame.connect(check)
	# Right after the synchronizer applies a received value, before anything could correct it.
	var on_receipt: Array[int] = [0, 0]
	for i: int in watched.size():
		watched[i].get_node("Synchronizer").synchronized.connect(func() -> void:
			if not watched[i].global_transform.is_finite():
				on_receipt[i] += 1)
	var received := _syncs_of(_item(_server()))
	_item(ada).set_physics_process(false)
	_item(ada).transform = Transform3D(Basis.IDENTITY, Vector3(NAN, NAN, NAN))
	assert_bool(await _wait_seconds_for(func() -> bool: return received[0] > 0, WAKE_DEADLINE)).is_true()
	await _seconds(0.5)
	get_tree().physics_frame.disconnect(check)
	assert_int(received[0]).is_greater(0)
	assert_int(frames[0]).is_greater(10)
	assert_array(bad).is_equal([0, 0])
	assert_array(on_receipt).is_equal([0, 0])


## A server's frames while a cube lies still, faster than real time: each poll advances the engine's
## per-peer sync clock, and the items get the frame step a real frame gives them after it. A heartbeat
## gets HEARTBEAT_WAIT of real frames, as the synchronizer sends only once its interval has passed.
func _quiet_frames(count: int) -> void:
	var server := _server()
	var items := Grabbable.all_in(server.get_level())
	for i: int in count:
		server.multiplayer.poll()
		var beat := false
		for item: Grabbable in items:
			beat = item._rest.frame() == RestTracker.Change.SEND_ONCE or beat
		if beat:
			await _seconds(HEARTBEAT_WAIT)
	await _settle()


## The client drops a sync whose clock is not newer than the last one it took, comparing as plain
## numbers within half the range, so a silence only bites once the sender's clock has wrapped past
## the client's. The first rest and wake bring the client's clock to about 40,000, so the second
## silence of 40,000 frames wraps it.
func test_item_wakes_after_a_long_rest() -> void:
	var clients := await _start(TestPorts.at(34724), ["Ada"] as Array[String], &"test_room")
	var server_item := _item(_server())
	var copy := _item(clients[0])
	await _wait_resting(server_item)
	await _seconds(IN_FLIGHT)
	await _quiet_frames(LONG_REST)
	await _wake_and_rest(server_item, copy)
	await _quiet_frames(LONG_REST)
	await _seconds(IN_FLIGHT)
	var start := copy.global_position
	var received := _syncs_of(copy)
	server_item.apply_central_impulse(Vector3(0.6, 1.0, 0))
	var moved := func() -> bool: return received[0] > 0 and copy.global_position.distance_to(start) > WAKE_MOVE
	assert_bool(await _wait_seconds_for(moved, WAKE_DEADLINE)).is_true()
	assert_int(received[0]).is_greater(0)
	assert_float(copy.global_position.distance_to(start)).is_greater(WAKE_MOVE)


func _wake_and_rest(server_item: Grabbable, copy: Grabbable) -> void:
	var start := copy.global_position
	server_item.apply_central_impulse(Vector3(0.6, 1.0, 0))
	var moved := func() -> bool: return copy.global_position.distance_to(start) > WAKE_MOVE
	assert_bool(await _wait_seconds_for(moved, WAKE_DEADLINE)).is_true()
	await _wait_resting(server_item)
	await _seconds(IN_FLIGHT)


## Heartbeats at 16,384 and 32,768 frames.
func test_resting_item_is_quiet_over_a_long_rest() -> void:
	var clients := await _start(TestPorts.at(34730), ["Ada"] as Array[String], &"test_room")
	var server_item := _item(_server())
	await _wait_resting(server_item)
	await _seconds(IN_FLIGHT)
	var received := _syncs_of(_item(clients[0]))
	await _quiet_frames(LONG_REST)
	await _seconds(IN_FLIGHT)
	assert_int(received[0]).is_equal(2)
	assert_bool(_item(clients[0]).is_resting()).is_true()
	assert_vector(_item(clients[0]).global_position).is_equal_approx(server_item.global_position, Vector3.ONE * 0.001)


## A retransmitted rest announcement can arrive after the syncs of the wake that followed it.
func test_rest_announced_before_a_wake_is_ignored_after_it() -> void:
	var clients := await _start(TestPorts.at(34731), ["Ada"] as Array[String], &"test_room")
	var ada := clients[0]
	var server_item := _item(_server())
	var copy := _item(ada)
	await _wait_resting(server_item)
	await _seconds(IN_FLIGHT)
	var rest_serial: int = server_item.net_rest
	var rest_at := server_item.transform
	assert_bool(copy.is_resting()).is_true()
	server_item.apply_central_impulse(Vector3(0.6, 1.0, 0))
	await _poll(func() -> bool: return not copy.is_resting())
	assert_bool(copy.is_resting()).is_false()
	server_item._rested.rpc_id(_id(ada), rest_at, rest_serial)
	var shown_resting: Array[bool] = []
	var until := Clock.now() + 0.15
	while Clock.now() < until:
		await await_idle_frame()
		if copy.is_resting():
			shown_resting.append(true)
	assert_bool(server_item.is_resting()).is_false()
	assert_array(shown_resting).is_empty()


## A throw under gravity that lands: the copy follows the arc without jumps, never runs back against
## the throw and never sinks into the floor.
func test_thrown_item_arcs_smoothly_on_clients(rate: int, test_parameters := RATES) -> void:
	Engine.physics_ticks_per_second = rate
	await get_tree().physics_frame
	var clients := await _start(TestPorts.at(35100) + rate, ["Ada"] as Array[String], &"test_room")
	var server_item := _item(_server())
	var copy := _item(clients[0])
	await _wait_resting(server_item)
	await _seconds(IN_FLIGHT)
	var floor_y := server_item.global_position.y
	var received := _syncs_of(copy)
	server_item.sleeping = false
	server_item.linear_velocity = Vector3(2.0, 3.0, 0)
	await _poll(func() -> bool: return not server_item.is_resting())
	var server_steps: Array[float] = []
	var copy_steps: Array[Vector3] = []
	var server_last := server_item.global_position
	var copy_last := copy.global_position
	var lowest := copy_last.y
	var until := Clock.now() + REST_TIMEOUT
	await get_tree().physics_frame
	while not server_item.is_resting() and Clock.now() < until:
		await get_tree().physics_frame
		server_steps.append(server_item.global_position.distance_to(server_last))
		# Judged from the first sync of the throw on: before it the copy has nothing to follow.
		if received[0] > 0:
			copy_steps.append(copy.global_position - copy_last)
		server_last = server_item.global_position
		copy_last = copy.global_position
		lowest = minf(lowest, copy_last.y)
	assert_bool(server_item.is_resting()).is_true()
	assert_bool(copy_steps.is_empty()).is_false()
	var largest: float = server_steps.max()
	var worst_step := 0.0
	var most_back := 0.0
	for step: Vector3 in copy_steps:
		worst_step = maxf(worst_step, step.length())
		most_back = minf(most_back, step.x)
	assert_float(worst_step).is_less_equal(1.5 * largest)
	assert_float(most_back).is_greater_equal(-LANDING_BACK)
	assert_float(lowest).is_greater_equal(floor_y - LANDING_DIP)
	await _seconds(IN_FLIGHT)
	assert_float(copy.global_position.distance_to(server_item.global_position)).is_less(0.05)


## A shallow fast throw lands at once and skids along the floor. Until the server's cube first steps
## back (it can tip and rock back at the end of the skid), the copy never steps back; after that it
## goes back no further than the server's cube does.
func test_shallow_fast_throw_skids_without_stepping_back(rate: int, test_parameters := RATES) -> void:
	Engine.physics_ticks_per_second = rate
	await get_tree().physics_frame
	var clients := await _start(TestPorts.at(35200) + rate, ["Ada"] as Array[String], &"test_room")
	var server_item := _item(_server())
	var copy := _item(clients[0])
	await _wait_resting(server_item)
	await _seconds(IN_FLIGHT)
	var floor_y := server_item.global_position.y
	server_item.sleeping = false
	server_item.linear_velocity = Vector3(4.0, 0.5, 0)
	await _poll(func() -> bool: return not server_item.is_resting())
	var copy_last := copy.global_position
	var server_last := server_item.global_position
	var copy_back := 0.0
	var server_back := 0.0
	var most_back_before_rocking := 0.0
	var lowest := copy_last.y
	var until := Clock.now() + REST_TIMEOUT
	while not server_item.is_resting() and Clock.now() < until:
		await get_tree().physics_frame
		var copy_step := copy.global_position.x - copy_last.x
		server_back += maxf(0.0, server_last.x - server_item.global_position.x)
		if server_back == 0.0:
			most_back_before_rocking = minf(most_back_before_rocking, copy_step)
		copy_back += maxf(0.0, -copy_step)
		copy_last = copy.global_position
		server_last = server_item.global_position
		lowest = minf(lowest, copy_last.y)
	assert_bool(server_item.is_resting()).is_true()
	assert_float(most_back_before_rocking).is_greater_equal(-LANDING_BACK)
	assert_float(copy_back).is_less_equal(server_back + SKID_BACK)
	assert_float(lowest).is_greater_equal(floor_y - LANDING_DIP)
	await _seconds(IN_FLIGHT)
	assert_float(copy.global_position.distance_to(server_item.global_position)).is_less(0.05)
