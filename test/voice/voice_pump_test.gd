extends GdUnitTestSuite

## Simulated time in steps of STEP frames: a packet arrives every 20 ms, the pump runs once a frame
## with that frame's delta, and the mixer takes MIXER_BLOCK frames at a time from the generator.

const STEP := 16
const MIXER_BLOCK := 512
const CAPACITY := 9600
const FRAMES_PER_MS := 48


class FakeDecoder:
	extends RefCounted

	var resets: int = 0
	var decoded: int = 0
	var dropped: int = 0

	func reset_stream() -> void:
		resets += 1

	func decode_frame(_packet: PackedByteArray) -> PackedVector2Array:
		decoded += 1
		return _frame()

	func decode_dropped() -> PackedVector2Array:
		dropped += 1
		return _frame()

	func _frame() -> PackedVector2Array:
		var frames := PackedVector2Array()
		frames.resize(VoiceRules.FRAMES_PER_PACKET)
		return frames


var _decoder: FakeDecoder = null
## Mixer blocks that found fewer frames than they take, from the first audio to the last arrival,
## leaving out the blocks inside a hitch.
var _starved: int = 0
## Packets that arrived but were never decoded: their place was already concealed or passed.
var _discarded: int = 0


## Arrivals as Vector2i(frame time, sequence), packet i at i * 20 ms after `first_ms`.
static func _stream(first_packet: int, count: int, first_ms: float = 0.0) -> Array[Vector2i]:
	var arrivals: Array[Vector2i] = []
	for i: int in count:
		arrivals.append(Vector2i(_to_step(first_ms + (first_packet + i) * 20.0), first_packet + i))
	return arrivals


## A steady stream with each arrival moved by up to `jitter_ms` either way, offset so none is early.
static func _jittered(count: int, jitter_ms: float, seed: int) -> Array[Vector2i]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var arrivals: Array[Vector2i] = []
	for i: int in count:
		arrivals.append(Vector2i(_to_step(jitter_ms + i * 20.0 + rng.randf_range(-jitter_ms, jitter_ms)), i))
	return arrivals


## Frame time of `ms`, rounded to a whole step.
static func _to_step(ms: float) -> int:
	return roundi(ms * FRAMES_PER_MS / STEP) * STEP


## The pump runs every `pump_every_ms`, except that none runs for `hitch_ms` after `hitch_at_ms`.
func _run(arrivals: Array[Vector2i], pump_every_ms: float, hitch_at_ms: float = INF,
		hitch_ms: float = 0.0) -> void:
	_decoder = FakeDecoder.new()
	_starved = 0
	arrivals = arrivals.duplicate()
	arrivals.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x)
	var pump := VoicePump.new(_decoder)
	var last_arrival: int = arrivals.back().x
	var hitch_start := _to_step(hitch_at_ms) if hitch_at_ms != INF else -1
	var hitch_end := _to_step(hitch_at_ms + hitch_ms) if hitch_at_ms != INF else -1
	var next_arrival := 0
	var next_pump_ms := 0.0
	var last_pump := 0
	var queued := 0
	var started := false
	var t := 0
	while t <= last_arrival + 500 * FRAMES_PER_MS:
		while next_arrival < arrivals.size() and arrivals[next_arrival].x <= t:
			pump.push(arrivals[next_arrival].y, PackedByteArray([1]))
			next_arrival += 1
		if t >= _to_step(next_pump_ms) and (t < hitch_start or t >= hitch_end):
			var frames := pump.pull(queued, CAPACITY - queued, float(t - last_pump) / VoiceRules.MIX_RATE)
			queued += frames.size()
			started = started or not frames.is_empty()
			last_pump = t
			next_pump_ms += pump_every_ms
			while _to_step(next_pump_ms) <= t:
				next_pump_ms += pump_every_ms
		if t % MIXER_BLOCK == 0 and t > 0:
			var in_hitch := t >= hitch_start and t < hitch_end
			if started and t <= last_arrival and queued < MIXER_BLOCK and not in_hitch:
				_starved += 1
			queued = maxi(0, queued - MIXER_BLOCK)
		t += STEP
	_discarded = arrivals.size() - _decoder.decoded


func test_steady_stream_plays_without_a_break_at_any_frame_rate() -> void:
	for pump_every_ms: float in [11.1, 16.67, 22.2, 27.8, 50.0]:
		_run(_stream(0, 500), pump_every_ms)
		assert_int(_decoder.resets).override_failure_message("resets at %s ms" % pump_every_ms).is_equal(1)
		assert_int(_decoder.decoded).override_failure_message("decoded at %s ms" % pump_every_ms).is_equal(500)
		assert_int(_decoder.dropped).override_failure_message("dropped at %s ms" % pump_every_ms).is_equal(0)
		assert_int(_starved).override_failure_message("starved at %s ms" % pump_every_ms).is_equal(0)


func test_150_ms_hitch_recovers_without_a_reset() -> void:
	_run(_stream(0, 500), 16.67, 3000.0, 150.0)
	assert_int(_decoder.resets).is_equal(1)
	assert_int(_decoder.decoded).is_equal(500)
	assert_int(_decoder.dropped).is_equal(0)
	assert_int(_starved).is_equal(0)


func test_gap_in_arrivals_refills_once() -> void:
	var arrivals := _stream(0, 50)
	arrivals.append_array(_stream(50, 50, 200.0 - 20.0))
	_run(arrivals, 16.67)
	assert_int(_decoder.resets).is_equal(2)
	assert_int(_decoder.decoded).is_equal(100)
	assert_int(_decoder.dropped).is_equal(0)


func test_lost_packet_is_concealed_without_a_reset() -> void:
	var arrivals := _stream(0, 50)
	arrivals.remove_at(25)
	_run(arrivals, 16.67)
	assert_int(_decoder.resets).is_equal(1)
	assert_int(_decoder.decoded).is_equal(49)
	assert_int(_decoder.dropped).is_equal(1)


func test_swapped_pair_plays_in_order() -> void:
	for pump_every_ms: float in [11.1, 16.67]:
		var arrivals := _stream(0, 50)
		arrivals[25].x = arrivals[26].x
		arrivals[26].x -= _to_step(10.0)
		_run(arrivals, pump_every_ms)
		assert_int(_decoder.resets).override_failure_message("resets at %s ms" % pump_every_ms).is_equal(1)
		assert_int(_decoder.dropped).override_failure_message("dropped at %s ms" % pump_every_ms).is_equal(0)
		assert_int(_discarded).override_failure_message("discarded at %s ms" % pump_every_ms).is_equal(0)


## 500 packets each up to 15 ms early or late, at 90 and 72 fps. A packet is concealed only when the
## queue would otherwise run out before the next pull, so one that arrives before then is played.
## This pins that these ten seeds discard none, and no more: the margin depends on when the third
## packet arrived, and other seeds discard up to about one packet in these ten seconds.
func test_jittered_arrivals_are_played_not_discarded() -> void:
	for pump_every_ms: float in [11.1, 13.9]:
		for seed: int in 10:
			_run(_jittered(500, 15.0, seed), pump_every_ms)
			var where := "at %s ms, seed %d" % [pump_every_ms, seed]
			assert_int(_discarded).override_failure_message("discarded " + where).is_equal(0)
			assert_int(_decoder.dropped).override_failure_message("dropped " + where).is_equal(0)
			assert_int(_decoder.resets).override_failure_message("resets " + where).is_between(1, 2)
			assert_int(_starved).override_failure_message("starved " + where).is_equal(0)


## After the app was paused (a headset taken off) the packets held from before the gap are dropped,
## and playback waits for the buffer to refill instead of playing them.
func test_reset_drops_what_was_held() -> void:
	var decoder := FakeDecoder.new()
	var pump := VoicePump.new(decoder)
	for i: int in 6:
		pump.push(i, PackedByteArray([1]))
	assert_int(pump.pull(0, CAPACITY, 1.0 / 60.0).size()).is_greater(0)
	var decoded := decoder.decoded
	var resets := decoder.resets
	pump.reset()
	assert_int(pump.pull(0, CAPACITY, 1.0 / 60.0).size()).is_equal(0)
	assert_int(decoder.decoded).is_equal(decoded)
	for i: int in JitterBuffer.DEPTH + 3:
		pump.push(6 + i, PackedByteArray([1]))
	assert_int(pump.pull(0, CAPACITY, 1.0 / 60.0).size()).is_greater(0)
	assert_int(decoder.resets).is_equal(resets + 1)
