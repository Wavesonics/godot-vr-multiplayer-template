class_name ItemFollower
extends RefCounted

## A client's view of a free item that the server simulates: where the server last had it, and the
## transform to show each physics tick, eased toward that and led on at the sent velocity.
##
## The server bumps a serial each time the item comes to rest and each time it wakes, and sends it
## with every sync and rest announcement. Anything carrying an older serial than the last one taken
## was overtaken in transit and is ignored; a sync carrying the serial of the rest it follows is the
## server's heartbeat during that rest and changes nothing.

## Seconds of velocity the shown item may lead the last sync by: one sync interval (0.05 s) and a
## tick of a 60 Hz server, whose syncs come 3 or 4 ticks apart. A sync one tick late then finds the
## shown item still moving at speed.
const MAX_LEAD := 0.07
## Metres per second under which a sync's velocity is not led on.
const STILL_SPEED := 0.1
## Metres from where a resting item lies at which it is put exactly there.
const SETTLED_DISTANCE := 0.001

## The server's last word on where the item is.
var target: Transform3D = Transform3D.IDENTITY
## The server last announced the item free and asleep.
var at_rest: bool = false
var serial: int = 0
## False until the server or this peer has said where the item is; the first word is not eased.
var has_state: bool = false
## func(from: Transform3D, motion: Vector3) -> float: the fraction of `motion` the item can make from
## `from` before it meets something. The lead stops there, so a sync taken as the item lands, already
## in the floor and still falling, is not led on through it.
var clearance: Callable = Callable()

var _lead: Vector3 = Vector3.ZERO
var _lead_time: float = MAX_LEAD
var _last_velocity: Vector3 = Vector3.ZERO
var _age: float = 0.0
var _snap: bool = false
var _shown_held: bool = false
var _was_sending: bool = false


## Where this peer puts the item itself, as when it lets go.
func aim(at: Transform3D) -> void:
	target = at
	_lead = Vector3.ZERO
	_last_velocity = Vector3.ZERO
	_age = 0.0
	has_state = true


## A sync from the server. False when it is ignored: overtaken, or a heartbeat.
func sync(at: Transform3D, velocity: Vector3, sync_serial: int) -> bool:
	if not at.is_finite() or sync_serial < serial or (sync_serial == serial and at_rest):
		return false
	serial = sync_serial
	at_rest = false
	var speed := GrabRules.clamp_speed(velocity if velocity.is_finite() else Vector3.ZERO,
			GrabRules.MAX_LINEAR_SPEED)
	# A bounce reverses the velocity; leading on from before it would show the item through a wall.
	var bounced := speed.dot(_last_velocity) < 0.0
	_lead = Vector3.ZERO if bounced or speed.length() < STILL_SPEED else speed
	_last_velocity = speed
	_lead_time = MAX_LEAD
	if _lead != Vector3.ZERO and clearance.is_valid():
		var clear: float = clearance.call(at, _lead * MAX_LEAD)
		_lead_time *= clampf(clear, 0.0, 1.0) if is_finite(clear) else 0.0
	_take(at)
	return true


## The server's announcement that the item came to rest at `at`. False when overtaken.
func rest(at: Transform3D, rest_serial: int) -> bool:
	if not at.is_finite() or rest_serial <= serial:
		return false
	serial = rest_serial
	at_rest = true
	_lead = Vector3.ZERO
	_last_velocity = Vector3.ZERO
	_take(at)
	return true


## Where to show the item, from `current`, once this peer shows it `held` or not and `sending` its
## syncs or not. A peer that stops sending keeps the item where it is until the server says
## otherwise; one that stops showing its guess of a hold puts it back where the server last had it.
func shown(held: bool, sending: bool, current: Transform3D) -> Transform3D:
	var was_held := _shown_held
	var was_sending := _was_sending
	_shown_held = held
	_was_sending = sending
	if held:
		at_rest = false
	elif not sending and was_sending:
		aim(current)
	elif not sending and was_held:
		return target
	return current


## The transform to show this tick, from `current`.
func step(current: Transform3D, delta: float) -> Transform3D:
	if _snap:
		_snap = false
		return target
	if current == target and _lead == Vector3.ZERO:
		return current
	_age += delta
	var goal := target.translated(_lead * minf(_age, _lead_time))
	var next := PoseInterpolator.step(current, goal, delta)
	if at_rest and next.origin.distance_to(goal.origin) < SETTLED_DISTANCE:
		return goal
	return next


func _take(at: Transform3D) -> void:
	target = at
	_age = 0.0
	if not has_state:
		has_state = true
		_snap = true
