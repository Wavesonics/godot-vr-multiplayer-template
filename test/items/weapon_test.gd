extends SessionHarness

## The test room's deathmatch would end the round at the first kill, so these run in a copy of the
## test room without a game mode.
const WEAPON_LEVEL_PATH := "res://test/items/weapon_level.tscn"
const WEAPON_LAST_LEVEL_PATH := "res://test/items/weapon_last_level.tscn"

var _registry: LevelRegistry = null
var _ada: Node = null
var _bob: Node = null
var _ada_id: int = 0
var _bob_id: int = 0
var _all: Array[Node] = []


func before_test() -> void:
	_registry = LevelRegistry.new()
	for pair: Array in [[&"lobby", "res://levels/lobby/lobby.tscn"], [&"weapons", WEAPON_LEVEL_PATH]]:
		var entry := LevelEntry.new()
		entry.id = pair[0]
		entry.scene_path = pair[1]
		_registry.entries.append(entry)


func _new_session() -> Node:
	var session := super()
	session.level_registry = _registry
	return session


func _begin(port: int, level: StringName = &"weapons",
		names: Array[String] = ["Ada", "Bob"] as Array[String]) -> Array[Node]:
	var clients := await _start(port, names, level)
	_ada = clients[0]
	_bob = clients[1]
	_ada_id = _id(_ada)
	_bob_id = _id(_bob)
	_all = [_server()]
	_all.append_array(clients)
	return clients


func _thing(session: Node, item_name: String) -> Grabbable:
	return session.get_level().get_node(item_name) as Grabbable


func _weapon(session: Node, item_name: String) -> Weapon:
	return _thing(session, item_name).get_node("Weapon") as Weapon


func _health(session: Node, peer_id: int) -> int:
	return session.get_player(peer_id).health


func _healths(peer_id: int) -> Array[int]:
	var result: Array[int] = []
	for session: Node in _all:
		result.append(_health(session, peer_id))
	return result


func _holds(session: Node, item_name: String) -> void:
	var server_item := _thing(_server(), item_name)
	await _put_hand_at(session, 1, server_item.global_position + Vector3(0, 0.3, 0))
	_thing(session, item_name).request_grab(1)
	await _settle()
	assert_int(_server().grabs.holder_of(server_item.item_id())).is_equal(_id(session))


## Fires `session`'s gun, which points at no one, and reports a hit on `victim` as the shot's own.
func _shoot_at(session: Node, victim: int) -> void:
	_thing(session, "Gun").request_use()
	_weapon(session, "Gun").report_hit(victim)


## Moves `session`'s player so its feet are at `feet`, and waits until every other session's smoothed
## view of its head has caught up. Off the floor a rig falls, so only horizontal distances are checked.
func _move_player(session: Node, feet: Vector3) -> void:
	var peer := _id(session)
	_own_body(session).teleport(Transform3D(Basis.IDENTITY, feet))
	var flat := func(a: Vector3, b: Vector3) -> float: return Vector2(a.x - b.x, a.z - b.z).length()
	var caught_up := func() -> bool:
		var own := _own_body(session).head().global_position
		if flat.call(own, feet) >= 0.3:
			return false
		for other: Node in _all:
			var seen: Vector3 = other.get_body(peer).head().global_position
			if flat.call(seen, own) >= 0.05:
				return false
		return true
	await _poll(caught_up)
	assert_bool(caught_up.call()).is_true()


func _touches(blade: Blade, peer: int) -> bool:
	return blade.get_overlapping_areas().any(func(a: Area3D) -> bool: return a is Hurtbox and (a as Hurtbox).peer_id() == peer)


func test_hit_damages_victim() -> void:
	await _begin(TestPorts.at(32300))
	await _holds(_ada, "Gun")
	var landed: Array = []
	_weapon(_server(), "Gun").hit_landed.connect(func(a: int, v: int) -> void: landed.append([a, v]))
	_shoot_at(_ada, _bob_id)
	await _settle()
	assert_array(_healths(_bob_id)).is_equal([75, 75, 75])
	assert_array(landed).is_equal([[_ada_id, _bob_id]])


func test_four_hits_kill() -> void:
	await _begin(TestPorts.at(32301))
	await _holds(_ada, "Gun")
	for i: int in 4:
		_shoot_at(_ada, _bob_id)
		await _seconds(0.3)
	await _settle()
	for session: Node in _all:
		assert_bool(session.get_player(_bob_id).alive).is_false()
		assert_int(session.get_player(_ada_id).kills).is_equal(1)


## Each bad request follows a fresh shot of Ada's, so only the rule named fails it.
func test_hits_a_client_cannot_make() -> void:
	await _begin(TestPorts.at(32302))
	await _holds(_ada, "Gun")
	var server := _server()
	var ada_item := _thing(_ada, "Gun")
	var ada_gun := _weapon(_ada, "Gun")
	var serial: int = _ada.get_level().serial
	var log := TestErrorLog.start()

	ada_item.request_use()
	ada_gun._ask_hit.rpc_id(1, serial, 9999)
	await _seconds(0.3)
	ada_item.request_use()
	ada_gun._ask_hit.rpc_id(1, serial - 1, _bob_id)
	await _seconds(0.3)
	ada_item.request_use()
	_weapon(_bob, "Gun")._ask_hit.rpc_id(1, serial, _ada_id)
	await _seconds(0.3)
	assert_array(_healths(_ada_id)).is_equal([100, 100, 100])
	assert_array(_healths(_bob_id)).is_equal([100, 100, 100])

	server.get_player(_bob_id).alive = false
	ada_item.request_use()
	ada_gun._ask_hit.rpc_id(1, serial, _bob_id)
	await _seconds(0.3)
	assert_int(_health(server, _bob_id)).is_equal(100)
	server.get_player(_bob_id).alive = true

	var near := _feet(_own_body(_bob))
	var gun_at := _thing(server, "Gun").global_position
	await _move_player(_bob, Vector3(gun_at.x + 60.0, 0, gun_at.z))
	ada_item.request_use()
	ada_gun._ask_hit.rpc_id(1, serial, _bob_id)
	await _settle()
	assert_int(_health(server, _bob_id)).is_equal(100)
	await _move_player(_bob, near)

	await _seconds(0.3)
	ada_item.request_use()
	ada_item.request_release(Vector3.ZERO, Vector3.ZERO)
	ada_gun._ask_hit.rpc_id(1, serial, _bob_id)
	await _settle()
	assert_int(server.grabs.holder_of(_thing(server, "Gun").item_id())).is_equal(0)
	log.stop()
	assert_array(_healths(_ada_id)).is_equal([100, 100, 100])
	assert_array(_healths(_bob_id)).is_equal([100, 100, 100])
	assert_array(log.errors()).is_empty()


func test_gun_hit_without_a_use_does_nothing() -> void:
	await _begin(TestPorts.at(32309))
	await _holds(_ada, "Gun")
	_weapon(_ada, "Gun")._ask_hit.rpc_id(1, _ada.get_level().serial, _bob_id)
	_weapon(_ada, "Gun").report_hit(_bob_id)
	await _settle()
	assert_array(_healths(_bob_id)).is_equal([100, 100, 100])


func test_one_use_allows_one_hit() -> void:
	await _begin(TestPorts.at(32310))
	await _holds(_ada, "Gun")
	_shoot_at(_ada, _bob_id)
	# Past the hit spacing, inside the use window.
	await _seconds(0.25)
	_weapon(_ada, "Gun").report_hit(_bob_id)
	await _settle()
	assert_array(_healths(_bob_id)).is_equal([75, 75, 75])


func test_an_old_use_allows_no_hit() -> void:
	await _begin(TestPorts.at(32311))
	await _holds(_ada, "Gun")
	_thing(_ada, "Gun").request_use()
	await _seconds(Weapon.USE_WINDOW + 0.1)
	_weapon(_ada, "Gun").report_hit(_bob_id)
	await _settle()
	assert_array(_healths(_bob_id)).is_equal([100, 100, 100])


func test_sword_hit_rate_is_capped() -> void:
	await _begin(TestPorts.at(32303), &"lobby")
	await _holds(_ada, "Sword")
	var serial: int = _ada.get_level().serial
	for i: int in 10:
		_weapon(_ada, "Sword")._ask_hit.rpc_id(1, serial, _bob_id)
	await _settle()
	assert_array(_healths(_bob_id)).is_equal([66, 66, 66])


func test_sword_needs_a_real_swing() -> void:
	await _begin(TestPorts.at(32304), &"lobby")
	await _holds(_ada, "Sword")
	var blade := _thing(_ada, "Sword").get_node("Blade") as Blade
	assert_bool(blade.try_hit(_bob_id, 1.0)).is_false()
	await _settle()
	assert_int(_health(_server(), _bob_id)).is_equal(100)
	assert_bool(blade.try_hit(_bob_id, 3.0)).is_true()
	assert_bool(blade.try_hit(_bob_id, 3.0)).is_false()
	await _settle()
	assert_array(_healths(_bob_id)).is_equal([66, 66, 66])


func test_sword_cannot_hit_its_holder() -> void:
	await _begin(TestPorts.at(32305), &"lobby")
	await _holds(_ada, "Sword")
	var blade := _thing(_ada, "Sword").get_node("Blade") as Blade
	assert_bool(blade.try_hit(_ada_id, 3.0)).is_false()


## The server refuses a sword hit on its holder too.
func test_server_refuses_a_sword_hit_on_its_holder() -> void:
	await _begin(TestPorts.at(32316), &"lobby")
	await _holds(_ada, "Sword")
	_weapon(_ada, "Sword")._ask_hit.rpc_id(1, _ada.get_level().serial, _ada_id)
	await _settle()
	assert_array(_healths(_ada_id)).is_equal([100, 100, 100])


func test_sword_out_of_reach_is_refused() -> void:
	await _begin(TestPorts.at(32306), &"lobby")
	await _holds(_ada, "Sword")
	var sword_at := _thing(_server(), "Sword").global_position
	await _move_player(_bob, Vector3(sword_at.x + 5.0, 0, sword_at.z))
	_weapon(_ada, "Sword")._ask_hit.rpc_id(1, _ada.get_level().serial, _bob_id)
	await _settle()
	assert_array(_healths(_bob_id)).is_equal([100, 100, 100])


func test_blade_does_not_touch_a_dead_player() -> void:
	await _begin(TestPorts.at(32312), &"lobby")
	await _holds(_ada, "Sword")
	var blade := _thing(_ada, "Sword").get_node("Blade") as Blade
	var hand := _own_body(_ada).hand(1).global_position
	await _move_player(_bob, Vector3(hand.x, 0, hand.z - 0.5))
	await _poll(_touches.bind(blade, _bob_id))
	assert_bool(_touches(blade, _bob_id)).is_true()
	assert_bool(_server().lives.damage(_bob_id, 100, _ada_id)).is_true()
	await _poll(func() -> bool: return not _touches(blade, _bob_id))
	assert_bool(_touches(blade, _bob_id)).is_false()


func test_shot_hits_the_player_the_gun_points_at() -> void:
	await _begin(TestPorts.at(32307))
	await _holds(_ada, "Gun")
	var bob_torso: Vector3 = _ada.get_body(_bob_id).torso().global_position
	var hand: Vector3 = _own_body(_ada).hand(1).global_position
	TestHands.aim(_own_body(_ada), 1, hand, bob_torso)
	await _seconds(0.3)
	var shots: Array[int] = [0, 0, 0]
	for i: int in _all.size():
		_thing(_all[i], "Gun").used.connect(func(_peer: int) -> void: shots[i] += 1)
	_thing(_ada, "Gun").request_use()
	await _settle()
	assert_array(shots).is_equal([1, 1, 1])
	assert_array(_healths(_bob_id)).is_equal([75, 75, 75])
	assert_array(_healths(_ada_id)).is_equal([100, 100, 100])


## Cal stands between Ada and Bob. Alive, he takes the shot; dead, it passes through him to Bob.
func test_a_dead_player_does_not_stop_a_shot() -> void:
	var clients := await _begin(TestPorts.at(32313), &"weapons", ["Ada", "Bob", "Cal"] as Array[String])
	var cal: Node = clients[2]
	var cal_id := _id(cal)
	await _holds(_ada, "Gun")
	var hand := _own_body(_ada).hand(1).global_position
	var bob_feet := Vector3(hand.x + 3.0, 0, hand.z)
	await _move_player(_bob, bob_feet)
	await _move_player(cal, bob_feet + Vector3(-1.5, 0, 0))
	var bob_torso: Vector3 = _ada.get_body(_bob_id).torso().global_position
	var muzzle_rise := Vector3(0, 0.065, 0)
	var from := Vector3(hand.x, bob_torso.y, hand.z) - muzzle_rise
	TestHands.aim(_own_body(_ada), 1, from, bob_torso - muzzle_rise)
	await _seconds(0.3)

	_thing(_ada, "Gun").request_use()
	await _settle()
	assert_int(_health(_server(), cal_id)).is_equal(75)
	assert_int(_health(_server(), _bob_id)).is_equal(100)

	assert_bool(_server().lives.damage(cal_id, 100, _bob_id)).is_true()
	await _poll(func() -> bool: return not _ada.get_player(cal_id).alive)
	await _settle()
	_thing(_ada, "Gun").request_use()
	await _settle()
	assert_array(_healths(_bob_id)).is_equal([75, 75, 75, 75])


## Ada's gun, held 1.4 m out from her chest, points back at it. Her rig's capsule, held still halfway
## along and put on the world layer as any part of a body there would be, stands in the shot's way; it
## is passed over and the shot hits her torso. Only the rig's physics processing stops: a disabled body
## leaves the physics space.
func _aim_at_own_torso(session: Node) -> void:
	var body := _own_body(session)
	var torso := body.torso().global_position
	var out := Vector3.FORWARD
	TestHands.aim(body, 1, torso + out * 1.4, torso)
	TestHands.place_head(body, body.head().global_position)
	var rig := body.get_node_or_null("XROrigin3D/PlayerBody") as CollisionObject3D
	if rig != null:
		rig.set_physics_process(false)
		rig.collision_layer |= Player.WORLD_LAYER
		rig.global_position = Vector3(torso.x, 0.0, torso.z) + out * 0.7
	await _seconds(0.3)
	if rig != null:
		var muzzle := _thing(session, "Gun").get_node("Gun/Muzzle") as Node3D
		var query := PhysicsRayQueryParameters3D.create(muzzle.global_position, torso, Player.WORLD_LAYER)
		assert_object(body.get_world_3d().direct_space_state.intersect_ray(query).get("collider")).is_same(rig)


func test_a_gun_can_shoot_its_holder() -> void:
	await _begin(TestPorts.at(32317))
	await _holds(_ada, "Gun")
	var died: Array = []
	_server().lives.player_died.connect(func(victim: int, killer: int) -> void: died.append([victim, killer]))
	await _aim_at_own_torso(_ada)
	_thing(_ada, "Gun").request_use()
	await _settle()
	assert_array(_healths(_ada_id)).is_equal([75, 75, 75])
	assert_array(_healths(_bob_id)).is_equal([100, 100, 100])
	# A self-kill scores as a fall does: a death, and no kill for anyone.
	for i: int in 3:
		await _seconds(0.3)
		_thing(_ada, "Gun").request_use()
	await _settle()
	assert_array(died).is_equal([[_ada_id, _ada_id]])
	for session: Node in _all:
		assert_bool(session.get_player(_ada_id).alive).is_false()
		assert_int(session.get_player(_ada_id).deaths).is_equal(1)
		assert_int(session.get_player(_ada_id).kills).is_equal(0)
		assert_int(session.get_player(_bob_id).kills).is_equal(0)


## Puts the holder's gun so its muzzle is at `at`, pointing along `direction`, and the head where it is.
func _muzzle_at(session: Node, at: Vector3, direction: Vector3) -> Node3D:
	var body := _own_body(session)
	var head := body.head().global_position
	var muzzle := _thing(session, "Gun").get_node("Gun/Muzzle") as Node3D
	var hand := at
	for i: int in 2:
		TestHands.aim(body, 1, hand, hand + direction)
		TestHands.place_head(body, head)
		await _seconds(0.3)
		hand += at - muzzle.global_position
	return muzzle


## A gun to the temple: the muzzle inside Ada's head hurtbox counts as a hit on her head.
func test_a_muzzle_inside_the_holders_head_hits_them() -> void:
	await _begin(TestPorts.at(32319))
	await _holds(_ada, "Gun")
	var head_box := _own_body(_ada).head().get_node("Hurtbox") as Hurtbox
	var right := _own_body(_ada).head().global_basis.x
	var temple := head_box.global_position + right * 0.1
	var muzzle := await _muzzle_at(_ada, temple, -right)
	assert_float(muzzle.global_position.distance_to(head_box.global_position)).is_less(0.13)
	_thing(_ada, "Gun").request_use()
	await _settle()
	assert_array(_healths(_ada_id)).is_equal([75, 75, 75])
	assert_array(_healths(_bob_id)).is_equal([100, 100, 100])


## A gun held to the face to aim: the muzzle inside Ada's head, pointing out at Bob, hits Bob only.
func test_a_muzzle_inside_the_holders_head_pointing_out_hits_the_target() -> void:
	await _begin(TestPorts.at(32321))
	await _holds(_ada, "Gun")
	var head_box := _own_body(_ada).head().get_node("Hurtbox") as Hurtbox
	var right := _own_body(_ada).head().global_basis.x
	right.y = 0.0
	right = right.normalized()
	var ada_head := head_box.global_position
	await _move_player(_bob, Vector3(ada_head.x, 0, ada_head.z) + right * 3.0)
	var bob_head: Vector3 = _ada.get_body(_bob_id).head().global_position
	var cheek := ada_head + right * 0.08
	var muzzle := await _muzzle_at(_ada, cheek, bob_head - cheek)
	assert_float(muzzle.global_position.distance_to(head_box.global_position)).is_less(0.13)
	_thing(_ada, "Gun").request_use()
	await _settle()
	assert_array(_healths(_ada_id)).is_equal([100, 100, 100])
	assert_array(_healths(_bob_id)).is_equal([75, 75, 75])


## Held where a hand rests, half a metre below and in front of the head, pointing ahead: never a self-hit.
func test_a_gun_held_normally_never_hits_its_holder() -> void:
	await _begin(TestPorts.at(32320))
	await _holds(_ada, "Gun")
	var head := _own_body(_ada).head()
	var forward := -head.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var at := head.global_position + Vector3.DOWN * 0.5 + forward * 0.35 + head.global_basis.x * 0.2
	await _muzzle_at(_ada, at, forward)
	for i: int in 3:
		_thing(_ada, "Gun").request_use()
		await _seconds(0.3)
	await _settle()
	assert_array(_healths(_ada_id)).is_equal([100, 100, 100])


## With its muzzle inside Ada's torso, a shot at Bob goes out of her and hits him.
func test_a_muzzle_inside_the_holder_does_not_hit_them() -> void:
	await _begin(TestPorts.at(32318))
	await _holds(_ada, "Gun")
	var body := _own_body(_ada)
	var torso := body.torso().global_position
	var muzzle := _thing(_ada, "Gun").get_node("Gun/Muzzle") as Node3D
	var bob_torso: Vector3 = _ada.get_body(_bob_id).torso().global_position
	TestHands.aim(body, 1, torso, bob_torso)
	TestHands.place_head(body, body.head().global_position)
	await _seconds(0.3)
	var hurtbox_center := body.torso().get_node("Hurtbox").global_position as Vector3
	assert_float(muzzle.global_position.distance_to(hurtbox_center)).is_less(0.2)
	_thing(_ada, "Gun").request_use()
	await _settle()
	assert_array(_healths(_ada_id)).is_equal([100, 100, 100])
	assert_array(_healths(_bob_id)).is_equal([75, 75, 75])


func test_player_host_shot_hits_the_player_the_gun_points_at() -> void:
	await _player_host_shot(TestPorts.at(32308), "Gun")


## The Weapon records the use before the gun reports the hit, whatever the order of their nodes.
func test_player_host_shot_lands_with_the_weapon_after_the_gun() -> void:
	var entry := LevelEntry.new()
	entry.id = &"weapon_last"
	entry.scene_path = WEAPON_LAST_LEVEL_PATH
	_registry.entries.append(entry)
	await _player_host_shot(TestPorts.at(32315), "WeaponLastGun", &"weapon_last")


func _player_host_shot(port: int, gun_name: String, level: StringName = &"weapons") -> void:
	var host := _new_session()
	host.start_level = level
	assert_int(host.host(port, false)).is_equal(OK)
	var ada := _new_session()
	assert_int(ada.join("127.0.0.1", port, "Ada")).is_equal(OK)
	var ada_id := _id(ada)
	await _poll(func() -> bool: return ada.get_body(1) != null and ada.get_body(ada_id) != null)
	await _settle()
	await _put_hand_at(host, 1, _thing(host, gun_name).global_position + Vector3(0, 0.3, 0))
	_thing(host, gun_name).request_grab(1)
	await _settle()
	assert_int(host.grabs.holder_of(_thing(host, gun_name).item_id())).is_equal(1)
	var hand: Vector3 = host.get_body(1).hand(1).global_position
	TestHands.aim(host.get_body(1), 1, hand, host.get_body(ada_id).torso().global_position)
	await _seconds(0.3)
	var shots: Array[int] = [0, 0]
	_thing(host, gun_name).used.connect(func(_peer: int) -> void: shots[0] += 1)
	_thing(ada, gun_name).used.connect(func(_peer: int) -> void: shots[1] += 1)
	_thing(host, gun_name).request_use()
	await _settle()
	assert_array(shots).is_equal([1, 1])
	assert_int(_health(host, ada_id)).is_equal(75)
	assert_int(_health(ada, ada_id)).is_equal(75)


## Ada holds the sword far from Bob and makes her copy claim it is on Bob's head. The hit is sent
## from the server's `synchronized` handler for that forged transform, so it is judged before the
## server's next physics step puts the item back on Ada's hand: the ordering a real attacker has to
## win by chance.
func test_hit_range_ignores_the_holders_claimed_item_transform() -> void:
	await _begin(TestPorts.at(32314), &"lobby")
	await _holds(_ada, "Sword")
	var sword_at := _thing(_server(), "Sword").global_position
	await _move_player(_bob, Vector3(sword_at.x + 8.0, 0, sword_at.z))
	var bob_head: Vector3 = _server().get_body(_bob_id).head().global_position
	var ada_sword := _thing(_ada, "Sword")
	ada_sword.set_physics_process(false)
	ada_sword.global_transform = Transform3D(Basis.IDENTITY, bob_head)
	var server_sword := _thing(_server(), "Sword")
	var judged: Array[bool] = []
	var on_sync := func() -> void:
		if judged.is_empty() and server_sword.global_position.distance_to(bob_head) < 0.01:
			judged.append(true)
			_weapon(_server(), "Sword")._server_hit(_ada_id, _bob_id)
	server_sword.get_node("Synchronizer").synchronized.connect(on_sync)
	await _poll(func() -> bool: return not judged.is_empty())
	assert_array(judged).is_equal([true])
	await _settle()
	assert_array(_healths(_bob_id)).is_equal([100, 100, 100])
