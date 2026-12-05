extends SessionHarness

## Test sessions open no audio devices, so none has a capture or speakers, and packets can be
## arbitrary bytes.

const RECORDING_VOICE_CHAT := preload("res://test/voice/recording_voice_chat.gd")

var _ada: Node = null
var _bob: Node = null
var _ada_id: int = 0
var _bob_id: int = 0


func _begin(port: int, names: Array[String] = ["Ada", "Bob"] as Array[String]) -> Array[Node]:
	var clients := await _start(port, names, &"test_room")
	_ada = clients[0]
	_bob = clients[1]
	_ada_id = _id(_ada)
	_bob_id = _id(_bob)
	return clients


static func _packet(size: int = 40) -> PackedByteArray:
	var packet := PackedByteArray()
	packet.resize(size)
	for i: int in size:
		packet[i] = (i * 37 + 11) % 256
	return packet


static func _frames(seconds: float, amplitude: float) -> PackedVector2Array:
	var frames := PackedVector2Array()
	frames.resize(int(seconds * VoiceRules.MIX_RATE))
	for i: int in frames.size():
		var sample := amplitude * sin(TAU * 440.0 * i / VoiceRules.MIX_RATE)
		frames[i] = Vector2(sample, sample)
	return frames


func _heard(listener: Node, speaker: int) -> int:
	return listener.voice.received.get(speaker, 0)


## One packet every 20 ms, as a microphone sends them.
func _send(session: Node, count: int) -> void:
	for i: int in count:
		session.voice.send_packet(_packet())
		await _seconds(0.02)


## Moves `session`'s player so its feet are at `feet`, and waits until the server's view of its head
## has caught up. Off the floor a rig falls, so only horizontal distances are checked.
func _put_feet_at(session: Node, feet: Vector3) -> void:
	var peer := _id(session)
	_own_body(session).teleport(Transform3D(Basis.IDENTITY, feet))
	var flat := func(a: Vector3, b: Vector3) -> float: return Vector2(a.x - b.x, a.z - b.z).length()
	var caught_up := func() -> bool:
		var own := _own_body(session).head().global_position
		var seen: Vector3 = _server().get_body(peer).head().global_position
		return flat.call(own, feet) < 0.3 and flat.call(seen, own) < 0.05
	await _poll(caught_up)
	assert_bool(caught_up.call()).is_true()


## How far apart the server sees two players' heads.
func _head_distance(a: Node, b: Node) -> float:
	var server := _server()
	var a_head: Vector3 = server.get_body(_id(a)).head().global_position
	return a_head.distance_to(server.get_body(_id(b)).head().global_position)


func test_packets_reach_other_players_only() -> void:
	await _begin(TestPorts.at(32500))
	var sequences: Array[int] = []
	_bob.voice.packet_received.connect(func(speaker: int, sequence: int, _p: PackedByteArray) -> void:
		if speaker == _ada_id:
			sequences.append(sequence))

	await _send(_ada, 5)
	await _poll(func() -> bool: return _heard(_bob, _ada_id) >= 5)
	assert_bool(_ada.voice.is_speaking(_ada_id)).is_true()
	assert_bool(_bob.voice.is_speaking(_ada_id)).is_true()
	await _settle()
	assert_int(_heard(_bob, _ada_id)).is_equal(5)
	sequences.sort()
	assert_array(sequences).is_equal([0, 1, 2, 3, 4])
	assert_dict(_ada.voice.received).is_empty()
	assert_dict(_server().voice.received).is_empty()

	await _seconds(0.5)
	assert_bool(_ada.voice.is_speaking(_ada_id)).is_false()
	assert_bool(_bob.voice.is_speaking(_ada_id)).is_false()


func test_out_of_earshot_hears_nothing() -> void:
	await _begin(TestPorts.at(32501))
	_server().voice.hearing_distance = 1.0
	await _put_feet_at(_ada, Vector3(-1.5, 0, 0))
	await _put_feet_at(_bob, Vector3(1.5, 0, 0))
	assert_float(_head_distance(_ada, _bob)).is_greater(2.5)

	await _send(_ada, 5)
	await _seconds(0.3)
	assert_dict(_bob.voice.received).is_empty()

	await _put_feet_at(_bob, Vector3(-0.7, 0, 0))
	assert_float(_head_distance(_ada, _bob)).is_less(1.0)
	await _send(_ada, 5)
	await _poll(func() -> bool: return _heard(_bob, _ada_id) >= 5)
	assert_int(_heard(_bob, _ada_id)).is_equal(5)


func test_muting() -> void:
	var clients := await _begin(TestPorts.at(32502), ["Ada", "Bob", "Cy"] as Array[String])
	var cy: Node = clients[2]

	_ada.voice.muted = true
	await _send(_ada, 5)
	await _seconds(0.3)
	assert_dict(_bob.voice.received).is_empty()
	assert_dict(cy.voice.received).is_empty()
	assert_bool(_ada.voice.is_speaking(_ada_id)).is_false()

	_ada.voice.muted = false
	_bob.voice.set_peer_muted(_ada_id, true)
	assert_bool(_bob.voice.is_peer_muted(_ada_id)).is_true()
	assert_bool(_bob.voice.is_peer_muted(_id(cy))).is_false()
	await _send(_ada, 5)
	await _poll(func() -> bool: return _heard(cy, _ada_id) >= 5)
	await _settle()
	assert_int(_heard(cy, _ada_id)).is_equal(5)
	assert_dict(_bob.voice.received).is_empty()
	assert_bool(_bob.voice.is_speaking(_ada_id)).is_false()


func test_bad_and_flooding_packets_are_dropped() -> void:
	await _begin(TestPorts.at(32503))
	var log := TestErrorLog.start()

	_ada.voice._to_server.rpc_id(1, 0, PackedByteArray())
	_ada.voice._to_server.rpc_id(1, 1, _packet(VoiceRules.MAX_PACKET_BYTES + 1))
	await _seconds(0.3)
	assert_dict(_bob.voice.received).is_empty()

	for i: int in 300:
		_ada.voice.send_packet(_packet())
	await _seconds(0.5)
	assert_int(_heard(_bob, _ada_id)).is_between(1, VoiceChat.RELAY_BURST)
	log.stop()
	assert_array(log.errors()).is_empty()


## Bob's VoiceChat records every _from_server call, so the test shows Ada's call arrives and is
## refused by the sender check rather than lost on the way.
func test_client_cannot_speak_as_someone_else() -> void:
	await _begin(TestPorts.at(32504))
	var voice: Node = _bob.voice
	voice.set_script(RECORDING_VOICE_CHAT)
	voice.head_of = _bob._head_of
	voice.start(false)

	_ada.voice._from_server.rpc_id(_bob_id, 1, 0, _packet())
	await _poll(func() -> bool: return voice.from_server_senders.has(_ada_id))
	assert_array(voice.from_server_senders).contains([_ada_id])
	assert_dict(voice.received).is_empty()

	await _send(_ada, 1)
	await _poll(func() -> bool: return _heard(_bob, _ada_id) >= 1)
	assert_array(voice.from_server_senders).contains([1])
	assert_int(_heard(_bob, _ada_id)).is_equal(1)


func test_speaker_leaving_mid_stream() -> void:
	await _begin(TestPorts.at(32505))
	var log := TestErrorLog.start()
	for i: int in 5:
		_ada.voice.send_packet(_packet())
	_forget_rig_of(_ada)
	_ada.leave()
	await _seconds(0.5)
	log.stop()
	assert_array(log.errors()).is_empty()
	assert_int(_heard(_bob, _ada_id)).is_less_equal(5)


func test_capture_without_a_microphone() -> void:
	var capture: VoiceCapture = auto_free(VoiceCapture.new())
	capture.input_available = func() -> bool: return false
	add_child(capture)
	var log := TestErrorLog.start()
	assert_bool(capture.start()).is_false()
	assert_int(log.warnings().size()).is_equal(1)
	assert_array(capture.take_packets()).is_empty()
	assert_bool(capture.start()).is_false()
	log.stop()
	assert_int(log.warnings().size()).is_equal(1)
	assert_array(log.errors()).is_empty()


func test_capture_gates_silence() -> void:
	var capture: VoiceCapture = auto_free(VoiceCapture.new())
	capture.feed(_frames(1.0, 0.0))
	assert_array(capture.take_packets()).is_empty()

	capture.feed(_frames(1.0, 0.5))
	assert_int(capture.take_packets().size()).is_between(45, 50)

	capture.feed(_frames(1.0, 0.0))
	var after_speech: int = capture.take_packets().size()
	assert_int(after_speech).is_between(1, int((VoiceRules.HANGOVER + 0.05) / (VoiceRules.FRAMES_PER_PACKET / VoiceRules.MIX_RATE)))
	capture.feed(_frames(1.0, 0.0))
	assert_array(capture.take_packets()).is_empty()


## Android mixes, and so captures, at 44100 Hz whatever the project's mix rate says. A second of it
## reaches the encoder as a second at VoiceRules.MIX_RATE, 50 packets, not 45 sped up.
func test_capture_resamples_a_44100_input() -> void:
	var capture: VoiceCapture = auto_free(VoiceCapture.new())
	var input := PackedVector2Array()
	input.resize(44100)
	for i: int in input.size():
		var sample := 0.5 * sin(TAU * 440.0 * i / 44100.0)
		input[i] = Vector2(sample, sample)
	capture.feed(input, 44100.0)
	assert_int(capture.take_packets().size()).is_between(49, 50)


## Audio captured before the app was paused (a headset taken off) is not sent after it resumes.
func test_capture_drops_what_it_held_on_resume() -> void:
	var capture: VoiceCapture = auto_free(VoiceCapture.new())
	capture.feed(_frames(1.0, 0.5))
	capture.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	assert_array(capture.take_packets()).is_empty()
	capture.feed(_frames(1.0, 0.5))
	assert_int(capture.take_packets().size()).is_between(45, 50)


## Packets a speaker held from before the app was paused are not played after it resumes.
func test_speaker_drops_what_it_held_on_resume() -> void:
	# Opus is part of the template, so a run without it is a broken setup, not a case to skip.
	assert_bool(VoiceSpeaker.available()).override_failure_message("no VoiceSpeaker: the Opus addon did not load").is_true()
	if not VoiceSpeaker.available():
		return
	var speaker: VoiceSpeaker = auto_free(VoiceSpeaker.new())
	add_child(speaker)
	for i: int in 6:
		speaker.push(i, PackedByteArray([1]))
	var buffer: JitterBuffer = speaker._pump._buffer
	assert_int(buffer.held()).is_equal(6)
	speaker.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	assert_int(buffer.held()).is_equal(0)


func test_test_sessions_open_no_audio_devices() -> void:
	await _begin(TestPorts.at(32515))
	for session: Node in _sessions:
		assert_bool(session.voice_devices).is_false()
		assert_object(session.voice.get_node_or_null("Capture")).is_null()
		assert_bool(session.voice.playback).is_false()
