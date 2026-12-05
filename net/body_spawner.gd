class_name BodySpawner
extends Node3D

## The session's Bodies node: one Player per PlayerInfo, spawned by the server once a level exists,
## respawned at the new level's spawn points after a level change and freed when the player leaves.

const PLAYER_SCENE := preload("res://player/player.tscn")

var _session: GameSession = null
## Server only: the spawn index each living body was placed at.
var _spawn_slots: Dictionary[int, int] = {}

@onready var _spawner: MultiplayerSpawner = $BodySpawner


func _ready() -> void:
	_spawner.spawn_function = _spawn_body


## Called by the session as it connects its own signals, so the order of its listeners stays fixed.
func attach(session: GameSession) -> void:
	_session = session
	session.player_joined.connect(_on_player_joined)
	session.player_left.connect(_on_player_left)
	session.level_changed.connect(_on_level_changed)


func get_body(peer_id: int) -> Player:
	var body := get_node_or_null(str(peer_id)) as Player
	if body == null or body.is_queued_for_deletion():
		return null
	return body


## The level spawn point of the slot `peer_id`'s body was placed at. Slots are known only on the server.
func spawn_transform_for(peer_id: int) -> Transform3D:
	var level := _session.get_level()
	if level == null:
		return Transform3D.IDENTITY
	return level.spawn_point(_spawn_slots.get(peer_id, 0))


## Removed now so respawned bodies can take the same names, and freed later in case a body is the caller.
func free_all() -> void:
	_spawn_slots.clear()
	for child: Node in get_children():
		if child is Player:
			remove_child(child)
			child.queue_free()


func _spawn_player_body(peer_id: int) -> void:
	var level := _session.get_level()
	if level == null or get_body(peer_id) != null:
		return
	var slot := SpawnSlots.pick(_spawn_slots.values())
	_spawn_slots[peer_id] = slot
	_spawner.spawn([peer_id, level.spawn_point(slot)])


## Runs on every peer with [peer_id, spawn transform], so authority is the owning peer everywhere.
func _spawn_body(data: Array) -> Node:
	var peer_id: int = data[0]
	var body: Player = PLAYER_SCENE.instantiate()
	body.name = str(peer_id)
	body.peer_id = peer_id
	body.transform = data[1]
	body.session = _session
	body.set_multiplayer_authority(peer_id)
	return body


func _on_player_joined(info: PlayerInfo) -> void:
	if _session.is_server():
		_spawn_player_body(info.peer_id)


func _on_player_left(peer_id: int) -> void:
	if not _session.is_server():
		return
	_spawn_slots.erase(peer_id)
	var body := get_body(peer_id)
	if body != null:
		remove_child(body)
		body.queue_free()


## The old bodies stood in the old level, so every player starts again at a spawn point of the new one.
func _on_level_changed(_level_id: StringName) -> void:
	if not _session.is_server():
		return
	free_all()
	for peer_id: int in _session.join_order():
		_spawn_player_body(peer_id)
