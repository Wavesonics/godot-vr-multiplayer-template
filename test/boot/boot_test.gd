extends SessionHarness

const BOOT := preload("res://boot/boot.gd")


## The --player value becomes the launch name, which the session's chosen name prefers to the saved
## one; without it the saved name is used.
func test_launch_name_comes_from_the_player_argument() -> void:
	var session: GameSession = _new_session()
	session.settings.player_name = "Ada"
	BOOT.apply_args(session, LaunchArgs.parse(PackedStringArray(["--join=10.0.0.5", "--player=Hal"])))
	assert_str(session.local_player_name).is_equal("Hal")
	assert_str(session.chosen_name()).is_equal("Hal")

	BOOT.apply_args(session, LaunchArgs.parse(PackedStringArray(["--join=10.0.0.5"])))
	assert_str(session.local_player_name).is_empty()
	assert_str(session.chosen_name()).is_equal("Ada")

	session.settings.player_name = ""
	assert_str(session.chosen_name()).is_empty()


func test_session_values_follow_the_arguments() -> void:
	var session: GameSession = _new_session()
	BOOT.apply_args(session, LaunchArgs.parse(PackedStringArray(["--server", "--level=arena", "--name=Friday", "--public", "--nolan"])))
	assert_str(String(session.start_level)).is_equal("arena")
	assert_str(session.server_name).is_equal("Friday")
	assert_bool(session.list_publicly).is_true()
	assert_bool(session.advertise_lan).is_false()


func test_no_dev_driver_when_dev_flags_are_not_allowed() -> void:
	for args: Array in [["--smoke=2", "--host"], ["--smoke-action=bot", "--join=127.0.0.1"]]:
		assert_object(BOOT.dev_driver(LaunchArgs.parse(PackedStringArray(args), false, false))).is_null()


func test_no_dev_driver_without_a_dev_flag() -> void:
	assert_object(BOOT.dev_driver(LaunchArgs.parse(PackedStringArray(["--host"]), false, true))).is_null()


## Between the request and its answer the permission reads as pending, not as never asked.
func test_microphone_request_waits_as_pending() -> void:
	var session: GameSession = _new_session()
	assert_bool(BOOT.ask_for_microphone(session, func() -> bool: return false)).is_false()
	assert_str(session.mic_permission).is_equal(GameSession.MIC_PENDING)
	assert_str(GameSession.MIC_PENDING).is_equal("pending")


func test_microphone_granted_at_once_is_granted() -> void:
	var session: GameSession = _new_session()
	assert_bool(BOOT.ask_for_microphone(session, func() -> bool: return true)).is_true()
	assert_str(session.mic_permission).is_equal(GameSession.MIC_GRANTED)


func test_microphone_answer_after_the_prompt() -> void:
	for granted: bool in [true, false]:
		var session: GameSession = _new_session()
		BOOT.ask_for_microphone(session, func() -> bool: return false)
		assert_bool(BOOT.record_microphone_answer(session, "android.permission.CAMERA", true)).is_false()
		assert_str(session.mic_permission).is_equal(GameSession.MIC_PENDING)
		assert_bool(BOOT.record_microphone_answer(session, "android.permission.RECORD_AUDIO", granted)).is_true()
		var expected := GameSession.MIC_GRANTED if granted else GameSession.MIC_DENIED
		assert_str(session.mic_permission).is_equal(expected)


## An interrupted prompt leaves the permission pending with no answer to come; a resume reads it again.
func test_a_resume_finds_a_pending_microphone_granted() -> void:
	var session: GameSession = _new_session()
	BOOT.ask_for_microphone(session, func() -> bool: return false)
	var asks: Array[int] = [0]
	var request := func() -> bool:
		asks[0] += 1
		return false
	var granted := PackedStringArray(["android.permission.RECORD_AUDIO"])
	assert_bool(BOOT.recheck_microphone(session, granted, request, false)).is_false()
	assert_str(session.mic_permission).is_equal(GameSession.MIC_GRANTED)
	assert_int(asks[0]).is_equal(0)


func test_a_resume_asks_a_pending_microphone_again_once() -> void:
	var session: GameSession = _new_session()
	BOOT.ask_for_microphone(session, func() -> bool: return false)
	var asks: Array[int] = [0]
	var request := func() -> bool:
		asks[0] += 1
		return false
	var asked := BOOT.recheck_microphone(session, PackedStringArray(), request, false)
	assert_bool(asked).is_true()
	assert_str(session.mic_permission).is_equal(GameSession.MIC_PENDING)
	assert_bool(BOOT.recheck_microphone(session, PackedStringArray(), request, asked)).is_true()
	assert_int(asks[0]).is_equal(1)
	assert_bool(BOOT.record_microphone_answer(session, "android.permission.RECORD_AUDIO", false)).is_true()
	assert_str(session.mic_permission).is_equal(GameSession.MIC_DENIED)


func test_a_resume_leaves_an_answered_microphone_alone() -> void:
	for state: String in [GameSession.MIC_GRANTED, GameSession.MIC_DENIED, GameSession.MIC_NOT_APPLICABLE]:
		var session: GameSession = _new_session()
		session.mic_permission = state
		var asks: Array[int] = [0]
		var request := func() -> bool:
			asks[0] += 1
			return true
		BOOT.recheck_microphone(session, PackedStringArray(["android.permission.RECORD_AUDIO"]), request, false)
		assert_str(session.mic_permission).is_equal(state)
		assert_int(asks[0]).is_equal(0)


## A capture waiting for the permission follows the session's answer, which boot may learn without
## a result signal. Only the refusal is driven here: a grant would open the microphone.
func test_a_waiting_capture_follows_a_refusal_on_the_session() -> void:
	var session: GameSession = _new_session()
	session.mic_permission = GameSession.MIC_PENDING
	var capture := VoiceCapture.new()
	session.add_child(capture)
	capture._waiting_for_permission = true
	capture._waiting_session = session
	session.mic_permission_changed.connect(capture._on_session_permission_changed)
	var log := TestErrorLog.start()
	session.mic_permission = GameSession.MIC_DENIED
	log.stop()
	assert_bool(capture.start()).is_false()
	assert_int(log.warnings().size()).is_equal(1)
	assert_bool(session.mic_permission_changed.is_connected(capture._on_session_permission_changed)).is_false()
	capture.free()


## The device report is logged early and again once a late refresh rate change has had time to land.
func test_the_device_report_is_logged_at_5_and_20_seconds() -> void:
	assert_array(BOOT.DEVICE_REPORT_DELAYS).is_equal([5.0, 20.0])
