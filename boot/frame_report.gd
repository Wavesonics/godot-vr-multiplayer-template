class_name FrameReport
extends Node

## Logs PREFIX and the frame and physics times of the last INTERVAL seconds once every INTERVAL
## seconds, for reading off a headset's log while it is under load.
##
## Every value covers the whole window. fps is the frames counted in the window over its length.
## Frame times are the process deltas between rendered frames. Physics times are measured per physics
## tick, from the scene's first _physics_process callback to its last, using two child nodes at the
## lowest and highest physics priority: the game's scripts and the engine nodes that work in that
## pass. The physics server's own simulation step is not included, nor are rendering and network
## polling. The window opens on the first frame, which carries startup and is not counted.

const PREFIX := "FRAME_REPORT "
const INTERVAL := 10.0

## Whose players are counted; none are without one.
var session: GameSession = null

var _frames: int = 0
var _frame_seconds: float = 0.0
var _worst_frame: float = 0.0
var _ticks: int = 0
var _tick_seconds: float = 0.0
var _worst_tick: float = 0.0
var _next_at: float = INF
var _tick_started_usec: int = -1


## Calls `on_tick` from its _physics_process.
class TickEdge:
	extends Node

	var on_tick: Callable

	func _physics_process(_delta: float) -> void:
		on_tick.call()


func _ready() -> void:
	var first := TickEdge.new()
	first.process_physics_priority = -2147483648
	first.on_tick = func() -> void: _tick_started_usec = Time.get_ticks_usec()
	add_child(first)
	var last := TickEdge.new()
	last.process_physics_priority = 2147483647
	last.on_tick = _end_tick
	add_child(last)


func _process(delta: float) -> void:
	var line := advance(delta, Clock.now())
	if not line.is_empty():
		print(line)


## Counts one frame of `delta` seconds at `now` and returns the line when the window is over, else
## an empty string. The first call only opens the first window.
func advance(delta: float, now: float) -> String:
	if is_inf(_next_at):
		_next_at = now + INTERVAL
		take()
		return ""
	add_frame(delta)
	if now < _next_at:
		return ""
	_next_at = now + INTERVAL
	return take_line()


func add_frame(delta: float) -> void:
	_frames += 1
	_frame_seconds += delta
	_worst_frame = maxf(_worst_frame, delta)


## One physics tick whose scene pass took `seconds`.
func add_tick(seconds: float) -> void:
	_ticks += 1
	_tick_seconds += seconds
	_worst_tick = maxf(_worst_tick, seconds)


## Physics ticks counted in the current window.
func tick_count() -> int:
	return _ticks


## The window's report; the next window starts empty.
func take() -> Dictionary:
	var report := {
		"fps": snappedf(_frames / _frame_seconds, 0.1) if _frame_seconds > 0.0 else 0.0,
		"frame_ms_avg": snappedf(_frame_seconds * 1000.0 / _frames, 0.01) if _frames > 0 else 0.0,
		"frame_ms_worst": snappedf(_worst_frame * 1000.0, 0.01),
		"physics_ms_avg": snappedf(_tick_seconds * 1000.0 / _ticks, 0.01) if _ticks > 0 else 0.0,
		"physics_ms_worst": snappedf(_worst_tick * 1000.0, 0.01),
		"players": session.get_players().size() if session != null else 0,
	}
	_frames = 0
	_frame_seconds = 0.0
	_worst_frame = 0.0
	_ticks = 0
	_tick_seconds = 0.0
	_worst_tick = 0.0
	return report


## take() as one log line: PREFIX and the report in JSON.
func take_line() -> String:
	return PREFIX + JSON.stringify(take())


func _end_tick() -> void:
	if _tick_started_usec >= 0:
		add_tick((Time.get_ticks_usec() - _tick_started_usec) / 1000000.0)
		_tick_started_usec = -1
