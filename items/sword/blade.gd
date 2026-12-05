class_name Blade
extends Area3D

## The sword's cutting edge. On the holder's machine, a hurtbox it touches while its tip moves fast
## enough is reported as a hit through the sibling Weapon.

const MIN_SWING_SPEED := 2.0

var _tracker := VelocityTracker.new()
## Per victim, ticks in seconds of the last hit this blade reported.
var _hit_at: Dictionary[int, float] = {}

@onready var _weapon: Weapon = get_parent().get_node("Weapon")
@onready var _tip: Node3D = $Tip


static func swing_counts(speed: float) -> bool:
	return is_finite(speed) and speed >= MIN_SWING_SPEED


func _ready() -> void:
	collision_layer = 0
	collision_mask = Hurtbox.LAYER
	monitorable = false
	# After the item has followed the hand this frame.
	process_physics_priority = 11


func _physics_process(delta: float) -> void:
	var item := _weapon.item()
	if item == null or not item.is_held_by_local():
		_tracker.reset()
		return
	_tracker.push(_tip.global_position, delta)
	var speed := _tracker.velocity().length()
	for area: Area3D in get_overlapping_areas():
		if area is Hurtbox:
			try_hit((area as Hurtbox).peer_id(), speed)


## Reports a hit on `victim` if the swing counts, the local player holds the sword, the victim is
## someone else and this blade has not hit them in the last hit_interval.
func try_hit(victim: int, speed: float) -> bool:
	var item := _weapon.item()
	if not swing_counts(speed) or item == null or not item.is_held_by_local():
		return false
	if victim <= 0 or victim == item.holder_peer:
		return false
	var now := Clock.now()
	if now - _hit_at.get(victim, -INF) < _weapon.hit_interval:
		return false
	_hit_at[victim] = now
	_weapon.report_hit(victim)
	return true
