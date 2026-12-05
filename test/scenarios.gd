class_name TestScenarios
extends RefCounted

## Scenarios that both their own suites and test/net/mixed_rate_test.gd drive, the latter at headset
## tick rates, so there is one copy of each. They drive and report; the suites assert.

const G := 9.8
## Health a 4 m fall() leaves with the default tuning. FallTracker reads that landing as 7.5 to 9.5 m/s
## when poses reach the server up to a 60 Hz frame late (fall_tracker_test.gd's
## test_jittered_arrivals), as a client's do: each carries the head from its last physics frame.
const FOUR_METRE_FALL_HEALTH_MIN := 70
const FOUR_METRE_FALL_HEALTH_MAX := 94
## Seconds a pose or a touch may take to reach the server: a deadline, not a window.
const ARRIVAL_SECONDS := 3.0


## The windowed runner keeps the local rig, whose PlayerBody moves the origin, and the hands and head
## with it, as it settles or falls. Tests that place them to the centimetre stop it. Teleports still
## move it.
static func hold_rig_still(body: Player) -> void:
	var rig := body.get_node_or_null("XROrigin3D/PlayerBody")
	if rig != null:
		rig.process_mode = Node.PROCESS_MODE_DISABLED


static func _seconds(node: Node, duration: float) -> void:
	await node.get_tree().create_timer(duration).timeout


## Whether `done` became true within `seconds`.
static func _wait_for(node: Node, done: Callable, seconds: float = ARRIVAL_SECONDS) -> bool:
	var deadline := Clock.now() + seconds
	while not done.call() and Clock.now() < deadline:
		await node.get_tree().process_frame
	return done.call()


## Waits until the server's copy of a player has hand `index` within a centimetre of `at` and trusts
## its reach, which soon after a spawn can take until Player.EXPECTED_JUMP_WINDOW and a jump penalty
## have passed. Whether it got there.
static func server_hand_near(server_body: Player, index: int, at: Vector3) -> bool:
	var there := func() -> bool:
		return server_body.hand(index).global_position.distance_to(at) < 0.01 and server_body.reach_trusted()
	var deadline := Clock.now() + Player.EXPECTED_JUMP_WINDOW + PoseRules.JUMP_PENALTY + 1.0
	while not there.call() and Clock.now() < deadline:
		await server_body.get_tree().process_frame
	return there.call()


## Puts hand `index` at `at`, and the head above it, then waits as server_hand_near().
static func hand_settled(body: Player, server_body: Player, index: int, at: Vector3) -> bool:
	TestHands.place(body, index, at)
	await _seconds(body, TestHands.LEAD)
	return await server_hand_near(server_body, index, at)


## Puts hand `index`, pointing along -Z, so its fingertip is at `tip`, and the head above it unless
## `move_head` is false.
static func tip_at(body: Player, index: int, tip: Vector3, move_head: bool = true) -> void:
	var at := tip - TouchRules.TIP_OFFSET
	TestHands.aim(body, index, at, at + Vector3.FORWARD)
	if move_head:
		TestHands.place_head(body, at + TestHands.HEAD_ABOVE_HAND)


## tip_at(), then waits as server_hand_near().
static func tip_settled(body: Player, server_body: Player, index: int, tip: Vector3) -> bool:
	tip_at(body, index, tip)
	await _seconds(body, TestHands.LEAD)
	return await server_hand_near(server_body, index, tip - TouchRules.TIP_OFFSET)


## A local_only touchable under `parent` at `at`, counting its `touched` into `count`.
static func local_touchable(parent: Node, at: Vector3, count: Array[int]) -> Touchable:
	var touchable := Touchable.new()
	touchable.local_only = true
	touchable.touched.connect(func(_peer: int, _hand: int) -> void: count[0] += 1)
	parent.add_child(touchable)
	touchable.global_position = at
	return touchable


## The fingertip of hand `index` settles at `from`, then moves along -Z onto `button` (the server's
## copy) and stops at its center, as press(). Reports "settled" (as tip_settled()), "contact_at" (as
## press()) and "accepted_at": when the server accepted each touch, up to a second after the first.
static func press_button(toucher: HandToucher, body: Player, server_body: Player, index: int, button: Touchable,
		from: Vector3, speed: float) -> Dictionary:
	var settled := await tip_settled(body, server_body, index, from)
	var accepted_at: Array[float] = []
	button.touched.connect(func(_peer: int, _hand: int) -> void: accepted_at.append(Clock.now()))
	var contact_at := await press(toucher, body, index, from, button.global_position, speed)
	await _wait_for(body, func() -> bool: return not accepted_at.is_empty())
	await _seconds(body, 1.0)
	return {"settled": settled, "contact_at": contact_at, "accepted_at": accepted_at}


## Moves the fingertip of hand `index` from `from` along -Z to the depth of `to` at `speed`, one step
## per physics frame, the head left where it is. When, by Clock.now(), `toucher` first touched
## something, or INF.
static func press(toucher: HandToucher, body: Player, index: int, from: Vector3, to: Vector3, speed: float) -> float:
	var contact_at := INF
	var tip := from
	while tip.z > to.z:
		await body.get_tree().physics_frame
		tip.z = maxf(to.z, tip.z - speed * body.get_physics_process_delta_time())
		tip_at(body, index, tip, false)
		if contact_at == INF and not toucher.touching().is_empty():
			contact_at = Clock.now()
	return contact_at


## With the fingertip of hand `index` already resting at `spot`, a local_only control appears there
## under `body`; then the hand leaves and comes back. Reports "panel"; what the toucher was touching
## and how many touches the control had while the hand rested ("touching", "resting"); what it was
## touching once the hand left ("left"); and the touches after the hand came back ("returned").
static func appear_at_hand(toucher: HandToucher, body: Player, index: int, spot: Vector3) -> Dictionary:
	var count: Array[int] = [0]
	var panel := local_touchable(body, spot, count)
	await _seconds(body, 0.6)
	var result := {"panel": panel, "touching": toucher.touching(), "resting": count[0]}
	tip_at(body, index, spot + Vector3(0, 0.25, 0), false)
	await _seconds(body, 0.3)
	result["left"] = toucher.touching()
	tip_at(body, index, spot, false)
	await _seconds(body, 0.3)
	result["returned"] = count[0]
	return result


## Where `lever`'s handle is at `angle`, in the world.
static func handle_at(lever: Lever, angle: float) -> Vector3:
	return lever.global_transform * LeverRules.tip(angle, lever.arm_length)


## Swings hand `index`, holding `lever`'s handle, from `from` to `to` radians at `speed` radians per
## second, one step per physics frame. The largest angle `watched` (a peer's copy of the lever)
## showed on the way.
static func swing(body: Player, index: int, lever: Lever, from: float, to: float, speed: float, watched: Lever) -> float:
	var angle := from
	var watched_max := 0.0
	while angle < to:
		await body.get_tree().physics_frame
		angle = minf(to, angle + speed * body.get_physics_process_delta_time())
		TestHands.place(body, index, handle_at(lever, angle), false)
		watched_max = maxf(watched_max, watched.angle)
	return watched_max


## Whether every one of `levers` is back near rest within `seconds`.
static func levers_at_rest_within(levers: Array[Lever], seconds: float) -> bool:
	var at_rest := func() -> bool:
		return levers.all(func(lever: Lever) -> bool: return lever.angle < 0.05)
	var deadline := Clock.now() + seconds
	while not at_rest.call() and Clock.now() < deadline:
		await levers[0].get_tree().process_frame
	return at_rest.call()


## Puts `body`'s head `height` above where it is now, in one step, and waits until `server_body` holds
## it there. Where the head was put.
static func raise_head(body: Player, server_body: Player, height: float) -> Vector3:
	var top := body.head_pose.origin + Vector3(0, height, 0)
	TestHands.place_head(body, top)
	await _wait_for(body, func() -> bool: return server_body.head_pose.origin.distance_to(top) < 0.05)
	return top


## Drops `body`'s head from `top` by `height` in free fall by the clock, one pose per physics frame as
## a headset would, then holds it at the bottom for 0.4 s, as a headset keeps reporting the resting
## head; for a body without a rig only the test does it.
static func drive_fall(body: Player, top: Vector3, height: float) -> void:
	var tree := body.get_tree()
	var start := Time.get_ticks_usec()
	while true:
		await tree.physics_frame
		var t := (Time.get_ticks_usec() - start) / 1000000.0
		var fallen := minf(0.5 * G * t * t, height)
		TestHands.place_head(body, top + Vector3.DOWN * fallen)
		if fallen >= height:
			break
	var held_until := Clock.now() + 0.4
	while Clock.now() < held_until:
		await tree.physics_frame
		TestHands.place_head(body, top + Vector3.DOWN * height)


## raise_head(), then after 0.2 s drive_fall() from there. Whether the server held the raised head.
static func fall(body: Player, server_body: Player, height: float) -> bool:
	var top := await raise_head(body, server_body, height)
	var raised := server_body.head_pose.origin.distance_to(top) < 0.05
	await _seconds(body, 0.2)
	await drive_fall(body, top, height)
	return raised


## Speeds hand `index` up from rest at `start` along +X at `acceleration` for `seconds`, one pose per
## physics frame at the current tick rate, then opens `grabber`'s grip, throwing what it holds.
static func throw(body: Player, index: int, grabber: HandGrabber, start: Vector3, acceleration: float, seconds: float) -> void:
	var tree := body.get_tree()
	var rate := Engine.physics_ticks_per_second
	for i: int in roundi(seconds * rate) + 1:
		await tree.physics_frame
		var t := float(i) / rate
		TestHands.place(body, index, start + Vector3(0.5 * acceleration * t * t, 0, 0), false)
	# The grabber pushes the last pose in the physics step after it is placed.
	await tree.physics_frame
	grabber.grip_released()


## Upward speed, in metres per second, a jump takes off at by default (GameConfig.jump_velocity).
const JUMP_SPEED := 3.0
## Height a JUMP_SPEED jump rises, about 0.46 m.
const JUMP_RISE := JUMP_SPEED * JUMP_SPEED / (2.0 * G)


## Jumps with the jump button (A on the right controller), the rig's PlayerBody doing the jump, and
## watches `server_body` for two seconds. Reports "rest" and "peak": the server's head height before
## and the highest it saw; "trusted": whether the server trusted the player's reach every frame.
static func button_jump(body: Player, server_body: Player) -> Dictionary:
	var tree := body.get_tree()
	var rest := server_body.head_pose.origin.y
	var peak := rest
	var trusted := true
	var own_rest := body.head_pose.origin.y
	var released := false
	TestButtons.press(body, 1, "ax_button")
	var deadline := Clock.now() + 2.0
	while Clock.now() < deadline:
		await tree.physics_frame
		if not released and body.head_pose.origin.y > own_rest + 0.05:
			TestButtons.release(body, 1, "ax_button")
			released = true
		peak = maxf(peak, server_body.head_pose.origin.y)
		trusted = trusted and server_body.reach_trusted()
	TestButtons.release(body, 1, "ax_button")
	return {"rest": rest, "peak": peak, "trusted": trusted}


## Drives `body`'s head from `from` along a jump that takes off at `take_off` metres per second and
## comes down `drop` metres below where it started, by the clock, one pose per physics frame, then
## holds it there for 0.4 s, as drive_fall().
static func drive_jump(body: Player, from: Vector3, take_off: float, drop: float) -> void:
	var tree := body.get_tree()
	var start := Time.get_ticks_usec()
	while true:
		await tree.physics_frame
		var t := (Time.get_ticks_usec() - start) / 1000000.0
		var rise := maxf(take_off * t - 0.5 * G * t * t, -drop)
		TestHands.place_head(body, from + Vector3.UP * rise)
		if rise <= -drop and t > 0.0:
			break
	var held_until := Clock.now() + 0.4
	while Clock.now() < held_until:
		await tree.physics_frame
		TestHands.place_head(body, from + Vector3.DOWN * drop)


## raise_head() by `height`, then after 0.2 s drive_jump() off that height at JUMP_SPEED, landing
## where the head started: a jump off a ledge `height` high. Whether the server held the raised head.
static func jump_off(body: Player, server_body: Player, height: float) -> bool:
	var top := await raise_head(body, server_body, height)
	var raised := server_body.head_pose.origin.distance_to(top) < 0.05
	await _seconds(body, 0.2)
	await drive_jump(body, top, JUMP_SPEED, height)
	return raised
