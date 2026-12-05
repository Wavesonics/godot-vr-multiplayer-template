class_name Door
extends Node3D

## A door that opens for everyone when a player holds a DoorKey with the same key_id at its Lock.
## The server decides and syncs `open`; a door never closes again within its level's lifetime.
## Detection is a distance poll rather than an Area3D, so it works on a headless dedicated server.

## Emitted on every peer when the door opens, a late joiner's copy included.
signal opened

const LOCK_RADIUS := 0.25
const RISE := 2.2
const SLIDE_SECONDS := 0.6
## A door that opens this soon after it was loaded snaps open instead of sliding: the peer has just
## joined or loaded the level, and `open` arrives a little after the door itself.
const ARRIVAL_SECONDS := 0.5

@export var key_id: StringName = &"key"

## Synced from the server at spawn and on change. Setting it on a client changes only that
## client's own copy.
var open: bool = false:
	set(value):
		if open or not value:
			return
		open = true
		if is_node_ready():
			set_physics_process(false)
			_slide(0.0 if Clock.now() - _ready_at < ARRIVAL_SECONDS else SLIDE_SECONDS)
			opened.emit()

var _session: GameSession = null
var _level: Level = null
var _closed_y: float = 0.0
var _ready_at: float = -INF

@onready var _panel: Node3D = $Panel
@onready var _lock: Node3D = $Lock


func _ready() -> void:
	_closed_y = _panel.position.y
	_session = GameSession.of(self)
	_level = Level.of(self)
	_ready_at = Clock.now()
	# Only the server polls for keys.
	set_physics_process(_level != null and _session != null and _session.is_server())


func _physics_process(_delta: float) -> void:
	if not _session.is_server():
		return
	var lock_at := _lock.global_position
	for item: Grabbable in Grabbable.all_in(_level):
		var key := item as DoorKey
		if key != null and key_fits(key.key_id, key_id, key.is_held(), key.server_position().distance_to(lock_at)):
			open = true
			return


static func key_fits(key_id: StringName, lock_id: StringName, held: bool, distance: float) -> bool:
	return key_id == lock_id and held and is_finite(distance) and distance <= LOCK_RADIUS


func _slide(seconds: float) -> void:
	var top := _closed_y + RISE
	if seconds <= 0.0:
		_panel.position.y = top
		return
	var tween := create_tween()
	tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	tween.tween_property(_panel, "position:y", top, seconds)
