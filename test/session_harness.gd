class_name SessionHarness
extends GdUnitTestSuite

## In-process sessions for network suites: a dedicated server and clients, each in its own world.

const SESSION_SCENE := preload("res://net/session.tscn")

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
	# Never the developer's microphone and speakers.
	session.voice_devices = false
	session.advertise_lan = false
	# Never a real repository: a suite that wants one points the url at a FakeRepository.
	var config := (session.config as GameConfig).duplicate() as GameConfig
	config.repository_url = ""
	session.config = config
	session.name = "Session%d" % _sessions.size()
	get_tree().set_multiplayer(SceneMultiplayer.new(), NodePath("%s/%s/%s" % [get_path(), world.name, session.name]))
	world.add_child(session)
	_sessions.append(session)
	return session


func after_test() -> void:
	get_tree().multiplayer_poll = true
	for session: Node in _sessions:
		session.menu_level = &""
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


## A dedicated server keeps the number of local rigs in the process to the clients' own (see player_test.gd).
## An empty `level` starts in the default level.
func _start(port: int, client_names: Array[String], level: StringName = &"") -> Array[Node]:
	var server := _new_session()
	server.start_level = level
	assert_int(server.host(port, true)).is_equal(OK)
	var clients: Array[Node] = []
	for player_name: String in client_names:
		var client := _new_session()
		assert_int(client.join("127.0.0.1", port, player_name)).is_equal(OK)
		clients.append(client)
	for i: int in 300:
		await await_idle_frame()
		if clients.all(func(c: Node) -> bool: return _has_all_bodies(c, clients)):
			await _settle()
			return clients
	fail("clients never got their bodies")
	return clients


func _has_all_bodies(session: Node, clients: Array[Node]) -> bool:
	for c: Node in clients:
		if session.get_body(c.multiplayer.get_unique_id()) == null:
			return false
	return true


func _server() -> Node:
	return _sessions[0]


func _id(session: Node) -> int:
	return session.multiplayer.get_unique_id()


## Sync runs on a 0.05 s interval, and idle frames in the windowed runner can be much shorter.
func _seconds(duration: float) -> void:
	await get_tree().create_timer(duration).timeout


func _settle(frames: int = 20) -> void:
	for i: int in frames:
		await await_idle_frame()


## Moves the hand, and the head with it, then waits until the server sees and trusts them.
func _put_hand_at(session: Node, hand: int, at: Vector3) -> void:
	TestHands.place(session.get_body(_id(session)), hand, at)
	await _seconds(TestHands.LEAD)


func _item(session: Node, index: int = 0) -> Grabbable:
	return Grabbable.all_in(session.get_level())[index]


func _own_body(session: Node) -> Player:
	return session.get_body(_id(session))


## The windowed runner keeps the local rig, where teleport() moves the rig's PlayerBody, not the Player.
func _feet(body: Player) -> Vector3:
	var rig := body.get_node_or_null("XROrigin3D/PlayerBody") as Node3D
	return rig.global_position if rig != null else body.global_position


## Stops `session`'s own rig, when the runner kept one (see TestScenarios.hold_rig_still()).
func _hold_rig_still(session: Node) -> void:
	var body := _own_body(session)
	if body != null:
		TestScenarios.hold_rig_still(body)


## True once `done` is, false if it is still not after `seconds`.
func _wait_seconds_for(done: Callable, seconds: float) -> bool:
	var deadline := Clock.now() + seconds
	while not done.call() and Clock.now() < deadline:
		await await_idle_frame()
	return done.call()


func _poll(done: Callable, frames: int = 300) -> void:
	for i: int in frames:
		if done.call():
			return
		await await_idle_frame()


## Each XR Tools PlayerBody collects every movement provider in the tree as it starts (into its
## private _movement_providers), so with two rigs in one process the others go on using a rig that
## leaves. The windowed runner keeps the rigs.
func _forget_rig_of(leaving: Node) -> void:
	var body: Player = leaving.get_body(_id(leaving))
	for session: Node in _sessions:
		var own: Player = session.get_body(_id(session))
		if session == leaving or own == null:
			continue
		var rig := own.get_node_or_null("XROrigin3D/PlayerBody") as XRToolsPlayerBody
		if rig != null:
			rig._movement_providers = rig._movement_providers.filter(func(p: Node) -> bool: return not body.is_ancestor_of(p))


## Before bodies are freed (a level change, say): stops their rigs and hides every provider from the
## rigs that start next, for the reason given at _forget_rig_of().
static func _retire_rigs(tree: SceneTree, bodies: Array[Player]) -> void:
	for provider: Node in tree.get_nodes_in_group("movement_providers"):
		provider.remove_from_group("movement_providers")
	for body: Player in bodies:
		var rig := body.get_node_or_null("XROrigin3D/PlayerBody")
		if rig != null:
			rig.process_mode = Node.PROCESS_MODE_DISABLED
