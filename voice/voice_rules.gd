class_name VoiceRules
extends RefCounted

## Checks on voice packets and who hears them.

## godot-opus works at this rate only.
const MIX_RATE := 48000.0
## Frames in one 20 ms packet.
const FRAMES_PER_PACKET := 960
## Opus application constant for voice.
const OPUS_APPLICATION_VOIP := 2048
const MAX_PACKET_BYTES := 400
## Most voice packets a peer may send per second.
const PACKETS_PER_SECOND := 60.0
## Mic level below which a frame counts as silence.
const SILENCE_PEAK := 0.01
## Seconds the mic keeps sending after it falls silent.
const HANGOVER := 0.4
const SEQUENCE_MODULO := 65536


static func packet_ok(packet: PackedByteArray) -> bool:
	return packet.size() >= 1 and packet.size() <= MAX_PACKET_BYTES


static func peak(frames: PackedVector2Array) -> float:
	var result := 0.0
	for frame: Vector2 in frames:
		result = maxf(result, maxf(absf(frame.x), absf(frame.y)))
	return result


## How far `a` is after `b`, in -32768 to 32767, allowing for wrap.
static func distance(a: int, b: int) -> int:
	var d := posmod(a - b, SEQUENCE_MODULO)
	return d - SEQUENCE_MODULO if d * 2 >= SEQUENCE_MODULO else d


static func is_newer(a: int, b: int) -> bool:
	return distance(a, b) > 0


static func listeners(speaker: int, positions: Dictionary[int, Vector3], max_distance: float) -> Array[int]:
	var result: Array[int] = []
	if not positions.has(speaker) or not positions[speaker].is_finite():
		return result
	var origin: Vector3 = positions[speaker]
	for peer: int in positions:
		var position: Vector3 = positions[peer]
		if peer != speaker and position.is_finite() and origin.distance_to(position) <= max_distance:
			result.append(peer)
	result.sort()
	return result
