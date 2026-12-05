extends GdUnitTestSuite

static func sine(frames: int, amplitude: float = 0.5) -> PackedVector2Array:
	var result := PackedVector2Array()
	result.resize(frames)
	for i: int in frames:
		var sample := amplitude * sin(TAU * 440.0 * i / VoiceRules.MIX_RATE)
		result[i] = Vector2(sample, sample)
	return result


func test_a_packet_survives_encode_and_decode() -> void:
	var log := TestErrorLog.start()
	var encoder: OpusEncoderNode = auto_free(OpusEncoderNode.new())
	encoder.channels = 1
	encoder.application = VoiceRules.OPUS_APPLICATION_VOIP
	encoder.bit_rate = 24000
	var decoder: OpusDecoderNode = auto_free(OpusDecoderNode.new())
	decoder.channels = 1

	encoder.push_audio(sine(VoiceRules.FRAMES_PER_PACKET))
	assert_bool(encoder.has_packet()).is_true()
	var packet := encoder.pop_packet()
	assert_bool(VoiceRules.packet_ok(packet)).is_true()
	assert_int(decoder.decode_frame(packet).size()).is_equal(VoiceRules.FRAMES_PER_PACKET)
	assert_int(decoder.decode_dropped().size()).is_equal(VoiceRules.FRAMES_PER_PACKET)
	log.stop()
	assert_array(log.errors()).is_empty()
	assert_array(log.warnings()).is_empty()
