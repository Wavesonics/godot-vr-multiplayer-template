class_name WristPanel
extends Node3D

## A small panel on the inside of the local player's left wrist, pressed with the right hand. It
## shows the player's health, tinted as it runs low. Mute turns the microphone off and on and saves
## the choice. Leave asks again first: a second touch within CONFIRM_SECONDS ends the session. Its buttons are local_only, so they act on this machine
## alone, and the panel is hidden and inert outside an online session.
##
## While its player is dead the panel is drawn over the DeathFade on the rig's camera (render
## priority 120 in player.tscn): its meshes and labels skip the depth test and draw in the
## transparent pass at a higher priority, so the panel stays readable on a black view.

const CONFIRM_SECONDS := 2.0
const LEAVE_TEXT := "Leave"
const CONFIRM_TEXT := "Again to leave"
## Above player.tscn's DeathFade. Plate, button bases, caps, label outlines and labels go up from
## it in that order.
const ABOVE_FADE_PRIORITY := 122
## Health tints, at or below these fractions of max health.
const HEALTH_LOW := 0.5
const HEALTH_CRITICAL := 0.25
const HEALTH_COLOR := Color.WHITE
const HEALTH_LOW_COLOR := Color(1.0, 0.75, 0.2)
const HEALTH_CRITICAL_COLOR := Color(1.0, 0.3, 0.25)

var _session: GameSession = null
## Clock.now() until which a touch of Leave ends the session.
var _confirm_until: float = -INF
var _shown_online: bool = true
var _body: Player = null
var _shown_above_fade: bool = false
## The meshes drawn above the fade while dead, each with a material of its own.
var _meshes: Array[MeshInstance3D] = []
var _labels: Array[Label3D] = []

@onready var _mute: PushButton = $MuteButton
@onready var _leave: PushButton = $LeaveButton
@onready var _health: Label3D = $Health


func _ready() -> void:
	_session = GameSession.of(self)
	var node := get_parent()
	while node != null and not node is Player:
		node = node.get_parent()
	_body = node as Player
	_meshes.append(_own_material($Plate))
	for button: PushButton in [_mute, _leave]:
		_meshes.append(_own_material(button.get_node("Base")))
	for button: PushButton in [_mute, _leave]:
		# The cap's override is the button's own material already.
		_meshes.append(button.get_node("Cap"))
		_labels.append(button.get_node("Label"))
	_labels.append(_health)
	_mute.pressed.connect(_on_mute_pressed)
	_leave.pressed.connect(_on_leave_pressed)
	_leave.text = LEAVE_TEXT
	_update()


func _process(_delta: float) -> void:
	_update()


func mute_button() -> PushButton:
	return _mute


func leave_button() -> PushButton:
	return _leave


## Whether the panel is drawn over the death fade.
func is_above_fade() -> bool:
	return _shown_above_fade


## The health readout.
func health_label() -> Label3D:
	return _health


func is_confirming() -> bool:
	return Clock.now() < _confirm_until


func _online() -> bool:
	return _session != null and _session.is_active() and not _session.is_offline()


func _update() -> void:
	var online := _online()
	if online != _shown_online:
		_shown_online = online
		visible = online
		_mute.enabled = online
		_leave.enabled = online
		if not online:
			_confirm_until = -INF
	var above := online and _body != null and not _body.is_alive()
	if above != _shown_above_fade:
		_show_above_fade(above)
	_update_health()
	var muted := _session != null and _session.voice.muted
	if _mute.lit != muted:
		_mute.lit = muted
	var confirming := is_confirming()
	if _leave.lit != confirming:
		_leave.lit = confirming
		_leave.text = CONFIRM_TEXT if confirming else LEAVE_TEXT


func _update_health() -> void:
	var player_info := _body.info() if _body != null else null
	if player_info == null or _session == null:
		return
	var text := str(player_info.health)
	if _health.text != text:
		_health.text = text
	var color := health_color(player_info.health, _session.config.max_health)
	if _health.modulate != color:
		_health.modulate = color


static func health_color(health: int, max_health: int) -> Color:
	var fraction := float(health) / float(max_health) if max_health > 0 else 0.0
	if fraction <= HEALTH_CRITICAL:
		return HEALTH_CRITICAL_COLOR
	if fraction <= HEALTH_LOW:
		return HEALTH_LOW_COLOR
	return HEALTH_COLOR


## Gives `mesh` an override copied from its mesh's material, so changing it touches no other button.
static func _own_material(mesh: MeshInstance3D) -> MeshInstance3D:
	var shared: Material = mesh.material_override
	if shared == null:
		shared = mesh.mesh.surface_get_material(0)
	mesh.material_override = shared.duplicate() if shared != null else StandardMaterial3D.new()
	return mesh


func _show_above_fade(above: bool) -> void:
	_shown_above_fade = above
	for mesh: MeshInstance3D in _meshes:
		var material := mesh.material_override as BaseMaterial3D
		material.no_depth_test = above
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if above else BaseMaterial3D.TRANSPARENCY_DISABLED
		material.render_priority = _layer_of(mesh) if above else 0
	for label: Label3D in _labels:
		label.no_depth_test = above
		label.outline_render_priority = ABOVE_FADE_PRIORITY + 3 if above else -1
		label.render_priority = ABOVE_FADE_PRIORITY + 4 if above else 0


func _layer_of(mesh: MeshInstance3D) -> int:
	match mesh.name:
		"Base":
			return ABOVE_FADE_PRIORITY + 1
		"Cap":
			return ABOVE_FADE_PRIORITY + 2
	return ABOVE_FADE_PRIORITY


func _on_mute_pressed(_peer: int) -> void:
	if not _online():
		return
	var muted := not _session.voice.muted
	_session.voice.muted = muted
	_session.settings.mic_muted = muted
	_session.settings.save()
	_update()


func _on_leave_pressed(_peer: int) -> void:
	if not _online():
		return
	if is_confirming():
		_confirm_until = -INF
		# After the press has played its click: leaving removes this panel's body from the tree.
		_session.leave.call_deferred()
		return
	_confirm_until = Clock.now() + CONFIRM_SECONDS
	_update()
