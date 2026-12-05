extends SessionHarness

## Test runs keep each client's local rig (Player.keep_rig_headless), which carries the panel. A body
## without a rig gets a panel on the avatar's left hand, whose buttons are touched in code, as the
## right hand's toucher would.

const PANEL_SCENE := preload("res://player/wrist_panel.tscn")
const DIR := "user://test_settings"
const LEFT := 0
const RIGHT := 1
const MENU := &"menu"

var _ada: Node = null
var _bob: Node = null


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)


func after_test() -> void:
	await super()
	for file: String in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(file))
	DirAccess.remove_absolute(DIR)


func _begin(port: int, names: Array[String] = ["Ada", "Bob"] as Array[String], level: StringName = &"test_room") -> Array[Node]:
	var clients := await _start(port, names, level)
	_ada = clients[0]
	_bob = clients[1]
	for session: Node in clients:
		_hold_rig_still(session)
	return clients


## The panel on the local rig's left controller, or for a body without a rig one added to the
## avatar's left hand.
func _panel(session: Node) -> WristPanel:
	var body := _own_body(session)
	var on_rig := body.get_node_or_null("XROrigin3D/LeftController/WristPanel") as WristPanel
	if on_rig != null:
		return on_rig
	var added := body.hand(LEFT).get_node_or_null("TestWristPanel") as WristPanel
	if added == null:
		added = PANEL_SCENE.instantiate()
		added.name = "TestWristPanel"
		body.hand(LEFT).add_child(added)
	return added


## Touches `button` with the right hand, after its cooldown since any earlier touch.
func _touch(button: PushButton) -> void:
	await _seconds(button.touchable().cooldown + 0.05)
	button.touchable().request_touch(RIGHT)
	await await_idle_frame()


func _in_menu(session: Node) -> bool:
	return session.is_active() and session.is_offline() and session.current_level_id() == MENU


func _send(session: Node, count: int) -> void:
	for i: int in count:
		session.voice.send_packet(PackedByteArray([1, 2, 3, 4]))
		await _seconds(0.02)


func _heard(listener: Node, speaker: Node) -> int:
	return listener.voice.received.get(_id(speaker), 0)


func _leave_by_panel(session: Node) -> void:
	_forget_rig_of(session)
	var panel := _panel(session)
	await _touch(panel.leave_button())
	await _touch(panel.leave_button())


## Puts the right fingertip `lift` metres off `button`'s cap, the hand coming in slanted along the
## cap's axis (straight down would be colinear with the up vector Basis.looking_at() uses).
func _tip_near(session: Node, button: PushButton, lift: float) -> void:
	var target := button.touchable().global_position
	var along := (button.global_basis.y.normalized() + Vector3(0.2, 0, 0.2)).normalized()
	TestHands.aim(_own_body(session), RIGHT, target + along * (lift + TouchRules.TIP_OFFSET.length()), target)


## Brings the real right-hand toucher off and then onto `button`: one new contact.
func _press_by_hand(session: Node, button: PushButton) -> void:
	TestHands.toucher(_own_body(session), RIGHT)
	_tip_near(session, button, 0.25)
	await _seconds(0.3)
	_tip_near(session, button, 0.0)
	await _seconds(0.3)


func _leave_by_hand(session: Node) -> void:
	_forget_rig_of(session)
	var panel := _panel(session)
	await _press_by_hand(session, panel.leave_button())
	await _press_by_hand(session, panel.leave_button())


## Kills `session`'s player on the server, with no respawn due, and waits until its own peer knows.
func _kill(session: Node) -> void:
	var peer := _id(session)
	_server().get_player(peer).alive = false
	var dead := func() -> bool:
		var info: PlayerInfo = session.get_player(peer)
		return info != null and not info.alive
	assert_bool(await _wait_seconds_for(dead, 2.0)).is_true()


func _all_bodies() -> Array[Player]:
	var bodies: Array[Player] = []
	for session: Node in _sessions:
		for child: Node in session.get_node("Bodies").get_children():
			if child is Player:
				bodies.append(child)
	return bodies


## With a rig the panel is on its left controller, out of reach of the left fingertip, and the right
## hand's toucher presses it. Without one no body has a panel.
func test_panel_is_on_the_local_rig_only() -> void:
	await _begin(TestPorts.at(33400))
	var body := _own_body(_ada)
	var rig_panel := body.get_node_or_null("XROrigin3D/LeftController/WristPanel") as WristPanel
	assert_object(_ada.get_body(_id(_bob)).get_node_or_null("XROrigin3D")).is_null()
	assert_object(_server().get_body(_id(_ada)).get_node_or_null("XROrigin3D")).is_null()
	if body.get_node_or_null("XROrigin3D") == null:
		assert_object(rig_panel).is_null()
		return
	assert_object(rig_panel).is_not_null()
	assert_bool(rig_panel.is_visible_in_tree()).is_true()
	var left := body.get_node("XROrigin3D/LeftController") as Node3D
	var tip := left.global_transform * TouchRules.TIP_OFFSET
	for button: PushButton in [rig_panel.mute_button(), rig_panel.leave_button()]:
		var touchable := button.touchable()
		var reach := TouchRules.TIP_RADIUS + touchable.radius * touchable.global_basis.get_scale().x
		assert_float(tip.distance_to(touchable.global_position)).is_greater(reach + 0.1)

	# The right fingertip comes down onto Mute along the panel's face normal.
	var target := rig_panel.mute_button().touchable().global_position
	var normal := rig_panel.global_basis.y.normalized()
	var toucher := TestHands.toucher(body, RIGHT)
	TestHands.aim(body, RIGHT, target + normal * (0.25 + TouchRules.TIP_OFFSET.length()), target)
	await _seconds(0.3)
	assert_array(toucher.touching()).is_empty()
	TestHands.aim(body, RIGHT, target + normal * TouchRules.TIP_OFFSET.length(), target)
	await _seconds(0.3)
	assert_array(toucher.touching()).is_equal([rig_panel.mute_button().touchable()])
	assert_bool(_ada.voice.muted).is_true()
	assert_bool(rig_panel.is_confirming()).is_false()


func test_mute_toggles_and_is_saved() -> void:
	await _begin(TestPorts.at(33401))
	var path := DIR.path_join("ada.cfg")
	_ada.settings = UserSettings.new()
	_ada.settings.path = path
	var panel := _panel(_ada)
	assert_bool(panel.mute_button().lit).is_false()

	await _touch(panel.mute_button())
	assert_bool(_ada.voice.muted).is_true()
	assert_bool(_ada.settings.mic_muted).is_true()
	assert_bool(panel.mute_button().lit).is_true()
	assert_bool(UserSettings.load_from(path).mic_muted).is_true()
	await _send(_ada, 5)
	await _seconds(0.3)
	assert_int(_heard(_bob, _ada)).is_equal(0)

	await _touch(panel.mute_button())
	assert_bool(_ada.voice.muted).is_false()
	assert_bool(panel.mute_button().lit).is_false()
	assert_bool(UserSettings.load_from(path).mic_muted).is_false()
	await _send(_ada, 5)
	assert_bool(await _wait_seconds_for(func() -> bool: return _heard(_bob, _ada) == 5, 2.0)).is_true()


func test_muted_setting_applies_at_session_start() -> void:
	var server := _new_session()
	server.start_level = &"test_room"
	assert_int(server.host(TestPorts.at(33402), true)).is_equal(OK)
	var ada := _new_session()
	ada.settings.mic_muted = true
	ada.voice.muted = false
	var bob := _new_session()
	bob.settings.mic_muted = false
	bob.voice.muted = true
	assert_int(ada.join("127.0.0.1", TestPorts.at(33402), "Ada")).is_equal(OK)
	assert_int(bob.join("127.0.0.1", TestPorts.at(33402), "Bob")).is_equal(OK)
	await _poll(func() -> bool: return ada.get_body(_id(ada)) != null and bob.get_body(_id(bob)) != null)
	await _settle()
	assert_bool(ada.voice.muted).is_true()
	assert_bool(bob.voice.muted).is_false()
	assert_bool(_panel(ada).mute_button().lit).is_true()
	assert_bool(_panel(bob).mute_button().lit).is_false()


func test_leave_needs_two_touches() -> void:
	await _begin(TestPorts.at(33403))
	_ada.menu_level = MENU
	var panel := _panel(_ada)
	var leave := panel.leave_button()
	await _touch(leave)
	assert_bool(leave.lit).is_true()
	assert_str(leave.text).is_equal(WristPanel.CONFIRM_TEXT)
	await _seconds(WristPanel.CONFIRM_SECONDS + 0.5)
	assert_bool(_ada.is_active() and not _ada.is_offline()).is_true()
	assert_bool(leave.lit).is_false()
	assert_str(leave.text).is_equal(WristPanel.LEAVE_TEXT)

	var ada_id := _id(_ada)
	await _leave_by_panel(_ada)
	assert_bool(await _wait_seconds_for(func() -> bool: return _in_menu(_ada), 3.0)).is_true()
	assert_bool(await _wait_seconds_for(func() -> bool: return _server().get_player(ada_id) == null, 3.0)).is_true()
	assert_str(_ada.last_end_reason).is_empty()


## Three players leave a lobby by their panels: the host mid-countdown, one holding an item and one
## dead. The server ends up with the item free and the countdown off, nothing logs an error, and a
## process that left can host again.
func test_leave_while_holding_an_item_dead_or_mid_countdown() -> void:
	var clients := await _begin(TestPorts.at(33404), ["Ada", "Bob", "Cy"] as Array[String], &"")
	var server := _server()
	# No respawn while the dead player leaves.
	var config := server.config.duplicate() as GameConfig
	config.respawn_delay = 60.0
	server.config = config
	for session: Node in clients:
		session.menu_level = MENU
	var log := TestErrorLog.start()
	var host_id: int = server.host_peer_id()
	var host: Node = clients.filter(func(s: Node) -> bool: return _id(s) == host_id)[0]
	var guests: Array[Node] = []
	guests.assign(clients.filter(func(s: Node) -> bool: return s != host))
	var holder: Node = guests[0]
	var dead: Node = guests[1]

	var station := server.get_level().get_node("Station") as LevelStation
	station.countdown_seconds = 30
	station._on_pressed(host_id, &"arena")
	station._on_pulled(host_id)
	assert_bool(station.is_counting()).is_true()
	await _leave_by_hand(host)
	assert_bool(await _wait_seconds_for(func() -> bool: return _in_menu(host), 3.0)).is_true()
	assert_bool(await _wait_seconds_for(func() -> bool: return not station.is_counting(), 3.0)).is_true()
	assert_int(server.host_peer_id()).is_not_equal(host_id)
	assert_bool(await _wait_seconds_for(func() -> bool:
		return guests.all(func(s: Node) -> bool: return (s.get_level().get_node("Station") as LevelStation).countdown == -1), 2.0)).is_true()

	var server_item := _item(server)
	var item_id := server_item.item_id()
	await _put_hand_at(holder, RIGHT, server_item.global_position + Vector3(0, 0.3, 0))
	_item(holder).request_grab(RIGHT)
	assert_bool(await _wait_seconds_for(func() -> bool: return server.grabs.holder_of(item_id) == _id(holder), 2.0)).is_true()
	await _leave_by_hand(holder)
	assert_bool(await _wait_seconds_for(func() -> bool: return _in_menu(holder), 3.0)).is_true()
	assert_bool(await _wait_seconds_for(func() -> bool: return server.grabs.holder_of(item_id) == 0, 3.0)).is_true()
	assert_int(_item(server).holder_peer).is_equal(0)
	assert_bool(await _wait_seconds_for(func() -> bool: return _item(dead).holder_peer == 0, 2.0)).is_true()

	var dead_id := _id(dead)
	assert_bool(server.lives.damage(dead_id, server.config.max_health * 10, dead_id)).is_true()
	assert_bool(await _wait_seconds_for(func() -> bool:
		var info: PlayerInfo = dead.get_player(dead_id)
		return info != null and not info.alive, 2.0)).is_true()
	await _leave_by_hand(dead)
	assert_bool(await _wait_seconds_for(func() -> bool: return _in_menu(dead), 3.0)).is_true()
	assert_bool(await _wait_seconds_for(func() -> bool: return server.get_players().is_empty(), 3.0)).is_true()

	_retire_rigs(get_tree(), _all_bodies())
	assert_int(host.switch_to_host(TestPorts.at(33405))).is_equal(OK)
	var hosting := func() -> bool:
		return host.is_active() and not host.is_offline() and host.is_server() and host.get_body(1) != null
	assert_bool(await _wait_seconds_for(hosting, 3.0)).is_true()
	await _seconds(0.5)
	log.stop()
	assert_array(log.errors()).is_empty()


func test_panel_is_inert_offline() -> void:
	var session := _new_session()
	session.menu_level = MENU
	assert_int(session.start_offline(MENU)).is_equal(OK)
	await _settle()
	_hold_rig_still(session)
	var panel := _panel(session)
	await await_idle_frame()
	assert_bool(panel.visible).is_false()
	assert_bool(panel.mute_button().enabled).is_false()
	assert_bool(panel.leave_button().enabled).is_false()
	await _touch(panel.mute_button())
	await _touch(panel.leave_button())
	await _touch(panel.leave_button())
	assert_bool(session.voice.muted).is_false()
	assert_bool(session.settings.mic_muted).is_false()
	assert_bool(_in_menu(session)).is_true()
	assert_bool(panel.is_confirming()).is_false()
	# Called straight, as a press that got through would be.
	panel._on_mute_pressed(1)
	panel._on_leave_pressed(1)
	panel._on_leave_pressed(1)
	assert_bool(session.voice.muted).is_false()
	assert_bool(_in_menu(session)).is_true()


## The panel is drawn over the death fade while dead, and normally again once alive.
func _assert_above_fade(session: Node, panel: WristPanel, above: bool) -> void:
	assert_bool(panel.is_above_fade()).is_equal(above)
	var fade := _own_body(session).get_node_or_null("XROrigin3D/XRCamera3D/DeathFade") as MeshInstance3D
	var fade_priority := ((fade.mesh as QuadMesh).material as BaseMaterial3D).render_priority if fade != null else 120
	for button: PushButton in [panel.mute_button(), panel.leave_button()]:
		for part: String in ["Base", "Cap"]:
			var material := (button.get_node(part) as MeshInstance3D).material_override as BaseMaterial3D
			assert_bool(material.no_depth_test).is_equal(above)
			if above:
				assert_int(material.render_priority).is_greater(fade_priority)
		var label := button.get_node("Label") as Label3D
		assert_bool(label.no_depth_test).is_equal(above)
		if above:
			assert_int(label.outline_render_priority).is_greater(fade_priority)
	assert_bool(panel.health_label().no_depth_test).is_equal(above)
	var plate := (panel.get_node("Plate") as MeshInstance3D).material_override as BaseMaterial3D
	assert_bool(plate.no_depth_test).is_equal(above)


func test_dead_player_mutes_and_leaves_by_hand() -> void:
	await _begin(TestPorts.at(33406))
	_ada.menu_level = MENU
	var panel := _panel(_ada)
	await _kill(_ada)
	await await_idle_frame()
	_assert_above_fade(_ada, panel, true)

	await _press_by_hand(_ada, panel.mute_button())
	assert_bool(_ada.voice.muted).is_true()
	await _press_by_hand(_ada, panel.leave_button())
	assert_bool(panel.is_confirming()).is_true()
	assert_bool(_ada.is_active() and not _ada.is_offline()).is_true()
	_forget_rig_of(_ada)
	await _press_by_hand(_ada, panel.leave_button())
	assert_bool(await _wait_seconds_for(func() -> bool: return _in_menu(_ada), 3.0)).is_true()


func test_dead_hand_presses_no_world_control() -> void:
	await _begin(TestPorts.at(33407))
	var level: Level = _ada.get_level()
	var board: RosterBoard = preload("res://player/roster_board.tscn").instantiate()
	level.add_child(board)
	board.global_position = (level.get_node("TestButton") as Node3D).global_position + Vector3(1.0, 0.5, 0)
	await _wait_seconds_for(func() -> bool: return board.mute_button_for(_id(_bob)) != null, 2.0)
	await _seconds(0.4)
	var pressed: Array[int] = []
	(_server().get_level().get_node("TestButton") as PushButton).pressed.connect(func(peer: int) -> void: pressed.append(peer))
	await _kill(_ada)
	var toucher := TestHands.toucher(_own_body(_ada), RIGHT)

	var button := level.get_node("TestButton") as PushButton
	await _press_by_hand(_ada, button)
	assert_array(toucher.touching()).is_equal([button.touchable()])
	assert_float(button.touchable()._requested_at).is_equal(-INF)
	var mute := board.mute_button_for(_id(_bob))
	await _press_by_hand(_ada, mute)
	assert_array(toucher.touching()).is_equal([mute.touchable()])
	assert_bool(_ada.voice.is_peer_muted(_id(_bob))).is_false()

	var lever := level.get_node("TestLever") as Lever
	TestHands.place(_own_body(_ada), RIGHT, lever.global_transform * LeverRules.tip(0.0, lever.arm_length), false)
	await _seconds(0.3)
	toucher.grip_pressed()
	await _seconds(0.6)
	toucher.grip_released()
	assert_int((_server().get_level().get_node("TestLever") as Lever).holder_peer).is_equal(0)
	assert_array(pressed).is_empty()


## A hand resting on the panel when its player dies presses nothing more; after revival the panel is
## drawn normally again. The hand comes back inside the button's cooldown, so its new contact is
## still waiting to press when the player dies: only death ending it keeps the press from landing.
func test_hand_resting_on_the_panel_at_death_presses_nothing() -> void:
	await _begin(TestPorts.at(33408))
	var panel := _panel(_ada)
	var mute := panel.mute_button()
	var toucher := TestHands.toucher(_own_body(_ada), RIGHT)
	await _press_by_hand(_ada, mute)
	assert_bool(_ada.voice.muted).is_true()
	await _seconds(mute.touchable().cooldown + 0.05)
	_tip_near(_ada, mute, 0.25)
	await _poll(func() -> bool: return toucher.touching().is_empty())
	_tip_near(_ada, mute, 0.0)
	await _poll(func() -> bool: return _ada.voice.muted == false)
	assert_bool(_ada.voice.muted).is_false()
	_tip_near(_ada, mute, 0.25)
	await _poll(func() -> bool: return toucher.touching().is_empty())
	_tip_near(_ada, mute, 0.0)
	await _poll(func() -> bool: return not toucher.touching().is_empty())
	assert_array(toucher.touching()).is_equal([mute.touchable()])
	# The new contact was refused by the cooldown; dying ends it at once, on Ada's own machine.
	_server().get_player(_id(_ada)).alive = false
	_ada.get_player(_id(_ada)).alive = false
	await _kill(_ada)
	await _seconds(1.0)
	assert_bool(_ada.voice.muted).is_false()
	_server().get_player(_id(_ada)).alive = true
	assert_bool(await _wait_seconds_for(func() -> bool: return _ada.get_player(_id(_ada)).alive, 2.0)).is_true()
	await await_idle_frame()
	_assert_above_fade(_ada, panel, false)

	await _press_by_hand(_ada, panel.leave_button())
	assert_bool(panel.is_confirming()).is_true()
	await _kill(_ada)
	await _seconds(WristPanel.CONFIRM_SECONDS + 0.5)
	assert_bool(_ada.is_active() and not _ada.is_offline()).is_true()
	assert_bool(panel.is_confirming()).is_false()
	assert_bool(_ada.voice.muted).is_false()


## A dead player sees a bright mark at the right fingertip, over the death fade, to aim at the panel.
func test_right_fingertip_is_marked_while_dead() -> void:
	await _begin(TestPorts.at(33409))
	var right := TestHands.toucher(_own_body(_ada), RIGHT)
	var left := TestHands.toucher(_own_body(_ada), LEFT)
	await await_idle_frame()
	var marker := right.tip_marker()
	assert_object(marker).is_not_null()
	assert_object(left.tip_marker()).is_null()
	assert_vector(marker.position).is_equal(TouchRules.TIP_OFFSET)
	var material := (marker.mesh as PrimitiveMesh).material as BaseMaterial3D
	assert_bool(material.no_depth_test).is_true()
	assert_int(material.render_priority).is_greater(WristPanel.ABOVE_FADE_PRIORITY + 4)
	assert_bool(marker.visible).is_false()

	await _kill(_ada)
	assert_bool(await _wait_seconds_for(func() -> bool: return marker.visible, 1.0)).is_true()
	_server().get_player(_id(_ada)).alive = true
	assert_bool(await _wait_seconds_for(func() -> bool: return _ada.get_player(_id(_ada)).alive, 2.0)).is_true()
	assert_bool(await _wait_seconds_for(func() -> bool: return not marker.visible, 1.0)).is_true()


func test_fingertip_mark_stays_hidden_without_a_player() -> void:
	var toucher: HandToucher = TestHands.HAND_TOUCHER_SCENE.instantiate()
	toucher.hand_index = RIGHT
	var holder: Node3D = auto_free(Node3D.new())
	holder.add_child(toucher)
	add_child(holder)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_bool(toucher.tip_marker().visible).is_false()


## The readout follows the server's health for this player, tinted as it runs low.
func test_health_readout_follows_damage() -> void:
	await _begin(TestPorts.at(33415))
	var panel := _panel(_ada)
	var label := panel.health_label()
	var peer := _id(_ada)
	var max_health: int = _server().config.max_health
	assert_str(label.text).is_equal(str(max_health))
	assert_object(label.modulate).is_equal(WristPanel.HEALTH_COLOR)
	# Bob's health is not Ada's readout.
	_server().get_player(_id(_bob)).health = 5
	var info: PlayerInfo = _server().get_player(peer)
	info.health = max_health - 60
	var shown := func() -> bool: return label.text == str(max_health - 60)
	assert_bool(await _wait_seconds_for(shown, 2.0)).is_true()
	assert_object(label.modulate).is_equal(WristPanel.HEALTH_LOW_COLOR)
	info.health = max_health / 10
	var low := func() -> bool: return label.text == str(max_health / 10)
	assert_bool(await _wait_seconds_for(low, 2.0)).is_true()
	assert_object(label.modulate).is_equal(WristPanel.HEALTH_CRITICAL_COLOR)


func test_health_color_thresholds() -> void:
	assert_object(WristPanel.health_color(100, 100)).is_equal(WristPanel.HEALTH_COLOR)
	assert_object(WristPanel.health_color(51, 100)).is_equal(WristPanel.HEALTH_COLOR)
	assert_object(WristPanel.health_color(50, 100)).is_equal(WristPanel.HEALTH_LOW_COLOR)
	assert_object(WristPanel.health_color(26, 100)).is_equal(WristPanel.HEALTH_LOW_COLOR)
	assert_object(WristPanel.health_color(25, 100)).is_equal(WristPanel.HEALTH_CRITICAL_COLOR)
	assert_object(WristPanel.health_color(0, 100)).is_equal(WristPanel.HEALTH_CRITICAL_COLOR)
	assert_object(WristPanel.health_color(10, 0)).is_equal(WristPanel.HEALTH_CRITICAL_COLOR)
