class_name VelocityTracker
extends RefCounted

## Seconds of motion the velocity is averaged over, the same at any physics rate: four 60 Hz steps.
const WINDOW := 4.0 / 60.0
## Bounds the samples kept when pushes come far faster than any physics rate.
const MAX_SAMPLES := 64

var _positions: Array[Vector3] = []
## _deltas[i] is the time from _positions[i - 1] to _positions[i]; _deltas[0] is unused.
var _deltas: Array[float] = []
## Time from the oldest kept position to the newest.
var _span: float = 0.0


## `delta` is the time since the previous push.
func push(position: Vector3, delta: float) -> void:
	if delta <= 0.0:
		return
	_positions.append(position)
	_deltas.append(delta)
	if _positions.size() > 1:
		_span += delta
	# Drops the oldest position while the rest still span the window.
	while _positions.size() > MAX_SAMPLES or (_positions.size() > 2 and _span - _deltas[1] >= WINDOW - 1e-6):
		_span -= _deltas[1]
		_positions.pop_front()
		_deltas.pop_front()


## Mean velocity from the oldest kept position to the newest, over about WINDOW seconds.
func velocity() -> Vector3:
	if _positions.size() < 2 or _span <= 0.0:
		return Vector3.ZERO
	return (_positions.back() - _positions.front()) / _span


func reset() -> void:
	_positions.clear()
	_deltas.clear()
	_span = 0.0
