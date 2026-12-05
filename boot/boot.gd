extends Node

## Loaded by path, so nothing depends on the simulator addon unless it is used.
const XR_SIMULATOR_PATH := "res://addons/xr-simulator/XRSimulator.tscn"
const MENU_LEVEL := &"menu"
## The smoke test driver, a dev tool the public template leaves out. Named by uid so this script
## does not depend on it, and so a copy without it still runs.
const DEV_DRIVER_UID := "uid://du3x6shb4lnmv"
## Seconds after start the debug build logs DeviceReport.line(), and logs it again, to catch a late
## change such as the headset's refresh rate.
const DEVICE_REPORT_DELAYS: Array[float] = [5.0, 20.0]

## Whether a resume has asked for the microphone a second time.
var _asked_again: bool = false


func _ready() -> void:
	var args := LaunchArgs.parse(OS.get_cmdline_user_args(), OS.has_feature("dedicated_server"), LaunchArgs.dev_allowed())
	var headless := DisplayServer.get_name() == "headless"
	# Never on a headless run, so tests and servers leave the player's file alone.
	if not headless:
		Session.settings = UserSettings.load_from(UserSettings.PATH)
	if args.max_players > 0:
		var config := Session.config.duplicate() as GameConfig
		config.max_players = args.max_players
		Session.config = config
	var driver := dev_driver(args)
	if driver != null:
		add_child(driver)
	if LaunchArgs.wants_xr(args.mode, headless):
		_start_xr()
	if OS.get_name() == "Android":
		_ask_for_microphone()
	if OS.is_debug_build():
		for delay: float in DEVICE_REPORT_DELAYS:
			get_tree().create_timer(delay).timeout.connect(func() -> void: print(DeviceReport.line(Session)))
	if LaunchArgs.wants_frame_report(args.frame_report, OS.get_name(), OS.is_debug_build()):
		var frames := FrameReport.new()
		frames.session = Session
		add_child(frames)
		Player.fall_report = true
	var port := args.port if args.port > 0 else Session.config.default_port
	apply_args(Session, args)
	# A windowed player always has the menu room to come back to; a dedicated server has no player.
	if args.mode != LaunchArgs.Mode.SERVER:
		Session.menu_level = args.menu_level if headless else MENU_LEVEL
	match args.mode:
		LaunchArgs.Mode.SERVER:
			_host(port, true, headless)
		LaunchArgs.Mode.HOST:
			if headless:
				_host(port, false, headless)
			elif Session.switch_to_host(port) != OK:
				printerr("Could not host on port %d." % port)
		LaunchArgs.Mode.JOIN:
			var err: Error
			if headless:
				err = Session.join(args.address, port, Session.chosen_name())
			else:
				# The player waits in the menu room while connecting.
				if Session.start_offline(MENU_LEVEL) != OK:
					push_error("Could not start the menu room.")
				err = Session.switch_to_join(args.address, port, Session.chosen_name())
			if err != OK:
				printerr("Could not join %s:%d: %s" % [args.address, port, error_string(err)])
		LaunchArgs.Mode.MENU:
			if headless:
				push_warning("Nothing starts headless without --server, --host or --join=<address> after a -- "
						+ "separator, for example: godot --headless --path . -- --server.")
			elif Session.start_offline(MENU_LEVEL) != OK:
				push_error("Could not start the menu room.")


## The session values the launch arguments set; --player becomes the launch name chosen_name() prefers.
static func apply_args(session: GameSession, args: LaunchArgs) -> void:
	session.start_level = args.level
	session.local_player_name = args.player_name
	session.server_name = args.server_name
	session.advertise_lan = args.lan
	session.list_publicly = args.is_public


## The smoke driver the dev flags ask for, or null. Without --smoke only the "bot" action starts it.
static func dev_driver(args: LaunchArgs) -> Node:
	if args.smoke_seconds <= 0.0 and args.smoke_action != "bot":
		return null
	if not ResourceLoader.exists(DEV_DRIVER_UID):
		push_warning("The smoke flags need the smoke test driver, which this copy of the project does not have.")
		return null
	var driver := (load(DEV_DRIVER_UID) as GDScript).new() as Node
	driver.set("seconds", args.smoke_seconds)
	driver.set("action", args.smoke_action)
	return driver


func _host(port: int, dedicated: bool, headless: bool) -> void:
	var err: Error = Session.host(port, dedicated)
	if err == OK:
		return
	printerr("Could not host on port %d: %s" % [port, error_string(err)])
	if headless:
		get_tree().quit(1)


## Once at start, so the answer is in before the first session opens the microphone. VoiceCapture
## waits for it rather than asking again.
func _ask_for_microphone() -> void:
	if not ask_for_microphone(Session, func() -> bool: return OS.request_permission("RECORD_AUDIO")):
		get_tree().on_request_permissions_result.connect(_on_permission_result)


func _on_permission_result(permission: String, granted: bool) -> void:
	if record_microphone_answer(Session, permission, granted):
		get_tree().on_request_permissions_result.disconnect(_on_permission_result)


## Calls `request`, which returns true when the permission is already granted. False when the answer
## is still to come; the permission is MIC_PENDING until record_microphone_answer() has it.
static func ask_for_microphone(session: GameSession, request: Callable) -> bool:
	session.mic_permission = GameSession.MIC_PENDING
	if request.call():
		session.mic_permission = GameSession.MIC_GRANTED
		return true
	return false


## False when `permission` is not the microphone's.
static func record_microphone_answer(session: GameSession, permission: String, granted: bool) -> bool:
	if not permission.ends_with("RECORD_AUDIO"):
		return false
	session.mic_permission = GameSession.MIC_GRANTED if granted else GameSession.MIC_DENIED
	return true


## Android reports an interrupted permission prompt with empty arrays and Godot emits nothing, which
## would leave the permission pending for good: a resume reads it again.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED and OS.get_name() == "Android":
		_asked_again = recheck_microphone(Session, OS.get_granted_permissions(),
				func() -> bool: return OS.request_permission("RECORD_AUDIO"), _asked_again)


## Only while the permission is MIC_PENDING: granted when `granted_permissions` has it; otherwise,
## unless `asked_again`, asks once more through `request` (true when already granted). Returns
## whether it has asked again.
static func recheck_microphone(session: GameSession, granted_permissions: PackedStringArray,
		request: Callable, asked_again: bool) -> bool:
	if session.mic_permission != GameSession.MIC_PENDING:
		return asked_again
	if granted_permissions.has("android.permission.RECORD_AUDIO"):
		session.mic_permission = GameSession.MIC_GRANTED
		return asked_again
	if asked_again:
		return true
	if request.call():
		session.mic_permission = GameSession.MIC_GRANTED
	return true


## The simulator finds XR nodes as they enter the tree, so it must be running before any body spawns.
func _start_xr() -> void:
	if XrStartup.start(get_viewport(), Session.config):
		return
	# The simulator itself does nothing without the editor feature.
	if OS.has_feature("editor") and ResourceLoader.exists(XR_SIMULATOR_PATH):
		push_warning("No headset runtime found. Using the desktop XR simulator (keyboard and mouse).")
		Session.xr_notice = "No headset found, so the desktop simulator is in use."
		add_child((load(XR_SIMULATOR_PATH) as PackedScene).instantiate())
	else:
		push_warning("No headset runtime found. Running without XR.")
		Session.xr_notice = "No headset found. Running on the desktop without VR."
