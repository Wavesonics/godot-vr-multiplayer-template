class_name PlayerJump
extends XRToolsMovementJump

## XR Tools' jump provider, one jump per press: XR Tools asks for a jump on every frame the button is
## down, so a held button would hop again at each landing. A press still waiting for the ground (made
## in the air) jumps on landing; after that the button must be let go first.

var _spent: bool = false
## True only inside this provider's own physics_movement(), so a jump from anything else spends nothing.
var _requesting: bool = false


func physics_movement(delta: float, player_body: XRToolsPlayerBody, disabled: bool) -> void:
	if _controller != null and _controller.get_is_active() and not _controller.is_button_pressed(jump_button_action):
		_spent = false
	if _spent:
		return
	if not player_body.player_jumped.is_connected(_on_jumped):
		player_body.player_jumped.connect(_on_jumped)
	_requesting = true
	super(delta, player_body, disabled)
	_requesting = false


## Ignores the button until it is let go, so a press held through a teleport or respawn never jumps.
func wait_for_release() -> void:
	_spent = true


func _on_jumped() -> void:
	if _requesting:
		_spent = true
