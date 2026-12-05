class_name Scoreboard
extends Node3D

## A wall board showing the round's clock if it has one, each player's kills and deaths, and once
## the round has ended the result and what it means for the local player. It only reads synced
## state, so it shows the same on every peer, a late joiner's included.

const REFRESH_SECONDS := 0.2

var _session: GameSession = null
var _level: Level = null
var _since_refresh: float = INF

@onready var _label: Label3D = $Label


func _ready() -> void:
	_session = GameSession.of(self)
	_level = Level.of(self)


func _process(delta: float) -> void:
	_since_refresh += delta
	if _since_refresh >= REFRESH_SECONDS:
		refresh()


func refresh() -> void:
	_since_refresh = 0.0
	_label.text = _compose()


func shown_text() -> String:
	return _label.text


## Minutes and seconds, never below 0:00.
static func clock(seconds: int) -> String:
	var s := maxi(seconds, 0)
	return "%d:%02d" % [s / 60, s % 60]


## What the result means for `local_peer`; blank when there is no local player (peer 0).
static func outcome_for(local_peer: int, winner_peer: int) -> String:
	if local_peer == 0:
		return ""
	if winner_peer == 0:
		return "Draw"
	return "You win" if local_peer == winner_peer else "You lose"


func _compose() -> String:
	if _session == null or not _session.is_active():
		return ""
	var mode := _level.game_mode() if _level != null else null
	var lines: PackedStringArray = []
	if mode != null and mode.has_clock():
		lines.append(clock(mode.seconds_left))
	var players := _session.get_players()
	players.sort_custom(func(a: PlayerInfo, b: PlayerInfo) -> bool:
		return a.kills > b.kills or (a.kills == b.kills and a.player_name < b.player_name))
	for info: PlayerInfo in players:
		lines.append("%s   %d kills   %d deaths" % [info.player_name, info.kills, info.deaths])
	if mode != null and mode.state == GameMode.State.ENDED:
		lines.append("")
		lines.append(mode.result_text)
		var me := multiplayer.get_unique_id()
		var outcome := outcome_for(me if _session.get_player(me) != null else 0, mode.winner_peer)
		if not outcome.is_empty():
			lines.append(outcome)
	return "\n".join(lines)
