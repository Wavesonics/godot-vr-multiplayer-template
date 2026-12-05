class_name Weapon
extends Node

## Makes its parent Grabbable hurt players. The holder's machine decides what was hit and reports
## it; the server checks the report against its own view before any damage is done. A report the
## server refuses is dropped without a reply.

signal hit_landed(attacker: int, victim: int)

## Seconds an accepted use of the item stays good for a hit, when hit_per_use is set.
const USE_WINDOW := 0.5

@export var damage: int = 25
## Metres from the item to the victim's head or torso, as the server sees them.
@export var max_range: float = 2.0
## Least seconds between hits. The server allows hits a little closer together, for network jitter.
@export var hit_interval: float = 0.2
## The server accepts a hit only against a use of the item it accepted from the same player within
## USE_WINDOW seconds, and the hit spends that use: one hit per shot.
@export var hit_per_use: bool = false
## Whether the item can hurt the player holding it. A gun can shoot its holder; a sword, held at the
## side, would keep cutting them.
@export var hits_holder: bool = false

var _session: GameSession = null
## Server only: when this weapon last landed a hit.
var _hit_at: float = -INF
## Server only: per player, when the server accepted its unspent use of the item.
var _unspent_use: Dictionary[int, float] = {}


## Connected on entering the tree, before any sibling's _ready connects, so on a player host the use
## is recorded before a sibling that reacts to `used` (the gun) reports the shot's hit.
func _enter_tree() -> void:
	if item() != null and not item().used.is_connected(_on_used):
		item().used.connect(_on_used)


func _ready() -> void:
	_session = GameSession.of(self)


func item() -> Grabbable:
	return get_parent() as Grabbable


## The session this weapon's level is loaded in, or null outside one.
func session() -> GameSession:
	return _session


## Does nothing unless the local player holds the item.
func report_hit(victim: int) -> void:
	var held := item()
	if _session == null or not _session.is_active() or held == null or not held.is_held_by_local():
		return
	if multiplayer.is_server():
		_server_hit(GameSession.SERVER, victim)
	else:
		_ask_hit.rpc_id(GameSession.SERVER, Level.serial_of(self), victim)


func _server_hit(attacker: int, victim: int) -> void:
	var now := Clock.now()
	if not Clock.spaced(now, _hit_at, hit_interval):
		return
	if hit_per_use and now - _unspent_use.get(attacker, -INF) > USE_WINDOW:
		return
	var body := _session.get_body(attacker)
	if body == null or not body.reach_trusted():
		return
	var attacker_info := _session.get_player(attacker)
	var victim_info := _session.get_player(victim)
	var level := _session.get_level()
	var valid := HitRules.validate(attacker, victim,
			_session.grabs.holder_of(item().item_id()) == attacker,
			attacker_info != null and attacker_info.alive,
			victim_info != null and victim_info.alive,
			level != null and level.damage_enabled,
			_distance_to(victim), max_range, hits_holder)
	if valid and _session.lives.damage(victim, damage, attacker):
		_hit_at = now
		_unspent_use.erase(attacker)
		hit_landed.emit(attacker, victim)


## From where the server has the item to the nearer of the victim's head and torso.
func _distance_to(victim: int) -> float:
	var body := _session.get_body(victim)
	var at := item().server_position()
	if body == null or not at.is_finite():
		return INF
	return minf(at.distance_to(body.head().global_position), at.distance_to(body.torso().global_position))


func _on_used(peer: int) -> void:
	if hit_per_use and _session != null and _session.is_server():
		_unspent_use[peer] = Clock.now()


@rpc("any_peer", "call_remote", "reliable")
func _ask_hit(serial: int, victim: int) -> void:
	if _session == null or not _session.is_active() or not multiplayer.is_server():
		return
	var attacker := multiplayer.get_remote_sender_id()
	if not _session.requests.allow(attacker, Clock.now()):
		return
	if serial != Level.serial_of(self):
		return
	_server_hit(attacker, victim)
