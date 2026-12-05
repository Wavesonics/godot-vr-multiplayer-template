class_name MenuRoom
extends Level

## The room a windowed player stands in between games, in an offline session. Its controls act only
## there: a server that loads this level online ignores them. TurnButton is local_only: it switches
## the local player between snap and smooth turning, lit for snap, and saves the choice.
## PublicButton, there only when config.repository_url is usable, switches whether a game hosted
## from here is listed publicly, lit when it is; without a url it and its stand are removed.

const SNAP_TEXT := "Snap turn"
const SMOOTH_TEXT := "Smooth turn"
const MIC_OFF_TEXT := "Microphone is off: others cannot hear you"

@onready var _host_button: PushButton = $HostButton
@onready var _quit_lever: Lever = $QuitLever
@onready var _notice: NoticeSign = $Notice
@onready var _turn_button: PushButton = $TurnButton
@onready var _public_button: PushButton = $PublicButton


func _ready() -> void:
	_host_button.pressed.connect(_on_host_pressed)
	_quit_lever.pulled.connect(_on_quit_pulled)
	_turn_button.pressed.connect(_on_turn_pressed)
	var session := GameSession.of(self)
	if session != null and ServerRepositoryClient.is_usable_url(session.config.repository_url):
		_public_button.pressed.connect(_on_public_pressed)
		_public_button.lit = session.list_publicly
	else:
		for node: Node in [_public_button, $PublicStand]:
			remove_child(node)
			node.queue_free()
		_public_button = null
	if session != null:
		session.connecting_changed.connect(_show_notice.unbind(1))
		session.mic_permission_changed.connect(_show_notice)
	_show_notice()
	_show_turn()


## A pending join, else why the last session ended, else a refused microphone, else the XR notice.
func _show_notice() -> void:
	var session := GameSession.of(self)
	if session == null:
		_notice.show_text("")
	elif session.is_connecting():
		_notice.show_text(session.connecting_text())
	elif not session.last_end_reason.is_empty():
		_notice.show_text(session.last_end_reason)
	elif session.mic_permission == GameSession.MIC_DENIED:
		_notice.show_text(MIC_OFF_TEXT)
	else:
		_notice.show_text(session.xr_notice)


func _offline_session() -> GameSession:
	var session := GameSession.of(self)
	return session if session != null and session.is_offline() else null


func _on_host_pressed(_peer: int) -> void:
	var session := _offline_session()
	if session != null:
		session.switch_to_host(session.config.default_port)


func _on_turn_pressed(_peer: int) -> void:
	var session := _offline_session()
	if session == null:
		return
	session.settings.snap_turn = not session.settings.snap_turn
	session.settings.save()
	var body := session.get_body(multiplayer.get_unique_id())
	if body != null:
		body.apply_turn_mode()
	_show_turn()


func _on_public_pressed(_peer: int) -> void:
	var session := _offline_session()
	if session != null:
		session.list_publicly = not session.list_publicly
		_public_button.lit = session.list_publicly


func _show_turn() -> void:
	var session := GameSession.of(self)
	var snap := session == null or session.settings.snap_turn
	_turn_button.lit = snap
	_turn_button.text = SNAP_TEXT if snap else SMOOTH_TEXT


func _on_quit_pulled(_peer: int) -> void:
	if _offline_session() != null:
		_quit()


func _quit() -> void:
	get_tree().quit()
