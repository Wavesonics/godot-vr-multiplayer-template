class_name Lives
extends Node

## Server-side health, death and respawn for the players of its parent GameSession. The values live
## on each PlayerInfo, which syncs them to every peer. A player whose head the server sees below the
## level's kill_plane_y is put back at their spawn point (return_to_spawn()).

signal player_died(victim: int, killer: int)
signal player_respawned(peer_id: int)
## Server only: return_to_spawn() put the player back at their spawn point.
signal player_returned(peer_id: int)

## Seconds after a respawn during which the player cannot be hurt. A remote owner's body stays where
## it died until the respawn_at RPC reaches it and its new pose comes back, so a hit there would
## otherwise land on a player who has already respawned.
const SPAWN_PROTECTION := 1.0
## Seconds after a player is placed at a spawn point before the kill plane may return them again.
const RETURN_GUARD := 1.0

var _session: GameSession = null
## Server only: per dead peer, the token of its scheduled respawn. A timer whose token is no longer
## here does nothing.
var _pending: Dictionary[int, int] = {}
var _next_token: int = 0
## Server only: ticks in seconds of each peer's last respawn.
var _respawned_at: Dictionary[int, float] = {}
## Server only: ticks in seconds each peer was last placed at a spawn point, by a respawn or a return.
var _placed_at: Dictionary[int, float] = {}
## Server only: dead peers with no respawn coming that the kill plane has already placed once.
var _dead_placed: Dictionary[int, bool] = {}


func _ready() -> void:
	_session = get_parent() as GameSession
	if _session == null:
		return
	_session.level_changed.connect(reset_all.unbind(1))
	_session.player_left.connect(_on_player_left)
	_session.session_ended.connect(_on_session_ended)


## Server only. False, with nothing changed, when damage is off in the level, the victim is not a
## living player, it respawned less than SPAWN_PROTECTION seconds ago, or `amount` is not positive.
func damage(victim: int, amount: int, attacker: int) -> bool:
	if not _is_server() or amount <= 0:
		return false
	var level := _session.get_level()
	if level == null or not level.damage_enabled:
		return false
	var info := _session.get_player(victim)
	if info == null or not info.alive:
		return false
	if Clock.now() - _respawned_at.get(victim, -INF) < SPAWN_PROTECTION:
		return false
	info.health = HitRules.apply(info.health, amount)
	if info.health == 0:
		_kill(info, attacker)
	return true


## Server only: hurts `victim` for landing at `impact_speed` metres per second, as a hit by itself, so
## a death from it gives no one a kill. False, as damage(), when nothing is taken.
func fall(victim: int, impact_speed: float) -> bool:
	if not _is_server() or not _session.config.fall_damage_enabled:
		return false
	var level := _session.get_level()
	if level == null:
		return false
	var config := _session.config
	var amount := FallRules.damage(impact_speed, config.fall_safe_speed, config.fall_damage_per_speed,
			level.fall_damage_scale)
	return damage(victim, amount, victim)


## Server only: full health at the peer's spawn point.
func respawn(peer_id: int) -> void:
	if not _is_server():
		return
	var info := _session.get_player(peer_id)
	if info == null:
		return
	_pending.erase(peer_id)
	_dead_placed.erase(peer_id)
	_respawned_at[peer_id] = Clock.now()
	info.health = _session.config.max_health
	info.alive = true
	_place_at_spawn(peer_id)
	player_respawned.emit(peer_id)


## Server only: puts the player back at their spawn point as respawn() does, with health, life and
## score left as they are and no SPAWN_PROTECTION, so a client cannot buy immunity by reporting a fall.
func return_to_spawn(peer_id: int) -> void:
	if not _is_server() or _session.get_player(peer_id) == null:
		return
	_place_at_spawn(peer_id)
	player_returned.emit(peer_id)


## Server only: everyone alive at full health with no kills or deaths, and no respawn pending.
func reset_all() -> void:
	_pending.clear()
	_respawned_at.clear()
	_placed_at.clear()
	_dead_placed.clear()
	if not _is_server():
		return
	for info: PlayerInfo in _session.get_players():
		info.health = _session.config.max_health
		info.alive = true
		info.kills = 0
		info.deaths = 0


## The server's view of each player's head against the level's kill plane. A living player placed at
## a spawn point less than RETURN_GUARD ago is skipped, as their owner's poses from below can still be
## arriving. A dead player is left to their respawn; one with no respawn coming is placed at their
## spawn point once per death, still dead, so their own client does not fall forever.
func _physics_process(_delta: float) -> void:
	if not _is_server():
		return
	var level := _session.get_level()
	if level == null:
		return
	var now := Clock.now()
	for info: PlayerInfo in _session.get_players():
		var body := _session.get_body(info.peer_id)
		if body == null or body.head_pose.origin.y >= level.kill_plane_y:
			continue
		if info.alive:
			if now - _placed_at.get(info.peer_id, -INF) >= RETURN_GUARD:
				return_to_spawn(info.peer_id)
		elif not _pending.has(info.peer_id) and not _dead_placed.has(info.peer_id):
			_dead_placed[info.peer_id] = true
			_place_at_spawn(info.peer_id)


func _place_at_spawn(peer_id: int) -> void:
	var body := _session.get_body(peer_id)
	if body == null:
		return
	_placed_at[peer_id] = Clock.now()
	var spawn := _session.spawn_transform_for(peer_id)
	body.expect_jump(spawn.origin)
	if peer_id == multiplayer.get_unique_id():
		body.teleport(spawn)
	else:
		body.respawn_at.rpc_id(peer_id, spawn)


func _kill(info: PlayerInfo, attacker: int) -> void:
	info.alive = false
	info.deaths += 1
	if attacker != info.peer_id:
		var killer := _session.get_player(attacker)
		if killer != null:
			killer.kills += 1
	_session.drop_items_of(info.peer_id)
	# Scheduled before the signal, so a listener that resets everyone (a level change) cancels it.
	_next_token += 1
	_pending[info.peer_id] = _next_token
	get_tree().create_timer(_session.config.respawn_delay).timeout.connect(
			_on_respawn_due.bind(info.peer_id, _next_token))
	player_died.emit(info.peer_id, attacker)


func _on_respawn_due(peer_id: int, token: int) -> void:
	if _pending.get(peer_id, 0) == token:
		respawn(peer_id)


func _on_player_left(peer_id: int) -> void:
	_pending.erase(peer_id)
	_respawned_at.erase(peer_id)
	_placed_at.erase(peer_id)
	_dead_placed.erase(peer_id)


func _on_session_ended(_reason: String) -> void:
	_pending.clear()
	_respawned_at.clear()
	_placed_at.clear()
	_dead_placed.clear()

func _is_server() -> bool:
	return _session != null and _session.is_server()
