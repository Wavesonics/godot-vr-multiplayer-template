extends GdUnitTestSuite

## Randomized check of the hand-holding invariant: Ada opens and closes both grips near one cube and
## moves her hands in and out of the server's reach, Bob opens and closes his right grip on the same
## cube, and the test polls both clients and the server by hand in random order, so requests and
## replies interleave in many different ways. Once the cube is settled on both clients: an open hand
## holds nothing on any peer; a closed hand that the server says holds the cube still holds it; at
## most one hand holds it; both clients, the server item and the arbiter agree on holder and hand.
## Also, as it happens: the server never lets the cube go from a hand more often than that hand was
## opened.
## Base seed: GRAB_ORDER_SEED in the environment (default 1000); sequences use base, base + 1, ...
## Count: GRAB_FUZZ_SEQUENCES in the environment (default DEFAULT_SEQUENCES; 200 for a thorough run).

const SESSION_SCENE := preload("res://net/session.tscn")
const DEFAULT_SEQUENCES := 30
const STEPS := 24
var test_port := TestPorts.at(32190)
## Outside the 1 m reach from the cube's spot on the table, even with the hand clamped to arm's reach.
const AWAY := Vector3(0, 0, 1.6)
const BOB_HAND := 1

var _sessions: Array[Node] = []


## Headless runs keep the local rig too (see Player.keep_rig_headless).
func before() -> void:
	Player.keep_rig_headless = true


func after() -> void:
	Player.keep_rig_headless = false


## Each session gets its own physics world, or every peer's copy of a cube would collide with the others.
func _new_session() -> Node:
	var world := SubViewport.new()
	world.name = "World%d" % _sessions.size()
	world.own_world_3d = true
	add_child(world)
	var session: Node = SESSION_SCENE.instantiate()
	session.voice_devices = false
	session.advertise_lan = false
	session.name = "Session%d" % _sessions.size()
	get_tree().set_multiplayer(SceneMultiplayer.new(), NodePath("%s/%s/%s" % [get_path(), world.name, session.name]))
	world.add_child(session)
	_sessions.append(session)
	return session


func after_test() -> void:
	get_tree().multiplayer_poll = true
	for session: Node in _sessions:
		session.leave()
	# Two frames: a test that ends on a timer resumes mid-frame, and queued frees need a full frame.
	await await_idle_frame()
	await await_idle_frame()
	for session: Node in _sessions:
		var path := session.get_path()
		var world := session.get_parent()
		session.free()
		world.free()
		get_tree().set_multiplayer(null, path)
	_sessions.clear()


func _physics_steps(count: int) -> void:
	for i: int in count + 1:
		await get_tree().physics_frame


func _item(session: Node) -> Grabbable:
	return Grabbable.all_in(session.get_level())[0]


func _body(session: Node) -> Player:
	return session.get_body(session.multiplayer.get_unique_id())


func test_holding_invariant_under_random_orderings(timeout := 900000) -> void:
	var base := int(OS.get_environment("GRAB_ORDER_SEED")) if OS.has_environment("GRAB_ORDER_SEED") else 1000
	var sequences := DEFAULT_SEQUENCES
	if OS.get_environment("GRAB_FUZZ_SEQUENCES").is_valid_int():
		sequences = maxi(1, OS.get_environment("GRAB_FUZZ_SEQUENCES").to_int())
	print("GRAB_ORDER base seed ", base, ", ", sequences, " sequences")
	var server := _new_session()
	var ada := _new_session()
	var bob := _new_session()
	assert_int(server.host(test_port, true)).is_equal(OK)
	assert_int(ada.join("127.0.0.1", test_port, "Ada")).is_equal(OK)
	assert_int(bob.join("127.0.0.1", test_port, "Bob")).is_equal(OK)
	for i: int in 300:
		await await_idle_frame()
		if _body(ada) != null and _body(bob) != null:
			break
	var ada_id: int = ada.multiplayer.get_unique_id()
	var bob_id: int = bob.multiplayer.get_unique_id()
	# Slots 0 and 1 are Ada's hands, slot 2 is Bob's.
	var grabbers: Array[HandGrabber] = [TestHands.grabber(_body(ada), 0), TestHands.grabber(_body(ada), 1),
			TestHands.grabber(_body(bob), BOB_HAND)]
	var anchor := _item(server).global_position
	for slot: int in 3:
		_place(ada, bob, slot, anchor)
	await get_tree().create_timer(TestHands.LEAD).timeout
	var slot_of := func(peer: int, hand: int) -> int:
		if peer == ada_id:
			return hand
		return 2 if peer == bob_id and hand == BOB_HAND else -1
	var failures: PackedStringArray = []
	# Which slot the server has the cube in, and how often each slot let go or was opened.
	var watch := {"slot": -1, "frees": [0, 0, 0], "opens": [0, 0, 0], "problem": ""}
	_item(server).grabbed.connect(func(peer: int, hand: int) -> void:
		watch["slot"] = slot_of.call(peer, hand))
	_item(server).released.connect(func(_peer: int) -> void:
		var s: int = watch["slot"]
		watch["slot"] = -1
		if s < 0:
			return
		watch["frees"][s] += 1
		if watch["frees"][s] > watch["opens"][s] and watch["problem"] == "":
			watch["problem"] = "slot %d let go of the cube without being opened" % s)

	for n: int in sequences:
		var seed_value := base + n
		await _reset(server, ada, bob, anchor)
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var grip: Array[bool] = [false, false, false]
		var log: PackedStringArray = []
		watch["frees"] = [0, 0, 0]
		watch["opens"] = [0, 0, 0]
		watch["problem"] = ""
		get_tree().multiplayer_poll = false
		for step: int in STEPS:
			var roll := rng.randi_range(0, 12)
			var slot := rng.randi_range(0, 1)
			match roll:
				0, 1, 2, 8, 9:
					if roll >= 8:
						slot = 2
					grip[slot] = not grip[slot]
					if grip[slot]:
						grabbers[slot].grip_pressed()
					else:
						watch["opens"][slot] += 1
						grabbers[slot].grip_released()
					log.append("%s%d" % ["press" if grip[slot] else "open", slot])
				3, 4:
					ada.multiplayer.poll()
					log.append("pollA")
				10:
					bob.multiplayer.poll()
					log.append("pollB")
				5, 6:
					server.multiplayer.poll()
					log.append("pollS")
				7:
					slot = rng.randi_range(0, 2)
					var away := rng.randf() < 0.5
					_place(ada, bob, slot, anchor + (AWAY if away else Vector3.ZERO))
					log.append("%s%d" % ["away" if away else "near", slot])
				_:
					await _physics_steps(1)
					log.append("step")
		get_tree().multiplayer_poll = true
		var problem: String = await _await_settled(ada, bob)
		if problem.is_empty():
			problem = watch["problem"]
		if problem.is_empty():
			problem = _check(server, ada, bob, grip, grabbers)
		if not problem.is_empty():
			failures.append("seed %d: %s after %s" % [seed_value, problem, " ".join(log)])
		for slot: int in 3:
			if grip[slot]:
				grabbers[slot].grip_released()
		# A failed sequence can leave the cube stuck; let go of it directly so the next one starts clean.
		await _physics_steps(10)
		for client: Node in [ada, bob]:
			if _item(client).is_held_by_local():
				_item(client).request_release(Vector3.ZERO, Vector3.ZERO)
	for line: String in failures:
		print("GRAB_ORDER ", line)
	assert_array(failures).is_empty()


## Hand slot 0 or 1 is Ada's, slot 2 Bob's.
func _place(ada: Node, bob: Node, slot: int, at: Vector3) -> void:
	if slot < 2:
		TestHands.place(_body(ada), slot, at, false)
	else:
		TestHands.place(_body(bob), BOB_HAND, at, false)


## Empty once the cube has stayed settled on both clients for a while, so closed hands waiting for
## the cube have had their chance to grab it; otherwise what is wrong.
func _await_settled(ada: Node, bob: Node) -> String:
	var quiet := 0
	for i: int in 300:
		await _physics_steps(1)
		quiet = quiet + 1 if _item(ada).is_settled() and _item(bob).is_settled() else 0
		if quiet >= 12:
			return ""
	return "the cube never settled on both clients"


## Empty when the invariant holds, otherwise what is wrong.
func _check(server: Node, ada: Node, bob: Node, grip: Array[bool], grabbers: Array[HandGrabber]) -> String:
	var on_server := _item(server)
	var id := on_server.item_id()
	var holder: int = server.grabs.holder_of(id)
	var hand: int = server.grabs.hand_of(id)
	if on_server.holder_peer != holder or on_server.holder_hand != hand:
		return "server item says %d/%d, arbiter %d/%d" % [on_server.holder_peer, on_server.holder_hand, holder, hand]
	for client: Node in [ada, bob]:
		var item := _item(client)
		if item.holder_peer != holder or item.holder_hand != hand:
			return "%s's item says %d/%d, arbiter %d/%d" % [client.name, item.holder_peer, item.holder_hand, holder, hand]
	var holding := 0
	for slot: int in 3:
		var client: Node = ada if slot < 2 else bob
		var client_hand := slot if slot < 2 else BOB_HAND
		var in_hand: bool = server.grabs.item_in_hand(client.multiplayer.get_unique_id(), client_hand) == id
		var shown := grabbers[slot].held_item() != null
		if in_hand or shown:
			holding += 1
		if not grip[slot] and (in_hand or shown):
			return "open hand %d still holds the cube" % slot
		if grip[slot] and in_hand and grabbers[slot].held_item() != _item(client):
			return "closed hand %d holds the cube on the server but its grabber does not" % slot
	if holding > 1:
		return "%d hands hold the cube" % holding
	return ""


## Opens every hand, waits for quiet, and puts the cube and all hands back at the anchor, with each
## head above it so no hand is clamped short of the cube.
func _reset(server: Node, ada: Node, bob: Node, anchor: Vector3) -> void:
	get_tree().multiplayer_poll = true
	await _physics_steps(12)
	var item := _item(server)
	if not item.is_held():
		item.global_transform = Transform3D(Basis.IDENTITY, anchor)
		item.linear_velocity = Vector3.ZERO
		item.angular_velocity = Vector3.ZERO
	for body: Player in [_body(ada), _body(bob)]:
		TestHands.place_head(body, anchor + TestHands.HEAD_ABOVE_HAND)
	for slot: int in 3:
		_place(ada, bob, slot, anchor)
	await _physics_steps(6)
