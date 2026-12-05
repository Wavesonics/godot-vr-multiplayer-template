class_name VoiceSpeaker
extends AudioStreamPlayer3D

## Plays one speaker's packets at the node it is attached to.

const BUFFER_SECONDS := 0.2

## OpusDecoderNode, found through ClassDB so a platform without the extension still runs.
var _decoder: Node = null
var _pump: VoicePump = null
var _playback: AudioStreamGeneratorPlayback = null
## Free frames in the generator while it is empty.
var _capacity: int = 0


static func available() -> bool:
	return ClassDB.class_exists(&"OpusDecoderNode")


func _ready() -> void:
	unit_size = 3.0
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = VoiceRules.MIX_RATE
	generator.buffer_length = BUFFER_SECONDS
	stream = generator
	if available():
		_decoder = ClassDB.instantiate(&"OpusDecoderNode")
		_decoder.set(&"channels", 1)
		add_child(_decoder)
		_pump = VoicePump.new(_decoder)
	play()
	_playback = get_stream_playback() as AudioStreamGeneratorPlayback
	_capacity = _playback.get_frames_available()


## After the app was paused (on a headset, taken off) what is held and queued is from before the gap.
func _notification(what: int) -> void:
	if what != NOTIFICATION_APPLICATION_RESUMED:
		return
	if _pump != null:
		_pump.reset()
	if _playback != null:
		_playback.clear_buffer()


func push(sequence: int, packet: PackedByteArray) -> void:
	if _pump != null:
		_pump.push(sequence, packet)


func _process(delta: float) -> void:
	if _playback == null or _pump == null:
		return
	var room := _playback.get_frames_available()
	var frames := _pump.pull(_capacity - room, room, delta)
	if not frames.is_empty():
		_playback.push_buffer(frames)
