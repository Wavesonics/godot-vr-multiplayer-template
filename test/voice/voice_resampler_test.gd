extends GdUnitTestSuite


static func _sine(rate: float, seconds: float) -> PackedVector2Array:
	var frames := PackedVector2Array()
	frames.resize(int(seconds * rate))
	for i: int in frames.size():
		var sample := 0.5 * sin(TAU * 440.0 * i / rate)
		frames[i] = Vector2(sample, sample)
	return frames


## Pushes `input` in chunks of uneven sizes, as the capture effect hands frames over.
static func _push_in_chunks(resampler: VoiceResampler, input: PackedVector2Array) -> PackedVector2Array:
	var output := PackedVector2Array()
	var sizes: Array[int] = [1, 735, 512, 3, 1024]
	var at := 0
	var i := 0
	while at < input.size():
		var size := mini(sizes[i % sizes.size()], input.size() - at)
		output.append_array(resampler.push(input.slice(at, at + size)))
		at += size
		i += 1
	return output


## A second at the Quest's 44100 Hz comes out as a second at 48000 Hz of the same tone, with no seam
## between chunks.
func test_44100_becomes_48000_at_the_same_pitch() -> void:
	var output := _push_in_chunks(VoiceResampler.new(44100.0, 48000.0), _sine(44100.0, 1.0))
	assert_int(output.size()).is_between(47998, 48000)
	var expected := _sine(48000.0, 1.0)
	var worst := 0.0
	for i: int in output.size():
		worst = maxf(worst, absf(output[i].x - expected[i].x))
	assert_float(worst).is_less(0.005)


func test_the_same_rate_passes_frames_through() -> void:
	var input := _sine(48000.0, 0.1)
	var output := _push_in_chunks(VoiceResampler.new(48000.0, 48000.0), input)
	assert_int(output.size()).is_equal(input.size() - 1)
	for i: int in output.size():
		assert_float(output[i].x).is_equal_approx(input[i].x, 0.000001)


func test_reset_forgets_the_held_frame() -> void:
	var resampler := VoiceResampler.new(44100.0, 48000.0)
	resampler.push(PackedVector2Array([Vector2.ONE, Vector2.ONE]))
	resampler.reset()
	assert_int(resampler.push(PackedVector2Array([Vector2.ZERO])).size()).is_equal(0)
	assert_float(resampler.push(PackedVector2Array([Vector2.ZERO]))[0].x).is_equal(0.0)
