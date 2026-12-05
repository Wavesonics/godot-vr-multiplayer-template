extends SessionHarness

## Players' headsets run physics at 72, 90 (the rate the game asks a Quest for) or 120 Hz and a
## dedicated server at 60. Sessions in one process share the engine's tick rate, so each scenario runs
## once per rate and must give, at every rate, the result it gives at 60. The scenarios are the ones
## their own suites drive (TestScenarios), checked against those suites' expectations.

const RATES := [[60], [72], [90], [120]]
## Ada's right hand, 1 in Player.hand().
const HAND := 1
## Metres per second squared a throwing hand speeds up at, for THROW_SECONDS.
const THROW_ACCELERATION := 9.0
const THROW_SECONDS := 1.0 / 3.0
## The release velocity a throw carries: the hand's mean over the tracker's window behind release.
const THROWN_SPEED := THROW_ACCELERATION * (THROW_SECONDS - VelocityTracker.WINDOW / 2.0)
## As in touchable_test.gd.
const PRESS_FROM := Vector3(0, 0, 0.35)
const PRESS_SPEED := 0.5
## As in lever_test.gd.
const PULL_SPEED := 1.0
const GROUND_LEVEL_PATH := "res://test/player/fall_ground_level.tscn"
## Seconds replicated state may take to reach every peer: a deadline, not a window.
const ARRIVAL_SECONDS := 3.0

var _rate: int = 0
var _registry: LevelRegistry = null
var _ada: Node = null
var _ada_id: int = 0
var _all: Array[Node] = []


func before_test() -> void:
	_rate = Engine.physics_ticks_per_second
	_registry = null


func after_test() -> void:
	Engine.physics_ticks_per_second = _rate
	TestButtons.clear()
	await super()


func _new_session() -> Node:
	var session := super()
	if _registry != null:
		session.level_registry = _registry
	return session


func _at_rate(rate: int) -> void:
	Engine.physics_ticks_per_second = rate
	await get_tree().physics_frame


func _begin(port: int, client_names: Array[String] = ["Ada", "Bob"] as Array[String], level: StringName = &"test_room") -> void:
	var clients := await _start(port, client_names, level)
	_ada = clients[0]
	_ada_id = _id(_ada)
	_all = [_server()]
	_all.append_array(clients)
	TestScenarios.hold_rig_still(_own_body(_ada))


func _ada_server_body() -> Player:
	return _server().get_body(_ada_id)


## How many times `signal_name` of each session's node, as `node_of` finds it, fires from now on, in
## the order of _all.
func _counts_of(signal_name: StringName, node_of: Callable) -> Array[int]:
	var counts: Array[int] = []
	counts.resize(_all.size())
	for i: int in _all.size():
		var index := i
		(node_of.call(_all[i]) as Object).connect(signal_name,
				func(_a: Variant = null, _b: Variant = null) -> void: counts[index] += 1)
	return counts


## No suite drives a throw with the hand; the throw and its expected speed live here.
func test_grab_and_throw(rate: int, test_parameters := RATES) -> void:
	await _at_rate(rate)
	await _begin(TestPorts.at(33600) + rate, ["Ada"] as Array[String])
	var server_item := _item(_server())
	var grabber := TestHands.grabber(_own_body(_ada), HAND)
	var start := server_item.global_position
	assert_bool(await TestScenarios.hand_settled(_own_body(_ada), _ada_server_body(), HAND, start)).is_true()
	grabber.grip_pressed()
	await _poll(func() -> bool: return server_item.holder_peer == _ada_id and grabber.held_item() != null \
			and grabber.held_item().is_settled())
	assert_int(server_item.holder_peer).is_equal(_ada_id)
	assert_object(grabber.held_item()).is_same(_item(_ada))

	var thrown: Array[Vector3] = []
	server_item.released.connect(func(_peer: int) -> void: thrown.append(server_item.linear_velocity))
	await TestScenarios.throw(_own_body(_ada), HAND, grabber, start, THROW_ACCELERATION, THROW_SECONDS)
	await _poll(func() -> bool: return not thrown.is_empty())
	assert_array(thrown).has_size(1)
	if thrown.size() == 1:
		assert_vector(thrown[0]).is_equal_approx(Vector3(THROWN_SPEED, 0, 0), Vector3(0.05, 0.05, 0.05))
	assert_int(server_item.holder_peer).is_equal(0)


func _touchable(session: Node) -> Touchable:
	return session.get_level().get_node("TestButton/Touchable") as Touchable


## touchable_test.gd's test_press_at_half_a_metre_a_second and
## test_control_appearing_at_the_hand_is_not_pressed.
func test_touch(rate: int, test_parameters := RATES) -> void:
	await _at_rate(rate)
	await _begin(TestPorts.at(33800) + rate)
	var body := _own_body(_ada)
	var toucher := TestHands.toucher(body, HAND)
	var touched := _counts_of(&"touched", _touchable)
	var shown := _counts_of(&"touch_shown", _touchable)
	var center := _touchable(_server()).global_position
	var press := await TestScenarios.press_button(toucher, body, _ada_server_body(), HAND, _touchable(_server()),
			center + PRESS_FROM, PRESS_SPEED)
	assert_bool(press["settled"]).is_true()
	var contact_at: float = press["contact_at"]
	var accepted_at: Array[float] = press["accepted_at"]
	assert_float(contact_at).is_less(INF)
	assert_int(accepted_at.size()).is_equal(1)
	if accepted_at.size() == 1:
		assert_float(accepted_at[0] - contact_at).is_less(HandToucher.RETRY_EVERY - 0.05)
	assert_array(touched).is_equal([1, 0, 0])
	assert_array(shown).is_equal([1, 1, 1])

	var spot := center + Vector3(0.5, 0, 0)
	assert_bool(await TestScenarios.tip_settled(body, _ada_server_body(), HAND, spot)).is_true()
	var result := await TestScenarios.appear_at_hand(toucher, body, HAND, spot)
	assert_array(result["touching"]).is_equal([result["panel"]])
	assert_int(result["resting"]).is_equal(0)
	assert_array(result["left"]).is_empty()
	assert_int(result["returned"]).is_equal(1)


func _lever(session: Node) -> Lever:
	return session.get_level().get_node("TestLever") as Lever


func _levers() -> Array[Lever]:
	var result: Array[Lever] = []
	for session: Node in _all:
		result.append(_lever(session))
	return result


func _lever_holders() -> Array[int]:
	var result: Array[int] = []
	for session: Node in _all:
		result.append(_lever(session).holder_peer)
	return result


## The first pull of lever_test.gd's test_pull_fires_once_for_everyone.
func test_lever_pull(rate: int, test_parameters := RATES) -> void:
	await _at_rate(rate)
	await _begin(TestPorts.at(34000) + rate)
	var body := _own_body(_ada)
	var toucher := TestHands.toucher(body, HAND)
	var pulled := _counts_of(&"pulled", _lever)
	var shown := _counts_of(&"pull_shown", _lever)
	var lever := _lever(_server())
	assert_bool(await TestScenarios.hand_settled(body, _ada_server_body(), HAND, TestScenarios.handle_at(lever, 0.0))).is_true()
	toucher.grip_pressed()
	await _wait_seconds_for(func() -> bool: return _lever_holders() == [_ada_id, _ada_id, _ada_id], ARRIVAL_SECONDS)
	assert_array(_lever_holders()).is_equal([_ada_id, _ada_id, _ada_id])
	var bob_max: Array[float] = [await TestScenarios.swing(body, HAND, lever, 0.0, LeverRules.MAX_ANGLE, PULL_SPEED, _lever(_all[2]))]
	var bob_pulled := func() -> bool:
		bob_max[0] = maxf(bob_max[0], _lever(_all[2]).angle)
		return bob_max[0] > LeverRules.PULL_ANGLE
	await _wait_seconds_for(bob_pulled, ARRIVAL_SECONDS)
	assert_float(bob_max[0]).is_greater(LeverRules.PULL_ANGLE)
	await _wait_seconds_for(func() -> bool: return shown == [1, 1, 1], ARRIVAL_SECONDS)
	# Long enough for a second pull to show, if there were one.
	await _seconds(0.5)
	assert_array(pulled).is_equal([1, 0, 0])
	assert_array(shown).is_equal([1, 1, 1])

	toucher.grip_released()
	assert_bool(await TestScenarios.levers_at_rest_within(_levers(), 0.5)).is_true()
	assert_array(_lever_holders()).is_equal([0, 0, 0])


func _use_fall_level() -> void:
	_registry = LevelRegistry.new()
	var entry := LevelEntry.new()
	entry.id = &"ground"
	entry.scene_path = GROUND_LEVEL_PATH
	_registry.entries.append(entry)


## fall_damage_test.gd's 4 m fall: health in TestScenarios' 4 m range on every peer, no death.
func _fall_and_check(session: Node) -> void:
	var body := _own_body(session)
	TestScenarios.hold_rig_still(body)
	# Within this window after spawning, a jump anywhere but the spawn point is dropped.
	await _seconds(Player.EXPECTED_JUMP_WINDOW)
	assert_bool(await TestScenarios.fall(body, _server().get_body(_id(session)), 4.0)).is_true()
	var max_health: int = _server().config.max_health
	var hurt_everywhere := func() -> bool:
		return _all.all(func(each: Node) -> bool: return each.get_player(_id(session)).health < max_health)
	await _wait_seconds_for(hurt_everywhere, ARRIVAL_SECONDS)
	await _settle()
	for each: Node in _all:
		var info: PlayerInfo = each.get_player(_id(session))
		assert_int(info.health).is_between(TestScenarios.FOUR_METRE_FALL_HEALTH_MIN,
				TestScenarios.FOUR_METRE_FALL_HEALTH_MAX)
		assert_bool(info.alive).is_true()
		assert_int(info.deaths).is_equal(0)


## fall_damage_test.gd's test_a_long_fall_hurts_on_every_peer.
func test_fall_damage_of_a_client(rate: int, test_parameters := RATES) -> void:
	await _at_rate(rate)
	_use_fall_level()
	await _begin(TestPorts.at(34200) + rate, ["Ada", "Bob"] as Array[String], &"ground")
	await _fall_and_check(_ada)


## fall_damage_test.gd's test_player_host_takes_fall_damage.
func test_fall_damage_of_a_player_host(rate: int, test_parameters := RATES) -> void:
	await _at_rate(rate)
	_use_fall_level()
	var host := _new_session()
	assert_int(host.host(TestPorts.at(34400) + rate, false)).is_equal(OK)
	_all = [host]
	await _settle()
	await _fall_and_check(host)


func _assert_health(session: Node, low: int, high: int) -> void:
	for each: Node in _all:
		var info: PlayerInfo = each.get_player(_id(session))
		assert_int(info.health).is_between(low, high)
		assert_int(info.deaths).is_equal(0)


## jump_crouch_test.gd's jump on flat ground, the rig's PlayerBody doing the jump at this rate, then
## fall_damage_test.gd's jump off a ledge.
func _jumps_and_check(session: Node) -> void:
	var body := _own_body(session)
	var server_body: Player = _server().get_body(_id(session))
	await _seconds(Player.EXPECTED_JUMP_WINDOW + 0.2)
	var jumped := await TestScenarios.button_jump(body, server_body)
	assert_float(jumped["peak"] - jumped["rest"]).is_between(TestScenarios.JUMP_RISE - 0.15, TestScenarios.JUMP_RISE + 0.1)
	assert_bool(jumped["trusted"]).is_true()
	await _settle()
	_assert_health(session, 100, 100)
	TestScenarios.hold_rig_still(body)
	assert_bool(await TestScenarios.jump_off(body, server_body, 4.0)).is_true()
	var max_health: int = _server().config.max_health
	var hurt_everywhere := func() -> bool:
		return _all.all(func(each: Node) -> bool: return each.get_player(_id(session)).health < max_health)
	await _wait_seconds_for(hurt_everywhere, ARRIVAL_SECONDS)
	await _settle()
	_assert_health(session, TestScenarios.FOUR_METRE_FALL_HEALTH_MIN, TestScenarios.FOUR_METRE_FALL_HEALTH_MAX)


func test_jumps_of_a_client(rate: int, test_parameters := RATES) -> void:
	await _at_rate(rate)
	_use_fall_level()
	var clients := await _start(TestPorts.at(34540) + rate, ["Ada"] as Array[String], &"ground")
	_all = [_server(), clients[0]]
	await _jumps_and_check(clients[0])


func test_jumps_of_a_player_host(rate: int, test_parameters := RATES) -> void:
	await _at_rate(rate)
	_use_fall_level()
	var host := _new_session()
	assert_int(host.host(TestPorts.at(34580) + rate, false)).is_equal(OK)
	_all = [host]
	await _settle()
	await _jumps_and_check(host)
