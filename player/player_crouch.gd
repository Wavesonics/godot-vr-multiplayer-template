class_name PlayerCrouch
extends XRToolsMovementCrouch

## XR Tools' crouch provider, which the game can also stand up: a respawn or a return to the spawn
## point ends a button crouch.


func is_crouching() -> bool:
	return _crouching


## Ends a button crouch; the body grows back to the player's own height at XR Tools' own rate.
func stand_up(player_body: XRToolsPlayerBody) -> void:
	_crouching = false
	if player_body != null:
		player_body.override_player_height(self)
