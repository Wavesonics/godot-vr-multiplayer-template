class_name JitterBuffer
extends RefCounted

## Reorders one speaker's voice packets and reports gaps, holding a few back to absorb jitter.

const DEPTH := 3
const MAX_HELD := 10
const RESET_GAP := 50
const RESTART_RUN := 3

enum Next { WAIT, PACKET, LOST }

var _held: Dictionary[int, PackedByteArray] = {}
var _expected := 0
## False until playback first starts, so packets may arrive out of order before then.
var _has_expected := false
## Set by asking for a packet while none is held (running dry), until DEPTH are held again.
## Taking the last packet does not set it, since the next may arrive before it is needed.
var _filling := true
## Consecutive packets far behind the stream, kept in case the stream restarted.
var _strays: Dictionary[int, PackedByteArray] = {}


## A packet more than RESET_GAP ahead restarts the buffer at once. One more than RESET_GAP behind is
## dropped as stale, unless RESTART_RUN of them arrive in a row, which means the stream restarted.
## Before playback, held packets span at most RESET_GAP.
func push(sequence: int, packet: PackedByteArray) -> void:
	sequence = posmod(sequence, VoiceRules.SEQUENCE_MODULO)
	if _has_expected or not _held.is_empty():
		var ahead := VoiceRules.distance(sequence, _expected if _has_expected else _lowest())
		var behind := VoiceRules.distance(_expected if _has_expected else _highest(), sequence)
		if ahead > RESET_GAP:
			reset()
		elif behind > RESET_GAP:
			_push_stray(sequence, packet)
			return
		elif ahead < 0 and _has_expected:
			_strays.clear()
			return
	_strays.clear()
	if _held.has(sequence):
		return
	_held[sequence] = packet
	if _held.size() > MAX_HELD:
		reset()
		_held[sequence] = packet


func next() -> Next:
	if _filling:
		if _held.size() < DEPTH:
			return Next.WAIT
		_expected = _lowest()
		_has_expected = true
		_filling = false
	if _held.is_empty():
		_filling = true
		return Next.WAIT
	return Next.PACKET if _held.has(_expected) else Next.LOST


func take() -> PackedByteArray:
	if next() == Next.WAIT:
		return PackedByteArray()
	var packet: PackedByteArray = _held.get(_expected, PackedByteArray())
	_held.erase(_expected)
	_expected = posmod(_expected + 1, VoiceRules.SEQUENCE_MODULO)
	return packet


func held() -> int:
	return _held.size()


func reset() -> void:
	_held.clear()
	_strays.clear()
	_has_expected = false
	_filling = true


func _push_stray(sequence: int, packet: PackedByteArray) -> void:
	if not _strays.is_empty() and absi(VoiceRules.distance(sequence, _strays.keys()[0])) > RESET_GAP:
		_strays.clear()
	_strays[sequence] = packet
	if _strays.size() < RESTART_RUN:
		return
	var run := _strays.duplicate()
	reset()
	_held = run


func _highest() -> int:
	var highest: int = _held.keys()[0]
	for sequence: int in _held:
		if VoiceRules.is_newer(sequence, highest):
			highest = sequence
	return highest


func _lowest() -> int:
	var lowest: int = _held.keys()[0]
	for sequence: int in _held:
		if VoiceRules.is_newer(lowest, sequence):
			lowest = sequence
	return lowest
