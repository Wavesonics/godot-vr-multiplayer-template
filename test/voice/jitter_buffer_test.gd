extends GdUnitTestSuite


func _p(n: int) -> PackedByteArray:
	return PackedByteArray([n % 256])


func _filled(first: int, count: int) -> JitterBuffer:
	var buffer := JitterBuffer.new()
	for i: int in count:
		buffer.push(first + i, _p(first + i))
	return buffer


func test_waits_for_depth_then_plays_in_order() -> void:
	var buffer := JitterBuffer.new()
	buffer.push(11, _p(11))
	buffer.push(10, _p(10))
	assert_int(buffer.next()).is_equal(JitterBuffer.Next.WAIT)
	buffer.push(12, _p(12))
	assert_int(buffer.next()).is_equal(JitterBuffer.Next.PACKET)
	assert_array(buffer.take()).is_equal(_p(10))
	assert_array(buffer.take()).is_equal(_p(11))
	assert_array(buffer.take()).is_equal(_p(12))
	assert_int(buffer.next()).is_equal(JitterBuffer.Next.WAIT)


func test_gap_is_reported_lost_once() -> void:
	var buffer := _filled(10, 2)
	buffer.push(13, _p(13))
	buffer.take()
	buffer.take()
	assert_int(buffer.next()).is_equal(JitterBuffer.Next.LOST)
	assert_array(buffer.take()).is_empty()
	assert_int(buffer.next()).is_equal(JitterBuffer.Next.PACKET)
	assert_array(buffer.take()).is_equal(_p(13))


func test_late_and_duplicate_packets_are_dropped() -> void:
	var buffer := _filled(10, 3)
	buffer.take()
	buffer.push(10, _p(99))
	buffer.push(11, _p(99))
	assert_array(buffer.take()).is_equal(_p(11))
	assert_array(buffer.take()).is_equal(_p(12))
	assert_int(buffer.next()).is_equal(JitterBuffer.Next.WAIT)


func test_underrun_refills_before_playing_again() -> void:
	var buffer := _filled(10, 3)
	for i: int in 3:
		buffer.take()
	assert_int(buffer.next()).is_equal(JitterBuffer.Next.WAIT)
	buffer.push(13, _p(13))
	assert_int(buffer.next()).is_equal(JitterBuffer.Next.WAIT)
	buffer.push(14, _p(14))
	buffer.push(15, _p(15))
	assert_array(buffer.take()).is_equal(_p(13))


## Taking the last packet is not running dry: the next one may still arrive before it is needed.
func test_emptied_buffer_plays_on_when_the_next_packet_is_in_time() -> void:
	var buffer := _filled(10, 3)
	for i: int in 3:
		buffer.take()
	buffer.push(14, _p(14))
	assert_int(buffer.next()).is_equal(JitterBuffer.Next.LOST)
	buffer.take()
	assert_array(buffer.take()).is_equal(_p(14))


func test_sequence_wraps() -> void:
	var buffer := _filled(65534, 2)
	buffer.push(0, _p(0))
	assert_array(buffer.take()).is_equal(_p(65534))
	assert_array(buffer.take()).is_equal(_p(65535))
	assert_array(buffer.take()).is_equal(_p(0))


func test_far_jump_and_overflow_restart() -> void:
	var buffer := _filled(10, 3)
	buffer.push(5000, _p(1))
	assert_int(buffer.next()).is_equal(JitterBuffer.Next.WAIT)
	buffer.push(5001, _p(2))
	buffer.push(5002, _p(3))
	assert_array(buffer.take()).is_equal(_p(1))
	var flood := JitterBuffer.new()
	for i: int in 30:
		flood.push(100 + i, _p(i))
	# Each overflow keeps only the packet that caused it: 110 and 120 restart the buffer.
	assert_array(flood.take()).is_equal(_p(20))
	var held := 1
	while flood.next() != JitterBuffer.Next.WAIT:
		flood.take()
		held += 1
	assert_int(held).is_equal(JitterBuffer.MAX_HELD)


func test_far_behind_packet_is_dropped_while_playing() -> void:
	var buffer := _filled(1000, 3)
	buffer.take()
	buffer.push(900, _p(1))
	assert_array(buffer.take()).is_equal(_p(1001))
	assert_array(buffer.take()).is_equal(_p(1002))
	assert_int(buffer.next()).is_equal(JitterBuffer.Next.WAIT)


func test_stream_restarted_far_behind_is_followed() -> void:
	var buffer := _filled(1000, 3)
	buffer.take()
	for i: int in JitterBuffer.RESTART_RUN:
		buffer.push(i, _p(i))
	assert_array(buffer.take()).is_equal(_p(0))
	assert_array(buffer.take()).is_equal(_p(1))
	assert_array(buffer.take()).is_equal(_p(2))
	assert_int(buffer.next()).is_equal(JitterBuffer.Next.WAIT)


func test_stream_restarted_far_behind_after_running_dry_is_followed() -> void:
	var buffer := _filled(1000, 3)
	for i: int in 3:
		buffer.take()
	for i: int in JitterBuffer.RESTART_RUN:
		buffer.push(i, _p(i))
	assert_array(buffer.take()).is_equal(_p(0))


func test_far_behind_run_is_broken_by_a_current_packet() -> void:
	var buffer := _filled(1000, 3)
	buffer.take()
	buffer.push(0, _p(0))
	buffer.push(1, _p(1))
	buffer.push(1003, _p(1003))
	buffer.push(2, _p(2))
	assert_array(buffer.take()).is_equal(_p(1001))
	assert_array(buffer.take()).is_equal(_p(1002))
	assert_array(buffer.take()).is_equal(_p(1003))
	assert_int(buffer.next()).is_equal(JitterBuffer.Next.WAIT)


func test_span_held_before_playback_is_bounded() -> void:
	var buffer := JitterBuffer.new()
	buffer.push(100, _p(100))
	buffer.push(51, _p(51))
	buffer.push(2, _p(2))
	assert_int(buffer.next()).is_equal(JitterBuffer.Next.WAIT)
	buffer.push(52, _p(52))
	assert_array(buffer.take()).is_equal(_p(51))
	assert_array(buffer.take()).is_equal(_p(52))
