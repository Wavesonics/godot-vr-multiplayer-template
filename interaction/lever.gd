class_name Lever
extends Node3D

## A lever pulled by hand. A player grips its handle (see HandToucher) and asks the server, which
## checks its own view of that hand as it does for a touch. The server alone decides the holder and
## announces it to every peer; there is no guess while a request is pending, so the arm starts to
## follow once the announcement arrives. A late joiner asks for the holder as it loads.
##
## The arm points at its holder's hand. Every peer works out `angle` itself, each frame, from the
## holder's hand on its own copy of that body, the way a held item follows its holder, so no lever
## state is sent by a client. Only the hand's position counts, never its basis. Once free, the arm
## falls back to rest over RETURN_SECONDS.
##
## The server's own angle alone decides a pull: `pulled` fires there when the arm first reaches
## LeverRules.PULL_ANGLE, and not again until it has dropped under LeverRules.REARM_ANGLE. The
## server lets go of the lever when its holder asks, when its view of the hand no longer grips the
## handle, when the holder dies or leaves, when `enabled` is false, and when `may_grip` stops
## allowing the holder.

## On the server, for each pull.
signal pulled(peer_id: int)
## On every peer for each pull, for feedback.
signal pull_shown(peer_id: int)
## On every peer when the holder it shows changes: 0 and -1 once the lever is let go.
signal holder_changed(peer_id: int, hand: int)
## On the server when `may_grip` refuses a grip the lever would otherwise have taken.
signal grip_refused(peer_id: int)

## Seconds the arm takes to fall back from fully pulled.
const RETURN_SECONDS := 0.3
const GROUP := &"levers"

@export var arm_length: float = 0.35:
	set(value):
		arm_length = value
		_show_arm()
## Whether grips are accepted. On the server this decides; on a client it only stops requests.
@export var enabled: bool = true

## Server only: called with a peer id, true when that peer may hold the lever. Unset means anyone.
var may_grip: Callable = Callable()
## As last announced by the server.
var holder_peer: int = 0
var holder_hand: int = -1
## Radians from rest, toward +Z.
var angle: float = 0.0

var _session: GameSession = null
## Server only: whether the next time the arm reaches PULL_ANGLE is a pull.
var _armed: bool = true
## Server only: peers already sent the holder once.
var _state_sent: Dictionary[int, bool] = {}

@onready var _arm: Node3D = $Arm
@onready var _rod: Node3D = $Arm/Rod
@onready var _handle: Node3D = $Arm/Handle
@onready var _click: AudioStreamPlayer3D = $Arm/Handle/Click


func _ready() -> void:
	add_to_group(GROUP)
	# After the players, so the arm uses this frame's hand pose.
	process_physics_priority = 10
	_session = GameSession.of(self)
	_click.stream = ClickSound.shared()
	_show_arm()
	if _in_session() and not multiplayer.is_server():
		_ask_state.rpc_id(GameSession.SERVER)


func _physics_process(delta: float) -> void:
	var hand := _holder_hand_local()
	if _is_server() and holder_peer != 0 and not _may_keep(hand):
		_set_holder(0, -1)
	if holder_peer != 0 and hand.is_finite():
		angle = LeverRules.angle_for(hand)
	else:
		angle = move_toward(angle, 0.0, LeverRules.MAX_ANGLE / RETURN_SECONDS * delta)
	if _is_server():
		_judge_pull()
	_show_arm()


## The session this lever belongs to, or null.
func session() -> GameSession:
	return _session


func is_held_by_local() -> bool:
	return holder_peer != 0 and holder_peer == multiplayer.get_unique_id()


## Where the handle is, in the world.
func handle_position() -> Vector3:
	return global_transform * LeverRules.tip(angle, arm_length)


## Whether a hand at `point`, in the world, is close enough to the handle to grip it.
func handle_in_reach(point: Vector3) -> bool:
	return LeverRules.still_gripping(_to_lever(point), angle, arm_length)


## Called on the gripping player's machine with the hand that grips: 0 left, 1 right.
func request_grip(hand: int) -> void:
	if not enabled or not _in_session() or (hand != 0 and hand != 1):
		return
	if multiplayer.is_server():
		_server_grip(GameSession.SERVER, hand)
	else:
		_ask_grip.rpc_id(GameSession.SERVER, Level.serial_of(self), hand)


func request_release() -> void:
	if not _in_session() or not is_held_by_local():
		return
	if multiplayer.is_server():
		_server_release(GameSession.SERVER)
	else:
		_ask_release.rpc_id(GameSession.SERVER, Level.serial_of(self))


func _in_session() -> bool:
	return _session != null and _session.is_active()


func _is_server() -> bool:
	return _in_session() and multiplayer.is_server()


func _to_lever(point: Vector3) -> Vector3:
	return global_transform.affine_inverse() * point


## The holder's hand in the lever's space on this peer's copy of the body, or Vector3.INF.
func _holder_hand_local() -> Vector3:
	if holder_peer == 0 or _session == null:
		return Vector3.INF
	var body := _session.get_body(holder_peer)
	if body == null:
		return Vector3.INF
	return _to_lever(body.hand(holder_hand).global_position)


## Server only. The hand is measured against the arc, at the angle it points the arm to, not
## against the arm's current angle: the arm takes this frame's angle from the hand only after this
## check, so a fast pull would leave last frame's handle behind and drop a hand that never left it.
## Off the ends of the arc the angle is clamped, so a hand pulled past the stop is still measured
## to the handle there.
func _may_keep(hand: Vector3) -> bool:
	var info := _session.get_player(holder_peer)
	return enabled and info != null and info.alive and _allowed(holder_peer) \
			and LeverRules.still_gripping(hand, LeverRules.angle_for(hand), arm_length)


func _allowed(peer: int) -> bool:
	return not may_grip.is_valid() or may_grip.call(peer)


func _judge_pull() -> void:
	if angle < LeverRules.REARM_ANGLE:
		_armed = true
	elif _armed and holder_peer != 0 and angle >= LeverRules.PULL_ANGLE:
		_armed = false
		pulled.emit(holder_peer)
		_show_pull(holder_peer)
		_pull_shown.rpc(holder_peer)


func _server_grip(peer: int, hand: int) -> void:
	if not enabled or holder_peer != 0 or (hand != 0 and hand != 1):
		return
	var body := _session.get_body(peer)
	var info := _session.get_player(peer)
	if body == null or info == null or not info.alive or not body.reach_trusted():
		return
	if not LeverRules.still_gripping(_to_lever(body.hand(hand).global_position), angle, arm_length):
		return
	if not _allowed(peer):
		grip_refused.emit(peer)
		return
	_set_holder(peer, hand)


func _server_release(peer: int) -> void:
	if peer == holder_peer:
		_set_holder(0, -1)


func _set_holder(peer: int, hand: int) -> void:
	_show_holder(peer, hand)
	_holder_changed.rpc(peer, hand)


func _show_holder(peer: int, hand: int) -> void:
	var shown_hand := hand if peer != 0 else -1
	if peer == holder_peer and shown_hand == holder_hand:
		return
	holder_peer = peer
	holder_hand = shown_hand
	holder_changed.emit(holder_peer, holder_hand)


func _show_pull(peer: int) -> void:
	pull_shown.emit(peer)
	_click.play()


func _show_arm() -> void:
	if not is_node_ready():
		return
	_arm.rotation.x = angle
	_rod.scale.y = arm_length
	_rod.position.y = arm_length / 2.0
	_handle.position.y = arm_length


func _from_server() -> bool:
	return not multiplayer.is_server() and multiplayer.get_remote_sender_id() == GameSession.SERVER


## Server only: false when the RPC sender is over its request rate.
func _within_rate() -> bool:
	return _session.requests.allow(multiplayer.get_remote_sender_id(), Clock.now())


@rpc("any_peer", "call_remote", "reliable")
func _ask_grip(serial: int, hand: int) -> void:
	if _is_server() and _within_rate() and serial == Level.serial_of(self):
		_server_grip(multiplayer.get_remote_sender_id(), hand)


@rpc("any_peer", "call_remote", "reliable")
func _ask_release(serial: int) -> void:
	if _is_server() and _within_rate() and serial == Level.serial_of(self):
		_server_release(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func _ask_state() -> void:
	# The first answer to each peer is free, as for Grabbable: a joiner asks for every control at once.
	if not _is_server() or holder_peer == 0:
		return
	var peer := multiplayer.get_remote_sender_id()
	if not _state_sent.has(peer) or _within_rate():
		_state_sent[peer] = true
		_holder_changed.rpc_id(peer, holder_peer, holder_hand)


@rpc("any_peer", "call_remote", "reliable")
func _holder_changed(peer: int, hand: int) -> void:
	if _from_server():
		_show_holder(peer, hand)


@rpc("any_peer", "call_remote", "reliable")
func _pull_shown(peer: int) -> void:
	if _from_server():
		_show_pull(peer)
