class_name Level
extends Node3D

@export var damage_enabled: bool = true
## Multiplies fall damage here; 0 turns it off for this level.
@export var fall_damage_scale: float = 1.0
## The server puts a living player whose head drops below this height back at their spawn point,
## unhurt and with no death counted. A dead player waits for their respawn (see Lives).
@export var kill_plane_y: float = -20.0

## Set by the session when it loads the level: the same on every peer, and different for every level
## the session loads, a reload of the same scene included. 0 outside a session.
var serial: int = 0


## The nearest Level above `node`, or null outside one.
static func of(node: Node) -> Level:
	var at := node.get_parent() if node != null else null
	while at != null and not at is Level:
		at = at.get_parent()
	return at as Level


## The serial of the level `node` is in, or 0 outside one. Requests to the server carry it, so one
## made for an earlier level is ignored.
static func serial_of(node: Node) -> int:
	var level := of(node)
	return level.serial if level != null else 0


## Global transform of SpawnPoints child index % count, or identity when there are none.
func spawn_point(index: int) -> Transform3D:
	var points := get_node_or_null(^"SpawnPoints")
	if points == null or points.get_child_count() == 0:
		return Transform3D.IDENTITY
	var marker := points.get_child(posmod(index, points.get_child_count())) as Node3D
	return marker.global_transform


## Its first GameMode child, or null when the level has none.
func game_mode() -> GameMode:
	for child: Node in get_children():
		if child is GameMode:
			return child
	return null
