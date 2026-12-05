class_name ServerBoard
extends Node3D

## A wall board in the menu room listing the games found, ROWS_PER_PAGE at a time. Each row shows
## the game's name, where it was found ("LAN" or "Public"), its players and, when it cannot be
## joined, why; public details are tinted, and LAN games come first (see ServerList). Its button is
## enabled only for a joinable game, and touching it joins that game. Two buttons page through the list when it is
## longer than a page. In an offline session that uses the LAN it fills itself from a LanBrowser,
## and when config.repository_url is set, also from the public list, fetched every
## PUBLIC_REFRESH_SECONDS. Public entries are untrusted: each needs a literal IP address, so a
## Join never looks up a name the repository chose, that is not loopback, unspecified or broadcast
## (ServerInfo.may_list_publicly), and goes through ServerInfo.parse; the invalid ones are dropped.
## The public rows are kept through one failed fetch and emptied by a second.
## Its buttons are local_only: what the board shows is this machine's own view of the network.
##
## A press must land on the game shown when the finger went down. A hand resting on a control keeps
## asking for a touch (see HandToucher), so a row whose game changes gets a new button: HandToucher
## ignores a control that appears under a resting hand, or that is disabled, until the hand leaves
## and comes back. A game that moves between the LAN and the public list counts as a change. An
## empty row has no button at all.

## Just before the board asks the session to join `info`.
signal join_pressed(info: ServerInfo)

const ROWS_PER_PAGE := 6
const LOOKING_TEXT := "Looking for games on your network"
## Shown in place of LOOKING_TEXT once the board has listened for NOTHING_FOUND_SECONDS with no game
## shown (counted from when the last one left): a network that filters broadcasts (some Quest setups)
## never shows one, and joining by address works.
const NOTHING_FOUND_TEXT := "No LAN games found. Join by address."
const NOTHING_FOUND_SECONDS := 5.0
const LAN_OFF_TEXT := "LAN search is off"
const PUBLIC_LOOKING_TEXT := "Looking for public games"
const PORT_IN_USE_TEXT := "Another game on this computer is already listening"
const FULL_TEXT := "Full"
const LAN_TEXT := "LAN"
const PUBLIC_TEXT := "Public"
const PUBLIC_DETAIL_COLOR := Color(1.0, 0.8, 0.45)
const OTHER_VERSION_TEXT := "Other version"
const ROW_HEIGHT := 0.13
## Local position of the first row's center; rows go down from there.
const FIRST_ROW := Vector3(0, 0.32, 0.03)
const NAME_X := -0.82
const DETAIL_X := 0.12
const JOIN_X := 0.62
const PAGE_X := 0.8
const PAGE_Y := 0.18
const BUTTON_SCALE := 0.5
const JOIN_COLOR := Color(0.2, 0.55, 0.25)
const PAGE_COLOR := Color(0.3, 0.35, 0.7)
const PUSH_BUTTON_SCENE := preload("res://interaction/push_button.tscn")
const PUBLIC_REFRESH_SECONDS := 10.0
## The longest textual IPv6 address; a longer public ip is dropped before it is parsed.
const MAX_PUBLIC_IP_LENGTH := 45
## Public entries past this many in one answer are not parsed.
const MAX_PUBLIC_ENTRIES := 200


## One line of the board.
class Row:
	extends RefCounted
	var node: Node3D = null
	var name_label: Label3D = null
	var detail_label: Label3D = null
	## Null while the row is empty.
	var button: PushButton = null
	## The key of the game the button was made for.
	var key: String = ""
	## Whether that game came from the public list.
	var is_public: bool = false


var _session: GameSession = null
var _list: ServerList = ServerList.new()
var _browser: LanBrowser = null
var _rows: Array[Row] = []
var _all: Array[ServerInfo] = []
var _page: int = 0
var _page_up: PushButton = null
var _page_down: PushButton = null
var _repository: ServerRepositoryClient = null
## Clock.now() of the last public fetch.
var _fetched_at: float = 0.0
## Public fetches failed in a row.
var _public_failures: int = 0
var public_refresh_seconds: float = PUBLIC_REFRESH_SECONDS
var nothing_found_seconds: float = NOTHING_FOUND_SECONDS
## Clock.now() when the browser last started listening, or -1 while it is not.
var _looking_since: float = -1.0
## Clock.now() when the last game left the board, or -1 if none ever showed.
var _empty_since: float = -1.0

@onready var _status: Label3D = $Status
@onready var _rows_node: Node3D = $Rows


func _ready() -> void:
	_session = GameSession.of(self)
	for i: int in ROWS_PER_PAGE:
		_rows.append(_make_row(i))
	_page_up = _make_button("PageUp", Vector3(PAGE_X, PAGE_Y, FIRST_ROW.z), PAGE_COLOR, self)
	_page_up.text = "Up"
	_page_down = _make_button("PageDown", Vector3(PAGE_X, -PAGE_Y, FIRST_ROW.z), PAGE_COLOR, self)
	_page_down.text = "Down"
	# Deferred: a press can come from the toucher's area_entered, where buttons cannot leave the tree.
	_page_up.pressed.connect(func(_by: int) -> void: _turn_page.call_deferred(-1))
	_page_down.pressed.connect(func(_by: int) -> void: _turn_page.call_deferred(1))
	if _session != null and _session.is_offline() and _session.advertise_lan:
		_browser = LanBrowser.new()
		_browser.name = "LanBrowser"
		_browser.listen_port = _session.lan_port
		_browser.changed.connect(_on_lan_changed)
		add_child(_browser)
	if _session != null and _session.is_offline() and ServerRepositoryClient.is_usable_url(_session.config.repository_url):
		_repository = ServerRepositoryClient.new()
		_repository.name = "RepositoryClient"
		_repository.url = _session.config.repository_url
		_repository.servers_received.connect(_on_public_received)
		_repository.failed.connect(_on_public_failed.unbind(1))
		add_child(_repository)
		_fetch_public()
	show_rows([] as Array[ServerInfo])


func _process(_delta: float) -> void:
	if _repository != null and Clock.now() - _fetched_at >= public_refresh_seconds:
		_fetch_public()
	if _browser != null and not _browser.is_listening():
		_looking_since = -1.0
	elif _browser != null and _looking_since < 0.0:
		_looking_since = Clock.now()
	if _all.is_empty() and _status.text != _idle_text():
		_status.text = _idle_text()


## Shows `rows` in their order, keeping the page when it is still in range.
func show_rows(rows: Array[ServerInfo]) -> void:
	if rows.is_empty() and not _all.is_empty():
		_empty_since = Clock.now()
	_all = rows.duplicate()
	_page = clampi(_page, 0, _last_page())
	_show_page()


func status_text() -> String:
	return _status.text


## The names on the current page, top to bottom.
func shown_names() -> Array[String]:
	var names: Array[String] = []
	for row: Row in _rows:
		if row.node.visible:
			names.append(row.name_label.text)
	return names


## The players and, when it cannot be joined, why, on row `index` of the current page.
func row_detail(index: int) -> String:
	return _rows[index].detail_label.text


## The join button of row `index` of the current page, or null while that row is empty.
func row_button(index: int) -> PushButton:
	return _rows[index].button


func page_up_button() -> PushButton:
	return _page_up


func page_down_button() -> PushButton:
	return _page_down


## Why `info` cannot be joined, or "" when it can.
func refusal(info: ServerInfo) -> String:
	if not ServerList.compatible(info, _own_protocol()):
		return OTHER_VERSION_TEXT
	if ServerList.is_full(info):
		return FULL_TEXT
	return ""


func _own_protocol() -> int:
	return _session.config.protocol_version if _session != null else GameConfig.new().protocol_version


func _last_page() -> int:
	return maxi(0, ceili(_all.size() / float(ROWS_PER_PAGE)) - 1)


func _turn_page(by: int) -> void:
	_page = clampi(_page + by, 0, _last_page())
	_show_page()


func _show_page() -> void:
	for i: int in ROWS_PER_PAGE:
		var index := _page * ROWS_PER_PAGE + i
		_show_row(_rows[i], _all[index] if index < _all.size() else null)
	var paged := _all.size() > ROWS_PER_PAGE
	_page_up.visible = paged
	_page_down.visible = paged
	_page_up.enabled = paged and _page > 0
	_page_down.enabled = paged and _page < _last_page()
	if _all.is_empty():
		_status.text = _idle_text()
	else:
		_status.text = "%d %s found. Touch a green button to join." % [_all.size(), "game" if _all.size() == 1 else "games"]
		if paged:
			_status.text += "  Page %d of %d" % [_page + 1, _last_page() + 1]


func _show_row(row: Row, info: ServerInfo) -> void:
	row.node.visible = info != null
	if info == null:
		_drop_button(row)
		return
	row.name_label.text = Handshake.sanitize_name(info.name.left(ServerInfo.MAX_NAME * 4), ServerInfo.MAX_NAME)
	var why := refusal(info)
	var source := PUBLIC_TEXT if info.is_public else LAN_TEXT
	row.detail_label.text = "%s  %d/%d" % [source, info.players, info.max_players] + ("  " + why if not why.is_empty() else "")
	row.detail_label.modulate = PUBLIC_DETAIL_COLOR if info.is_public else Color.WHITE
	var joinable := why.is_empty()
	if row.button == null or row.key != info.key() or row.is_public != info.is_public:
		_drop_button(row)
		row.key = info.key()
		row.is_public = info.is_public
		row.button = _make_button("JoinButton", Vector3(JOIN_X, 0, 0), JOIN_COLOR, row.node)
		var key := row.key
		row.button.pressed.connect(func(_by: int) -> void: _on_join_pressed(key))
	row.button.enabled = joinable


func _drop_button(row: Row) -> void:
	if row.button != null:
		row.node.remove_child(row.button)
		row.button.queue_free()
	row.button = null
	row.key = ""


## What the status line says with no games to show.
func _idle_text() -> String:
	if _browser == null:
		return PUBLIC_LOOKING_TEXT if _repository != null else LAN_OFF_TEXT
	if not _browser.is_listening():
		return PORT_IN_USE_TEXT
	var since := maxf(_looking_since, _empty_since)
	var heard_nothing := _looking_since >= 0.0 and Clock.now() - since >= nothing_found_seconds
	return NOTHING_FOUND_TEXT if heard_nothing else LOOKING_TEXT


## Joins the game `key` names, if it is still listed and joinable.
func _on_join_pressed(key: String) -> void:
	if _session == null or not _session.is_offline():
		return
	for info: ServerInfo in _all:
		if info.key() == key:
			if refusal(info).is_empty():
				join_pressed.emit(info)
				_session.settings.remember_address(info.address_text())
				_session.settings.save()
				_session.switch_to_join(info.ip, info.port, _session.chosen_name())
			return


func _on_lan_changed() -> void:
	_list.set_lan(_browser.servers())
	show_rows(_list.rows(_own_protocol()))


func _fetch_public() -> void:
	_fetched_at = Clock.now()
	_repository.fetch()


func _on_public_received(servers: Array) -> void:
	var infos: Array[ServerInfo] = []
	for raw: Variant in servers.slice(0, MAX_PUBLIC_ENTRIES):
		var ip: Variant = (raw as Dictionary).get("ip") if raw is Dictionary else null
		if not ip is String or (ip as String).length() > MAX_PUBLIC_IP_LENGTH or not ServerInfo.may_list_publicly(ip):
			continue
		var info := ServerInfo.parse(raw, ip)
		if info != null:
			info.is_public = true
			infos.append(info)
	_public_failures = 0
	_list.set_public(infos)
	show_rows(_list.rows(_own_protocol()))


func _on_public_failed() -> void:
	_public_failures += 1
	if _public_failures < 2:
		return
	_list.set_public([] as Array[ServerInfo])
	show_rows(_list.rows(_own_protocol()))


func _make_row(index: int) -> Row:
	var row := Row.new()
	row.node = Node3D.new()
	row.node.name = "Row%d" % index
	row.node.position = FIRST_ROW + Vector3.DOWN * ROW_HEIGHT * index
	_rows_node.add_child(row.node)
	row.name_label = _make_label("Name", NAME_X)
	row.node.add_child(row.name_label)
	row.detail_label = _make_label("Detail", DETAIL_X)
	row.node.add_child(row.detail_label)
	return row


func _make_label(label_name: String, x: float) -> Label3D:
	var label := Label3D.new()
	label.name = label_name
	label.pixel_size = 0.001
	label.font_size = 40
	label.outline_size = 0
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.position = Vector3(x, 0, 0)
	return label


## A local_only button whose cap faces out of the board.
func _make_button(button_name: String, at: Vector3, color: Color, parent: Node3D) -> PushButton:
	var button: PushButton = PUSH_BUTTON_SCENE.instantiate()
	button.name = button_name
	button.local_only = true
	button.color = color
	button.transform = Transform3D(Basis(Vector3.RIGHT, PI / 2.0).scaled(Vector3.ONE * BUTTON_SCALE), at)
	parent.add_child(button)
	return button
