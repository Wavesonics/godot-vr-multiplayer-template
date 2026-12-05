class_name RosterBoard
extends Node3D

## A wall board listing the players in the session, at most MAX_ROWS, in the order the roster holds
## them. Each row shows the name and a dot that lights while that player is heard speaking. Every
## row but the local player's own has a local_only button that mutes that player for the local
## player alone, lit while muted. With no local player, as on a dedicated server, rows have no
## buttons. It reads only the roster and this machine's voice, so it works on every peer.

const MAX_ROWS := 8
const REFRESH_SECONDS := 0.2
const ROW_HEIGHT := 0.12
## Local position of the first row's center; rows go down from there.
const FIRST_ROW := Vector3(0, 0.42, 0.03)
## Where names start; they are left aligned.
const NAME_X := -0.47
const DOT_X := -0.52
const BUTTON_X := 0.5
const BUTTON_SCALE := 0.5
const DOT_RADIUS := 0.025
const DOT_QUIET := Color(0.15, 0.25, 0.15)
const DOT_SPEAKING := Color(0.3, 1.0, 0.3)
const MUTED_SUFFIX := "  (muted)"
const PUSH_BUTTON_SCENE := preload("res://interaction/push_button.tscn")


## One shown player.
class Row:
	extends RefCounted
	var peer_id: int = 0
	var player_name: String = ""
	var node: Node3D = null
	var label: Label3D = null
	var dot: StandardMaterial3D = null
	## Null on the local player's own row and when there is no local player.
	var button: PushButton = null


var _session: GameSession = null
var _rows: Array[Row] = []
var _since_refresh: float = INF

@onready var _rows_node: Node3D = $Rows


func _ready() -> void:
	_session = GameSession.of(self)
	if _session != null:
		_session.player_joined.connect(_on_roster_changed.unbind(1))
		_session.player_left.connect(_on_roster_changed.unbind(1))
	refresh()


func _process(delta: float) -> void:
	_since_refresh += delta
	if _since_refresh >= REFRESH_SECONDS:
		refresh()


## Rebuilds the rows when the roster changed, and shows who speaks and who is muted.
func refresh() -> void:
	_since_refresh = 0.0
	if not is_inside_tree():
		return
	var players := _shown_players()
	var me := _local_peer()
	if not _same_players(players, me):
		_rebuild(players, me)
	for row: Row in _rows:
		var speaking := _session.voice.is_speaking(row.peer_id)
		row.dot.albedo_color = DOT_SPEAKING if speaking else DOT_QUIET
		row.dot.emission_enabled = speaking
		_show_muted(row)


func _show_muted(row: Row) -> void:
	var muted := _session.voice.is_peer_muted(row.peer_id)
	row.label.text = row.player_name + (MUTED_SUFFIX if muted else "")
	if row.button != null and row.button.lit != muted:
		row.button.lit = muted


## The peer ids of the rows, top to bottom.
func shown_peers() -> Array[int]:
	var peers: Array[int] = []
	for row: Row in _rows:
		peers.append(row.peer_id)
	return peers


func shown_names() -> Array[String]:
	var names: Array[String] = []
	for row: Row in _rows:
		names.append(row.player_name)
	return names


func shown_speaking(peer_id: int) -> bool:
	for row: Row in _rows:
		if row.peer_id == peer_id:
			return row.dot.emission_enabled
	return false


## The mute button on `peer_id`'s row, or null when that row has none or there is no such row.
func mute_button_for(peer_id: int) -> PushButton:
	for row: Row in _rows:
		if row.peer_id == peer_id:
			return row.button
	return null


func _shown_players() -> Array[PlayerInfo]:
	var players: Array[PlayerInfo] = []
	if _session == null or not _session.is_active():
		return players
	for info: PlayerInfo in _session.get_players():
		if info.is_inside_tree() and players.size() < MAX_ROWS:
			players.append(info)
	return players


## This machine's own player, or 0 when it has none.
func _local_peer() -> int:
	if _session == null or not _session.is_active():
		return 0
	var me := multiplayer.get_unique_id()
	return me if _session.get_player(me) != null else 0


func _same_players(players: Array[PlayerInfo], me: int) -> bool:
	if players.size() != _rows.size():
		return false
	for i: int in players.size():
		var row := _rows[i]
		if row.peer_id != players[i].peer_id or row.player_name != players[i].player_name:
			return false
		if (row.button != null) != (me != 0 and row.peer_id != me):
			return false
	return true


func _rebuild(players: Array[PlayerInfo], me: int) -> void:
	# Removed at once, so the new rows can take the same names.
	for row: Row in _rows:
		_rows_node.remove_child(row.node)
		row.node.queue_free()
	_rows.clear()
	for i: int in players.size():
		_rows.append(_make_row(i, players[i], me))


func _make_row(index: int, info: PlayerInfo, me: int) -> Row:
	var row := Row.new()
	row.peer_id = info.peer_id
	row.player_name = info.player_name
	row.node = Node3D.new()
	row.node.name = "Row%d" % index
	row.node.position = FIRST_ROW + Vector3.DOWN * ROW_HEIGHT * index
	_rows_node.add_child(row.node)

	var dot := MeshInstance3D.new()
	dot.name = "Dot"
	var sphere := SphereMesh.new()
	sphere.radius = DOT_RADIUS
	sphere.height = DOT_RADIUS * 2.0
	row.dot = StandardMaterial3D.new()
	row.dot.albedo_color = DOT_QUIET
	row.dot.emission = DOT_SPEAKING
	sphere.material = row.dot
	dot.mesh = sphere
	dot.position = Vector3(DOT_X, 0, 0)
	row.node.add_child(dot)

	row.label = Label3D.new()
	row.label.name = "Name"
	row.label.pixel_size = 0.001
	row.label.font_size = 40
	row.label.outline_size = 0
	row.label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.label.position = Vector3(NAME_X, 0, 0)
	row.label.text = info.player_name
	row.node.add_child(row.label)

	if me != 0 and info.peer_id != me:
		row.button = PUSH_BUTTON_SCENE.instantiate()
		row.button.name = "MuteButton"
		row.button.local_only = true
		row.button.color = Color(0.7, 0.45, 0.15)
		# The cap faces out of the board.
		row.button.transform = Transform3D(Basis(Vector3.RIGHT, PI / 2.0).scaled(Vector3.ONE * BUTTON_SCALE),
				Vector3(BUTTON_X, 0, 0))
		row.node.add_child(row.button)
		var peer := info.peer_id
		row.button.pressed.connect(func(_by: int) -> void: _toggle_mute(peer))
	return row


func _on_roster_changed() -> void:
	refresh.call_deferred()


func _toggle_mute(peer_id: int) -> void:
	if _session == null or not _session.is_active():
		return
	_session.voice.set_peer_muted(peer_id, not _session.voice.is_peer_muted(peer_id))
	for row: Row in _rows:
		if row.peer_id == peer_id:
			_show_muted(row)
	# Deferred: the press comes from the toucher's area_entered, where rows cannot leave the tree.
	refresh.call_deferred()
