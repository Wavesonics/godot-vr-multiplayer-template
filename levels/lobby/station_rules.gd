class_name StationRules
extends RefCounted

## What the level select station offers and when it may start a level.

const COUNTDOWN_SECONDS := 3
## Buttons the console has room for.
const MAX_LEVELS := 6


## The first MAX_LEVELS selectable entries that name a level and a scene.
static func offered(entries: Array[LevelEntry]) -> Array[LevelEntry]:
	var result: Array[LevelEntry] = []
	for entry: LevelEntry in entries:
		if result.size() >= MAX_LEVELS:
			break
		if entry != null and entry.selectable and not entry.id.is_empty() and not entry.scene_path.is_empty():
			result.append(entry)
	return result


static func may_start(selected: StringName, counting: bool, offered_ids: Array[StringName]) -> bool:
	return not selected.is_empty() and not counting and selected in offered_ids
