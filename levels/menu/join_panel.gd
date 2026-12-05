class_name JoinPanel
extends Control

## The face of the join console: a name and a server address, typed on the virtual keyboard or
## picked from the recent ones, and Join. It edits only the settings it is given and asks to join;
## the console does the joining. Its buttons never take focus, so the keys keep typing into the field
## last pointed at. The fields have the platform's own on-screen keyboard turned off: on a headset
## the virtual keyboard below them is the one to use. The XR Tools keyboard sends only a key press
## into Input, so each virtual key's release is sent here right after it: otherwise Input would keep
## the key held, and the desktop simulator, which reads movement keys from Input, would keep walking.
## The name is saved whenever it is submitted, loses focus or a join is asked for. A name given at
## launch (--player) is the one every join uses, so the field then shows it, read-only, with a note
## saying so, and the saved name is left as it is.

signal join_requested(address: String, port: int)

const BAD_ADDRESS_TEXT := "That address does not look right"
const NAME_MAX_LENGTH := Handshake.MAX_NAME_LENGTH
const LAUNCH_NAME_TEXT := "Set at launch with --player"

var _settings: UserSettings = UserSettings.new()
var _default_port: int = 0
var _recent: Array[Button] = []
var _launch_name: String = ""

@onready var _name_field: LineEdit = %NameField
@onready var _name_note: Label = %NameNote
@onready var _address_field: LineEdit = %AddressField
@onready var _join_button: Button = %JoinButton
@onready var _status: Label = %Status
@onready var _recent_list: VBoxContainer = %Recent


func _ready() -> void:
	_name_field.max_length = NAME_MAX_LENGTH
	_address_field.max_length = Address.MAX_LENGTH
	for field: LineEdit in [_name_field, _address_field]:
		field.virtual_keyboard_enabled = false
	_name_field.text_submitted.connect(_on_name_submitted.unbind(1))
	_name_field.focus_exited.connect(_save_name)
	_address_field.text_submitted.connect(func(_text: String) -> void: _on_join_pressed())
	_join_button.focus_mode = Control.FOCUS_NONE
	_join_button.pressed.connect(_on_join_pressed)
	for i: int in UserSettings.MAX_RECENT:
		var button := Button.new()
		button.name = "Recent%d" % i
		button.focus_mode = Control.FOCUS_NONE
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size = Vector2(0, 28)
		button.pressed.connect(_on_recent_pressed.bind(i))
		_recent_list.add_child(button)
		_recent.append(button)
	for key: XRToolsVirtualKeyChar in virtual_keys():
		key.pressed.connect(_release_key.bind(key))
	refresh_recent()


## Shows `settings`, which Join then changes and saves; `default_port` is used for an address that
## names none. A `launch_name` that is not blank is shown instead of the saved name, read-only.
func setup(settings: UserSettings, default_port: int, launch_name: String = "") -> void:
	_settings = settings
	_default_port = default_port
	_launch_name = "" if launch_name.strip_edges().is_empty() else Handshake.sanitize_name(launch_name)
	var locked := not _launch_name.is_empty()
	_name_field.text = _launch_name if locked else settings.player_name
	_name_field.editable = not locked
	_name_field.focus_mode = Control.FOCUS_NONE if locked else Control.FOCUS_ALL
	_name_note.text = LAUNCH_NAME_TEXT
	_name_note.visible = locked
	refresh_recent()


func show_status(text: String) -> void:
	_status.text = text


func status_text() -> String:
	return _status.text


## One button per recent address, most recent first; the rest are hidden.
func refresh_recent() -> void:
	for i: int in _recent.size():
		var shown := i < _settings.recent_addresses.size()
		_recent[i].visible = shown
		_recent[i].text = _settings.recent_addresses[i] if shown else ""


## Whichever field has focus loses it, so keys stop typing into the panel.
func release_field_focus() -> void:
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and is_ancestor_of(focused):
		focused.release_focus()


## Every character key of the virtual keyboard.
func virtual_keys() -> Array[XRToolsVirtualKeyChar]:
	var keys: Array[XRToolsVirtualKeyChar] = []
	for node: Node in $Keyboard.find_children("*", "Node2D", true, false):
		if node is XRToolsVirtualKeyChar:
			keys.append(node as XRToolsVirtualKeyChar)
	return keys


func name_field() -> LineEdit:
	return _name_field


func name_note() -> Label:
	return _name_note


func address_field() -> LineEdit:
	return _address_field


func join_button() -> Button:
	return _join_button


func recent_buttons() -> Array[Button]:
	return _recent


func _on_recent_pressed(index: int) -> void:
	if index < _settings.recent_addresses.size():
		_address_field.text = _settings.recent_addresses[index]
		_address_field.caret_column = _address_field.text.length()
		_address_field.grab_focus()


func _on_join_pressed() -> void:
	var text := _address_field.text.strip_edges()
	var address := Address.parse(text)
	if address == null:
		show_status(BAD_ADDRESS_TEXT)
		return
	_apply_name()
	_address_field.text = text
	_settings.remember_address(text)
	_settings.save()
	refresh_recent()
	show_status("")
	join_requested.emit(address.host, address.port if address.port != 0 else _default_port)


## Runs after the keyboard's own handler has sent the press.
func _release_key(key: XRToolsVirtualKeyChar) -> void:
	var code := OS.find_keycode_from_string(key.scan_code_text)
	var release := InputEventKey.new()
	release.keycode = code
	release.physical_keycode = code
	release.pressed = false
	Input.parse_input_event(release)


func _on_name_submitted() -> void:
	_save_name()
	_address_field.grab_focus()


func _save_name() -> void:
	if _apply_name():
		_settings.save()


## Puts the cleaned name in the settings and the field; true when the settings changed. Never with a
## launch name.
func _apply_name() -> bool:
	if not _launch_name.is_empty():
		return false
	var cleaned := UserSettings.clean_name(_name_field.text)
	if _name_field.text != cleaned:
		_name_field.text = cleaned
	if cleaned == _settings.player_name:
		return false
	_settings.player_name = cleaned
	return true
