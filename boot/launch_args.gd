class_name LaunchArgs
extends RefCounted

enum Mode { MENU, HOST, JOIN, SERVER }

var mode: Mode = Mode.MENU
var address: String = ""
## 0 means use the config default.
var port: int = 0
var server_name: String = ""
var player_name: String = ""
var is_public: bool = false
var lan: bool = true
var level: StringName = &""
var smoke_seconds: float = 0.0
var smoke_action: String = ""
## 0 means use the config default.
var max_players: int = 0
## Dev flag for headless runs: the level to fall back to when the session ends. Windowed runs
## always fall back to the menu.
var menu_level: StringName = &""
## Print FrameReport lines on any platform and in any build (see wants_frame_report()).
var frame_report: bool = false


## A build with the `dedicated_server` feature tag passes `dedicated_build` and is always a server.
## Without `dev_allowed` (see dev_allowed()), --smoke, --smoke-action and --menu-level are ignored.
static func parse(args: PackedStringArray, dedicated_build: bool = false, dev_allowed: bool = false) -> LaunchArgs:
	var result := LaunchArgs.new()
	for arg: String in args:
		var key := arg
		var value := ""
		var eq := arg.find("=")
		if eq >= 0:
			key = arg.substr(0, eq)
			value = arg.substr(eq + 1)
		match key:
			"--server":
				result.mode = Mode.SERVER
			"--host":
				result.mode = Mode.HOST
			"--join":
				var address := Address.parse(value)
				if address != null:
					result.mode = Mode.JOIN
					result.address = address.host
					if address.port > 0:
						result.port = address.port
			"--port":
				var p := _parse_port(value)
				if p > 0:
					result.port = p
			"--name":
				result.server_name = value
			"--player":
				result.player_name = value
			"--public":
				result.is_public = true
			"--nolan":
				result.lan = false
			"--level":
				result.level = StringName(value)
			"--smoke":
				if dev_allowed and value.is_valid_float():
					result.smoke_seconds = value.to_float()
			"--smoke-action":
				if dev_allowed:
					result.smoke_action = value
			"--menu-level":
				if dev_allowed:
					result.menu_level = StringName(value)
			"--frame-report":
				result.frame_report = true
			"--max-players":
				if value.is_valid_int() and value.to_int() > 0:
					result.max_players = value.to_int()
	if dedicated_build:
		result.mode = Mode.SERVER
	return result


## Dev flags work in the editor and in debug builds, never in a release export.
static func dev_allowed() -> bool:
	return OS.has_feature("editor") or OS.is_debug_build()


## Android debug builds always report frames, for a headset under test; elsewhere only with the flag,
## so editor runs and desktop logs stay quiet.
static func wants_frame_report(flag: bool, platform: String, debug: bool) -> bool:
	return flag or (platform == "Android" and debug)


## A dedicated server has no player of its own, so it never starts XR, windowed or not.
static func wants_xr(run_mode: Mode, headless: bool) -> bool:
	return not headless and run_mode != Mode.SERVER


static func _parse_port(value: String) -> int:
	if not value.is_valid_int():
		return 0
	var p := value.to_int()
	if p < 1 or p > 65535:
		return 0
	return p
