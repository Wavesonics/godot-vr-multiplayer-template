class_name VoiceChat
extends Node

## Always-on positional voice. Packets go to the server, which forwards them without decoding to
## the players within hearing distance of the speaker.
##
## Knows nothing of the game: whoever owns it sets head_of, hearing_distance and bitrate, and calls
## start() and stop() as its session starts and ends.

signal packet_received(speaker: int, sequence: int, packet: PackedByteArray)

## Seconds after a packet during which its speaker counts as speaking.
const SPEAKING_TIME := 0.3
## Transfer channel for both RPCs. Nothing else in the project uses channel 1, so voice never
## queues behind game messages.
const CHANNEL := 1
## Packets a speaker may send at once before the relay's rate limit applies.
const RELAY_BURST := 60

## func(peer_id: int) -> Node3D: the node a peer's voice comes from, or null when it has none.
var head_of: Callable = func(_peer_id: int) -> Node3D: return null
## Metres beyond which the server sends a listener none of a speaker's packets, and beyond which a
## speaker is silent.
var hearing_distance: float = 25.0
var bitrate: int = 24000
## Plays received voice through a speaker on each speaker's head. Left off on a headless peer.
var playback: bool = false
## Nothing is sent while true.
var muted: bool = false
## Packets received per speaker since start().
var received: Dictionary[int, int] = {}

var _active: bool = false
var _sequence: int = 0
var _peer_muted: Dictionary[int, bool] = {}
var _last_packet_at: Dictionary[int, float] = {}
## Server only: caps each speaker's packets.
var _limiter := _new_limiter()
var _capture: VoiceCapture = null
var _speakers: Dictionary[int, VoiceSpeaker] = {}
## The MultiplayerAPI whose peer_disconnected this listens to.
var _watched: MultiplayerAPI = null


func _ready() -> void:
	watch(multiplayer)


## Listens to `api` instead, for a session that takes over a new MultiplayerAPI.
func watch(api: MultiplayerAPI) -> void:
	if _watched != null and _watched.peer_disconnected.is_connected(_on_peer_disconnected):
		_watched.peer_disconnected.disconnect(_on_peer_disconnected)
	_watched = api
	api.peer_disconnected.connect(_on_peer_disconnected)


func is_active() -> bool:
	return _active


## The local microphone's capture, or null when this peer captures none.
func capture() -> VoiceCapture:
	return _capture


func _process(_delta: float) -> void:
	if _capture == null:
		return
	for packet: PackedByteArray in _capture.take_packets():
		send_packet(packet)


## Captures the local microphone only when `capture_local` is true.
func start(capture_local: bool) -> void:
	stop()
	_active = true
	_sequence = 0
	received.clear()
	_limiter = _new_limiter()
	if capture_local:
		_capture = VoiceCapture.new()
		_capture.name = "Capture"
		_capture.bitrate = bitrate
		add_child(_capture)
		_capture.start()


## Keeps `received`, so it can still be read once the session is over.
func stop() -> void:
	_active = false
	if _capture != null:
		_capture.stop()
		_capture.queue_free()
		_capture = null
	for peer_id: int in _speakers:
		if is_instance_valid(_speakers[peer_id]):
			_speakers[peer_id].queue_free()
	_speakers.clear()
	_peer_muted.clear()
	_last_packet_at.clear()


func set_peer_muted(peer_id: int, value: bool) -> void:
	if value:
		_peer_muted[peer_id] = true
	else:
		_peer_muted.erase(peer_id)


func is_peer_muted(peer_id: int) -> bool:
	return _peer_muted.has(peer_id)


func is_speaking(peer_id: int) -> bool:
	return Clock.now() - _last_packet_at.get(peer_id, -INF) < SPEAKING_TIME


func send_packet(packet: PackedByteArray) -> void:
	if not _active or muted:
		return
	var sequence := _sequence
	_sequence = (_sequence + 1) % VoiceRules.SEQUENCE_MODULO
	var own_id := multiplayer.get_unique_id()
	_last_packet_at[own_id] = Clock.now()
	if multiplayer.is_server():
		_relay(own_id, sequence, packet)
	else:
		_to_server.rpc_id(1, sequence, packet)


@rpc("any_peer", "call_remote", "unreliable", CHANNEL)
func _to_server(sequence: int, packet: PackedByteArray) -> void:
	if not _active or not multiplayer.is_server():
		return
	var speaker := multiplayer.get_remote_sender_id()
	if not VoiceRules.packet_ok(packet) or not _limiter.allow(speaker, Clock.now()):
		return
	_relay(speaker, posmod(sequence, VoiceRules.SEQUENCE_MODULO), packet)


@rpc("any_peer", "call_remote", "unreliable", CHANNEL)
func _from_server(speaker: int, sequence: int, packet: PackedByteArray) -> void:
	if not _active or multiplayer.is_server() or multiplayer.get_remote_sender_id() != 1:
		return
	_receive(speaker, sequence, packet)


func _relay(speaker: int, sequence: int, packet: PackedByteArray) -> void:
	var own_id := multiplayer.get_unique_id()
	var positions: Dictionary[int, Vector3] = {}
	for peer: int in Array(multiplayer.get_peers()) + [own_id]:
		var head := _head(peer)
		if head != null:
			positions[peer] = head.global_position
	for listener: int in VoiceRules.listeners(speaker, positions, hearing_distance):
		if listener == own_id:
			_receive(speaker, sequence, packet)
		else:
			_from_server.rpc_id(listener, speaker, sequence, packet)


func _receive(speaker: int, sequence: int, packet: PackedByteArray) -> void:
	if is_peer_muted(speaker):
		return
	received[speaker] = received.get(speaker, 0) + 1
	_last_packet_at[speaker] = Clock.now()
	packet_received.emit(speaker, sequence, packet)
	var voice := _speaker_for(speaker)
	if voice != null:
		voice.push(sequence, packet)


static func _new_limiter() -> RateLimiter:
	return RateLimiter.new(VoiceRules.PACKETS_PER_SECOND, RELAY_BURST)


func _head(peer_id: int) -> Node3D:
	var head := head_of.call(peer_id) as Node3D
	if head == null or not head.is_inside_tree():
		return null
	return head


## Null without playback, or while the speaker has no head.
func _speaker_for(peer_id: int) -> VoiceSpeaker:
	# Freed with the head it was attached to.
	if is_instance_valid(_speakers.get(peer_id)) and not _speakers[peer_id].is_queued_for_deletion():
		return _speakers[peer_id]
	_speakers.erase(peer_id)
	if not playback or not VoiceSpeaker.available():
		return null
	var head := _head(peer_id)
	if head == null:
		return null
	var voice := VoiceSpeaker.new()
	voice.name = "Voice"
	voice.max_distance = hearing_distance
	head.add_child(voice)
	_speakers[peer_id] = voice
	return voice


func _on_peer_disconnected(peer_id: int) -> void:
	_limiter.forget(peer_id)
	_last_packet_at.erase(peer_id)
	_peer_muted.erase(peer_id)
	_speakers.erase(peer_id)
