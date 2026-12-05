# Configuration

The values a game tunes, the settings file each player keeps, the collision layers and teleport locomotion.

Back to the [README](../../README.md).

## Tuning

`config/game_config.tres` (`GameConfig`) holds the values most games change:

- `game_name`, `default_port`, `max_players` (8). Above 64 players a game is neither announced on the LAN nor listed publicly; only a warning in the log says so.
- `protocol_version` (2): raise it when a build can no longer play with older ones; the board marks games on another version "Other version" and will not join them, and a server refuses them. Builds of this template from before version 2 are refused.
- `repository_url`: the public server list, blank for none.
- `max_health` (100), `respawn_delay` (3 s).
- `voice_hearing_distance` (25 m), `voice_bitrate`.
- `fall_damage_enabled`, `fall_safe_speed` (7 m/s at landing, about a 2.5 m drop, does no harm) and `fall_damage_per_speed` (health lost per m/s above that; a 12 m drop kills from full health).
- `jump_enabled` (on) and `jump_velocity` (3 m/s at take-off, about 0.45 m high; a jump on flat ground lands at about 3 m/s and does no harm). `crouch_enabled` (on) and `crouch_height` (1 m, the player's height while crouched with the button). Turned off, the local rig has no jump or crouch button at all. A respawn or a return from the kill plane stands a crouched player up, and a dead player cannot jump or crouch.
- `grab_highlight_enabled` (on): the outline on the item each empty hand would grab, seen only by its own player (`interaction/grab_highlight.gd`, which sets `interaction/grab_outline.tres` as the item's meshes' `material_overlay`, so any `Grabbable` gets it). `grab_haptics_enabled` (on): the pulse on a confirmed grab (`HAPTIC_DURATION` and `HAPTIC_AMPLITUDE` in `interaction/hand_grabber.gd`).

Per level, on the root node (`Level`): `damage_enabled` turns all damage off, and `fall_damage_scale` multiplies fall damage there (0 turns it off). The menu room has both off. The arena's `Lookout` platform is there to try fall damage.

Fall damage is judged by the server from the head poses it receives, not reported by the falling player, and counts as a hit by the player on themselves: a death from it gives no one a kill. If you add a lift or a fast moving platform, read the comment on `push()` in `player/fall_tracker.gd`: a platform going down faster than 3.5 m/s over more than 2.5 m can hurt its riders when it stops.

Elsewhere: `kill_limit` and `round_seconds` on a `Deathmatch` node, `result_seconds` on any game mode, and `countdown_seconds` on the station.

## Settings file

Each windowed run reads and writes `user://settings.cfg` (in Godot's user data folder; the editor's Project > Open User Data Folder shows it): `player_name`, `recent_addresses` (up to 5), `snap_turn` and `mic_muted`. It is one `[settings]` section of `key = value` lines, each value in JSON:

```
[settings]

player_name = "Ada"
recent_addresses = ["192.168.1.20", "example.org:31001"]
snap_turn = true
mic_muted = false
```

`config/user_settings.gd` reads it with its own small parser rather than Godot's `ConfigFile`, which would build any object a hand-edited value names. An unreadable value falls back to its default. A save writes a temporary file and renames it over the old one, so a failed save leaves the old file whole. Headless runs never touch it.

## Collision layers

- 1: the world and free items.
- 17: held items (`Grabbable.HELD_LAYER`, outside the player body's mask, so a held item never pushes its holder).
- 18: player hurtboxes (`Hurtbox.LAYER`).
- 19: touchables, the spots buttons are pressed at (`Touchable.LAYER`).
- 20: XR Tools' player body.
- 21: XR Tools' pointable panels, such as the join console's screen.

The gun's ray hits only layers 1 and 18, so it shoots through geometry on any other layer. It can hit its holder's own hurtboxes, never the rest of their body. The right hand's pointer stops at layers 1 and 21, so it never clicks a panel through a wall.

## Teleport locomotion

The server does not trust a player's reach for 0.5 s after their head jumps more than 2 m. XR Tools teleport locomotion would trip that check, leaving the player unable to grab, press, pull or hit for 0.5 s after each teleport, unless the server is first told where they will land with `Player.expect_jump(to)`, called on the server. A client has no way to ask the server for that yet (see [Known limitations](limitations.md)).
