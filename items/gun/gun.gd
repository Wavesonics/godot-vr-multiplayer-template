class_name Gun
extends Node3D

## Fires when its Grabbable is used. Every peer plays the shot and draws the tracer; only the
## holder's machine reports what the shot hit, through the sibling Weapon.

const WORLD_LAYER := 1
const TRACER_TIME := 0.05

var _shot: int = 0

@onready var _item: Grabbable = get_parent()
@onready var _weapon: Weapon = _item.get_node("Weapon")
@onready var _muzzle: Marker3D = $Muzzle
@onready var _sound: AudioStreamPlayer3D = $Muzzle/ShotSound
@onready var _tracer: MeshInstance3D = $Tracer


func _ready() -> void:
	_sound.stream = ShotSound.make()
	_tracer.top_level = true
	_tracer.visible = false
	_item.used.connect(_on_used)


func _on_used(peer: int) -> void:
	var from := _muzzle.global_position
	var forward := -_muzzle.global_basis.z.normalized()
	if not from.is_finite() or not forward.is_finite():
		return
	var hit := _cast(from, from + forward * _weapon.max_range, peer)
	_show_tracer(from, hit.position if not hit.is_empty() else from + forward * _weapon.max_range)
	_sound.play()
	if peer != multiplayer.get_unique_id() or not _item.is_held_by_local() or hit.is_empty():
		return
	var hurtbox := hit.collider as Hurtbox
	if hurtbox != null and hurtbox.peer_id() != 0 and (hurtbox.peer_id() != peer or _weapon.hits_holder):
		_weapon.report_hit(hurtbox.peer_id())


## The first world surface or hurtbox between `from` and `to`. It passes through the shooter's own
## body, the rig's capsule among it, except for the body's hurtboxes when the weapon hits its holder.
## A hurtbox the muzzle is inside is not hit (the query does not hit from inside), so a gun held
## against its holder's chest fires out of them, not into them. The holder's own head is the
## exception when the shot points into it, toward its centre (within 90 degrees), so a gun to the
## temple hits it; one held to the face and aimed out fires out as if the head were not there.
func _cast(from: Vector3, to: Vector3, shooter: int) -> Dictionary:
	var exclude: Array[RID] = []
	var session := _weapon.session()
	var body := session.get_body(shooter) if session != null else null
	var space := get_world_3d().direct_space_state
	if body != null and space != null and _weapon.hits_holder:
		var head := body.head().get_node_or_null("Hurtbox") as Hurtbox
		if head != null and (to - from).dot(head.global_position - from) > 0.0 and _contains(space, head, from):
			return {"collider": head, "position": from}
	if body != null:
		for node: Node in body.find_children("*", "CollisionObject3D", true, false):
			if not (node is Hurtbox and _weapon.hits_holder):
				exclude.append((node as CollisionObject3D).get_rid())
	var query := PhysicsRayQueryParameters3D.create(from, to, WORLD_LAYER | Hurtbox.LAYER, exclude)
	query.collide_with_areas = true
	query.hit_from_inside = false
	return space.intersect_ray(query) if space != null else {}


## Whether `point` is inside `hurtbox`; never while it is off (see Hurtbox.set_active()).
static func _contains(space: PhysicsDirectSpaceState3D, hurtbox: Hurtbox, point: Vector3) -> bool:
	var query := PhysicsPointQueryParameters3D.new()
	query.position = point
	query.collision_mask = Hurtbox.LAYER
	query.collide_with_areas = true
	query.collide_with_bodies = false
	for hit: Dictionary in space.intersect_point(query):
		if hit.collider == hurtbox:
			return true
	return false


func _show_tracer(from: Vector3, to: Vector3) -> void:
	var length := from.distance_to(to)
	if length < 0.01:
		return
	_shot += 1
	var shot := _shot
	var direction := (to - from) / length
	# looking_at() fails when the direction is parallel to its up vector.
	var up := Vector3.UP if absf(direction.y) < 0.99 else Vector3.BACK
	_tracer.global_transform = Transform3D(Basis.looking_at(direction, up).scaled_local(Vector3(1, 1, length)),
			(from + to) / 2.0)
	_tracer.visible = true
	get_tree().create_timer(TRACER_TIME).timeout.connect(_hide_tracer.bind(shot))


func _hide_tracer(shot: int) -> void:
	if shot == _shot:
		_tracer.visible = false
