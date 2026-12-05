class_name Touchable
extends Area3D

## A spot that players press with their hands. The toucher's machine detects the touch (see
## HandToucher) and asks the server, which checks the fingertip of its own view of that hand before
## accepting. A request the server refuses is dropped without a reply; the toucher asks again while
## the hand stays in contact. An accepted touch fires `touched` on the server and `touch_shown` on
## every peer. A request may name its contact, one hand's stay on the control: the server accepts
## at most one touch per contact, so asking again after an accepted touch whose `touch_shown` has
## not come back yet does nothing.
##
## A local_only control belongs to the local player, like a wrist panel on their own rig. There is
## no request: the touch is the local machine's alone and both signals fire there only, so a
## local_only touchable needs no level or session.
##
## Its collision sphere of `radius` is made in code, so a scene gives it no shape of its own.

## On the server once it accepts a touch, or on the local machine for a local_only touchable.
signal touched(peer_id: int, hand: int)
## On every peer for each accepted touch, for feedback.
signal touch_shown(peer_id: int)
## Alongside touch_shown, with the contact the accepted request named (0 for none). Contact ids are
## unique only on the machine that made them, so only that player's own machine can match them.
signal contact_shown(peer_id: int, contact: int)

## Layer 19.
const LAYER := 1 << 18

@export var radius: float = 0.05:
	set(value):
		radius = value
		if _shape != null:
			_shape.radius = value
## Least seconds between touches. Requests, and the touches the server accepts, may come a little
## closer together, for network jitter.
@export var cooldown: float = 0.3
@export var local_only: bool = false
@export var enabled: bool = true

var _session: GameSession = null
var _shape: SphereShape3D = null
var _entered_tree_frame: int = 0
var _entered_tree_at: float = 0.0
## When this machine last sent or made a touch.
var _requested_at: float = -INF
## Server only: when it last accepted a touch, and per player the contact of their last accepted one.
var _accepted_at: float = -INF
var _accepted_contact: Dictionary[int, int] = {}


func _enter_tree() -> void:
	_entered_tree_frame = Engine.get_physics_frames()
	_entered_tree_at = Clock.now()


func _ready() -> void:
	collision_layer = LAYER
	collision_mask = 0
	monitoring = false
	monitorable = true
	_shape = SphereShape3D.new()
	_shape.radius = radius
	var holder := CollisionShape3D.new()
	holder.name = "Shape"
	holder.shape = _shape
	add_child(holder)
	_session = GameSession.of(self)
	if _session != null:
		_session.player_left.connect(func(peer: int) -> void: _accepted_contact.erase(peer))


## The physics frame, by Engine.get_physics_frames(), in which the touchable last entered the tree.
func entered_tree_frame() -> int:
	return _entered_tree_frame


## When, by Clock.now(), the touchable last entered the tree.
func entered_tree_time() -> float:
	return _entered_tree_at


## Called on the toucher's machine with the hand that touched: 0 left, 1 right. `contact`, when not
## 0, names the hand's stay on the control, the same for every request of that stay.
func request_touch(hand: int, contact: int = 0) -> void:
	if not enabled or (hand != 0 and hand != 1):
		return
	var now := Clock.now()
	if local_only:
		if now - _requested_at < cooldown:
			return
		_requested_at = now
		var me := multiplayer.get_unique_id()
		touched.emit(me, hand)
		_show(me, contact)
		return
	if _session == null or not _session.is_active() or not Clock.spaced(now, _requested_at, cooldown):
		return
	_requested_at = now
	if multiplayer.is_server():
		_server_touch(GameSession.SERVER, hand, contact)
	else:
		_ask_touch.rpc_id(GameSession.SERVER, Level.serial_of(self), hand, contact)


func _server_touch(peer: int, hand: int, contact: int) -> void:
	var now := Clock.now()
	if not enabled or local_only or not Clock.spaced(now, _accepted_at, cooldown):
		return
	if contact != 0 and _accepted_contact.get(peer, 0) == contact:
		return
	var body := _session.get_body(peer)
	var info := _session.get_player(peer)
	if body == null or info == null or not info.alive or not body.reach_trusted():
		return
	if (hand != 0 and hand != 1) or not TouchRules.tip_in_touch(body.hand(hand).global_transform, global_position, radius):
		return
	_accepted_at = now
	_accepted_contact[peer] = contact
	touched.emit(peer, hand)
	_show(peer, contact)
	_shown.rpc(peer, contact)


@rpc("any_peer", "call_remote", "reliable")
func _ask_touch(serial: int, hand: int, contact: int) -> void:
	if _session == null or not _session.is_active() or not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if not _session.requests.allow(peer, Clock.now()):
		return
	if serial != Level.serial_of(self):
		return
	_server_touch(peer, hand, contact)


func _show(peer: int, contact: int) -> void:
	touch_shown.emit(peer)
	contact_shown.emit(peer, contact)


@rpc("any_peer", "call_remote", "reliable")
func _shown(peer: int, contact: int) -> void:
	if not multiplayer.is_server() and multiplayer.get_remote_sender_id() == GameSession.SERVER:
		_show(peer, contact)
