class_name ClickSound
extends RefCounted

## A button's click, made in code so the template ships no audio assets.

const MIX_RATE := 22050
const LENGTH := 0.03
const PITCH := 1200.0
## How fast the tone fades: the envelope is exp(-DECAY * t / LENGTH).
const DECAY := 6.0
const PEAK := 0.6

static var _shared: AudioStreamWAV = null


## The one click every control plays, made on first use.
static func shared() -> AudioStreamWAV:
	if _shared == null:
		_shared = make()
	return _shared


static func make() -> AudioStreamWAV:
	var count := int(MIX_RATE * LENGTH)
	var data := PackedByteArray()
	data.resize(count * 2)
	for i: int in count:
		var envelope := exp(-DECAY * float(i) / count)
		var wave := sin(TAU * PITCH * float(i) / MIX_RATE)
		data.encode_s16(i * 2, int(wave * envelope * PEAK * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.data = data
	return stream
