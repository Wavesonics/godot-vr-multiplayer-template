extends MenuRoom

## The menu room, counting quits instead of quitting.

var quits: int = 0


func _quit() -> void:
	quits += 1
