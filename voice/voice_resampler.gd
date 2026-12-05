class_name VoiceResampler
extends RefCounted

## Converts a stream of audio frames from one rate to another by linear interpolation, chunk by chunk,
## with no seam between chunks. Good enough for speech on its way into Opus.

var _step: float = 1.0
## Where the next output frame falls, in input frames from the last frame of the previous chunk.
var _position: float = 0.0
var _last: Vector2 = Vector2.ZERO
var _has_last: bool = false


func _init(from_rate: float, to_rate: float) -> void:
	_step = from_rate / to_rate


## The frames `input` adds to the output. The last input frame is held for the next chunk.
func push(input: PackedVector2Array) -> PackedVector2Array:
	var source := input
	if _has_last:
		source = PackedVector2Array([_last])
		source.append_array(input)
	var output := PackedVector2Array()
	if source.size() < 2:
		if not source.is_empty():
			_last = source[source.size() - 1]
			_has_last = true
		return output
	var end := float(source.size() - 1)
	output.resize(maxi(ceili((end - _position) / _step), 0))
	var count := 0
	var position := _position
	while position < end:
		var index := int(position)
		output[count] = source[index].lerp(source[index + 1], position - index)
		count += 1
		position += _step
	output.resize(count)
	_position = position - end
	_last = source[source.size() - 1]
	_has_last = true
	return output


func reset() -> void:
	_position = 0.0
	_has_last = false
