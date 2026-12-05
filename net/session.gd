class_name GameSession
extends Node

signal session_started
signal session_ended(reason: String)
signal player_joined(info: PlayerInfo)
signal player_left(peer_id: int)
signal level_changed(level_id: StringName)
## When a switch_to_join() starts or stops waiting for the server to admit the player.
signal connecting_changed(connecting: bool)
## When mic_permission changes.
signal mic_permission_changed

const PLAYER_INFO_SCENE := preload("res://net/player_info.tscn")
const REASON_HOST_ENDED := "The host ended the session."
const REASON_CONNECT_FAILED := "Could not connect."
const REASON_PAUSED_TOO_LONG := "The game was paused too long, and the server let you go."
## Seconds a connecting peer has to finish the handshake before it is dropped.
const AUTH_TIMEOUT := 5.0
## Extra ENet slots above max_players, so a peer over the limit still connects and hears why it was refused.
const REFUSAL_SLOTS := 4
## Item requests each peer may make per second, and in one burst.
const REQUEST_RATE := 20.0
const REQUEST_BURST := 20
## The server's peer id.
const SERVER := 1
## Values of mic_permission.
const MIC_GRANTED := "granted"
const MIC_DENIED := "denied"
const MIC_NOT_ASKED := "not_asked"
const MIC_PENDING := "pending"
const MIC_NOT_APPLICABLE := "n/a"

var config: GameConfig = GameConfig.load_default()
var player_hosted: bool = false
## The name given at launch (--player), blank when none was: see chosen_name().
var local_player_name: String = ""
var level_registry: LevelRegistry = LevelRegistry.load_default()
## Level host() loads; blank or unknown means the registry default.
var start_level: StringName = &""
## Who holds which item. Only the server's is used; cleared on host, leave and level change.
var grabs: GrabArbiter = GrabArbiter.new()
## Whether voice opens the microphone and plays other players: on for a peer with a display. Test
## sessions turn it off so a test run never opens the microphone.
var voice_devices: bool = DisplayServer.get_name() != "headless"
## Server only: caps each peer's item requests.
var requests: RateLimiter = RateLimiter.new(REQUEST_RATE, REQUEST_BURST)
## When set, a session that ends for any reason other than a switch is followed, at the end of the
## frame, by an offline session in this level. Blank for headless runs.
var menu_level: StringName = &""
## Why the last online session ended, or a switch failed: blank after a deliberate leave.
var last_end_reason: String = ""
## Set by boot when OpenXR could not start, for the menu room to show.
var xr_notice: String = ""
## Android's answer to the microphone permission boot asks for at start: MIC_PENDING while the
## prompt is open. MIC_NOT_APPLICABLE on every other platform.
var mic_permission: String = MIC_NOT_APPLICABLE:
	set(value):
		if mic_permission != value:
			mic_permission = value
			mic_permission_changed.emit()
## In memory unless boot loads the saved ones; every session start mutes the microphone as it says.
var settings: UserSettings = UserSettings.new()
## Whether this session uses the LAN: it announces a game it hosts online, and the menu room's board
## listens for others. Test sessions turn it off so a test run never touches the network's port.
var advertise_lan: bool = true
## The UDP port of LAN announcements.
var lan_port: int = ServerAdvertiser.DEFAULT_PORT
## The name announced for a hosted game; blank means "<host player name>'s game", or the game's name
## on a dedicated server.
var server_name: String = ""
## The port the last online host() or switch_to_host() listens on.
var host_port: int = 0
## Whether a game this session hosts online is listed on the public server list (see PublicListing).
var list_publicly: bool = false

var _active: bool = false
## Bumped on every host, join and leave so timers from an earlier session do nothing.
var _generation: int = 0
var _join_order: Array[int] = []
## The generation a leave() during a physics frame was queued in; one is waiting while it
## equals _generation.
var _queued_leave_generation: int = -1
var _offline: bool = false
## The name the last join sends in its hello.
var _hello_name: String = ""
var _link: PeerLink = PeerLink.new(self)
## func() -> float: seconds the length of a pause is measured with. The wall clock, because
## Clock.now() stops while the device sleeps. Replaceable for tests.
var wall_clock: Callable = Time.get_unix_time_from_system
## wall_clock at the last NOTIFICATION_APPLICATION_PAUSED, 0 when not paused.
var _paused_at: float = 0.0
var _switch: SessionSwitch = SessionSwitch.new(self)
var _handshake: SessionHandshake = SessionHandshake.new(self)

@onready var lives: Lives = $Lives
@onready var voice: VoiceChat = $Voice
@onready var _roster: Node = $Roster
@onready var _roster_spawner: MultiplayerSpawner = $Roster/RosterSpawner
@onready var _levels: LevelLoader = $LevelRoot
@onready var _bodies: BodySpawner = $Bodies
@onready var _lan_advert: LanAdvert = $LanAdvert
@onready var _public_listing: PublicListing = $PublicListing


func _ready() -> void:
	_handshake.watch(multiplayer as SceneMultiplayer)
	_switch.watch_connection(multiplayer)
	_roster_spawner.spawned.connect(_on_roster_spawned)
	_roster_spawner.despawned.connect(_on_roster_despawned)
	_levels.attach(self)
	_levels.spawner().spawned.connect(_on_level_spawned)
	_levels.spawner().despawned.connect(_on_level_despawned)
	_bodies.attach(self)
	level_changed.connect(_on_level_changed_clear_grabs)
	player_left.connect(_on_player_left_drop_items)
	player_left.connect(_on_player_left_forget_requests)
	voice.head_of = _head_of
	session_started.connect(_on_session_started_start_voice)
	session_started.connect(_on_session_started_clear_reason)
	session_started.connect(_on_session_started_apply_mute)
	session_ended.connect(_on_session_ended_stop_voice)
	session_started.connect(_lan_advert.start)
	session_ended.connect(_lan_advert.stop.unbind(1))
	player_joined.connect(_lan_advert.refresh.unbind(1))
	player_left.connect(_lan_advert.refresh.unbind(1))
	session_started.connect(_public_listing.start)
	session_ended.connect(_public_listing.stop.unbind(1))
	player_joined.connect(_public_listing.refresh.unbind(1))
	player_left.connect(_public_listing.refresh.unbind(1))


## The nearest GameSession above `node`, or null outside one. Nodes find their session this way, not
## through the Session autoload, so in-process tests with several sessions work.
static func of(node: Node) -> GameSession:
	var at := node.get_parent() if node != null else null
	while at != null and not at is GameSession:
		at = at.get_parent()
	return at as GameSession


func host(port: int, dedicated: bool) -> Error:
	if _active:
		return ERR_ALREADY_IN_USE
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, config.max_players + REFUSAL_SLOTS)
	if err != OK:
		return err
	host_port = port
	return _host_with(peer, dedicated)


## A session of the local player alone, as host, on no network: no voice and no advertising. It
## loads `level_id` or fails.
func start_offline(level_id: StringName) -> Error:
	if _active:
		return ERR_ALREADY_IN_USE
	_offline = true
	var err := _start_server(OfflineMultiplayerPeer.new(), false, level_id, false)
	if err != OK:
		_offline = false
	return err


func is_offline() -> bool:
	return _offline


## The name the local player hosts and joins under: the launch name when one was given, which keeps
## two instances on one machine apart although they share the settings, else the saved one. Blank
## when neither is set; the handshake makes that "Player".
func chosen_name() -> String:
	if not local_player_name.strip_edges().is_empty():
		return local_player_name
	return settings.player_name


func _host_with(peer: ENetMultiplayerPeer, dedicated: bool) -> Error:
	return _start_server(peer, dedicated, start_level, true)


## Loads `level_id`, or with `fallback` the registry default when that fails.
func _start_server(peer: MultiplayerPeer, dedicated: bool, level_id: StringName, fallback: bool) -> Error:
	_generation += 1
	_active = true
	player_hosted = not dedicated
	multiplayer.multiplayer_peer = peer
	grabs.clear()
	if not _load_level(level_id):
		var loaded := false
		if fallback:
			if not level_id.is_empty():
				push_warning("Could not load level '%s', loading the default." % level_id)
			loaded = _load_level(level_registry.default_id())
			if not loaded:
				push_error("Could not load the default level.")
		if not loaded:
			_active = false
			player_hosted = false
			peer.close()
			multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
			return ERR_CANT_CREATE
	if player_hosted:
		_add_player(1, chosen_name())
	session_started.emit()
	return OK


func join(address: String, port: int, player_name: String) -> Error:
	if _active:
		return ERR_ALREADY_IN_USE
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	return _join_with(peer, player_name)


func _join_with(peer: ENetMultiplayerPeer, player_name: String) -> Error:
	PeerLink.set_connect_timeout(peer)
	_hello_name = player_name
	multiplayer.multiplayer_peer = peer
	_begin_client()
	return OK


func _begin_client() -> void:
	_generation += 1
	_active = true
	player_hosted = false


## Leaves nothing behind that a SceneMultiplayer or an open socket could hang on to.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_switch.release()
		_handshake.unwatch_all()
	elif what == NOTIFICATION_APPLICATION_PAUSED:
		_paused_at = wall_clock.call()
	elif what == NOTIFICATION_APPLICATION_RESUMED and _paused_at > 0.0:
		var paused_for: float = wall_clock.call() - _paused_at
		_paused_at = 0.0
		resumed_after(paused_for)


## A client paused (on a headset, taken off) for longer than the server waits for a silent peer has
## been dropped by it, but its own ENet would take as long again to notice. Past the longest wait it
## leaves at once; past the shortest it may or may not have been dropped, so it probes the link with
## short timeouts, and a disconnect while probing gives REASON_PAUSED_TOO_LONG.
func resumed_after(seconds: float) -> void:
	if not is_active() or is_offline() or is_server():
		return
	var paused_ms := seconds * 1000.0
	if paused_ms > _link.peer_timeout_max_ms:
		leave(REASON_PAUSED_TOO_LONG)
	elif paused_ms > _link.peer_timeout_min_ms:
		_link.probe(SERVER)


func _process(_delta: float) -> void:
	_switch.poll_lookup()
	if get_tree().multiplayer_poll:
		_switch.poll()


## Ends the current session at the end of the frame, without returning to the menu, and hosts on
## `port`, taken at once. When hosting fails the menu comes back with the reason (see SessionSwitch).
func switch_to_host(port: int) -> Error:
	return _switch.host(port)


## Connects while the current session goes on, and switches once the server admits the player. A
## join that fails or is refused only sets last_end_reason.
func switch_to_join(address: String, port: int, player_name: String) -> Error:
	return _switch.join(address, port, player_name)


func is_connecting() -> bool:
	return _switch.is_connecting()


## The address a pending join is connecting to, or "".
func connecting_address() -> String:
	return _switch.connecting_address()


## What a pending join is doing, for a sign or panel, or "".
func connecting_text() -> String:
	if _switch.is_looking_up():
		return "Looking up %s" % connecting_address()
	if is_connecting():
		return "Connecting to %s" % connecting_address()
	return ""


## During a physics frame (a trigger's body_entered, say) the level cannot leave the tree yet, so the
## session stays active until the frame's callbacks are over and ends then; further calls before then
## are ignored, and the first reason is kept. A level change queued in the same frame is dropped at
## once. Call host() or join() only after session_ended has fired; the switches wait for it themselves.
func leave(reason: String = "") -> void:
	if Engine.is_in_physics_frame():
		_levels.discard_queued()
		if _queued_leave_generation != _generation:
			_queued_leave_generation = _generation
			_leave_queued.call_deferred(reason, _generation)
		return
	_end(reason)


func _end(reason: String) -> void:
	_queued_leave_generation = -1
	_switch.on_session_ending()
	if _active:
		if not _offline:
			last_end_reason = reason
		_active = false
		_offline = false
		_generation += 1
		player_hosted = false
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		_join_order.clear()
		_handshake.admitted.clear()
		_link.clear()
		# Freed at once so a host() in the same frame can reuse the peer id names.
		for child: Node in _roster.get_children():
			if child is PlayerInfo:
				child.free()
	_bodies.free_all()
	_levels.discard_queued()
	_levels.free_level()
	grabs.clear()
	session_ended.emit(reason)
	_switch.on_session_ended()


## Does nothing if the session already ended or started again since the leave() that queued it.
func _leave_queued(reason: String, generation: int) -> void:
	if generation == _generation and _queued_leave_generation == generation:
		_end(reason)


func is_active() -> bool:
	return _active


func is_server() -> bool:
	return _active and multiplayer.is_server()


func get_players() -> Array[PlayerInfo]:
	var players: Array[PlayerInfo] = []
	for child: Node in _roster.get_children():
		if child is PlayerInfo and not child.is_queued_for_deletion():
			players.append(child)
	return players


func get_player(peer_id: int) -> PlayerInfo:
	for info: PlayerInfo in get_players():
		if info.peer_id == peer_id:
			return info
	return null


func host_peer_id() -> int:
	for info: PlayerInfo in get_players():
		if info.is_host:
			return info.peer_id
	return 0


## False, with the current level kept, when the level cannot be built. During a physics frame (a
## portal's body_entered, say) the old level cannot leave the tree yet, so the swap happens once the
## frame's callbacks are over; the last request in a frame wins. False after a leave() in the frame.
func change_level(level_id: StringName) -> bool:
	if not is_server() or _queued_leave_generation == _generation:
		return false
	var level := _levels.build(level_id)
	if level == null:
		return false
	if not Engine.is_in_physics_frame():
		return _swap_level(level, level_id)
	_levels.queue(level, level_id, _swap_level)
	return true


func current_level_id() -> StringName:
	return _levels.current_id()


func get_level() -> Level:
	return _levels.get_level()


func get_body(peer_id: int) -> Player:
	return _bodies.get_body(peer_id)


## The level spawn point of the slot `peer_id`'s body was placed at. Slots are known only on the server.
func spawn_transform_for(peer_id: int) -> Transform3D:
	return _bodies.spawn_transform_for(peer_id)


## Peer ids of the players in the order they joined; the server's alone is complete.
func join_order() -> Array[int]:
	return _join_order.duplicate()


## Bumped on every host, join and leave.
func generation() -> int:
	return _generation


func _add_player(peer_id: int, raw_name: String) -> void:
	var info: PlayerInfo = PLAYER_INFO_SCENE.instantiate()
	info.name = str(peer_id)
	info.peer_id = peer_id
	info.player_name = Handshake.sanitize_name(raw_name)
	info.health = config.max_health
	_roster.add_child(info)
	_join_order.append(peer_id)
	_update_host()
	player_joined.emit(info)


func _update_host() -> void:
	var host_id := HostRole.pick(host_peer_id(), _join_order, player_hosted)
	for info: PlayerInfo in get_players():
		info.is_host = info.peer_id == host_id


func _on_peer_connected(id: int) -> void:
	if not is_server() or not _handshake.admitted.has(id):
		return
	var raw_name: String = _handshake.admitted[id]
	_handshake.admitted.erase(id)
	# The level and bodies go out in this poll, and a slow device cannot answer while it loads them.
	_link.raise_timeout(id)
	_add_player(id, raw_name)


func _on_peer_disconnected(id: int) -> void:
	if not is_server():
		return
	_handshake.admitted.erase(id)
	_link.forget(id)
	var info := get_player(id)
	if info == null:
		return
	_join_order.erase(id)
	info.queue_free()
	_update_host()
	player_left.emit(id)


func _on_connected_to_server() -> void:
	_link.raise_timeout(1)


func _on_connection_failed() -> void:
	leave(REASON_CONNECT_FAILED)


func _on_server_disconnected() -> void:
	leave(REASON_PAUSED_TOO_LONG if _link.is_probing(SERVER) else REASON_HOST_ENDED)


func _on_roster_spawned(node: Node) -> void:
	var info := node as PlayerInfo
	if info == null:
		return
	player_joined.emit(info)
	if info.peer_id == multiplayer.get_unique_id():
		session_started.emit()


func _on_roster_despawned(node: Node) -> void:
	var info := node as PlayerInfo
	if info != null:
		player_left.emit(info.peer_id)


func _load_level(level_id: StringName) -> bool:
	var level := _levels.build(level_id)
	return level != null and _swap_level(level, level_id)


func _swap_level(level: Level, level_id: StringName) -> bool:
	if not _levels.swap(level, level_id):
		return false
	for peer_id: int in multiplayer.get_peers():
		_link.raise_timeout(peer_id)
	level_changed.emit(level_id)
	return true


func _on_level_spawned(_node: Node) -> void:
	_link.end_loading(1, PeerLink.LEVEL_ARRIVED_GRACE)
	level_changed.emit(_levels.current_id())


## A client's report that it spawned the level of `serial` (see LevelLoader).
func _on_level_loaded(peer_id: int, serial: int) -> void:
	# A report the limiter drops leaves the loading timeouts until the grace ends.
	if get_player(peer_id) == null or not requests.allow(peer_id, Clock.now()):
		return
	var level := get_level()
	# The short grace covers the acks the client sent with the report, as on the client.
	if level != null and serial == level.serial:
		_link.end_loading(peer_id, PeerLink.LEVEL_ARRIVED_GRACE)


func _on_level_despawned(_node: Node) -> void:
	_link.raise_timeout(1)


func _on_level_changed_clear_grabs(_level_id: StringName) -> void:
	grabs.clear()


func _head_of(peer_id: int) -> Node3D:
	var body := get_body(peer_id)
	return body.head() if body != null else null


func _on_session_started_start_voice() -> void:
	if _offline:
		return
	voice.hearing_distance = config.voice_hearing_distance
	voice.bitrate = config.voice_bitrate
	var devices := uses_voice_devices(voice_devices, player_hosted, multiplayer.is_server())
	voice.playback = devices
	voice.start(devices)


## Whether a session opens the microphone and plays voice: only with devices and a player of its own.
## A dedicated server has no player, even with a display.
static func uses_voice_devices(has_devices: bool, is_player_hosted: bool, is_server: bool) -> bool:
	return has_devices and (is_player_hosted or not is_server)


func _on_session_started_clear_reason() -> void:
	if not _offline:
		last_end_reason = ""


func _on_session_started_apply_mute() -> void:
	voice.muted = settings.mic_muted


func _on_session_ended_stop_voice(_reason: String) -> void:
	voice.stop()


func _on_player_left_forget_requests(peer_id: int) -> void:
	requests.forget(peer_id)


## Runs after the body is freed, so the items stay where the server last had them.
func _on_player_left_drop_items(peer_id: int) -> void:
	drop_items_of(peer_id)


## Server only: lets go of every item `peer_id` holds, where each is.
func drop_items_of(peer_id: int) -> void:
	if not is_server():
		return
	for item_id: int in grabs.release_all_for(peer_id):
		var item := Grabbable.find_in(get_level(), item_id)
		if item != null:
			item.drop()
