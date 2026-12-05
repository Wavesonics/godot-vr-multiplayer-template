class_name LevelEntry
extends Resource

@export var id: StringName = &""
@export var display_name: String = ""
@export_file("*.tscn") var scene_path: String = ""
@export var preview: Texture2D
## Whether players may pick it at the level select station.
@export var selectable: bool = true
