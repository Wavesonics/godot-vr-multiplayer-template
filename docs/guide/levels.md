# Levels

Adding a level and offering it at the level select station.

Back to the [README](../../README.md).

## Add a level

1. Make a scene whose root node uses `levels/level.gd` (class `Level`). Give it a floor, and a `SpawnPoints` node with one `Marker3D` child per spawn point, facing where players should look.
2. Add a `LevelEntry` for it to `levels/level_registry.tres`, with an `id` and its `scene_path`. The first entry is the default level.
3. Start in it with `--level=<id>` on the server, or switch everyone to it on the server with `GameSession.of(self).change_level(&"<id>")` from any node in the session.

A new `LevelEntry` has `selectable` ticked, so the level shows on the station; untick it for a level that should not be offered there.

Untick `damage_enabled` on the level's root to make it safe. `kill_plane_y` on the root (default -20) is the height below which the server puts a living player back at their spawn point, unhurt and with no death counted; a dead player with no respawn coming is placed there once, still dead. To play a round there, add a game mode as a direct child of the root (see [Game modes](game-modes.md)). Add `player/roster_board.tscn` to a wall so players can mute each other there. `levels/arena/arena.tscn` is a complete example.

## Add a level to the station

The station offers every entry of `levels/level_registry.tres` whose `selectable` is ticked and that has an `id` and a `scene_path`, in registry order, up to six (`StationRules.MAX_LEVELS`). Each button's sign shows the entry's `display_name`, and its `preview` texture when it has one. The lobby, test room and menu room are entries with `selectable` unticked. So adding a level to the station is steps 1 and 2 above with `selectable` ticked; give the level a game mode if it should play a round.
