class_name Deathmatch
extends GameMode

## Free for all: the first to kill_limit kills wins, or the leader when the clock runs out. A tie
## for the lead at the end is a draw.

## 0 or less means no kill limit.
@export var kill_limit: int = 5
## 0 or less means no time limit. With neither limit the round never ends on its own.
@export var round_seconds: int = 300

var _carry: float = 0.0


func _round_started() -> void:
	seconds_left = round_seconds if round_seconds > 0 else NO_CLOCK
	_carry = 0.0
	_check()


func _player_died(_victim: int, _killer: int) -> void:
	_check()


func _tick(delta: float) -> void:
	if not has_clock():
		return
	_carry += delta
	if _carry >= 1.0:
		_carry -= 1.0
		seconds_left -= 1
		_check()


func _check() -> void:
	var current := scores()
	if not RoundRules.is_over(current, kill_limit, seconds_left):
		return
	var winner := RoundRules.leader(current)
	var info := session().get_player(winner) if winner != 0 else null
	if info == null:
		end_round(0, "Draw")
	else:
		end_round(winner, "%s wins" % info.player_name)
