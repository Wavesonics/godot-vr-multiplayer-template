class_name GrabHighlight
extends Node

## On the local rig: outlines the item each hand's grip would take (HandGrabber.outline_target()),
## once even when both hands pick the same item. Client-side only. The outline is OUTLINE set as the
## material_overlay of the item's visible meshes, so imported models need no setup; a mesh that
## already has an overlay is left alone.

## Loaded with the player scene. Nothing draws it until the first outline; Godot's pipeline
## precompilation and ubershaders keep that first draw from stalling.
const OUTLINE := preload("res://interaction/grab_outline.tres")

## The two hands.
@export var grabbers: Array[HandGrabber] = []

var _player: Player = null
var _shown: Array[Grabbable] = []


func _ready() -> void:
	# After the grabbers and the items, so it sees this frame's hands and holders.
	process_physics_priority = 20
	var node := get_parent()
	while node != null and not node is Player:
		node = node.get_parent()
	_player = node as Player
	set_physics_process(_player != null and _player.is_local())


func _physics_process(_delta: float) -> void:
	var first: Grabbable = null
	var second: Grabbable = null
	if _enabled():
		for grabber: HandGrabber in grabbers:
			var item := grabber.outline_target()
			if item == null or item == first:
				continue
			if first == null:
				first = item
			else:
				second = item
	if _shows_exactly(first, second):
		return
	var wanted: Array[Grabbable] = []
	for item: Grabbable in [first, second]:
		if item != null:
			wanted.append(item)
	_show(wanted)


func _exit_tree() -> void:
	_show([])


## The items outlined now.
func shown() -> Array[Grabbable]:
	var items: Array[Grabbable] = []
	for entry: Variant in _shown:
		if is_instance_valid(entry):
			items.append(entry)
	return items


## Whether `item` carries the outline.
static func is_outlined(item: Grabbable) -> bool:
	for mesh: MeshInstance3D in _meshes(item):
		if mesh.material_overlay == OUTLINE:
			return true
	return false


## Whether the items shown are exactly the non-null ones of `first` and `second`.
func _shows_exactly(first: Grabbable, second: Grabbable) -> bool:
	var count := int(first != null) + int(second != null)
	return _shown.size() == count and (first == null or _shown.has(first)) \
			and (second == null or _shown.has(second))


func _enabled() -> bool:
	return _player != null and _player.session != null and _player.session.config.grab_highlight_enabled


func _show(wanted: Array[Grabbable]) -> void:
	for entry: Variant in _shown:
		if is_instance_valid(entry) and not wanted.has(entry):
			for mesh: MeshInstance3D in _meshes(entry):
				if mesh.material_overlay == OUTLINE:
					mesh.material_overlay = null
	for item: Grabbable in wanted:
		if not _shown.has(item):
			for mesh: MeshInstance3D in _meshes(item):
				if mesh.material_overlay == null and mesh.visible:
					mesh.material_overlay = OUTLINE
	_shown = wanted


## Not `owned`, so the meshes inside an instanced model are found too.
static func _meshes(item: Grabbable) -> Array[MeshInstance3D]:
	var meshes: Array[MeshInstance3D] = []
	for node: Node in item.find_children("*", "MeshInstance3D", true, false):
		meshes.append(node as MeshInstance3D)
	return meshes
