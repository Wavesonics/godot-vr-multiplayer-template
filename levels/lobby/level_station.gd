class_name LevelStation
extends Node3D

## A console for picking the next level: one button per level offered (see StationRules) and a
## lever that starts it. Everyone sees it and may touch it, but only the host's presses count and
## only the host can hold the lever; anyone else's presses and grips are refused on every peer with
## `denied`, and a holder who stops being the host is let go. The server decides everything and
## syncs `selected` and `countdown`; each peer lights its own buttons from `selected`.
##
## The host pulling the lever with a level selected starts a countdown of `countdown_seconds`,
## shown and beeped on every peer, and then loads that level for everyone. The host pressing a
## button during the countdown, or the host role leaving the player who started it, cancels it.
## When the last player leaves a dedicated server, the selection and any countdown are cleared.
##
## A grip refused for not being the host is announced at most once every NOTICE_SECONDS per peer, as
## a closed hand on the handle asks again several times a second.

## On every peer when a player who is not the host presses a button or grips the lever.
signal denied(peer_id: int)

## Seconds a notice such as "Host only" stays on the status, under the count while counting.
const NOTICE_SECONDS := 1.5
const HOST_ONLY := "Host only"
const PICK_A_LEVEL := "Pick a level"
const NOT_COUNTING := -1
## Metres between button centres along the console.
const BUTTON_SPACING := 0.16
## The preview picture's width on a sign.
const PREVIEW_WIDTH := 0.14
const BUTTON_SCENE := preload("res://interaction/push_button.tscn")

@export var countdown_seconds: int = StationRules.COUNTDOWN_SECONDS

## Synced from the server at spawn and on change. Setting them on a client changes only that
## client's own copy.
var selected: StringName = &"":
	set(value):
		selected = value
		_show_selection()
## Whole seconds left before the selected level loads, or NOT_COUNTING.
var countdown: int = NOT_COUNTING:
	set(value):
		var beep := value > 0 and value != countdown
		countdown = value
		if beep and is_node_ready():
			_beep.play()
		_show_status()

var _session: GameSession = null
var _offered: Array[LevelEntry] = []
var _buttons: Array[PushButton] = []
var _signs: Array[Label3D] = []
var _notice: String = ""
var _notice_until: float = -INF
## Server only: the host who started the countdown, and its one-second ticks.
var _counting_host: int = 0
var _tick: Timer = null
## Server only: Clock.now() of each peer's last refused grip that was announced.
var _grip_denied_at: Dictionary[int, float] = {}

@onready var _row: Node3D = $Row
@onready var _lever: Lever = $StartLever
@onready var _status: Label3D = $Status
@onready var _beep: AudioStreamPlayer3D = $Beep


func _ready() -> void:
	_session = GameSession.of(self)
	var registry := _session.level_registry if _session != null else LevelRegistry.load_default()
	_offered = StationRules.offered(registry.selectable())
	_build_row()
	_beep.stream = BeepSound.make()
	_lever.pulled.connect(_on_pulled)
	_lever.may_grip = _is_host
	_lever.grip_refused.connect(_on_grip_refused)
	if _is_server():
		_tick = Timer.new()
		_tick.wait_time = 1.0
		_tick.timeout.connect(_on_tick)
		add_child(_tick)
		_session.player_left.connect(_on_player_left)
	_show_selection()
	_show_status()


func _process(_delta: float) -> void:
	if not _notice.is_empty() and Clock.now() >= _notice_until:
		_notice = ""
		_show_status()


## The buttons in the order of the levels offered.
func buttons() -> Array[PushButton]:
	return _buttons.duplicate()


## The level names on the signs, in the same order.
func sign_texts() -> Array[String]:
	var texts: Array[String] = []
	for label: Label3D in _signs:
		texts.append(label.text)
	return texts


func status_text() -> String:
	return _status.text


func offered_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for entry: LevelEntry in _offered:
		ids.append(entry.id)
	return ids


func is_counting() -> bool:
	return countdown != NOT_COUNTING


## Every peer builds the same row from its own registry, so the buttons' paths match for their
## requests to the server.
func _build_row() -> void:
	var first_x := -BUTTON_SPACING * (_offered.size() - 1) / 2.0
	for i: int in _offered.size():
		var entry := _offered[i]
		var x := first_x + BUTTON_SPACING * i
		var button: PushButton = BUTTON_SCENE.instantiate()
		button.name = "Button%d" % i
		button.position = Vector3(x, 0, 0)
		button.color = Color(0.2, 0.45, 0.8)
		_row.add_child(button)
		button.pressed.connect(_on_pressed.bind(entry.id))
		_buttons.append(button)

		var label := Label3D.new()
		label.name = "Sign%d" % i
		label.text = entry.display_name
		label.position = Vector3(x, 0.32, -0.2)
		label.pixel_size = 0.0006
		label.font_size = 48
		label.outline_size = 8
		label.width = 200.0
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_row.add_child(label)
		_signs.append(label)

		if entry.preview != null:
			var preview := Sprite3D.new()
			preview.name = "Preview%d" % i
			preview.texture = entry.preview
			preview.pixel_size = PREVIEW_WIDTH / maxf(1.0, float(entry.preview.get_width()))
			preview.position = Vector3(x, 0.45, -0.2)
			_row.add_child(preview)


func _show_selection() -> void:
	for i: int in _buttons.size():
		_buttons[i].lit = _offered[i].id == selected


func _show_status() -> void:
	if not is_node_ready():
		return
	var lines: Array[String] = []
	if countdown > 0:
		lines.append(str(countdown))
	if not _notice.is_empty():
		lines.append(_notice)
	_status.text = "\n".join(lines)


func _show_notice(text: String) -> void:
	_notice = text
	_notice_until = Clock.now() + NOTICE_SECONDS
	_show_status()


func _on_pressed(peer: int, level_id: StringName) -> void:
	if not _is_server():
		return
	if peer != _session.host_peer_id():
		_deny(peer)
		return
	_cancel()
	selected = level_id


func _on_pulled(peer: int) -> void:
	if not _is_server():
		return
	if peer != _session.host_peer_id():
		_deny(peer)
	elif StationRules.may_start(selected, is_counting(), offered_ids()):
		_counting_host = peer
		countdown = maxi(1, countdown_seconds)
		_tick.start()
	elif not is_counting():
		_need_level()


func _is_host(peer: int) -> bool:
	return _session != null and peer == _session.host_peer_id()


func _on_grip_refused(peer: int) -> void:
	if not _is_server() or Clock.now() - _grip_denied_at.get(peer, -INF) < NOTICE_SECONDS:
		return
	_grip_denied_at[peer] = Clock.now()
	_deny(peer)


func _on_tick() -> void:
	if not _is_server() or not is_counting():
		return
	if _session.host_peer_id() != _counting_host:
		_cancel()
		return
	if countdown > 1:
		countdown -= 1
		return
	_tick.stop()
	var level_id := selected
	if not _session.change_level(level_id):
		push_warning("Could not start level '%s'." % level_id)
		_cancel()


func _on_player_left(peer: int) -> void:
	if not _is_server():
		return
	_grip_denied_at.erase(peer)
	if _session.get_players().is_empty():
		_cancel()
		selected = &""
	elif is_counting() and _session.host_peer_id() != _counting_host:
		_cancel()


func _cancel() -> void:
	if _tick != null:
		_tick.stop()
	_counting_host = 0
	countdown = NOT_COUNTING


func _deny(peer: int) -> void:
	_show_denied(peer)
	_denied.rpc(peer)


func _need_level() -> void:
	_show_notice(PICK_A_LEVEL)
	_level_needed.rpc()


func _show_denied(peer: int) -> void:
	_show_notice(HOST_ONLY)
	denied.emit(peer)


## False once the level has been taken out of the tree, while it waits to be freed.
func _is_server() -> bool:
	return _session != null and _session.is_server() and is_inside_tree()


func _from_server() -> bool:
	return not multiplayer.is_server() and multiplayer.get_remote_sender_id() == GameSession.SERVER


@rpc("any_peer", "call_remote", "reliable")
func _denied(peer: int) -> void:
	if _from_server():
		_show_denied(peer)


@rpc("any_peer", "call_remote", "reliable")
func _level_needed() -> void:
	if _from_server():
		_show_notice(PICK_A_LEVEL)
