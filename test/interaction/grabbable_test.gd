extends GdUnitTestSuite

const SESSION_SCENE := preload("res://net/session.tscn")
const LOBBY_SCENE := preload("res://levels/lobby/lobby.tscn")

var _sessions: Array[Node] = []


## Headless runs keep the local rig too (see Player.keep_rig_headless).
func before() -> void:
	Player.keep_rig_headless = true


func after() -> void:
	Player.keep_rig_headless = false


func _new_session() -> Node:
	var session: Node = SESSION_SCENE.instantiate()
	session.voice_devices = false
	session.advertise_lan = false
	session.name = "Session%d" % _sessions.size()
	get_tree().set_multiplayer(SceneMultiplayer.new(), NodePath("%s/%s" % [get_path(), session.name]))
	add_child(session)
	_sessions.append(session)
	return session


func after_test() -> void:
	for session: Node in _sessions:
		session.leave()
	await await_idle_frame()
	for session: Node in _sessions:
		var path := session.get_path()
		session.free()
		get_tree().set_multiplayer(null, path)
	_sessions.clear()


## physics_frame is emitted before nodes run _physics_process, so two awaits span one full physics step.
func _physics_steps(count: int) -> void:
	for i: int in count + 1:
		await get_tree().physics_frame


func _hosted(port: int) -> Node:
	var session := _new_session()
	session.local_player_name = "Hal"
	assert_int(session.host(port, false)).is_equal(OK)
	return session


func _items(session: Node) -> Array[Grabbable]:
	return Grabbable.all_in(session.get_level())


func _put_hand_at(body: Player, index: int, at: Vector3) -> void:
	TestHands.place(body, index, at)
	await _physics_steps(2)


func _grabbed_by_host(port: int) -> Grabbable:
	var session := _hosted(port)
	var item: Grabbable = _items(session)[0]
	await _put_hand_at(session.get_body(1), 1, item.global_position + Vector3(0, 0.3, 0))
	item.request_grab(1)
	await _physics_steps(1)
	return item


func test_lobby_items_have_different_ids() -> void:
	var session := _hosted(TestPorts.at(32150))
	var items := _items(session)
	var names: Array[String] = []
	var ids: Dictionary[int, bool] = {}
	for item: Grabbable in items:
		names.append(String(item.name))
		assert_int(item.item_id()).is_not_equal(0)
		ids[item.item_id()] = true
	assert_array(names).is_equal(["Cube1", "Cube2", "Gun", "Sword", "Key"])
	assert_int(ids.size()).is_equal(items.size())


func test_item_id_is_stable_across_instantiations() -> void:
	var first: Level = auto_free(LOBBY_SCENE.instantiate())
	var second: Level = auto_free(LOBBY_SCENE.instantiate())
	add_child(first)
	add_child(second)
	var a := Grabbable.all_in(first)
	var b := Grabbable.all_in(second)
	assert_int(a[0].item_id()).is_equal(b[0].item_id())
	assert_int(a[1].item_id()).is_equal(b[1].item_id())


## The second cube is the key's reward, on the floor of the room behind the door.
func test_first_cube_sits_on_the_table_and_the_second_on_the_floor() -> void:
	var session := _hosted(TestPorts.at(32151))
	var items := _items(session).slice(0, 2)
	for item: Grabbable in items:
		assert_str(String(item.name)).starts_with("Cube")
		assert_float(item.mass).is_equal(0.5)
	assert_float(items[0].global_position.y).is_equal_approx(0.975, 0.01)
	assert_float(items[1].global_position.y).is_equal_approx(0.075, 0.01)
	assert_float(items[0].global_position.distance_to(items[1].global_position)).is_greater_equal(0.3)


func test_host_grab_holds_and_freezes() -> void:
	var item := await _grabbed_by_host(TestPorts.at(32152))
	var session: Node = _sessions[0]
	assert_bool(item.is_held_by_local()).is_true()
	assert_bool(item.is_held()).is_true()
	assert_bool(item.freeze).is_true()
	assert_int(session.grabs.holder_of(item.item_id())).is_equal(1)
	assert_int(item.holder_hand).is_equal(1)
	var hand: Node3D = session.get_body(1).hand(1)
	assert_vector(item.global_position).is_equal_approx(hand.global_position, Vector3.ONE * 0.001)


func test_release_throws() -> void:
	var item := await _grabbed_by_host(TestPorts.at(32153))
	var session: Node = _sessions[0]
	item.request_release(Vector3(1, 0, 0), Vector3.ZERO)
	await _physics_steps(1)
	assert_bool(item.is_held()).is_false()
	assert_bool(item.freeze).is_false()
	assert_float(item.linear_velocity.x).is_greater(0.5)
	assert_int(session.grabs.holder_of(item.item_id())).is_equal(0)


func test_thrown_speed_is_clamped() -> void:
	var item := await _grabbed_by_host(TestPorts.at(32154))
	item.request_release(Vector3(100, 0, 0), Vector3(0, 300, 0))
	assert_float(item.linear_velocity.length()).is_less_equal(20.0)
	assert_float(item.angular_velocity.length()).is_less_equal(30.0)


func test_used_only_while_held() -> void:
	var item := await _grabbed_by_host(TestPorts.at(32155))
	var uses: Array[int] = []
	item.used.connect(func(peer_id: int) -> void: uses.append(peer_id))
	item.request_use()
	assert_array(uses).contains_exactly([1])
	item.request_release(Vector3.ZERO, Vector3.ZERO)
	item.request_use()
	assert_array(uses).contains_exactly([1])


func test_grab_out_of_reach_is_refused() -> void:
	var session := _hosted(TestPorts.at(32156))
	var item: Grabbable = _items(session)[0]
	await _put_hand_at(session.get_body(1), 1, item.global_position + Vector3(0, 0, 3))
	item.request_grab(1)
	await _physics_steps(1)
	assert_bool(item.is_held()).is_false()
	assert_int(session.grabs.holder_of(item.item_id())).is_equal(0)


func test_pass_to_other_hand() -> void:
	var item := await _grabbed_by_host(TestPorts.at(32157))
	var session: Node = _sessions[0]
	await _put_hand_at(session.get_body(1), 0, item.global_position)
	item.request_grab(0)
	await _physics_steps(1)
	assert_int(item.holder_hand).is_equal(0)
	assert_int(session.grabs.item_in_hand(1, 1)).is_equal(0)
	assert_int(session.grabs.item_in_hand(1, 0)).is_equal(item.item_id())


func test_item_does_not_follow_a_non_finite_hand() -> void:
	var item := await _grabbed_by_host(TestPorts.at(32166))
	var session: Node = _sessions[0]
	var hand: Node3D = session.get_body(1).hand(1)
	var before := item.global_transform
	(hand.get_parent() as Node3D).transform = Transform3D(Basis.IDENTITY, Vector3(NAN, 0, 0))
	await _physics_steps(2)
	assert_bool(hand.global_transform.is_finite()).is_false()
	assert_bool(item.global_transform.is_finite()).is_true()
	assert_vector(item.global_position).is_equal_approx(before.origin, Vector3.ONE * 0.001)


func test_release_from_non_finite_transform_uses_last_finite_one() -> void:
	var item := await _grabbed_by_host(TestPorts.at(32159))
	var before := item.global_transform
	item.global_transform = Transform3D(Basis.IDENTITY, Vector3(NAN, NAN, NAN))
	item.request_release(Vector3(NAN, 0, 0), Vector3(0, INF, 0))
	assert_bool(item.is_held()).is_false()
	assert_bool(item.global_transform.is_finite()).is_true()
	assert_vector(item.global_position).is_equal_approx(before.origin, Vector3.ONE * 0.001)
	assert_bool(item.linear_velocity.is_finite() and item.angular_velocity.is_finite()).is_true()
	await _physics_steps(2)
	assert_bool(item.global_transform.is_finite()).is_true()


func test_drop_from_non_finite_transform_uses_last_finite_one() -> void:
	var item := await _grabbed_by_host(TestPorts.at(32160))
	var before := item.global_transform
	item.global_transform = Transform3D(Basis.IDENTITY, Vector3(INF, 0, 0))
	item.drop()
	assert_bool(item.is_held()).is_false()
	assert_bool(item.global_transform.is_finite()).is_true()
	assert_vector(item.global_position).is_equal_approx(before.origin, Vector3.ONE * 0.001)


func test_level_change_clears_grabs() -> void:
	var item := await _grabbed_by_host(TestPorts.at(32161))
	var session: Node = _sessions[0]
	var id := item.item_id()
	assert_int(session.grabs.holder_of(id)).is_equal(1)
	# Called during a physics frame, so the swap happens once the frame's callbacks are over.
	assert_bool(session.change_level(&"test_room")).is_true()
	await await_idle_frame()
	assert_str(String(session.current_level_id())).is_equal("test_room")
	assert_int(session.grabs.holder_of(id)).is_equal(0)
	assert_int(session.grabs.item_in_hand(1, 1)).is_equal(0)
	await _physics_steps(1)
	for room_item: Grabbable in _items(session):
		assert_bool(room_item.is_held()).is_false()


func test_level_change_leaves_grabbers_empty() -> void:
	await _grabbed_by_host(TestPorts.at(32162))
	var session: Node = _sessions[0]
	assert_bool(session.change_level(&"test_room")).is_true()
	await _physics_steps(1)
	var grabbers: Array = session.get_body(1).find_children("*", "Area3D", true, false).filter(
			func(n: Node) -> bool: return n is HandGrabber)
	assert_int(grabbers.size()).is_equal(2)
	for grabber: HandGrabber in grabbers:
		assert_object(grabber.held_item()).is_null()


func test_hand_grabber_follows_items_freed_or_added_at_runtime() -> void:
	var session := _hosted(TestPorts.at(32158))
	var body: Player = session.get_body(1)
	var grabber := body.get_node("XROrigin3D/RightController/HandGrabber") as HandGrabber
	var level: Level = session.get_level()
	assert_object(grabber.held_item()).is_null()
	var first: Grabbable = _items(session)[0]
	first.free()
	await _physics_steps(2)
	assert_object(grabber.held_item()).is_null()

	var added: Grabbable = (load("res://items/cube/cube.tscn") as PackedScene).instantiate()
	added.name = "Added"
	level.add_child(added)
	added.global_position = Vector3(0, 0.975, 0)
	await _put_hand_at(body, 1, added.global_position)
	await _physics_steps(2)
	grabber.grip_pressed()
	await _physics_steps(1)
	assert_object(grabber.held_item()).is_same(added)
	grabber.grip_released()
	await _physics_steps(1)
	assert_object(grabber.held_item()).is_null()
	assert_bool(added.is_held()).is_false()


func test_test_room_has_two_cubes_on_the_floor_then_a_gun() -> void:
	var session := _hosted(TestPorts.at(32163))
	assert_bool(session.change_level(&"test_room")).is_true()
	var items := _items(session)
	var names: Array[String] = []
	for item: Grabbable in items:
		names.append(String(item.name))
	assert_array(names).is_equal(["Cube1", "Cube2", "Gun"])
	items = items.slice(0, 2)
	for item: Grabbable in items:
		assert_float(item.global_position.y).is_equal_approx(0.075, 0.01)
	assert_float(items[0].global_position.distance_to(items[1].global_position)).is_greater_equal(0.3)


func test_leave_clears_grabs() -> void:
	var item := await _grabbed_by_host(TestPorts.at(32164))
	var session: Node = _sessions[0]
	var id := item.item_id()
	# Out of the physics frame _grabbed_by_host() ends in, where leave() waits for the frame to end.
	await await_idle_frame()
	session.leave()
	assert_int(session.grabs.holder_of(id)).is_equal(0)


func test_hand_grabber_grabs_nearest_and_releases() -> void:
	var session := _hosted(TestPorts.at(32165))
	var body: Player = session.get_body(1)
	var grabber := body.get_node_or_null("XROrigin3D/RightController/HandGrabber") as HandGrabber
	assert_object(grabber).is_not_null()
	assert_int(grabber.hand_index).is_equal(1)
	var item: Grabbable = _items(session)[0]
	await _put_hand_at(body, 1, item.global_position + Vector3(0, 0.05, 0))
	await _physics_steps(2)
	assert_object(grabber.nearest_grabbable()).is_same(item)
	grabber.grip_pressed()
	await _physics_steps(1)
	assert_object(grabber.held_item()).is_same(item)
	assert_bool(item.is_held_by_local()).is_true()
	grabber.grip_released()
	await _physics_steps(1)
	assert_object(grabber.held_item()).is_null()
	assert_bool(item.is_held()).is_false()


func test_is_resting_before_ready_is_false() -> void:
	var log := TestErrorLog.start()
	var item: Grabbable = auto_free(Grabbable.new())
	var resting := item.is_resting()
	log.stop()
	assert_bool(resting).is_false()
	assert_array(log.errors()).is_empty()
