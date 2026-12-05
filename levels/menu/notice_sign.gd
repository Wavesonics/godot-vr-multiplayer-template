class_name NoticeSign
extends Node3D

## A sign on a wall that shows a short message, or nothing.

## Longer text is cut, and control characters become spaces, whatever the caller checked.
const MAX_LENGTH := 200

var _text: String = ""

@onready var _label: Label3D = $Label


func _ready() -> void:
	show_text(_text)


func show_text(text: String) -> void:
	_text = Handshake.without_controls(text.left(MAX_LENGTH)).strip_edges()
	visible = not _text.is_empty()
	if _label != null:
		_label.text = _text


func text() -> String:
	return _text
