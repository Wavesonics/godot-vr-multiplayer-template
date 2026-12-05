class_name GameConfig
extends Resource

const DEFAULT_PATH := "res://config/game_config.tres"

@export var game_name: String = "VR Multiplayer Template"
@export var protocol_version: int = 2
@export var default_port: int = 31000
@export var max_players: int = 8
## Public server list endpoint. Blank hides the public list.
@export var repository_url: String = ""
@export var respawn_delay: float = 3.0
@export var max_health: int = 100
## Opus bits per second.
@export var voice_bitrate: int = 24000
## Metres beyond which a speaker is not sent to a listener.
@export var voice_hearing_distance: float = 25.0
## Display refresh rate, in Hz, asked of a headset that offers it; physics runs at the rate the
## headset reports. See XrStartup.pick_refresh_rate().
@export var preferred_refresh_rate: float = 90.0
@export var fall_damage_enabled: bool = true
## Downward speed of the head at landing, in metres per second, that does no harm: about a 2.5 m drop.
@export var fall_safe_speed: float = 7.0
## Health lost per metre per second above the safe speed: about 15.3 m/s, a 12 m drop, kills from full
## health.
@export var fall_damage_per_speed: float = 12.0
## The local rig jumps when A on the right controller is pressed. Off, the rig has no jump at all.
@export var jump_enabled: bool = true
## Upward speed at take-off, in metres per second: 3.0 rises about 0.45 m and lands at about 3 m/s,
## well under fall_safe_speed. A jump lands at its take-off speed, so above fall_safe_speed a jump on
## flat ground costs health.
@export var jump_velocity: float = 3.0
## B on the right controller toggles a crouch, for seated players and those who cannot bend down. Off,
## the rig has no crouch button; crouching in person always works.
@export var crouch_enabled: bool = true
## The player's height, in metres, while crouched with the button: the head rests about 0.1 m lower.
@export var crouch_height: float = 1.0
## Outline, on the local player's view only, the item each empty hand's grip would take.
@export var grab_highlight_enabled: bool = true
## Pulse the controller of the hand that the server confirms an item in.
@export var grab_haptics_enabled: bool = true


static func load_default() -> GameConfig:
	return load(DEFAULT_PATH) as GameConfig
