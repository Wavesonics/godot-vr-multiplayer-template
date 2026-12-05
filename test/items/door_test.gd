extends SessionHarness

const DOOR_LEVEL_PATH := "res://test/items/door_level.tscn"

var _registry: LevelRegistry = null
var _ada: Node = null
var _bob: Node = null
var _all: Array[Node] = []
var _opened: Dictionary[Node, int] = {}


func _new_session() -> Node:
	var session := super()
	session.level_registry = _registry
	return session


func _begin(port: int) -> void:
	_registry = LevelRegistry.new()
	var entry := LevelEntry.new()
	entry.id = &"door"
	entry.scene_path = DOOR_LEVEL_PATH
	_registry.entries.append(entry)
	var clients := await _start(port, ["Ada", "Bob"] as Array[String], &"door")
	_ada = clients[0]
	_bob = clients[1]
	_all = [_server()]
	_all.append_array(clients)
	for session: Node in _all:
		_count_opened(session)


func _count_opened(session: Node) -> void:
	_opened[session] = 0
	_door(session).opened.connect(func() -> void: _opened[session] += 1)


func _door(session: Node) -> Door:
	return session.get_level().get_node("Door") as Door


func _key(session: Node, key_name: String) -> DoorKey:
	return session.get_level().get_node(key_name) as DoorKey


func _lock_at() -> Vector3:
	return _door(_server()).get_node("Lock").global_position


func _opens() -> Array[bool]:
	var result: Array[bool] = []
	for session: Node in _all:
		result.append(_door(session).open)
	return result


func _polling() -> Array[bool]:
	var result: Array[bool] = []
	for session: Node in _all:
		result.append(_door(session).is_physics_processing())
	return result


func _holds(session: Node, key_name: String) -> void:
	var server_key := _key(_server(), key_name)
	await _put_hand_at(session, 1, server_key.global_position + Vector3(0, 0.3, 0))
	_key(session, key_name).request_grab(1)
	await _settle()
	assert_int(_server().grabs.holder_of(server_key.item_id())).is_equal(_id(session))


## Waits until the server's copy of the key is within `radius` of `at`, as the server's view of the
## holder's hand is smoothed.
func _server_key_near(key_name: String, at: Vector3, radius: float) -> void:
	var near := func() -> bool: return _key(_server(), key_name).global_position.distance_to(at) < radius
	await _poll(near)
	assert_bool(near.call()).is_true()


func test_key_fits() -> void:
	assert_bool(Door.key_fits(&"key", &"key", true, 0.25)).is_true()
	assert_bool(Door.key_fits(&"other", &"key", true, 0.25)).is_false()
	assert_bool(Door.key_fits(&"key", &"key", false, 0.25)).is_false()
	assert_bool(Door.key_fits(&"key", &"key", true, 0.26)).is_false()
	assert_bool(Door.key_fits(&"key", &"key", true, NAN)).is_false()
	assert_bool(Door.key_fits(&"key", &"key", true, INF)).is_false()
	assert_bool(Door.key_fits(&"key", &"key", true, -INF)).is_false()


func test_held_key_opens_the_door_for_everyone() -> void:
	await _begin(TestPorts.at(32400))
	assert_array(_opens()).is_equal([false, false, false])
	assert_array(_polling()).is_equal([true, false, false])
	await _holds(_ada, "Key")
	await _put_hand_at(_ada, 1, _lock_at())
	await _poll(func() -> bool: return _opens().all(func(o: bool) -> bool: return o))
	await _settle()
	assert_array(_opens()).is_equal([true, true, true])
	assert_array(_polling()).is_equal([false, false, false])
	for session: Node in _all:
		assert_int(_opened[session]).is_equal(1)
		assert_float(_door(session).get_node("Panel").position.y).is_equal_approx(1.05 + Door.RISE, 0.001)


func test_wrong_key_and_thrown_key_do_not_open() -> void:
	await _begin(TestPorts.at(32401))
	var lock := _lock_at()
	await _holds(_ada, "OtherKey")
	await _put_hand_at(_ada, 1, lock)
	await _server_key_near("OtherKey", lock, 0.05)
	await _seconds(0.3)
	assert_array(_opens()).is_equal([false, false, false])
	_key(_ada, "OtherKey").request_release(Vector3.ZERO, Vector3.ZERO)
	await _settle()

	# Let go above the lock, out of reach of it, so the key falls onto the ledge under the lock.
	await _holds(_ada, "Key")
	await _put_hand_at(_ada, 1, lock + Vector3(0, 0.4, 0))
	await _server_key_near("Key", lock + Vector3(0, 0.4, 0), 0.05)
	_key(_ada, "Key").request_release(Vector3.ZERO, Vector3.ZERO)
	await _settle()
	assert_bool(_key(_server(), "Key").is_held()).is_false()
	await _server_key_near("Key", lock, Door.LOCK_RADIUS)
	await _seconds(0.5)
	assert_array(_opens()).is_equal([false, false, false])
	for session: Node in _all:
		assert_int(_opened[session]).is_equal(0)


func test_late_joiner_sees_the_open_door() -> void:
	await _begin(TestPorts.at(32402))
	await _holds(_ada, "Key")
	await _put_hand_at(_ada, 1, _lock_at())
	await _poll(func() -> bool: return _door(_server()).open)
	assert_bool(_door(_server()).open).is_true()

	var cy := _new_session()
	var cy_opened: Array[int] = [0]
	cy.get_node("LevelRoot").child_entered_tree.connect(func(level: Node) -> void:
		var door := level.get_node_or_null("Door") as Door
		if door != null:
			door.opened.connect(func() -> void: cy_opened[0] += 1))
	assert_int(cy.join("127.0.0.1", TestPorts.at(32402), "Cy")).is_equal(OK)
	await _poll(func() -> bool: return cy.get_level() != null and _door(cy).open)
	assert_bool(_door(cy).open).is_true()
	# Snapped open, not sliding. The panel is an AnimatableBody3D, which takes its new position on the
	# next physics step.
	for i: int in 3:
		await get_tree().physics_frame
	var top: float = _door(_server()).get_node("Panel").position.y
	assert_float(_door(cy).get_node("Panel").position.y).is_equal_approx(top, 0.001)
	await _poll(func() -> bool: return cy.get_body(_id(cy)) != null)
	await _settle()
	assert_float(_door(cy).get_node("Panel").position.y).is_equal_approx(top, 0.001)
	assert_int(cy_opened[0]).is_equal(1)
	assert_bool(_door(cy).is_physics_processing()).is_false()


func test_client_cannot_open_the_door() -> void:
	await _begin(TestPorts.at(32403))
	_door(_ada).open = true
	await _seconds(0.5)
	assert_bool(_door(_server()).open).is_false()
	assert_bool(_door(_bob).open).is_false()


## Ada holds the key far from the lock and makes her copy claim it is in the lock. The door's poll
## is run from the server's `synchronized` handler for that forged transform, before the next physics
## step puts the key back on Ada's hand, so the door judges the transform the holder claimed.
func test_key_claimed_at_the_lock_from_afar_does_not_open() -> void:
	await _begin(TestPorts.at(32404))
	await _holds(_ada, "Key")
	var lock := _lock_at()
	assert_float(_own_body(_ada).hand(1).global_position.distance_to(lock)).is_greater(2.0)
	var ada_key := _key(_ada, "Key")
	ada_key.set_physics_process(false)
	ada_key.global_transform = Transform3D(Basis.IDENTITY, lock)
	var server_key := _key(_server(), "Key")
	var judged: Array[bool] = []
	server_key.get_node("Synchronizer").synchronized.connect(func() -> void:
		if judged.is_empty() and server_key.global_position.distance_to(lock) < 0.01:
			judged.append(true)
			_door(_server())._physics_process(0.0))
	await _poll(func() -> bool: return not judged.is_empty())
	assert_array(judged).is_equal([true])
	await _seconds(0.3)
	assert_array(_opens()).is_equal([false, false, false])
	for session: Node in _all:
		assert_int(_opened[session]).is_equal(0)
