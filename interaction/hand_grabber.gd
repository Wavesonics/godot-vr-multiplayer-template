class_name HandGrabber
extends Area3D

## Sits on a controller of the local player's rig: grip grabs the nearest item in reach, letting go
## throws it with the hand's velocity, trigger uses it. Remote and headless bodies have no rig.
## What the hand holds is read from the items each physics frame, never kept longer, because server
## replies can move an item into or out of this hand in any order. Once an item is settled (see
## Grabbable.is_settled), an open hand lets go of whatever it shows, so an open hand ends up empty
## whatever order the replies came in. A grip that closes on an item another player holds waits for
## it, and takes it once it is free if the grip is still closed and the item still in reach.
## The controller pulses once when the server confirms an item in this hand.

const GRIP_ACTION := &"grip_click"
const TRIGGER_ACTION := &"trigger_click"
## The haptic output action in openxr_action_map.tres.
const HAPTIC_ACTION := "haptic"
## Seconds the grab pulse lasts.
const HAPTIC_DURATION := 0.05
## Strength of the grab pulse, 0 to 1.
const HAPTIC_AMPLITUDE := 0.5

## 0 is the left hand, 1 the right, as in Player.hand().
@export var hand_index: int = 0

var _controller: XRController3D = null
var _player: Player = null
var _tracker := VelocityTracker.new()
## Whether the hand is closed, set by grip_pressed() and grip_released().
var _grip_down: bool = false
## Last raw controller readings, for edge detection.
var _grip_input: bool = false
var _trigger_input: bool = false
## Grabbables in the current level, rebuilt when the level changes or an item enters or leaves the tree.
var _items_level_id: int = 0
var _items: Array[Grabbable] = []
var _items_dirty: bool = true
## The held item the closed grip waits for, or null.
var _awaited: Grabbable = null
## The item this hand last showed held with nothing pending, so a repeated reply never pulses again.
var _felt: Grabbable = null
## held_item() as of this physics frame, after any grip edge; null while inactive.
var _held: Grabbable = null
## Called as XRNode3D.trigger_haptic_pulse() for each grab pulse: the controller's by default.
## Tests put a spy here.
var haptic_pulse: Callable


func _ready() -> void:
	_controller = get_parent() as XRController3D
	if _controller != null:
		haptic_pulse = _controller.trigger_haptic_pulse
	var node := get_parent()
	while node != null and not node is Player:
		node = node.get_parent()
	_player = node as Player
	get_tree().node_added.connect(_on_node_added_or_removed)
	get_tree().node_removed.connect(_on_node_added_or_removed)


func _physics_process(delta: float) -> void:
	if not _is_active():
		_grip_down = false
		_awaited = null
		_felt = null
		_held = null
		return
	_held = held_item()
	_feel_grab(_held)
	_tracker.push(global_position, delta)
	var grip := _controller.is_button_pressed(GRIP_ACTION)
	if grip != _grip_input:
		_grip_input = grip
		if grip:
			grip_pressed()
		else:
			grip_released()
		_held = held_item()
	var trigger := _controller.is_button_pressed(TRIGGER_ACTION)
	if trigger and not _trigger_input:
		trigger_pressed()
	_trigger_input = trigger
	if not _grip_down:
		_let_go_if_open(_held)
	else:
		_take_awaited_if_free(_held)


## The item the local player holds in this hand, as the item itself says.
func held_item() -> Grabbable:
	for entry: Variant in _level_items():
		if not is_instance_valid(entry):
			continue
		var item: Grabbable = entry
		if item.is_held_by_local() and item.holder_hand == hand_index:
			return item
	return null


func grip_pressed() -> void:
	if not _is_active():
		return
	_grip_down = true
	if held_item() != null:
		return
	var item := grip_choice()
	if item != null and _is_taken(item):
		_awaited = item
	elif item != null:
		item.request_grab(hand_index, true)


func grip_released() -> void:
	_grip_down = false
	_awaited = null
	var item := held_item()
	if item != null:
		_throw(item)


func trigger_pressed() -> void:
	var item := held_item()
	if item != null:
		item.request_use()


## Free items, stealable ones, and the one in this player's other hand.
func nearest_grabbable() -> Grabbable:
	return _nearest_in_reach(false)


## What a grip closing now would go for: nearest_grabbable(), else the nearest item another player
## holds, which the grip would wait for.
func grip_choice() -> Grabbable:
	var item := nearest_grabbable()
	return item if item != null else _nearest_in_reach(true)


## The item to outline for this hand: grip_choice() while the hand is empty and its player alive.
## Reads what the hand holds as of this hand's last physics frame.
func outline_target() -> Grabbable:
	if not _is_active() or _held != null:
		return null
	return grip_choice()


## With `held_by_others`, only the items nearest_grabbable() leaves out because another player holds them.
func _nearest_in_reach(held_by_others: bool) -> Grabbable:
	var best: Grabbable = null
	var best_distance := INF
	for body: Node3D in get_overlapping_bodies():
		var item := body as Grabbable
		if item == null:
			continue
		if _is_taken(item) != held_by_others:
			continue
		var distance := global_position.distance_to(item.global_position)
		if distance < best_distance:
			best = item
			best_distance = distance
	return best


func _is_taken(item: Grabbable) -> bool:
	return item.is_held() and not item.stealable and item.holder_peer != multiplayer.get_unique_id()


## Pulses when this hand shows an item held with none of the item's requests pending, and that item
## is not the one it last pulsed for while still held.
func _feel_grab(item: Grabbable) -> void:
	if item == null:
		_felt = null
	elif item.is_settled() and item != _felt:
		_felt = item
		if _player.session.config.grab_haptics_enabled:
			haptic_pulse.call(HAPTIC_ACTION, 0.0, HAPTIC_AMPLITUDE, HAPTIC_DURATION, 0.0)


## A refused pass to the other hand, or the grant of a grab whose grip has since opened, can leave
## an item in this hand after its grip opened. Items grabbed by code are left to that code.
func _let_go_if_open(item: Grabbable) -> void:
	if item != null and item.is_settled() and not item.held_by_code:
		_throw(item)


func _take_awaited_if_free(held: Grabbable) -> void:
	if _awaited == null:
		return
	if not is_instance_valid(_awaited) or not _awaited.is_inside_tree():
		_awaited = null
	elif not _awaited.is_held() and held == null and overlaps_body(_awaited):
		var item := _awaited
		_awaited = null
		item.request_grab(hand_index, true)


func _throw(item: Grabbable) -> void:
	# Spin is not tracked, so a throw carries only the hand's linear velocity.
	item.request_release(_tracker.velocity(), Vector3.ZERO)


func _level_items() -> Array[Grabbable]:
	var level: Level = _player.session.get_level() if _player != null and _player.session != null else null
	var level_id := level.get_instance_id() if level != null else 0
	if level_id != _items_level_id or _items_dirty:
		_items_level_id = level_id
		_items_dirty = false
		_items = Grabbable.all_in(level)
	return _items


func _on_node_added_or_removed(node: Node) -> void:
	if node is Grabbable:
		_items_dirty = true


## Inactive on remote bodies and while its player is dead.
func _is_active() -> bool:
	return _controller != null and _player != null and _player.is_local() and _player.is_alive()
