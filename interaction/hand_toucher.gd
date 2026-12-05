class_name HandToucher
extends Area3D

## Sits on a controller of the local player's rig, its fingertip sphere (TouchRules.TIP_OFFSET and
## TIP_RADIUS) just ahead of the hand, and asks each Touchable it comes into contact with for one
## touch per contact. A refused request is asked again every RETRY_EVERY seconds while the contact
## lasts, until this player's touch is shown; then nothing more until the hand leaves and comes back.
## Remote and headless bodies have no rig. While its player is dead the toucher grips nothing and
## touches only local_only controls on its own player's body (the wrist panel), so a dead player can
## still mute and leave. The right hand's toucher then shows a bright mark at its fingertip, drawn
## over the death fade, so the player can aim at the panel on a black view.
##
## A contact that begins while the toucher is inert, or while the touchable is settling (see
## is_settling(): a level loading with a button where the hand rests), asks nothing. A
## disabled control ends the contact the same way, so a hand resting on it does not press it the
## moment it is enabled. Dying ends every contact, so a hand resting on a control does not press it
## at death or on revival. Another player's local_only controls are skipped altogether; a
## local_only control on no player's body (a roster board's buttons, say) belongs to whoever touches
## it on their own machine.
##
## The toucher also grips levers. When the grip closes with the hand within LeverRules.GRIP_REACH of
## a free lever's handle, it asks for that lever, and asks again every RETRY_EVERY seconds while the
## grip stays closed and the handle in reach, until the lever shows this hand holding it. An open
## grip lets go of any lever this hand holds, asking again every RETRY_EVERY seconds, so a grip the
## server grants after the hand has opened is let go too. HandGrabber reads the same grip, so a grip
## that closes on a handle with an item in reach takes both.

const RETRY_EVERY := 0.25
## Seconds a touchable settles for after entering the tree. The frames that time takes at the current
## tick rate must pass as well, so a long first frame after a load cannot use the time up.
const SETTLE_SECONDS := 0.3
## Above player.tscn's DeathFade (120) and everything WristPanel draws over it.
const TIP_MARKER_PRIORITY := 127
const TIP_MARKER_RADIUS := 0.008
const TIP_MARKER_COLOR := Color(1.0, 0.9, 0.2)


class Contact:
	extends RefCounted
	## Unique on this machine, so the server can tell a new contact from a retry. 0 when the contact
	## asks nothing.
	var id: int = 0
	var asked_at: float = -INF
	var done: bool = false
	## Connected to the touchable's contact_shown while the contact lasts.
	var on_shown: Callable = Callable()


## Contact ids handed out so far, shared by every toucher on this machine.
static var _contacts_made: int = 0

## 0 is the left hand, 1 the right, as in Player.hand().
@export var hand_index: int = 0

var _controller: XRController3D = null
var _player: Player = null
var _contacts: Dictionary[Touchable, Contact] = {}
## Whether the hand is closed, set by grip_pressed() and grip_released().
var _grip_down: bool = false
## Last raw controller reading, for edge detection.
var _grip_input: bool = false
## The lever the closed grip reaches for until it holds it, or null.
var _lever: Lever = null
var _lever_asked_at: float = -INF
var _release_asked_at: float = -INF
var _was_alive: bool = true
var _tip_marker: MeshInstance3D = null


func _ready() -> void:
	_controller = get_parent() as XRController3D
	var node := get_parent()
	while node != null and not node is Player:
		node = node.get_parent()
	_player = node as Player
	var tip := CollisionShape3D.new()
	tip.name = "Tip"
	var sphere := SphereShape3D.new()
	sphere.radius = TouchRules.TIP_RADIUS
	tip.shape = sphere
	tip.position = TouchRules.TIP_OFFSET
	add_child(tip)
	if hand_index == 1:
		_tip_marker = _make_tip_marker()
		add_child(_tip_marker)
	area_entered.connect(_on_area_entered)
	area_exited.connect(_on_area_exited)


func _physics_process(_delta: float) -> void:
	var alive := _player != null and _player.is_alive()
	if _was_alive and not alive:
		for contact: Contact in _contacts.values():
			contact.done = true
	_was_alive = alive
	if _tip_marker != null:
		_tip_marker.visible = _player != null and not alive
	_update_grip()
	_update_contacts()


## The right hand's fingertip mark, null on the left hand.
func tip_marker() -> MeshInstance3D:
	return _tip_marker


static func _make_tip_marker() -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = TIP_MARKER_COLOR
	material.no_depth_test = true
	# The transparent pass is the one drawn in render_priority order.
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.render_priority = TIP_MARKER_PRIORITY
	var sphere := SphereMesh.new()
	sphere.radius = TIP_MARKER_RADIUS
	sphere.height = TIP_MARKER_RADIUS * 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	sphere.material = material
	var marker := MeshInstance3D.new()
	marker.name = "TipMarker"
	marker.mesh = sphere
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.position = TouchRules.TIP_OFFSET
	marker.visible = false
	return marker


func _update_contacts() -> void:
	if _contacts.is_empty():
		return
	var now := Clock.now()
	for key: Variant in _contacts.keys():
		if not is_instance_valid(key):
			_contacts.erase(key)
			continue
		var touchable: Touchable = key
		var contact := _contacts[touchable]
		if not _may_ask(touchable):
			contact.done = true
		elif not contact.done and now - contact.asked_at >= RETRY_EVERY:
			_ask(touchable, contact)


func _update_grip() -> void:
	if not _is_active():
		_grip_down = false
		_lever = null
		return
	var grip := _controller.is_button_pressed(HandGrabber.GRIP_ACTION)
	if grip != _grip_input:
		_grip_input = grip
		if grip:
			grip_pressed()
		else:
			grip_released()
	var now := Clock.now()
	if _grip_down:
		if _lever == null:
			return
		if not is_instance_valid(_lever) or _holds(_lever) or _lever.holder_peer != 0 \
				or not _lever.handle_in_reach(global_position):
			_lever = null
		elif now - _lever_asked_at >= RETRY_EVERY:
			_ask_lever()
	elif now - _release_asked_at >= RETRY_EVERY:
		_let_go_of_levers()


func grip_pressed() -> void:
	if not _is_active():
		return
	_grip_down = true
	_lever = _nearest_free_lever()
	if _lever != null:
		_ask_lever()


func grip_released() -> void:
	_grip_down = false
	_lever = null
	_let_go_of_levers()


## The lever this hand holds, as the lever says, or null.
func held_lever() -> Lever:
	for lever: Lever in _levers():
		if _holds(lever):
			return lever
	return null


func _nearest_free_lever() -> Lever:
	var best: Lever = null
	var best_distance := INF
	for lever: Lever in _levers():
		if lever.holder_peer != 0 or not lever.enabled or not lever.handle_in_reach(global_position):
			continue
		var distance := global_position.distance_to(lever.handle_position())
		if distance < best_distance:
			best = lever
			best_distance = distance
	return best


## The levers in this player's session.
func _levers() -> Array[Lever]:
	var result: Array[Lever] = []
	if _player == null or _player.session == null:
		return result
	for node: Node in get_tree().get_nodes_in_group(Lever.GROUP):
		var lever := node as Lever
		if lever != null and lever.session() == _player.session:
			result.append(lever)
	return result


func _holds(lever: Lever) -> bool:
	return lever.is_held_by_local() and lever.holder_hand == hand_index


func _ask_lever() -> void:
	_lever_asked_at = Clock.now()
	_lever.request_grip(hand_index)


func _let_go_of_levers() -> void:
	var lever := held_lever()
	if lever != null:
		_release_asked_at = Clock.now()
		lever.request_release()


func touching() -> Array[Touchable]:
	var result: Array[Touchable] = []
	for area: Area3D in get_overlapping_areas():
		if area is Touchable:
			result.append(area)
	return result


func _on_area_entered(area: Area3D) -> void:
	var touchable := area as Touchable
	if touchable == null or (touchable.local_only and not _may_touch_local(touchable)):
		return
	var contact := Contact.new()
	_contacts[touchable] = contact
	if not _may_ask(touchable) or is_settling(touchable):
		contact.done = true
		return
	_contacts_made += 1
	contact.id = _contacts_made
	contact.on_shown = func(peer: int, shown: int) -> void:
		if peer == multiplayer.get_unique_id() and shown == contact.id:
			contact.done = true
	touchable.contact_shown.connect(contact.on_shown)
	_ask(touchable, contact)


## Whether `touchable` entered the tree less than SETTLE_SECONDS ago, or fewer physics frames ago than
## SETTLE_SECONDS takes at the current tick rate. Requiring both keeps a change of rate mid-settle
## from shortening it.
static func is_settling(touchable: Touchable) -> bool:
	var frames := roundi(SETTLE_SECONDS * Engine.physics_ticks_per_second)
	return Engine.get_physics_frames() - touchable.entered_tree_frame() < frames \
			or Clock.now() - touchable.entered_tree_time() < SETTLE_SECONDS


func _on_area_exited(area: Area3D) -> void:
	var touchable := area as Touchable
	if touchable == null:
		return
	var contact: Contact = _contacts.get(touchable)
	_contacts.erase(touchable)
	if contact != null and contact.on_shown.is_valid() and touchable.contact_shown.is_connected(contact.on_shown):
		touchable.contact_shown.disconnect(contact.on_shown)


func _ask(touchable: Touchable, contact: Contact) -> void:
	contact.asked_at = Clock.now()
	touchable.request_touch(hand_index, contact.id)


func _may_touch_local(touchable: Touchable) -> bool:
	if _player == null:
		return false
	var node := touchable.get_parent()
	while node != null and not node is Player:
		node = node.get_parent()
	return node == null or node == _player


## Whether a touch of `touchable` may be asked for now: never while it is disabled, always while
## alive, and while dead only for this player's own local_only controls.
func _may_ask(touchable: Touchable) -> bool:
	if not _is_local_rig() or not touchable.enabled:
		return false
	return _player.is_alive() or (touchable.local_only and _player.is_ancestor_of(touchable))


func _is_local_rig() -> bool:
	return _controller != null and _player != null and _player.is_local()


func _is_active() -> bool:
	return _is_local_rig() and _player.is_alive()
