extends Level

## Sends the server to `target` when a body falls into the Portal area, as a level portal would.

@export var target: StringName = &"lobby"


func _ready() -> void:
	($Portal as Area3D).body_entered.connect(_on_portal_body_entered)


func _on_portal_body_entered(_body: Node3D) -> void:
	var node := get_parent()
	while node != null and not node.has_method("change_level"):
		node = node.get_parent()
	if node != null:
		node.change_level(target)
