# Controls

What a player does in a session: the controls, the lobby, the station, the arena, the wrist panel and the roster board.

Back to the [README](../../README.md).

## In a session

**Controls**: the left stick moves and the right stick turns (snap or smooth, switched in the menu room). Grip grabs, trigger uses what you hold. An empty hand outlines the item its grip would take, and the controller gives a short pulse once the server confirms a grab. A on the right controller jumps and B toggles a crouch, for playing seated or when you cannot bend down; crouching in person works too (on Vive wands and WMR controllers without A/B buttons, right trackpad click jumps and the right menu button toggles crouch; see [PC VR](pc-vr.md#controller-bindings)). Developers can turn jump and crouch off in `config/game_config.tres` (see [Tuning](configuration.md#tuning)).

The lobby (`levels/lobby/lobby.tscn`) has a table with a cube, a gun, a sword and a key, a second cube on the floor, and an inner wall with a door the key opens (a `DoorKey` held at the door's lock). Damage is on, so you can fight there; dying just respawns you.

**The level select station** (`levels/lobby/level_station.gd`) is a console with one button per level on offer and a start lever. The host presses a level's button (it lights up for everyone) and pulls the lever: a 3 second countdown, beeped for everyone, then everyone moves to that level. Only the host's presses count and only the host can hold the lever: anyone else's press or grip shows "Host only", under the count while one runs. On a dedicated server the host is the first player in.

The arena (`levels/arena/arena.tscn`) plays a deathmatch: the first to 5 kills wins, or the leader after 5 minutes. The scoreboard on the wall shows the result, and 6 seconds later everyone is back in the lobby. The test room (`--level=test_room`) has a quick deathmatch that ends at the first kill, plus a test button and lever.

**The wrist panel** (`player/wrist_panel.gd`) sits on the inside of your left wrist; touch it with the fingertip of your right hand. It shows your health, amber at half or less and red at a quarter or less. Mute turns your microphone off and on, and the choice is saved. Leave asks again: touch it a second time within 2 s to leave. It shows only in an online session, and it still works while you are dead (mute and leave are all a dead player can touch).

**The roster board** (`player/roster_board.gd`), on a wall in the lobby and the arena, lists the players. A dot lights while someone is heard speaking, and the button beside each other player mutes them for you alone.
