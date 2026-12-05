class_name HitRules
extends RefCounted

## Server-side checks on a hit a peer reports.

## Metres a hit may land beyond the weapon's range, to allow for latency.
const RANGE_SLACK := 1.5


## `hits_holder` lets the attacker hit itself (see Weapon.hits_holder).
static func validate(attacker: int, victim: int, attacker_holds: bool, attacker_alive: bool,
		victim_alive: bool, damage_enabled: bool, distance: float, max_range: float,
		hits_holder: bool = false) -> bool:
	if attacker <= 0 or victim <= 0 or (attacker == victim and not hits_holder):
		return false
	if not (attacker_holds and attacker_alive and victim_alive and damage_enabled):
		return false
	return is_finite(distance) and distance <= max_range + RANGE_SLACK


static func apply(health: int, damage: int) -> int:
	if damage <= 0:
		return health
	return maxi(health - damage, 0)
