class_name DeviceReport
extends RefCounted

## What this device and session are running with, for reading off a headset's log. It only reads:
## voice and LAN nodes are reported as the session already has them, never created for the report.
## The refresh rates the headset offered and the one the game asked for, and when, are as XrStartup
## recorded them.

const PREFIX := "DEVICE_REPORT "


static func collect(session: GameSession) -> Dictionary:
	var openxr := XRServer.find_interface("OpenXR") as OpenXRInterface
	var xr := openxr != null and openxr.is_initialized()
	var refresh_rate := openxr.get_display_refresh_rate() if xr else DisplayServer.screen_get_refresh_rate()
	return {
		"platform": OS.get_name(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"xr": xr,
		"refresh_rate": maxf(refresh_rate, 0.0),
		"physics_rate": Engine.physics_ticks_per_second,
		"refresh_rates_offered": XrStartup.offered_rates.duplicate(),
		"refresh_rate_asked": XrStartup.asked_rate,
		"refresh_rate_asked_at": XrStartup.asked_at,
		"refresh_log": XrStartup.refresh_log.duplicate(true),
		"preferred_refresh_rate": XrStartup.preferred_rate(),
		"opus": ClassDB.class_exists(&"OpusEncoderNode") and ClassDB.class_exists(&"OpusDecoderNode"),
		"mic_permission": _mic_permission(session),
		"mic_input": _mic_input(session),
		"lan_listening": _lan_listening(session),
		"lan_advertising": _lan_advertising(session),
	}


## The report as one log line: PREFIX and the report in JSON.
static func line(session: GameSession) -> String:
	return PREFIX + JSON.stringify(collect(session))


static func _mic_permission(session: GameSession) -> String:
	if OS.get_name() != "Android":
		return GameSession.MIC_NOT_APPLICABLE
	if OS.get_granted_permissions().has("android.permission.RECORD_AUDIO"):
		return GameSession.MIC_GRANTED
	return session.mic_permission if session != null else GameSession.MIC_NOT_ASKED


static func _mic_input(session: GameSession) -> bool:
	if session == null or session.voice == null:
		return false
	var capture := session.voice.capture()
	return capture != null and capture.is_running()


static func _lan_listening(session: GameSession) -> bool:
	var level := session.get_level() if session != null else null
	if level == null:
		return false
	for browser: Node in level.find_children("*", "LanBrowser", true, false):
		if (browser as LanBrowser).is_listening():
			return true
	return false


static func _lan_advertising(session: GameSession) -> bool:
	var advert := session.get_node_or_null(^"LanAdvert") as LanAdvert if session != null else null
	return advert != null and advert.advertiser() != null
