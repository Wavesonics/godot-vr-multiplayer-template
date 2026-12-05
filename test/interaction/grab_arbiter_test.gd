extends GdUnitTestSuite

var a: GrabArbiter

func before_test() -> void:
	a = GrabArbiter.new()

func test_free_item_is_granted() -> void:
	assert_bool(a.request(10, 2, 0, false)).is_true()
	assert_int(a.holder_of(10)).is_equal(2)
	assert_int(a.hand_of(10)).is_equal(0)

func test_second_player_is_refused_and_first_keeps_it() -> void:
	a.request(10, 2, 0, false)
	assert_bool(a.request(10, 3, 1, false)).is_false()
	assert_int(a.holder_of(10)).is_equal(2)
	assert_int(a.item_in_hand(3, 1)).is_equal(0)

func test_stealable_item_changes_hands() -> void:
	a.request(10, 2, 0, true)
	assert_bool(a.request(10, 3, 1, true)).is_true()
	assert_int(a.holder_of(10)).is_equal(3)
	assert_int(a.item_in_hand(2, 0)).is_equal(0)

func test_own_other_hand_takes_over() -> void:
	a.request(10, 2, 0, false)
	assert_bool(a.request(10, 2, 1, false)).is_true()
	assert_int(a.hand_of(10)).is_equal(1)
	assert_int(a.item_in_hand(2, 0)).is_equal(0)

func test_full_hand_cannot_take_second_item() -> void:
	a.request(10, 2, 0, false)
	assert_bool(a.request(11, 2, 0, false)).is_false()
	assert_int(a.holder_of(11)).is_equal(0)

func test_release_only_by_holder() -> void:
	a.request(10, 2, 0, false)
	assert_bool(a.release(10, 3)).is_false()
	assert_bool(a.release(10, 2)).is_true()
	assert_int(a.holder_of(10)).is_equal(0)
	assert_bool(a.release(99, 2)).is_false()

func test_disconnect_drops_everything_and_frees_items() -> void:
	a.request(10, 2, 0, false)
	a.request(11, 2, 1, false)
	a.request(12, 3, 0, false)
	assert_array(a.release_all_for(2)).contains_exactly([10, 11])
	assert_bool(a.request(10, 3, 1, false)).is_true()
	assert_int(a.holder_of(12)).is_equal(3)

func test_hand_outside_zero_and_one_is_refused() -> void:
	assert_bool(a.request(10, 2, 2, false)).is_false()
	assert_bool(a.request(10, 2, -1, true)).is_false()
	assert_int(a.holder_of(10)).is_equal(0)
	assert_int(a.item_in_hand(2, 2)).is_equal(0)

func test_item_zero_is_refused() -> void:
	assert_bool(a.request(0, 2, 0, false)).is_false()
	assert_int(a.item_in_hand(2, 0)).is_equal(0)
	assert_int(a.holder_of(0)).is_equal(0)

func test_peer_zero_is_refused() -> void:
	assert_bool(a.request(10, 0, 0, false)).is_false()
	assert_int(a.holder_of(10)).is_equal(0)
	assert_int(a.item_in_hand(0, 0)).is_equal(0)

func test_invalid_request_does_not_disturb_holder() -> void:
	a.request(10, 2, 0, true)
	assert_bool(a.request(10, 3, 5, true)).is_false()
	assert_bool(a.request(10, 0, 1, true)).is_false()
	assert_int(a.holder_of(10)).is_equal(2)
	assert_int(a.hand_of(10)).is_equal(0)
	assert_int(a.item_in_hand(2, 0)).is_equal(10)
