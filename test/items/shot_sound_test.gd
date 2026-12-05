extends GdUnitTestSuite


func test_make() -> void:
	var stream := ShotSound.make()
	assert_int(stream.format).is_equal(AudioStreamWAV.FORMAT_16_BITS)
	assert_int(stream.mix_rate).is_equal(22050)
	assert_bool(stream.stereo).is_false()
	assert_float(stream.get_length()).is_equal_approx(0.15, 0.001)
	var data := stream.data
	var loudest_start := 0
	var loudest_end := 0
	for i: int in 100:
		loudest_start = maxi(loudest_start, absi(data.decode_s16(i * 2)))
		loudest_end = maxi(loudest_end, absi(data.decode_s16(data.size() - 2 - i * 2)))
	assert_int(loudest_start).is_greater(loudest_end)
