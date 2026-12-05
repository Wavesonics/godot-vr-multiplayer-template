extends SessionHarness

## The outline on the item each hand would grab, and the pulse on a confirmed grab, on a client's own rig.


const PULSE := ["haptic", 0.0, HandGrabber.HAPTIC_AMPLITUDE, HandGrabber.HAPTIC_DURATION, 0.0]


func _steps(count: int) -> void:
	for i: int in count + 1:
		await get_tree().physics_frame


func _named(session: Node, item_name: String) -> Grabbable:
	return session.get_level().get_node(item_name) as Grabbable


func _place(session: Node, hand: int, at: Vector3) -> void:
	TestHands.place(_own_body(session), hand, at)
	await _steps(3)


func _highlight(session: Node) -> GrabHighlight:
	return _own_body(session).get_node("XROrigin3D/GrabHighlight") as GrabHighlight


## Each call the grabber makes to trigger_haptic_pulse(), as its argument list.
func _pulses(grabber: HandGrabber) -> Array[Array]:
	var pulses: Array[Array] = []
	grabber.haptic_pulse = func(action: String, frequency: float, amplitude: float, duration: float, delay: float) -> void:
		pulses.append([action, frequency, amplitude, duration, delay])
	return pulses


func test_outlines_the_nearest_item_in_reach_and_follows_the_hand() -> void:
	var ada: Node = (await _start(TestPorts.at(33700), ["Ada"] as Array[String], &"lobby"))[0]
	var cube := _named(ada, "Cube1")
	var gun := _named(ada, "Gun")
	var grabber := TestHands.grabber(_own_body(ada), 1)
	await _place(ada, 1, cube.global_position + Vector3(0, 0.05, 0))
	assert_object(grabber.outline_target()).is_same(cube)
	assert_array(_highlight(ada).shown()).contains_exactly([cube])
	assert_bool(GrabHighlight.is_outlined(cube)).is_true()
	await _place(ada, 1, gun.global_position)
	assert_array(_highlight(ada).shown()).contains_exactly([gun])
	assert_bool(GrabHighlight.is_outlined(gun)).is_true()
	assert_bool(GrabHighlight.is_outlined(cube)).is_false()
	await _place(ada, 1, gun.global_position + Vector3(0, 3, 0))
	assert_object(grabber.outline_target()).is_null()
	assert_array(_highlight(ada).shown()).is_empty()
	assert_bool(GrabHighlight.is_outlined(gun)).is_false()


func test_imported_models_get_the_outline() -> void:
	var ada: Node = (await _start(TestPorts.at(33701), ["Ada"] as Array[String], &"lobby"))[0]
	for item_name: String in ["Gun", "Sword", "Key"]:
		var item := _named(ada, item_name)
		await _place(ada, 1, item.global_position)
		assert_array(_highlight(ada).shown()).contains_exactly([item])
		assert_bool(GrabHighlight.is_outlined(item)).override_failure_message(item_name).is_true()
	# The gun's hidden tracer is not part of the outline.
	var tracer := _named(ada, "Gun").get_node("Gun/Tracer") as MeshInstance3D
	assert_object(tracer.material_overlay).is_null()


func test_two_hands_on_one_item_show_it_once_and_on_two_items_show_both() -> void:
	var ada: Node = (await _start(TestPorts.at(33702), ["Ada"] as Array[String], &"lobby"))[0]
	var cube := _named(ada, "Cube1")
	var gun := _named(ada, "Gun")
	TestHands.place(_own_body(ada), 0, cube.global_position)
	await _place(ada, 1, cube.global_position)
	assert_object(TestHands.grabber(_own_body(ada), 0).outline_target()).is_same(cube)
	assert_object(TestHands.grabber(_own_body(ada), 1).outline_target()).is_same(cube)
	assert_array(_highlight(ada).shown()).contains_exactly([cube])
	await _place(ada, 1, gun.global_position)
	assert_array(_highlight(ada).shown()).contains_exactly_in_any_order([cube, gun])
	assert_bool(GrabHighlight.is_outlined(cube) and GrabHighlight.is_outlined(gun)).is_true()


func test_outline_clears_on_grab_and_returns_on_release() -> void:
	var ada: Node = (await _start(TestPorts.at(33703), ["Ada"] as Array[String], &"lobby"))[0]
	var cube := _named(ada, "Cube1")
	var grabber := TestHands.grabber(_own_body(ada), 1)
	await _put_hand_at(ada, 1, cube.global_position)
	assert_bool(GrabHighlight.is_outlined(cube)).is_true()
	grabber.grip_pressed()
	await _poll(func() -> bool: return cube.is_held_by_local() and cube.is_settled())
	await _steps(1)
	assert_bool(cube.is_held_by_local()).is_true()
	assert_object(grabber.outline_target()).is_null()
	assert_array(_highlight(ada).shown()).is_empty()
	assert_bool(GrabHighlight.is_outlined(cube)).is_false()
	grabber.grip_released()
	await _poll(func() -> bool: return not cube.is_held() and cube.is_settled())
	# Thrown with no speed, it falls out of the hand, so the hand follows it.
	await _place(ada, 1, cube.global_position)
	assert_bool(GrabHighlight.is_outlined(cube)).is_true()


func test_outline_clears_on_death() -> void:
	var ada: Node = (await _start(TestPorts.at(33704), ["Ada"] as Array[String], &"lobby"))[0]
	var cube := _named(ada, "Cube1")
	await _place(ada, 1, cube.global_position)
	assert_bool(GrabHighlight.is_outlined(cube)).is_true()
	ada.get_player(_id(ada)).alive = false
	await _steps(1)
	assert_array(_highlight(ada).shown()).is_empty()
	assert_bool(GrabHighlight.is_outlined(cube)).is_false()


func test_outline_clears_on_level_change() -> void:
	var ada: Node = (await _start(TestPorts.at(33705), ["Ada"] as Array[String], &"lobby"))[0]
	var cube := _named(ada, "Cube1")
	await _place(ada, 1, cube.global_position)
	assert_bool(GrabHighlight.is_outlined(cube)).is_true()
	var level: Level = ada.get_level()
	SessionHarness._retire_rigs(get_tree(), [_own_body(ada)] as Array[Player])
	assert_bool(_server().change_level(&"test_room")).is_true()
	await _poll(func() -> bool: return ada.get_level() != level and _own_body(ada) != null)
	await _steps(3)
	assert_str(String(ada.current_level_id())).is_equal("test_room")
	assert_array(_highlight(ada).shown()).is_empty()
	for item: Grabbable in Grabbable.all_in(ada.get_level()):
		assert_bool(GrabHighlight.is_outlined(item)).is_false()
	# The new level's items get it as before.
	var room_cube := _named(ada, "Cube1")
	await _place(ada, 1, room_cube.global_position)
	assert_bool(GrabHighlight.is_outlined(room_cube)).is_true()


func test_outline_is_off_when_the_config_says_so() -> void:
	var ada: Node = (await _start(TestPorts.at(33706), ["Ada"] as Array[String], &"lobby"))[0]
	(ada.config as GameConfig).grab_highlight_enabled = false
	var cube := _named(ada, "Cube1")
	await _place(ada, 1, cube.global_position)
	assert_object(TestHands.grabber(_own_body(ada), 1).outline_target()).is_same(cube)
	assert_array(_highlight(ada).shown()).is_empty()
	assert_bool(GrabHighlight.is_outlined(cube)).is_false()


## A grip closing on an item another player holds waits for it, so that item is outlined; a stealable
## one would be taken outright, and is outlined too.
func test_item_held_by_another_player_is_outlined_as_the_grip_would_wait_for_it() -> void:
	var clients := await _start(TestPorts.at(33707), ["Ada", "Bob"] as Array[String], &"lobby")
	var ada: Node = clients[0]
	var bob: Node = clients[1]
	var bobs_cube := _named(bob, "Cube1")
	await _put_hand_at(bob, 1, bobs_cube.global_position)
	TestHands.grabber(_own_body(bob), 1).grip_pressed()
	var adas_cube := _named(ada, "Cube1")
	await _poll(func() -> bool: return adas_cube.holder_peer == _id(bob))
	await _place(ada, 0, adas_cube.global_position)
	var grabber := TestHands.grabber(_own_body(ada), 0)
	assert_object(grabber.outline_target()).is_same(adas_cube)
	assert_object(grabber.grip_choice()).is_same(adas_cube)
	assert_bool(GrabHighlight.is_outlined(adas_cube)).is_true()


func test_confirmed_grab_pulses_once() -> void:
	var ada: Node = (await _start(TestPorts.at(33708), ["Ada"] as Array[String], &"lobby"))[0]
	var cube := _named(ada, "Cube1")
	var grabber := TestHands.grabber(_own_body(ada), 1)
	var pulses := _pulses(grabber)
	await _put_hand_at(ada, 1, cube.global_position)
	get_tree().multiplayer_poll = false
	grabber.grip_pressed()
	await _steps(3)
	# Shown held at once, but not yet confirmed.
	assert_bool(cube.is_held_by_local()).is_true()
	assert_array(pulses).is_empty()
	get_tree().multiplayer_poll = true
	await _poll(func() -> bool: return cube.is_settled())
	await _steps(2)
	assert_array(pulses).is_equal([PULSE])
	# A reply that repeats the state, as the answer to a late _ask_state() would.
	cube._confirm_holder(_id(ada), 1)
	_ask_state_again(cube)
	await _seconds(0.3)
	await _steps(2)
	assert_bool(cube.is_held_by_local()).is_true()
	assert_array(pulses).is_equal([PULSE])


func _ask_state_again(item: Grabbable) -> void:
	item._ask_state.rpc_id(GameSession.SERVER)


func test_refused_grab_does_not_pulse() -> void:
	var ada: Node = (await _start(TestPorts.at(33709), ["Ada"] as Array[String], &"lobby"))[0]
	var cube := _named(ada, "Cube1")
	var grabber := TestHands.grabber(_own_body(ada), 1)
	var pulses := _pulses(grabber)
	await _put_hand_at(ada, 1, cube.global_position + Vector3(0, 0, 3))
	cube.request_grab(1, true)
	assert_bool(cube.is_held_by_local()).is_true()
	await _poll(func() -> bool: return cube.is_settled())
	await _steps(2)
	assert_bool(cube.is_held()).is_false()
	assert_array(pulses).is_empty()


func test_no_pulse_when_the_config_says_so() -> void:
	var ada: Node = (await _start(TestPorts.at(33710), ["Ada"] as Array[String], &"lobby"))[0]
	(ada.config as GameConfig).grab_haptics_enabled = false
	var cube := _named(ada, "Cube1")
	var grabber := TestHands.grabber(_own_body(ada), 1)
	var pulses := _pulses(grabber)
	await _put_hand_at(ada, 1, cube.global_position)
	grabber.grip_pressed()
	await _poll(func() -> bool: return cube.is_held_by_local() and cube.is_settled())
	await _steps(2)
	assert_bool(cube.is_held_by_local()).is_true()
	assert_array(pulses).is_empty()
