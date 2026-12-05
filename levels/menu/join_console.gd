class_name JoinConsole
extends Node3D

## A waist-high console whose sloped top shows a JoinPanel, used with the right hand's pointer (see
## Player.POINTER_PANELS). A join it asks for is made only from an offline session, under the
## session's chosen_name(): the name typed on the panel unless one was given at launch. The panel's
## status follows the session's pending join: where it connects, then why it failed.
##
## The screen sends every physical key into the panel, so a field loses focus when the pointer leaves
## the screen or the local player's head is more than FOCUS_RANGE from the console; walking with the
## keyboard then never types into it.
##
## Screen mirrors the node tree of the addon's objects/viewport_2d_in_3d.tscn instead of instancing
## it: that scene's material holds a ViewportTexture with no viewport path, which logs engine errors
## whenever the scene is loaded. Keep in step with the addon: the root's viewport_2d_in_3d.gd and its
## exports (screen_size, collision_layer, scene, viewport_size, transparent, unshaded), and the
## children Viewport (SubViewport), Screen (MeshInstance3D with a local-to-scene QuadMesh of
## screen_size) and StaticBody3D (viewport_2d_in_3d_body.gd, with screen_size and viewport_size) with
## its CollisionShape3D (a local-to-scene box 0.02 deep, 0.01 behind the screen). The script makes
## the screen's material itself.

## Meters, measured flat from the console's origin: beyond the right hand pointer's 3 m, so a field
## clicked from as far as the pointer reaches keeps its focus.
const FOCUS_RANGE := 3.5

var _session: GameSession = null
var _panel: JoinPanel = null

@onready var _screen: XRToolsViewport2DIn3D = $Screen


func _enter_tree() -> void:
	add_to_group(Player.POINTER_PANELS)


func _ready() -> void:
	_session = GameSession.of(self)
	_panel = _screen.get_scene_instance() as JoinPanel
	var settings := _session.settings if _session != null else UserSettings.new()
	var port := _session.config.default_port if _session != null else GameConfig.new().default_port
	_panel.setup(settings, port, _session.local_player_name if _session != null else "")
	_panel.join_requested.connect(_on_join_requested)
	_screen.pointer_event.connect(_on_pointer_event)
	if _session != null:
		_session.connecting_changed.connect(_show_status.unbind(1))
	_show_status()


func _physics_process(_delta: float) -> void:
	if _session == null:
		return
	var body := _session.get_body(multiplayer.get_unique_id())
	if body == null:
		return
	var offset := body.head_pose.origin - global_position
	if Vector2(offset.x, offset.z).length() > FOCUS_RANGE:
		_panel.release_field_focus()


func panel() -> JoinPanel:
	return _panel


func _on_pointer_event(event: XRToolsPointerEvent) -> void:
	if event.event_type == XRToolsPointerEvent.Type.EXITED:
		_panel.release_field_focus()


func _on_join_requested(address: String, port: int) -> void:
	if _session != null and _session.is_offline():
		_session.switch_to_join(address, port, _session.chosen_name())


## Also refreshes the recent addresses, which a join from the server board adds to.
func _show_status() -> void:
	if _session == null:
		return
	_panel.refresh_recent()
	if _session.is_connecting():
		_panel.show_status(_session.connecting_text())
	else:
		_panel.show_status(_session.last_end_reason)
