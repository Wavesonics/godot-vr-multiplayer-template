class_name XrStartup
extends RefCounted

## Starts OpenXR and keeps the physics rate at the headset's display refresh rate, so hands and held
## items move once per displayed frame. A run that never starts OpenXR (a dedicated server, a desktop
## without a headset) keeps the project's 60 Hz.

const DEFAULT_PHYSICS_RATE := 60
const MAX_PHYSICS_RATE := 120
## Requests a session may make in answer to the headset changing away from the pick: the runtime may
## refuse a rate (battery saver, say), and the game must not fight it.
const MAX_CHANGE_REQUESTS := 3
## Entries refresh_log keeps; the oldest go first.
const MAX_LOG := 12

## The refresh rate asked of the headset.
static var _preferred_rate: float = 0.0
## For the device report: the refresh rates the headset last offered, as read; the rate the game last
## asked for, or 0.0 if it never asked; and the moment it asked, "begun", "visible", "focused" or
## "changed".
static var offered_rates: Array = []
static var asked_rate: float = 0.0
static var asked_at: String = ""
## For the device report: one entry per call of ask_for_rate() or on_rate_changed(), with its moment,
## "before" (for "changed" the new rate the headset reported, else the rate read before the request),
## how many rates were offered, the preferred rate, the pick and whether a request was made ("asked").
static var refresh_log: Array[Dictionary] = []
## Requests made this session by on_rate_changed().
static var _change_requests: int = 0


## Returns false when no OpenXR runtime or headset could be started. `config` gives the preferred
## refresh rate; the default config when null.
static func start(viewport: Viewport, config: GameConfig = null) -> bool:
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr == null:
		return false
	if not xr.is_initialized() and not xr.initialize():
		return false
	# The headset paces frames; vsync on the desktop window would cap it at the monitor rate.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	viewport.use_xr = true
	_preferred_rate = (config if config != null else GameConfig.load_default()).preferred_refresh_rate
	if not xr.session_begun.is_connected(_on_session_begun):
		xr.session_begun.connect(_on_session_begun)
	if not xr.session_visible.is_connected(_on_session_visible):
		xr.session_visible.connect(_on_session_visible)
	if not xr.session_focussed.is_connected(_on_session_focused):
		xr.session_focussed.connect(_on_session_focused)
	if not xr.refresh_rate_changed.is_connected(_on_refresh_rate_changed):
		xr.refresh_rate_changed.connect(_on_refresh_rate_changed)
	var state := xr.get_session_state()
	if state >= OpenXRInterface.SESSION_STATE_READY and state <= OpenXRInterface.SESSION_STATE_FOCUSED:
		_on_session_begun()
	return true


## The preferred rate when offered; else the highest offered rate below it; else the lowest offered;
## 0.0 when nothing usable is offered. Entries that are not positive finite numbers are ignored.
static func pick_refresh_rate(available: Array, preferred: float) -> float:
	var below := 0.0
	var lowest := INF
	for entry: Variant in available:
		if not (entry is float or entry is int):
			continue
		var rate := float(entry)
		if not is_finite(rate) or rate <= 0.0:
			continue
		if is_equal_approx(rate, preferred):
			return rate
		if rate < preferred:
			below = maxf(below, rate)
		lowest = minf(lowest, rate)
	if below > 0.0:
		return below
	return lowest if is_finite(lowest) else 0.0


## Physics ticks per second for a display refresh rate: the rate rounded, within 60 to 120.
static func physics_rate_for(refresh_rate: float) -> int:
	if not is_finite(refresh_rate) or refresh_rate <= 0.0:
		return DEFAULT_PHYSICS_RATE
	return clampi(roundi(refresh_rate), DEFAULT_PHYSICS_RATE, MAX_PHYSICS_RATE)


## Runs physics at the rate the headset reports.
static func use_refresh_rate(refresh_rate: float) -> void:
	Engine.physics_ticks_per_second = physics_rate_for(refresh_rate)


## The refresh rate the game asks a headset for, as start() read it from the config.
static func preferred_rate() -> float:
	return _preferred_rate


## Reads the rates `xr` offers and asks it for pick_refresh_rate() of `preferred`, once, even when its
## rate already reads as the pick: early in a session it can read so before the app has asked, and an
## app that never asks runs at the headset's default. Then runs physics at its current rate. `xr` is
## an OpenXRInterface, or anything with its get_available_display_refresh_rates() and
## display_refresh_rate. "begun" starts a new session's count of change requests.
static func ask_for_rate(xr: Object, preferred: float, moment: String) -> void:
	if moment == "begun":
		_change_requests = 0
	var offered: Array = xr.get_available_display_refresh_rates()
	offered_rates = offered.duplicate()
	var before: float = xr.get("display_refresh_rate")
	var rate := pick_refresh_rate(offered, preferred)
	_request(xr, rate, rate > 0.0, moment, before, offered.size(), preferred)
	use_refresh_rate(xr.get("display_refresh_rate"))


## On the headset reporting `reported` as its new rate: runs physics at it, then asks once more for
## the pick if it differs, at most MAX_CHANGE_REQUESTS times a session.
static func on_rate_changed(xr: Object, preferred: float, reported: float) -> void:
	use_refresh_rate(reported)
	var offered: Array = xr.get_available_display_refresh_rates()
	offered_rates = offered.duplicate()
	var rate := pick_refresh_rate(offered, preferred)
	var ask := rate > 0.0 and not is_equal_approx(rate, reported) and _change_requests < MAX_CHANGE_REQUESTS
	if ask:
		_change_requests += 1
	_request(xr, rate, ask, "changed", reported, offered.size(), preferred)


static func _request(xr: Object, rate: float, ask: bool, moment: String, before: float, offered: int,
		preferred: float) -> void:
	if ask:
		xr.set("display_refresh_rate", rate)
		asked_rate = rate
		asked_at = moment
	refresh_log.append({"moment": moment, "before": before, "offered": offered, "preferred": preferred,
			"pick": rate, "asked": ask})
	while refresh_log.size() > MAX_LOG:
		refresh_log.pop_front()


## Refresh rates can only be read and asked for once the session has begun. A Quest 3 has run whole
## sessions at 72 Hz with 90 offered, so the request is repeated as the session becomes visible and
## as it gains focus, and after a change away from the pick. A rate asked for may take effect later;
## refresh_rate_changed then reports it.
static func _on_session_begun() -> void:
	_ask_openxr("begun")


static func _on_session_visible() -> void:
	_ask_openxr("visible")


static func _on_session_focused() -> void:
	_ask_openxr("focused")


static func _on_refresh_rate_changed(refresh_rate: float) -> void:
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr != null:
		on_rate_changed(xr, _preferred_rate, refresh_rate)
	else:
		use_refresh_rate(refresh_rate)


static func _ask_openxr(moment: String) -> void:
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr != null:
		ask_for_rate(xr, _preferred_rate, moment)
