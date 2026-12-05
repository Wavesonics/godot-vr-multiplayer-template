extends GameMode

## Counts its hook calls, for deathmatch_test.gd.

var round_started_calls: int = 0
var player_joined_calls: int = 0
var player_died_calls: int = 0
var tick_calls: int = 0


func _round_started() -> void:
	round_started_calls += 1


func _player_joined(_info: PlayerInfo) -> void:
	player_joined_calls += 1


func _player_died(_victim: int, _killer: int) -> void:
	player_died_calls += 1


func _tick(_delta: float) -> void:
	tick_calls += 1
