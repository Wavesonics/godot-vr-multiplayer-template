class_name VoicePump
extends RefCounted

## Moves one speaker's packets from a jitter buffer through a decoder into a playback queue.
##
## Each pull tops the queue up to one packet plus what the mixer may take before the next pull, so a
## slow frame pulls several packets and a fast one none. The pump asks the buffer for a packet only
## while it holds one, or once the queue is empty: asking an empty buffer starts a refill, and with
## the decoder reset that follows, a refill while audio is still queued would be a click for nothing.

## The audio mixer takes frames from the queue in blocks of up to this many.
const MIXER_BLOCK_FRAMES := 512
## Most of a frame's delta counted as lead, so one long hitch does not queue seconds of audio.
const MAX_LEAD_FRAMES := 4800

var _buffer := JitterBuffer.new()
## Has reset_stream(), decode_frame(packet) and decode_dropped(), as OpusDecoderNode does.
var _decoder: Object
## True until the buffer first fills, and again whenever it runs dry.
var _dry: bool = true


func _init(decoder: Object) -> void:
	_decoder = decoder


func push(sequence: int, packet: PackedByteArray) -> void:
	_buffer.push(sequence, packet)


## Drops every packet held. Playback starts again once the buffer refills.
func reset() -> void:
	_buffer.reset()
	_dry = true


## Frames to keep queued after a pull, when the last frame took `delta` seconds.
static func target(delta: float) -> int:
	var lead := mini(int(delta * VoiceRules.MIX_RATE), MAX_LEAD_FRAMES)
	return VoiceRules.FRAMES_PER_PACKET + lead + MIXER_BLOCK_FRAMES


## Audio to add to a playback that has `queued` frames waiting and room for `room` more. `delta` is
## the time since the last pull, taken as the time until the next.
func pull(queued: int, room: int, delta: float) -> PackedVector2Array:
	var wanted := target(delta)
	var frames := PackedVector2Array()
	# After running dry, playback starts only once the buffer can fill the whole target.
	if _dry and _buffer.held() * VoiceRules.FRAMES_PER_PACKET < wanted - queued:
		return frames
	while queued + frames.size() < wanted and room - frames.size() >= VoiceRules.FRAMES_PER_PACKET:
		if not _dry and _buffer.held() == 0 and queued + frames.size() > 0:
			break
		var next := _buffer.next()
		if next == JitterBuffer.Next.WAIT:
			_dry = true
			break
		# A missing packet may only be late, as unreliable packets can arrive out of order, so it is
		# concealed only once the queue cannot last until the next pull without it.
		if next == JitterBuffer.Next.LOST and queued + frames.size() >= wanted - VoiceRules.FRAMES_PER_PACKET:
			break
		if _dry:
			_decoder.call(&"reset_stream")
			_dry = false
		var packet := _buffer.take()
		if next == JitterBuffer.Next.PACKET:
			frames.append_array(_decoder.call(&"decode_frame", packet))
		else:
			frames.append_array(_decoder.call(&"decode_dropped"))
	return frames
