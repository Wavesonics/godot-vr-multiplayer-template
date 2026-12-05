class_name LevelRegistry
extends Resource

const DEFAULT_PATH := "res://levels/level_registry.tres"

@export var entries: Array[LevelEntry] = []


func find(id: StringName) -> LevelEntry:
	for entry: LevelEntry in entries:
		if entry.id == id:
			return entry
	return null


func selectable() -> Array[LevelEntry]:
	var result: Array[LevelEntry] = []
	for entry: LevelEntry in entries:
		if entry.selectable:
			result.append(entry)
	return result


func default_id() -> StringName:
	return entries[0].id if not entries.is_empty() else &""


static func load_default() -> LevelRegistry:
	return load(DEFAULT_PATH) as LevelRegistry
