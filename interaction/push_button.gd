class_name PushButton
extends Node3D

## A button pressed by touching its cap. Every peer sees the cap dip and hears a click for each
## accepted press; `pressed` fires where the press is decided (see Touchable).

signal pressed(peer_id: int)

const DIP := 0.005
const DIP_SECONDS := 0.15
## How much lighter the cap is while lit, and how much darker while disabled.
const LIT_LIGHTEN := 0.45
const DISABLED_DARKEN := 0.6
const LIT_GLOW := 1.5

@export var text: String = "":
	set(value):
		text = value
		if is_node_ready():
			_label.text = value
@export var color: Color = Color(0.75, 0.2, 0.15):
	set(value):
		color = value
		_show_look()
@export var local_only: bool = false:
	set(value):
		local_only = value
		if is_node_ready():
			_touchable.local_only = value

## Brightens the cap. Local to this peer.
var lit: bool = false:
	set(value):
		lit = value
		_show_look()
## Whether presses are accepted. On the server this decides; on a client it only stops requests.
var enabled: bool = true:
	set(value):
		enabled = value
		if is_node_ready():
			_touchable.enabled = value
		_show_look()

var _material := StandardMaterial3D.new()
var _cap_rest_y: float = 0.0
var _dip_tween: Tween = null

@onready var _cap: MeshInstance3D = $Cap
@onready var _label: Label3D = $Label
@onready var _touchable: Touchable = $Touchable
@onready var _click: AudioStreamPlayer3D = $Click


func _ready() -> void:
	_cap_rest_y = _cap.position.y
	_cap.material_override = _material
	_label.text = text
	_touchable.local_only = local_only
	_touchable.enabled = enabled
	_touchable.touched.connect(func(peer: int, _hand: int) -> void: pressed.emit(peer))
	_touchable.touch_shown.connect(_on_touch_shown)
	_click.stream = ClickSound.shared()
	_show_look()


func touchable() -> Touchable:
	return _touchable


func _on_touch_shown(_peer: int) -> void:
	if _dip_tween != null:
		_dip_tween.kill()
	_cap.position.y = _cap_rest_y - DIP
	_dip_tween = create_tween()
	_dip_tween.tween_interval(DIP_SECONDS)
	_dip_tween.tween_callback(func() -> void: _cap.position.y = _cap_rest_y)
	_click.play()


func _show_look() -> void:
	var shown := color
	if lit:
		shown = color.lightened(LIT_LIGHTEN)
	elif not enabled:
		shown = color.darkened(DISABLED_DARKEN)
	_material.albedo_color = shown
	_material.emission_enabled = lit
	_material.emission = color
	_material.emission_energy_multiplier = LIT_GLOW
