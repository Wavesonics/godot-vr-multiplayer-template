class_name FallTracker
extends RefCounted

## Finds falls in the head heights the server receives for one player, one push() per pose.
##
## Only the poses that reach the server are judged, so skipping a fall is an accepted limit: a
## modified client can leave out the poses in between. A head jump of more than PoseRules.MAX_HEAD_STEP
## costs it some reach for a moment, but stepping down just under that per pose with a still pose
## between, sending one non-finite pose, or pausing its poses for MAX_GAP costs it nothing.

## Downward speed, in metres per second, that starts a fall once two speed readings in a row exceed it.
const FALLING_SPEED := 3.0
## A fall ends on two readings in a row under this. One alone is not enough: after a frame stall the
## host runs the missed physics frames back to back, so the first reading spans the stall but holds
## one frame's descent, and reads slow in mid-air. It is above how fast the head goes down walking
## down a slope (about 1.4 m/s on the arena's ramp), so landing on one and walking on
## counts at touchdown.
const LANDED_SPEED := 2.5
## No speed is read over a shorter gap: a sample this soon after the last one read is passed over. A
## host that falls behind runs several physics frames at once, packets arrive in bursts after a
## stall, and the clock ticks in whole milliseconds.
const MIN_GAP := 0.015
## A longer gap between samples resets the tracker.
const MAX_GAP := 0.5
## A head this close below the top of the descent still counts as being at the top.
const TOP_SLACK := 0.05

## Metres per second squared, the gravity falls happen under.
var gravity: float = 9.8
## The last sample a speed was read to. Floats are 64 bits in GDScript, so the clock keeps its
## precision however long the server runs.
var _last_time: float = NAN
var _last_height: float = NAN
## Where the current descent began: the highest sample since the head last rose, and when the head
## was last there.
var _top: float = NAN
var _top_time: float = NAN
var _fast_readings: int = 0
var _peak: float = 0.0
## The landing speed the last reading would end the fall at, held until the next reading confirms it;
## NAN when none is held.
var _held_landing: float = NAN
var _held_report: Dictionary = {}
var _report: Dictionary = {}


func _init(fall_gravity: float = 9.8) -> void:
	gravity = fall_gravity


## The landing speed on the sample where a fall ends, else 0. The landing is judged on the first slow
## reading and returned on the second (see LANDED_SPEED). It is the lowest of three bounds, since
## speeds are read between arrival times, and network jitter or a burst of samples can make one look
## fast: the highest speed read during the fall; the speed a free fall from the top of the descent
## reaches; and twice the descent's average rate, which no fall from rest under steady acceleration
## exceeds. The last keeps a walk down a ramp with one bad pair of readings from landing as a fall.
## For a descent at constant speed v it is 2v, so a lift or platform going down faster than 3.5 m/s
## over more than 2.5 m is held back only by the peak reading, and with the default tuning its riders
## can be hurt when it stops.
func push(height: float, now: float) -> float:
	if not is_finite(height) or not is_finite(now):
		reset()
		return 0.0
	if is_nan(_last_time):
		_start_at(height, now)
		return 0.0
	var gap := now - _last_time
	if gap < 0.0 or gap > MAX_GAP:
		reset()
		_start_at(height, now)
		return 0.0
	if gap < MIN_GAP:
		return 0.0
	var previous := _last_height
	var speed := (previous - height) / gap
	var previous_time := _last_time
	_last_time = now
	_last_height = height
	if not is_nan(_held_landing):
		var held := _held_landing
		_held_landing = NAN
		if speed < LANDED_SPEED:
			_fast_readings = 0
			_peak = 0.0
			_top = height
			_top_time = now
			_report = _held_report
			_report["confirmed"] = true
			return held
		_report = _held_report
		_report["confirmed"] = false
	elif _fast_readings >= 2 and speed < LANDED_SPEED:
		# The head may come back up a little as the legs take the landing.
		var drop := maxf(_top - minf(previous, height), 0.0)
		var elapsed := (previous_time + now) / 2.0 - _top_time
		var landing := minf(_peak, sqrt(2.0 * gravity * drop))
		if elapsed > 0.0:
			landing = minf(landing, 2.0 * drop / elapsed)
		_held_landing = landing
		_held_report = {"drop": drop, "elapsed": elapsed, "peak": _peak, "speed": landing}
		return 0.0
	if height > previous:
		_top = height
		_top_time = now
	elif height >= _top - TOP_SLACK:
		_top_time = now
	if speed > FALLING_SPEED:
		_fast_readings += 1
		_peak = maxf(_peak, speed)
	elif _fast_readings < 2:
		_fast_readings = 0
		_peak = 0.0
	return 0.0


## The last slow reading in a fall that the next reading judged, then forgets it; empty when there is
## none. "drop", "elapsed", "peak" and "speed" are the drop from the top, the time since it, the
## highest speed read and the landing speed, as that reading found them; "confirmed" is false when the
## next reading was not slow and the fall went on.
func take_report() -> Dictionary:
	var report := _report
	_report = {}
	return report


func reset() -> void:
	_held_report = {}
	_report = {}
	_last_time = NAN
	_last_height = NAN
	_top = NAN
	_top_time = NAN
	_fast_readings = 0
	_peak = 0.0
	_held_landing = NAN


func _start_at(height: float, now: float) -> void:
	_last_time = now
	_last_height = height
	_top = height
	_top_time = now
