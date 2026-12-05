class_name BeepSound
extends RefCounted

## A countdown beep, made in code so the template ships no audio assets.

const MIX_RATE := 22050
const LENGTH := 0.1
const PITCH := 880.0
## Seconds the tone takes to fade in and out, so it starts and stops without a click.
const RAMP := 0.01
const PEAK := 0.5


static func make() -> AudioStreamWAV:
	var count := int(MIX_RATE * LENGTH)
	var ramp := int(MIX_RATE * RAMP)
	var data := PackedByteArray()
	data.resize(count * 2)
	for i: int in count:
		var envelope := minf(1.0, minf(float(i + 1) / ramp, float(count - i) / ramp))
		var wave := sin(TAU * PITCH * float(i) / MIX_RATE)
		data.encode_s16(i * 2, int(wave * envelope * PEAK * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.data = data
	return stream
