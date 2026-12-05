class_name ShotSound
extends RefCounted

## The gun's shot, made in code so the template ships no audio assets.

const MIX_RATE := 22050
const LENGTH := 0.15
## How fast the noise fades: the envelope is exp(-DECAY * t / LENGTH).
const DECAY := 5.0
const PEAK := 0.8


static func make() -> AudioStreamWAV:
	var count := int(MIX_RATE * LENGTH)
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	for i: int in count:
		var envelope := exp(-DECAY * float(i) / count)
		data.encode_s16(i * 2, int(rng.randf_range(-1.0, 1.0) * envelope * PEAK * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.data = data
	return stream
