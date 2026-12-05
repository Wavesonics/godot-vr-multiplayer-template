extends GdUnitTestSuite

const AT := Transform3D(Basis.IDENTITY, Vector3(1, 0, 0))


func test_rest_and_wake_each_bump_the_serial_and_switch_syncs() -> void:
	var sync: MultiplayerSynchronizer = auto_free(MultiplayerSynchronizer.new())
	sync.replication_interval = 0.05
	var tracker := RestTracker.new(sync)
	assert_int(tracker.watch(false, AT)).is_equal(RestTracker.Change.NONE)
	assert_int(tracker.watch(true, AT)).is_equal(RestTracker.Change.RESTED)
	assert_bool(tracker.at_rest).is_true()
	assert_int(tracker.serial).is_equal(1)
	assert_float(sync.replication_interval).is_equal(RestTracker.RESTING_INTERVAL)
	assert_int(tracker.watch(true, AT)).is_equal(RestTracker.Change.NONE)
	assert_int(tracker.watch(false, AT)).is_equal(RestTracker.Change.WOKE)
	assert_int(tracker.serial).is_equal(2)
	assert_float(sync.replication_interval).is_equal(0.05)


func test_moved_by_code_while_asleep_is_a_wake() -> void:
	var tracker := RestTracker.new()
	tracker.watch(true, AT)
	assert_int(tracker.watch(true, AT.translated(Vector3.UP))).is_equal(RestTracker.Change.WOKE)


func test_heartbeat_opens_syncs_for_one_frame() -> void:
	var sync: MultiplayerSynchronizer = auto_free(MultiplayerSynchronizer.new())
	sync.replication_interval = 0.05
	var tracker := RestTracker.new(sync)
	tracker.watch(true, AT)
	var changes: Array[int] = []
	for i: int in (RestTracker.HEARTBEAT_FRAMES + 1) * 2:
		var change := tracker.frame()
		if change != RestTracker.Change.NONE:
			changes.append(change)
			assert_float(sync.replication_interval).is_equal(0.05 if change == RestTracker.Change.SEND_ONCE \
					else RestTracker.RESTING_INTERVAL)
	assert_array(changes).is_equal([RestTracker.Change.SEND_ONCE, RestTracker.Change.QUIET,
			RestTracker.Change.SEND_ONCE, RestTracker.Change.QUIET])


func test_held_item_syncs_and_is_not_at_rest() -> void:
	var sync: MultiplayerSynchronizer = auto_free(MultiplayerSynchronizer.new())
	sync.replication_interval = 0.05
	var tracker := RestTracker.new(sync)
	tracker.watch(true, AT)
	tracker.held()
	assert_bool(tracker.at_rest).is_false()
	assert_int(tracker.serial).is_equal(1)
	assert_float(sync.replication_interval).is_equal(0.05)
	assert_int(tracker.frame()).is_equal(RestTracker.Change.NONE)
