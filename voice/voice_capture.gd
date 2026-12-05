class_name VoiceCapture
extends Node

## The local microphone, encoded into 20 ms Opus packets while it hears something.
##
## Every failure (no input, permission denied, no Opus on this platform) ends in one warning and an
## idle capture, so voice never blocks play.

const BUS_NAME := &"VoiceCapture"
## Seconds of audio the capture effect holds between two take_packets() calls.
const CAPTURE_BUFFER := 0.5

var bitrate: int = 24000
## func() -> bool: whether audio input can be opened. Replaceable for tests.
var input_available: Callable = VoiceCapture.has_audio_input

## OpusEncoderNode, found through ClassDB so a platform without the extension still runs.
var _encoder: Node = null
var _capture: AudioEffectCapture = null
var _microphone: AudioStreamPlayer = null
var _running: bool = false
var _waiting_for_permission: bool = false
## The session whose mic_permission is watched while waiting.
var _waiting_session: GameSession = null
var _failed: bool = false
var _pending := PackedVector2Array()
## Seconds of audio since the mic last heard something; starts closed.
var _quiet_for: float = INF
## The mixer's rate, which the capture effect delivers at. Android's audio driver mixes at 44100 Hz
## whatever audio/driver/mix_rate says, and the encoder takes VoiceRules.MIX_RATE only.
var _capture_rate: float = VoiceRules.MIX_RATE
## Brings frames fed at _resampled_from up to VoiceRules.MIX_RATE; null while none needed it.
var _resampler: VoiceResampler = null
var _resampled_from: float = 0.0


## True while capturing, or on Android while the permission request is open. After a failure it
## returns false without warning again.
func start() -> bool:
	if _running or _waiting_for_permission:
		return true
	if _failed:
		return false
	if not is_inside_tree():
		_fail("Voice chat is off: the capture was started outside the scene tree.")
		return false
	if not _ensure_encoder():
		_fail("Voice chat is off: the Opus extension is not available on this platform.")
		return false
	if not input_available.call():
		_fail("Voice chat is off: no audio input is available.")
		return false
	if OS.get_name() == "Android" and not OS.get_granted_permissions().has("android.permission.RECORD_AUDIO"):
		# Boot asks once at start; this waits for that answer instead of asking again.
		var session := GameSession.of(self)
		if session != null and session.mic_permission == GameSession.MIC_DENIED:
			_fail("Voice chat is off: microphone permission was denied.")
			return false
		_waiting_for_permission = true
		get_tree().on_request_permissions_result.connect(_on_permission_result)
		# Boot may learn the answer without a result signal (see boot.gd recheck_microphone).
		if session != null:
			_waiting_session = session
			session.mic_permission_changed.connect(_on_session_permission_changed)
		if session == null or session.mic_permission != GameSession.MIC_PENDING:
			OS.request_permission("RECORD_AUDIO")
		return true
	_open_microphone()
	return true


func stop() -> void:
	_running = false
	_end_wait()
	if _microphone != null:
		_microphone.queue_free()
		_microphone = null
	_capture = null
	_pending.clear()
	_quiet_for = INF
	_resampler = null


func is_running() -> bool:
	return _running


## After the app was paused (on a headset, taken off) the audio held is from before the gap, and the
## encoder restarts with the next thing it hears.
func _notification(what: int) -> void:
	if what != NOTIFICATION_APPLICATION_RESUMED:
		return
	_pending.clear()
	if _capture != null:
		_capture.clear_buffer()
	_quiet_for = INF
	_resampler = null


## Pushes frames as if the microphone captured them at `rate` frames a second.
func feed(frames: PackedVector2Array, rate: float = VoiceRules.MIX_RATE) -> void:
	if rate == VoiceRules.MIX_RATE:
		_pending.append_array(frames)
		return
	if _resampler == null or _resampled_from != rate:
		_resampler = VoiceResampler.new(rate, VoiceRules.MIX_RATE)
		_resampled_from = rate
	_pending.append_array(_resampler.push(frames))


## The packets finished since the last call. Audio is skipped once the mic has been quiet for longer
## than VoiceRules.HANGOVER, and the encoder restarts when it hears something again.
func take_packets() -> Array[PackedByteArray]:
	var packets: Array[PackedByteArray] = []
	if _capture != null:
		feed(_capture.get_buffer(_capture.get_frames_available()), _capture_rate)
	if not _ensure_encoder():
		_pending.clear()
		return packets
	var used := 0
	while _pending.size() - used >= VoiceRules.FRAMES_PER_PACKET:
		var window := _pending.slice(used, used + VoiceRules.FRAMES_PER_PACKET)
		used += VoiceRules.FRAMES_PER_PACKET
		var was_closed := _quiet_for > VoiceRules.HANGOVER
		if VoiceRules.peak(window) >= VoiceRules.SILENCE_PEAK:
			_quiet_for = 0.0
		else:
			_quiet_for += VoiceRules.FRAMES_PER_PACKET / VoiceRules.MIX_RATE
		if _quiet_for > VoiceRules.HANGOVER:
			continue
		if was_closed:
			_encoder.call(&"reset_stream")
		_encoder.call(&"push_audio", window)
		while _encoder.call(&"has_packet"):
			packets.append(_encoder.call(&"pop_packet"))
	_pending = _pending.slice(used)
	return packets


func _ensure_encoder() -> bool:
	if _encoder != null:
		return true
	if not ClassDB.class_exists(&"OpusEncoderNode"):
		return false
	_encoder = ClassDB.instantiate(&"OpusEncoderNode")
	_encoder.set(&"channels", 1)
	_encoder.set(&"application", VoiceRules.OPUS_APPLICATION_VOIP)
	_encoder.set(&"bit_rate", bitrate)
	add_child(_encoder)
	return true


static func has_audio_input() -> bool:
	return (ProjectSettings.get_setting("audio/driver/enable_input", false)
			and AudioServer.get_driver_name() != "Dummy"
			and not AudioServer.get_input_device_list().is_empty())


func _open_microphone() -> void:
	var bus := AudioServer.get_bus_index(BUS_NAME)
	if bus == -1:
		bus = AudioServer.bus_count
		AudioServer.add_bus(bus)
		AudioServer.set_bus_name(bus, BUS_NAME)
		var effect := AudioEffectCapture.new()
		effect.buffer_length = CAPTURE_BUFFER
		AudioServer.add_bus_effect(bus, effect)
	# Muted so nobody hears themselves; the capture effect still sees the audio.
	AudioServer.set_bus_mute(bus, true)
	for i: int in AudioServer.get_bus_effect_count(bus):
		if AudioServer.get_bus_effect(bus, i) is AudioEffectCapture:
			_capture = AudioServer.get_bus_effect(bus, i)
	if _capture == null:
		_fail("Voice chat is off: the %s bus has no capture effect." % BUS_NAME)
		return
	_capture_rate = AudioServer.get_mix_rate()
	_microphone = AudioStreamPlayer.new()
	_microphone.stream = AudioStreamMicrophone.new()
	_microphone.bus = BUS_NAME
	add_child(_microphone)
	_microphone.play()
	_capture.clear_buffer()
	_running = true


func _on_permission_result(permission: String, granted: bool) -> void:
	if not permission.ends_with("RECORD_AUDIO") or not _waiting_for_permission:
		return
	_answered(granted)


func _on_session_permission_changed() -> void:
	if not _waiting_for_permission or _waiting_session == null:
		return
	if _waiting_session.mic_permission == GameSession.MIC_GRANTED:
		_answered(true)
	elif _waiting_session.mic_permission == GameSession.MIC_DENIED:
		_answered(false)


func _answered(granted: bool) -> void:
	_end_wait()
	if granted:
		_open_microphone()
	else:
		_fail("Voice chat is off: microphone permission was denied.")


func _end_wait() -> void:
	_waiting_for_permission = false
	if is_inside_tree() and get_tree().on_request_permissions_result.is_connected(_on_permission_result):
		get_tree().on_request_permissions_result.disconnect(_on_permission_result)
	if is_instance_valid(_waiting_session) and _waiting_session.mic_permission_changed.is_connected(_on_session_permission_changed):
		_waiting_session.mic_permission_changed.disconnect(_on_session_permission_changed)
	_waiting_session = null


func _fail(message: String) -> void:
	push_warning(message)
	_failed = true
	stop()
