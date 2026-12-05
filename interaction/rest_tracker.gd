class_name RestTracker
extends RefCounted

## The server's watch over a free item it simulates: whether it is at rest, the serial that orders
## rests and wakes for clients (see ItemFollower), and the item synchronizer's interval, which is
## raised to RESTING_INTERVAL at rest rather than hiding the synchronizer, because a peer that cannot
## see an item's synchronizer cannot be sent the item's RPCs either.
##
## The engine stamps every sync with a 16-bit clock per peer that ticks on every network frame, even
## for a silent synchronizer, and a client drops a sync whose stamp is not newer than the last it
## took. After about 32,768 silent frames the clock can wrap behind the client's, and every sync of
## the wake that follows would be dropped. A heartbeat every HEARTBEAT_FRAMES keeps the client's
## last stamp within range.

enum Change { NONE, RESTED, WOKE, SEND_ONCE, QUIET }

const HEARTBEAT_FRAMES := 16384
## Seconds between syncs of an item at rest: in effect, never.
const RESTING_INTERVAL := 1.0e6

var at_rest: bool = false
var serial: int = 0
## Where the item came to rest; moved from there by code, it is awake.
var rest_transform: Transform3D = Transform3D.IDENTITY

var _quiet_frames: int = 0
var _beating: bool = false
var _sync: MultiplayerSynchronizer = null
var _interval: float = 0.0


func _init(sync: MultiplayerSynchronizer = null) -> void:
	_sync = sync
	if sync != null:
		_interval = sync.replication_interval


## Each physics tick of the free item: RESTED once it sleeps, WOKE once it moves again.
func watch(asleep: bool, at: Transform3D) -> Change:
	if at_rest:
		if asleep and at == rest_transform:
			return Change.NONE
		at_rest = false
		serial += 1
		_send(true)
		return Change.WOKE
	if not asleep:
		return Change.NONE
	at_rest = true
	serial += 1
	rest_transform = at
	_quiet_frames = 0
	_beating = false
	_send(false)
	return Change.RESTED


## Each network frame: SEND_ONCE when a resting item syncs once, QUIET the frame after.
func frame() -> Change:
	if not at_rest:
		return Change.NONE
	if _beating:
		_beating = false
		_send(false)
		return Change.QUIET
	_quiet_frames += 1
	if _quiet_frames < HEARTBEAT_FRAMES:
		return Change.NONE
	_quiet_frames = 0
	_beating = true
	_send(true)
	return Change.SEND_ONCE


## The item was picked up: no longer at rest, with no wake to announce.
func held() -> void:
	at_rest = false
	_beating = false
	_send(true)


func _send(on: bool) -> void:
	if _sync != null:
		_sync.replication_interval = _interval if on else RESTING_INTERVAL
