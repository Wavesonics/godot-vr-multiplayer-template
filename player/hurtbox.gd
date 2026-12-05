class_name Hurtbox
extends Area3D

## A part of a player's body that weapons can hit. Weapons look for it; it looks for nothing.

const LAYER := 1 << 17


func _ready() -> void:
	collision_layer = LAYER
	collision_mask = 0
	monitoring = false


## Off, a hurtbox is on no layer and not monitorable, so no ray, overlap or shape query finds it.
## Monitorable alone does not hide an area from ray casts.
func set_active(active: bool) -> void:
	collision_layer = LAYER if active else 0
	monitorable = active


## The peer that owns the player this hurtbox belongs to, or 0 outside a player.
func peer_id() -> int:
	var node := get_parent()
	while node != null and not node is Player:
		node = node.get_parent()
	return (node as Player).peer_id if node != null else 0
