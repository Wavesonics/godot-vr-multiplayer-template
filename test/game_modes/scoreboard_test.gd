extends GdUnitTestSuite


func test_clock() -> void:
	assert_str(Scoreboard.clock(300)).is_equal("5:00")
	assert_str(Scoreboard.clock(7)).is_equal("0:07")
	assert_str(Scoreboard.clock(0)).is_equal("0:00")
	assert_str(Scoreboard.clock(-3)).is_equal("0:00")


func test_outcome_for() -> void:
	assert_str(Scoreboard.outcome_for(2, 2)).is_equal("You win")
	assert_str(Scoreboard.outcome_for(2, 3)).is_equal("You lose")
	assert_str(Scoreboard.outcome_for(2, 0)).is_equal("Draw")
	assert_str(Scoreboard.outcome_for(0, 3)).is_equal("")
	assert_str(Scoreboard.outcome_for(0, 0)).is_equal("")


func test_scoreboard_outside_a_session_shows_no_round() -> void:
	var board: Scoreboard = auto_free((load("res://game_modes/scoreboard.tscn") as PackedScene).instantiate())
	add_child(board)
	board.refresh()
	assert_str(board.shown_text()).is_equal("")
