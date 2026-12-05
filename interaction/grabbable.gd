class_name Grabbable
extends RigidBody3D

## An item placed in a level that any player can pick up. The server decides who holds it.
## While held, the holder's peer is its multiplayer authority and moves it with its hand.
##
## A client shows its own guess while any of its grab or release requests for the item are
## unanswered. The server answers each request with _acknowledged() after any broadcast it caused,
## and replies arrive in order, so once nothing is pending the client shows exactly the last state
## the server announced. A late reply can never overwrite a newer guess. A request the server
## ignores (over the rate limit, or meant for an earlier level at the same path) is acknowledged too.
##
## A use fires `used` at once on the holder's own machine and, once the server accepts it, on every
## other peer, so it fires exactly once per use everywhere.
##
## The server syncs a free item while it moves. Once the body sleeps it sends one reliable _rested(),
## also its answer to a later _ask_state(), and then only a rare heartbeat (RestTracker). Clients
## ease a free item between syncs (ItemFollower). A non-finite transform is dropped on receipt.

signal grabbed(peer_id: int, hand: int)
signal released(peer_id: int)
signal used(peer_id: int)

## Layer 17, outside the XR Tools player body's mask, so a held item never pushes its holder.
const HELD_LAYER := 1 << 16

@export var stealable: bool = false
## Least seconds between uses. The server allows uses a little closer together, for network jitter.
@export var use_interval: float = 0.0

## Synced, in this order, by the Synchronizer: the sender's values on read, received values on write.
var net_rest: int:
	get: return _rest.serial if multiplayer.is_server() else _follower.serial
	set(value): _incoming_rest = value
var net_velocity: Vector3:
	get: return linear_velocity
	set(value): _incoming_velocity = value
var net_transform: Transform3D:
	get: return transform
	set(value): _receive(value)

## What this peer shows: the server's state, or this peer's guess while its requests are pending.
var holder_peer: int = 0
var holder_hand: int = -1
## True while the local peer holds the item through request_grab() called from code. Hand grabbers
## leave such items alone; one grabbed with a grip is let go when that grip is open. A grip pass to
## the other hand makes it grip-held, so if the server refuses the pass, the item returns to a hand
## whose grip is open and is dropped.
var held_by_code: bool = false

var _session: GameSession = null
var _validator: GrabValidator = null
var _free_layer: int = 1
## Holder and hand as last announced by the server.
var _confirmed: Vector2i = Vector2i(0, -1)
## This peer's grab and release requests the server has not acknowledged yet.
var _pending: int = 0
## Put back whenever the item would otherwise take a non-finite transform.
var _last_finite: Transform3D = Transform3D.IDENTITY
## Server only: peers already sent this item's state once.
var _state_sent: Dictionary[int, bool] = {}
## When the local holder last used the item, and when the server last accepted a use of it.
var _used_at: float = -INF
var _use_accepted_at: float = -INF
var _rest: RestTracker = null
var _follower: ItemFollower = ItemFollower.new()
var _incoming_rest: int = 0
var _incoming_velocity: Vector3 = Vector3.ZERO


func _ready() -> void:
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	# After the players, so a held item uses this frame's hand pose.
	process_physics_priority = 10
	_free_layer = collision_layer
	_last_finite = global_transform
	_follower.target = transform
	_follower.clearance = _clearance
	_rest = RestTracker.new(get_node_or_null("Synchronizer"))
	_session = GameSession.of(self)
	if _session != null:
		_validator = GrabValidator.new(self, _session)
	_update_body()
	# Only the server watches rests; see _process().
	set_process(_in_session() and multiplayer.is_server())
	if _in_session() and not multiplayer.is_server():
		_ask_state.rpc_id(GameSession.SERVER)


func _physics_process(delta: float) -> void:
	if holder_peer != 0 and _session != null:
		var body := _session.get_body(holder_peer)
		if body != null and body.hand(holder_hand).global_transform.is_finite():
			global_transform = body.hand(holder_hand).global_transform
	elif _in_session() and not is_multiplayer_authority():
		var next := _follower.step(transform, delta)
		if next != transform:
			transform = next
	elif _in_session() and multiplayer.is_server():
		match _rest.watch(sleeping, transform):
			RestTracker.Change.WOKE:
				sleeping = false
			RestTracker.Change.RESTED:
				_rested.rpc(_rest.rest_transform, _rest.serial)
	finite_transform()


func _process(_delta: float) -> void:
	_rest.frame()


## Hash of the path from the level root, so it is the same on every peer. Never 0.
func item_id() -> int:
	var level := Level.of(self)
	var path := String(level.get_path_to(self)) if level != null else String(name)
	var id := path.hash()
	return id if id != 0 else 1


## The current transform, or the last finite one (restored) if the current one is not finite.
func finite_transform() -> Transform3D:
	if global_transform.is_finite():
		_last_finite = global_transform
	else:
		global_transform = _last_finite
	return _last_finite


## Server only: where the server has the item. While it is held, the holder's hand as the server
## sees it, not the transform the holder syncs; not finite if the holder has no body.
func server_position() -> Vector3:
	if _validator == null or _session.grabs.holder_of(item_id()) == 0:
		return finite_transform().origin
	return _validator.held_transform().origin


func is_held() -> bool:
	return holder_peer != 0


## Free and asleep on the server. On a client, as the server last announced it. False before _ready.
func is_resting() -> bool:
	if _rest == null or not is_inside_tree():
		return false
	return holder_peer == 0 and (_rest.at_rest if multiplayer.is_server() else _follower.at_rest)


func is_held_by_local() -> bool:
	return holder_peer != 0 and holder_peer == multiplayer.get_unique_id()


## False while this peer waits for answers to its own requests; then it may show a guess.
func is_settled() -> bool:
	return _pending == 0


## Attaches the item to the local player's hand at once and asks the server, which may undo it.
## Called from code, the item stays held until request_release(); a HandGrabber passes `by_grip`.
func request_grab(hand: int, by_grip: bool = false) -> void:
	if not _in_session() or (hand != 0 and hand != 1):
		return
	held_by_code = not by_grip
	if multiplayer.is_server():
		_server_grab(GameSession.SERVER, hand)
		return
	_pending += 1
	_show(multiplayer.get_unique_id(), hand)
	_ask_grab.rpc_id(GameSession.SERVER, Level.serial_of(self), hand)


func request_release(linear: Vector3, angular: Vector3) -> void:
	if not _in_session() or not is_held_by_local():
		return
	held_by_code = false
	if multiplayer.is_server():
		_server_release(GameSession.SERVER, holder_hand, global_transform, linear, angular)
		return
	var hand := holder_hand
	var at := global_transform
	_pending += 1
	_show(0, -1)
	_ask_release.rpc_id(GameSession.SERVER, Level.serial_of(self), hand, at, linear, angular)


func request_use() -> void:
	if not _in_session() or not is_held_by_local():
		return
	var now := Clock.now()
	if now - _used_at < use_interval:
		return
	_used_at = now
	if multiplayer.is_server():
		_server_use(GameSession.SERVER)
	else:
		# Asked first, so the server has the use before any request a `used` listener sends.
		_ask_use.rpc_id(GameSession.SERVER)
		used.emit(multiplayer.get_unique_id())


## Server only: lets go of the item where it is, with no velocity. Used when the holder leaves.
func drop() -> void:
	if not _in_session() or not multiplayer.is_server() or holder_peer == 0:
		return
	var peer := holder_peer
	# A no-op after Session's release_all_for; keeps the arbiter in step when drop() is called alone.
	_validator.release(peer, holder_hand)
	var at := finite_transform()
	_confirm_release(peer, at, Vector3.ZERO, Vector3.ZERO)
	_released.rpc(peer, at)


## Every Grabbable under `root`, in tree order.
static func all_in(root: Node) -> Array[Grabbable]:
	var items: Array[Grabbable] = []
	if root == null:
		return items
	for child: Node in root.get_children():
		if child is Grabbable:
			items.append(child)
		items.append_array(all_in(child))
	return items


static func find_in(root: Node, id: int) -> Grabbable:
	for item: Grabbable in all_in(root):
		if item.item_id() == id:
			return item
	return null


func _server_grab(peer: int, hand: int) -> void:
	if _validator.grab(peer, hand):
		_confirm_holder(peer, hand)
		_holder_changed.rpc(peer, hand)


## Ignored unless `peer` holds the item in `hand`, so a release meant for one hand never drops it
## from the other.
func _server_release(peer: int, hand: int, at: Transform3D, linear: Vector3, angular: Vector3) -> void:
	var final := _validator.release_transform(at)
	if not _validator.release(peer, hand):
		return
	_confirm_release(peer, final, GrabRules.clamp_speed(linear, GrabRules.MAX_LINEAR_SPEED),
			GrabRules.clamp_speed(angular, GrabRules.MAX_ANGULAR_SPEED))
	_released.rpc(peer, final)


func _server_use(peer: int) -> void:
	var now := Clock.now()
	if _validator.may_use(peer) and Clock.spaced(now, _use_accepted_at, use_interval):
		_use_accepted_at = now
		used.emit(peer)
		_used.rpc(peer)


func _confirm_holder(peer: int, hand: int) -> void:
	var now := Vector2i(peer, hand if peer != 0 else -1)
	var changed := now != _confirmed
	_confirmed = now
	if is_settled():
		_show(now.x, now.y)
	else:
		_update_body()
	if changed and peer != 0:
		grabbed.emit(peer, hand)


func _confirm_release(peer: int, at: Transform3D, linear: Vector3, angular: Vector3) -> void:
	_confirmed = Vector2i(0, -1)
	_follower.at_rest = false
	if is_settled():
		_show(0, -1)
		global_transform = at if at.is_finite() else _last_finite
		finite_transform()
		_follower.aim(transform)
		if is_multiplayer_authority():
			linear_velocity = linear if linear.is_finite() else Vector3.ZERO
			angular_velocity = angular if angular.is_finite() else Vector3.ZERO
			sleeping = false
	else:
		_update_body()
	released.emit(peer)


func _show(peer: int, hand: int) -> void:
	holder_peer = peer
	holder_hand = hand if peer != 0 else -1
	_update_body()


## Authority (item and synchronizer, set_multiplayer_authority is recursive) follows the server's
## holder on every peer, because the synchronizer's own authority decides who sends and every peer
## must agree or sync is rejected. A peer that has asked to let go stops sending at once.
## Only the authority simulates a free item; everyone else follows the synchronizer.
func _update_body() -> void:
	var me := multiplayer.get_unique_id()
	var authority := _confirmed.x if _confirmed.x != 0 else GameSession.SERVER
	if authority == me and holder_peer != me:
		authority = GameSession.SERVER
	set_multiplayer_authority(authority)
	var held := holder_peer != 0
	var sending := is_multiplayer_authority()
	freeze = held or not sending
	collision_layer = HELD_LAYER if held else _free_layer
	if held:
		_rest.held()
	var shown := _follower.shown(held, sending, transform)
	if shown != transform:
		transform = shown


## The synchronizer's write of a received transform. On a held item it is the holder's claim, taken
## as is until this peer's next physics step puts the item on the holder's hand. A free item takes
## only the server's: a holder's sync carries the holder's own rest serial, which the follower must
## never take.
func _receive(value: Transform3D) -> void:
	if not value.is_finite():
		return
	if holder_peer != 0:
		_follower.aim(value)
		transform = value
	elif not multiplayer.is_server() and get_multiplayer_authority() == GameSession.SERVER:
		_follower.sync(value, _incoming_velocity, _incoming_rest)


## About the fraction of `motion` from `from`, both relative to the parent, that this item can make
## before it meets something in its collision mask: the test first pushes the item out of anything it
## overlaps at `from` and measures from there. On a sample resting on the floor any downward part of
## `motion` meets it at once, so the fraction is 0.
## It queries the physics server outside the physics step, which is safe only while
## physics/3d/run_on_separate_thread is off.
func _clearance(from: Transform3D, motion: Vector3) -> float:
	if not is_inside_tree():
		return 1.0
	var parent := get_parent_node_3d()
	var to_global := parent.global_transform if parent != null else Transform3D.IDENTITY
	var params := PhysicsTestMotionParameters3D.new()
	params.from = to_global * from
	params.motion = to_global.basis * motion
	var result := PhysicsTestMotionResult3D.new()
	if not PhysicsServer3D.body_test_motion(get_rid(), params, result):
		return 1.0
	return result.get_collision_safe_fraction()


func _in_session() -> bool:
	return _session != null and _session.is_active()


## Server only: false when the RPC sender is over its request rate.
func _within_rate() -> bool:
	return _session.requests.allow(multiplayer.get_remote_sender_id(), Clock.now())


func _from_server() -> bool:
	return not multiplayer.is_server() and multiplayer.get_remote_sender_id() == GameSession.SERVER


@rpc("any_peer", "call_remote", "reliable")
func _ask_grab(serial: int, hand: int) -> void:
	if _in_session() and multiplayer.is_server():
		var peer := multiplayer.get_remote_sender_id()
		if _within_rate() and serial == Level.serial_of(self):
			_server_grab(peer, hand)
		_acknowledged.rpc_id(peer)


@rpc("any_peer", "call_remote", "reliable")
func _ask_release(serial: int, hand: int, at: Transform3D, linear: Vector3, angular: Vector3) -> void:
	if _in_session() and multiplayer.is_server():
		var peer := multiplayer.get_remote_sender_id()
		if _within_rate() and serial == Level.serial_of(self):
			_server_release(peer, hand, at, linear, angular)
		_acknowledged.rpc_id(peer)


@rpc("any_peer", "call_remote", "reliable")
func _ask_use() -> void:
	if _in_session() and multiplayer.is_server() and _within_rate():
		_server_use(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func _ask_state() -> void:
	# Every item asks as it loads, so a joiner into a level of many held items would outrun its
	# budget; each peer's first answer is free.
	# A free item that is moving answers with its next sync.
	if not _in_session() or not multiplayer.is_server() or (holder_peer == 0 and not _rest.at_rest):
		return
	var peer := multiplayer.get_remote_sender_id()
	if not _state_sent.has(peer) or _within_rate():
		_state_sent[peer] = true
		if holder_peer != 0:
			_holder_changed.rpc_id(peer, holder_peer, holder_hand)
		else:
			_rested.rpc_id(peer, _rest.rest_transform, _rest.serial)


@rpc("any_peer", "call_remote", "reliable")
func _holder_changed(peer: int, hand: int) -> void:
	if _from_server():
		_confirm_holder(peer, hand)


@rpc("any_peer", "call_remote", "reliable")
func _released(peer: int, at: Transform3D) -> void:
	if _from_server():
		_confirm_release(peer, at, Vector3.ZERO, Vector3.ZERO)


@rpc("any_peer", "call_remote", "reliable")
func _rested(at: Transform3D, serial: int) -> void:
	if _from_server():
		_follower.rest(at, serial)


@rpc("any_peer", "call_remote", "reliable")
func _acknowledged() -> void:
	if _from_server() and _pending > 0:
		_pending -= 1
		if is_settled():
			_show(_confirmed.x, _confirmed.y)


@rpc("any_peer", "call_remote", "reliable")
func _used(peer: int) -> void:
	if _from_server() and peer != multiplayer.get_unique_id():
		used.emit(peer)
