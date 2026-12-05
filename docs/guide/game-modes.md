# Game modes

Writing a game mode: the round hooks, ending a round and the scoreboard.

Back to the [README](../../README.md).

## Add a game mode

Extend `GameMode` (`game_modes/game_mode.gd`), make a scene inheriting `game_modes/game_mode.tscn` with your script, and add it as a direct child of a level. Override any of the four hooks, which run on the server only:

- `_round_started()`: once, after the level and its players exist.
- `_player_joined(info)`: a player joined mid-round.
- `_player_died(victim, killer)`: kills and deaths are already counted on each `PlayerInfo`. A fall is a death by the player's own hand, so `killer` equals `victim`.
- `_tick(delta)`: each physics frame while the round plays.

Call `end_round(winner_peer, text)` to finish: everyone sees the text, damage turns off, and after `result_seconds` the server loads `return_level` (the lobby when blank or unknown). `scores()` gives each player's kills, and `seconds_left` is synced for a clock; leave it at `NO_CLOCK` for a round without one and the scoreboard shows none. In `Deathmatch`, a `kill_limit` or `round_seconds` of 0 means no such limit. Add `game_modes/scoreboard.tscn` to a wall to show it all. `game_modes/deathmatch/deathmatch.gd` is the example, in about 40 lines.

Every death schedules a respawn `respawn_delay` seconds later (`config/game_config.tres`), and there is no setting to turn respawns off: a mode without respawns (last player standing, limited lives) has to change `Lives._kill` in `player/lives.gd`.

Joining a game replaces the tree's `MultiplayerAPI`, so a node that lives across sessions and connects to `multiplayer.peer_connected` and the like once in `_ready` stops hearing them after a join. Listen to the session's own `player_joined`, `player_left` and `session_started` signals instead (`GameSession.of(node)`).
