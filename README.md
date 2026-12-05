# VR Multiplayer Template

A Godot 4.7 project template for small multiplayer VR games. Players start in a menu room, host or find a game on the LAN (or on an optional public list), see each other as tracked heads and hands, talk, pass physics objects between them, and fight a round of deathmatch, with every control an object you touch in the world. The plumbing (rig, sessions, voice, networked grabbing) is ordinary project code meant to be read and edited; add levels, items and game modes on top of it.

![The lobby, with the level select station and the item table](screenshots/lobby_station.png)

The Quest is the target and the only headset it has run on so far (see "Tested on hardware"); on a desktop with no headset, an XR simulator drives the same rig from keyboard and mouse.

## Requirements

- Godot 4.7 (developed on 4.7.2), standard build, with the 4.7 export templates for exporting.
- A Meta Quest 3, a PC VR headset, or neither: with no headset the desktop simulator runs the game from the editor. Only the Quest 3 has been tried; PC VR is untested.
- For Quest builds: Godot's Android export set up once (Android SDK, Java and a debug keystore in Editor Settings, as Godot's "Exporting for Android" page describes) and `adb` on the path.

## Press Play

Open the project in Godot 4.7 and press Play. You stand in the menu room (`levels/menu/menu.tscn`, script `levels/menu/menu_room.gd`). With no headset, the desktop simulator drives the rig (see "Desktop development without a headset"). The room holds:

- **Host a game**, a button: you host on port 31000 and move to the lobby as its host. The game is announced on the LAN.
- **The server board** on a wall (`levels/menu/server_board.gd`): the games found, six rows a page. Each row shows the game's name, where it was found (`LAN` or `Public`), its players, and `Full` or `Other version` when it cannot be joined. Touch a row's button to join. LAN games come first. When it has heard no LAN game for 5 s, it says "No LAN games found. Join by address."
- **The join console** (`levels/menu/join_console.gd`): a screen with a name field, an address field, the last five addresses and a virtual keyboard. With your right hand empty, point it at the screen (a laser appears on the screen) and pull the trigger to click. An address is `host`, `host:port`, `[ipv6]` or `[ipv6]:port`; a host name is looked up in the background ("Looking up <name>" on the sign) and fails after 5 s. The name you type is the one you play under, hosting or joining, unless the game was started with `--player=<name>`, which wins; left blank, you are "Player". The fields take keys while you stand within 3.5 m of the console, beyond the pointer's 3 m reach.
- **Snap turn / Smooth turn**, a button that switches how the right stick turns you.
- **List publicly**, a button that is there only when a public list is configured (see below).
- **Quit**, a lever: pull it to close the game.
- **A notice sign** that says why your last session ended, or that no headset was found.

Joining keeps you in the menu room, with "Connecting to <address>" on the sign, until the server lets you in. An address with nobody answering fails in about 7.5 s, and a refusal (full server, other version) shows its reason; you can try again at once. Whenever a session ends (the host quits, the connection drops, you leave), you come back to the menu room and the sign says why.

## Build for Quest

1. Put the headset in developer mode (Meta Horizon phone app, Devices, Developer Mode), connect it by USB, put it on and allow USB debugging. `adb devices` should list it as `device`.
2. Change the package name before you ship anything: Project > Export > Quest > Package > Unique Name is `com.example.vrmultiplayertemplate`. Also set the app's display name there.
3. Build and run, from the project folder:

```sh
export GODOT_BIN=/path/to/Godot_v4.7.2-stable_linux.x86_64
tools/quest.sh all
```

`tools/quest.sh` takes `build` (a debug APK with the "Quest" export preset, to `build/quest/template.apk`), `install`, `run`, `log` (the app's Godot log lines) or `all` (the four in order). The preset uses Godot's Gradle build, so it needs the Android build template in `android/`: `build` installs it when it is missing, and the editor offers Project > Install Android Build Template when you export from there. With two headsets connected, set `ANDROID_SERIAL` to the one to use. It is a bash script; without bash, export from the editor (Project > Export, preset "Quest") and install with `adb install -r`.

The preset is arm64 only, enables the Meta plugin of the Godot OpenXR Vendors addon, and signs with the debug keystore; add your own release keystore for a release export. It asks for these Android permissions:

- `RECORD_AUDIO`: voice chat. The game asks for it at start. If it is denied, the menu room's sign says "Microphone is off: others cannot hear you" and everything else works.
- `INTERNET`: all networking (ENet, LAN discovery, the public list).
- `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE` and `CHANGE_WIFI_MULTICAST_STATE`: unused today. Some Android devices only deliver LAN broadcasts to an app that holds a Wi-Fi multicast lock, which needs an Android plugin and these permissions; they are kept so such a plugin can be added if LAN discovery from a Quest needs one. Untick them if you do not want them; nothing else changes.

All but `RECORD_AUDIO` are granted at install without a prompt.

Settings that matter on Quest:

- Physics runs at the headset's refresh rate (72, 90 or 120 Hz), and the game asks for 90 Hz (`preferred_refresh_rate` in `config/game_config.tres`). A run without a headset and a dedicated server stay at 60. Nothing in the rules depends on the tick rate.
- Foveated rendering is on at level high (`xr/openxr/foveation_level`), not dynamic. MSAA is off on Android (`anti_aliasing/quality/msaa_3d.android=0`) and 2x elsewhere. On a Quest 3, foveation and MSAA together leave the view flat gray after the headset is taken off and put back on, so pick one: to use MSAA on Quest, turn foveation off.
- In debug builds the log shows a `DEVICE_REPORT` line 5 s and again 20 s after start (platform, renderer, refresh and physics rates, the preferred rate, the refresh rates the headset offered, the one the game asked for and when, a log of each refresh rate step, whether Opus loaded, the microphone permission, LAN state). A debug build on the Quest also prints a `FRAME_REPORT` line every 10 s (frame and physics times, player count); any other run prints it only when started with `--frame-report`. Runs that print it also print a `FALL_REPORT` line for each landing the host judges (drop, timing, landing speed, health after). `tools/quest.sh log` shows them.

## In a session

**Controls**: the left stick moves and the right stick turns (snap or smooth, switched in the menu room). Grip grabs, trigger uses what you hold. An empty hand outlines the item its grip would take, and the controller gives a short pulse once the server confirms a grab. A on the right controller jumps and B toggles a crouch, for playing seated or when you cannot bend down; crouching in person works too. Developers can turn jump and crouch off in `config/game_config.tres` (see "Tuning").

The lobby (`levels/lobby/lobby.tscn`) has a table with a cube, a gun, a sword and a key, a second cube on the floor, and an inner wall with a door the key opens (a `DoorKey` held at the door's lock). Damage is on, so you can fight there; dying just respawns you.

**The level select station** (`levels/lobby/level_station.gd`) is a console with one button per level on offer and a start lever. The host presses a level's button (it lights up for everyone) and pulls the lever: a 3 second countdown, beeped for everyone, then everyone moves to that level. Only the host's presses count and only the host can hold the lever: anyone else's press or grip shows "Host only", under the count while one runs. On a dedicated server the host is the first player in.

The arena (`levels/arena/arena.tscn`) plays a deathmatch: the first to 5 kills wins, or the leader after 5 minutes. The scoreboard on the wall shows the result, and 6 seconds later everyone is back in the lobby. The test room (`--level=test_room`) has a quick deathmatch that ends at the first kill, plus a test button and lever.

**The wrist panel** (`player/wrist_panel.gd`) sits on the inside of your left wrist; touch it with the fingertip of your right hand. It shows your health, amber at half or less and red at a quarter or less. Mute turns your microphone off and on, and the choice is saved. Leave asks again: touch it a second time within 2 s to leave. It shows only in an online session, and it still works while you are dead (mute and leave are all a dead player can touch).

**The roster board** (`player/roster_board.gd`), on a wall in the lobby and the arena, lists the players. A dot lights while someone is heard speaking, and the button beside each other player mutes them for you alone.

## What is in it

- Sessions: host from the menu room (a player host), run a dedicated server (`--server`), or join (`--join=<address>`, the board or the console). The server keeps the roster, refuses peers over the player limit or on another protocol version, picks a host player, and sends every player back to the menu room with a reason when a session ends.
- Levels: the menu room, a lobby, an arena and a test room, greybox all. The server switches levels for everyone; late joiners load the current one and see every item, door, lever and station where it is.
- Players: a tracked head and hands, seen by others as a simple avatar with a name tag. Jump and a crouch button. Health, death and respawn.
- Items: two cubes, a key that opens a door, a sword and a gun. Grip grabs with either hand, the other hand can take over, letting go throws, trigger uses. The server decides who holds what. A free item at rest sends nothing, and a moving one is smoothed on clients.
- In-world controls: push buttons, levers, the level select station, the wrist panel, the roster board, the server board and the join console.
- Always-on positional voice chat (Opus).
- A game mode base, a deathmatch with a scoreboard, and the round loop: play, show the result, return to the lobby.
- LAN discovery, joining by address, an optional public server list, a settings file, fall damage.
- Unit tests (GdUnit4) for the rules and the network protocol, run at 60, 72, 90 and 120 Hz where the tick rate matters, and a script check of `tools/quest.sh`.

## Tested on hardware

On a Quest 3, a person has run debug builds of the template: the app starts and the menu room renders, tracking works, the microphone permission prompt appears and can be granted, and the view survives taking the headset off and putting it back on. Hosting alone as a player host works: the Host button, the level select station and its lever, grabbing with the outline and the grab pulse, the gun (including on its holder), falls and jumps with their damage, and the health number on the wrist panel. It runs at 90 Hz: the game asks for it as the session begins, becomes visible and gains focus, and again after a change away from 90, and the `DEVICE_REPORT` line logs each step.

Not yet tried on a headset: the rest of a single-headset session (typing at the console, the wrist panel's Mute and Leave, readability of every sign, comfort), microphone capture, staying in a session across taking the headset off and putting it back on, anything with two headsets, voice between headsets, finding games on the LAN from a Quest, and hosting from a Quest under load. The Quest 2, Quest Pro and Quest 3S are listed in the app's manifest but untested. No PC VR headset has been tried. The desktop XR simulator has been tried for moving and turning only. Everything else is checked only by headless unit tests.

## Running two instances

```sh
$GODOT_BIN --path . -- --host --player=Ada
$GODOT_BIN --path . -- --join=127.0.0.1 --player=Bob
```

`--host` and `--join` skip the menu room's buttons: the host goes straight to the lobby, and the joiner waits in the menu room until it is let in. Add `--port=<n>` to both to use a port other than 31000, and `--level=test_room` to the host to start in the test room. `--server` instead of `--host` runs a dedicated server (see below).

Only one process on a machine can listen for LAN games. Press Play twice and the second instance's board says "Another game on this computer is already listening" until the first one leaves the menu room (it tries again every 2 s). So host from the first instance: once it is in the lobby, the second instance's board hears its game. Or give the second instance `--join=127.0.0.1`, or type the address on its console. Both instances share `user://settings.cfg` (name, mute, turn mode), so give each its own `--player=<name>`.

In the editor and in debug builds a headless run also takes `--menu-level=<id>`, the level it falls back to when its session ends; a release export ignores it.

Project arguments must come after a `--` separator; anything before it is read by the engine and never reaches the game. With no project arguments (plain Play in the editor) a windowed run opens the menu room, and a headless run warns and starts nothing.

From the editor: open Debug > Customize Run Instances, tick Enable Multiple Instances, set the number of instances to 2, tick Override Main Run Args for both, and give them these Launch Arguments:

```
-- --host --player=Ada
-- --join=127.0.0.1 --player=Bob
```

The editor passes these arguments to the engine as typed and adds no separator of its own (this was read from the Godot editor source, not tried in the 4.7.2 editor), so the leading `--` is needed. The same goes for the single-instance Main Run Args in Project Settings (Editor > Run).

## Dedicated server

```sh
$GODOT_BIN --headless --path . -- --server --port=31000 --name="Friday game" --public
```

A dedicated server has no player of its own; the first player in is the host and runs the station. Its arguments:

- `--port=<n>`: the port to listen on (default `default_port` in `config/game_config.tres`, 31000).
- `--name=<text>`: the name the board shows. Blank means the game's name (`game_name`) on a dedicated server, and "<host player's name>'s game" on a player host.
- `--public`: list the game on the public server list. Does nothing while `repository_url` is blank.
- `--nolan`: do not announce the game on the LAN.
- `--level=<id>` and `--max-players=<n>` work here too.
- `--frame-report`: print a `FRAME_REPORT` line every 10 s (frame and physics times, player count), in any build and on any platform. A debug build on the Quest prints it without the flag.

A build exported with the `dedicated_server` feature tag is always a dedicated server, whatever its arguments. A windowed `--server` starts no XR.

## Public server list

Off by default: `repository_url` in `config/game_config.tres` is blank, so the board shows LAN games only, the menu room has no "List publicly" button and `--public` does nothing. Set it to a repository service's base url and:

- the board also fetches the public list every 10 s, below the LAN games;
- "List publicly" in the menu room lists a game you then host from there, and `--public` lists a game started with `--server` or `--host`.
- a failed fetch keeps the last public games on the board; a second failure in a row empties them.

A listing does not get anyone through NAT. Players can join only a server they can reach, so it is practical for dedicated servers and for hosts who forward their port. A listed game publishes its name, port, protocol version and player counts, nothing else about the players; the name, unless `--name` sets one, includes the hosting player's name. A public entry must give a literal IP address, so a press never looks up a name the repository chose, and one that is loopback, unspecified (`0.0.0.0`, `::`) or broadcast is dropped.

The repository service does not exist yet. The client is its own addon, and `addons/server_repository/README.md` holds the HTTP contract a service must follow.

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

## Running tests

Tests use [gdUnit4](https://github.com/MikeSchulze/gdUnit4) and live in `test/`, mirroring the feature folders.

```sh
export GODOT_BIN=/path/to/Godot_v4.7.2-stable_linux.x86_64
tools/test.sh        # the whole suite, 4 processes at once (tools/test.sh <jobs> for 1 to 8)
```

Most network tests wait on real time, so `tools/test.sh` splits the test files into groups balanced by the times in `tools/test_times.txt` and runs each group as its own headless gdUnit4 process with its own ports, `user://` folder and report folder (`reports/test_sh/group_<n>/`). Tests keep the local XR rig in headless runs (`Player.keep_rig_headless`), so headless runs take the same rig paths as a windowed run. One check has a windowed half no headless run reaches: the voice devices default in `test/net/session_test.gd` (on with a display); `./addons/gdUnit4/runtest.sh` on a machine with a display runs windowed and covers it. It prints one combined summary and the failing tests, and exits non-zero if any group failed, crashed or skipped a case, or if a file ran a different number of cases than `tools/test_times.txt` lists. Ctrl-C stops every process it started. Only one run at a time: a second one stops at once with a message. After adding or changing tests, refresh the times and counts from a passing run with `tools/test.sh --times >tools/test_times.txt`; it refuses the reports of a run with a crashed group or a failed, erroring or skipped case (a run that failed only its case counts is fine).

One folder or file in one process (the `--import` run registers class names on a fresh checkout; `tools/test.sh` does it for you):

```sh
$GODOT_BIN --headless --path . --import
./addons/gdUnit4/runtest.sh -a test/net
```

`test/interaction/grab_ordering_test.gd` checks the grab rules under 30 randomized orderings of requests and replies. Set `GRAB_FUZZ_SEQUENCES` to run more (200 takes about 3.5 minutes), and `GRAB_ORDER_SEED` to change the base seed:

```sh
GRAB_FUZZ_SEQUENCES=200 ./addons/gdUnit4/runtest.sh -a test/interaction/grab_ordering_test.gd
```

The test runner stops a suite at its first failing test; add `-c` to run every test regardless.

Test ports: every port a test uses is a base port from 32100 to 35400 plus `TEST_PORT_OFFSET` (from -30000 to 29000), which defaults to -20000 so the tests stay below Linux's ephemeral port range (32768 to 60999), where another program's socket can take a test's port. To run a second copy of a suite beside another, give it its own offset (`tools/test.sh` does this per group):

```sh
TEST_PORT_OFFSET=-16000 ./addons/gdUnit4/runtest.sh -a test/net
```

`test/tools/quest_sh_test.sh` checks `tools/quest.sh` against a fake Godot and a fake `adb`, and `test/tools/test_sh_test.sh` checks `tools/test.sh` against a fake Godot; run them directly. They exit non-zero and print FAIL lines when a check fails.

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

## Add a level

1. Make a scene whose root node uses `levels/level.gd` (class `Level`). Give it a floor, and a `SpawnPoints` node with one `Marker3D` child per spawn point, facing where players should look.
2. Add a `LevelEntry` for it to `levels/level_registry.tres`, with an `id` and its `scene_path`. The first entry is the default level.
3. Start in it with `--level=<id>` on the server, or switch everyone to it on the server with `GameSession.of(self).change_level(&"<id>")` from any node in the session.

A new `LevelEntry` has `selectable` ticked, so the level shows on the station; untick it for a level that should not be offered there.

Untick `damage_enabled` on the level's root to make it safe. `kill_plane_y` on the root (default -20) is the height below which the server puts a living player back at their spawn point, unhurt and with no death counted; a dead player with no respawn coming is placed there once, still dead. To play a round there, add a game mode as a direct child of the root (see below). Add `player/roster_board.tscn` to a wall so players can mute each other there. `levels/arena/arena.tscn` is a complete example.

## Add a level to the station

The station offers every entry of `levels/level_registry.tres` whose `selectable` is ticked and that has an `id` and a `scene_path`, in registry order, up to six (`StationRules.MAX_LEVELS`). Each button's sign shows the entry's `display_name`, and its `preview` texture when it has one. The lobby, test room and menu room are entries with `selectable` unticked. So adding a level to the station is steps 1 and 2 above with `selectable` ticked; give the level a game mode if it should play a round.

## Add a button

Instance `interaction/push_button.tscn` in a level scene and connect its `pressed(peer_id)` signal. Like items, a button must be part of the level scene, so it has the same path on every peer. The toucher's machine notices the touch and asks the server, which checks the fingertip of its own copy of that hand; `pressed` then fires on the server only, so act there. Its exports: `text` (the label), `color`, and `local_only`. From code: `enabled` (on the server this decides whether presses count) and `lit` (brightens the cap, on this peer only). For feedback on every peer, its `Touchable` child, reached with `button.touchable()`, emits `touch_shown(peer_id)` for each accepted press; the cap dip and click are built in. To show what a press changed on every peer, change a property a `MultiplayerSynchronizer` syncs, as the station does with `selected` and `countdown`, or send an RPC that clients accept only from the server, as its `_denied` does with `_from_server()`. `levels/menu/menu_room.gd` (the Host button) and `levels/lobby/level_station.gd` are examples.

A hand resting on a button does not press it again; it has to leave and come back. A button that appears under a resting hand (a level loading, a row redrawn), or that is enabled while a hand rests on it, is ignored until the hand leaves and returns.

Tick `local_only` for a control that belongs to the local player alone: there is no request, and `pressed` fires on the touching machine only. The menu room's `TurnButton`, `player/wrist_panel.gd` and the server board's rows (`levels/menu/server_board.gd`) are examples.

## Add a lever

Instance `interaction/lever.tscn` in a level scene and connect `pulled(peer_id)`, which fires on the server when the arm reaches the pulled angle, and not again until it has dropped back. A player grips the handle with the grip button; the server decides who holds it, and the arm follows the server's view of that hand, so no lever state is sent by a client. `pull_shown(peer_id)` fires on every peer for each pull and `holder_changed(peer_id, hand)` when the holder changes. The arm swings from straight up toward the lever node's +Z, so a pull brings the handle toward a player standing on that side. Untick `enabled` to refuse grips; `arm_length` sets its size. On the server, set `may_grip` to a `Callable` that takes a peer id to choose who may hold it: a grip it refuses fires `grip_refused(peer_id)` on the server, and a holder it stops allowing is let go. The station uses it so only the host holds its lever. Keep grabbable items out of reach of the handle: one grip takes both. The station's `StartLever` and the menu room's `QuitLever` are examples.

## Add an item

Make a scene that inherits `interaction/grabbable.tscn` (like `items/cube/cube.tscn`), give it a collision shape and a mesh, and instance it inside a level scene. Items must be part of the level scene: an item's id is a hash of its path in the level, and a late joiner asks the server for the state of each item it finds in its own copy of the level. An item spawned at runtime would need its own `MultiplayerSpawner` and the same node names on every peer. Set `stealable` to let another player take it from a holder's hand, and `use_interval` to limit how often it can be used.

For game logic, add a child node with a script that connects to the item's `grabbed`, `released` and `used` signals. `used(peer_id)` fires when the holder pulls the trigger: at once on the holder's machine, and on the server and everyone else only after the server has checked the use, so act on it on the server when it changes the world. `items/gun/gun.gd` is a short example of a child that listens to `used`. For an item that changes the world on the server, see the key and door: `items/key/key.gd` (class `DoorKey`, a `Grabbable` with a `key_id`) and `items/door/door.gd`, which the server opens for everyone when a held key with the same `key_id` reaches its lock.

## Add a weapon

Add a `Weapon` node (`items/weapon.gd`) as a child of the item, and something that reports hits through it with `report_hit(victim_peer_id)` on the holder's machine. The server checks each hit before it applies damage. Its three values:

- `damage`: health taken per hit (players have 100).
- `max_range`: metres from the item to the victim, as the server sees them.
- `hit_interval`: least seconds between hits.

Tick `hit_per_use` when each hit must follow a use, like a shot. Tick `hits_holder` when the item can hurt the player holding it: the gun can shoot its holder (its ray passes through the shooter's own body but can hit their head and torso; a muzzle already inside their torso fires out of it, and one inside their head hits it when pointing into it, a gun to the temple, but fires out when aimed away from the face), and a death from it counts as a fall does, with no kill for anyone; the sword, which would keep cutting a holder who carries it at their side, cannot. The `Weapon` listens to `used` from `_enter_tree`, so a sibling that reports hits from `used` must connect in `_ready` or later, as the gun does, to report after the use is recorded. `items/gun/gun.tscn` (a ray on each trigger pull) and `items/sword/sword.tscn` (a blade that hits above a swing speed) are the two examples.

## Collision layers

- 1: the world and free items.
- 17: held items (`Grabbable.HELD_LAYER`, outside the player body's mask, so a held item never pushes its holder).
- 18: player hurtboxes (`Hurtbox.LAYER`).
- 19: touchables, the spots buttons are pressed at (`Touchable.LAYER`).
- 20: XR Tools' player body.
- 21: XR Tools' pointable panels, such as the join console's screen.

The gun's ray hits only layers 1 and 18, so it shoots through geometry on any other layer. It can hit its holder's own hurtboxes, never the rest of their body. The right hand's pointer stops at layers 1 and 21, so it never clicks a panel through a wall.

## Teleport locomotion

The server does not trust a player's reach for 0.5 s after their head jumps more than 2 m. XR Tools teleport locomotion would trip that check, leaving the player unable to grab, press, pull or hit for 0.5 s after each teleport, unless the server is first told where they will land with `Player.expect_jump(to)`, called on the server. A client has no way to ask the server for that yet (see "Known limitations").

## Add a game mode

Extend `GameMode` (`game_modes/game_mode.gd`), make a scene inheriting `game_modes/game_mode.tscn` with your script, and add it as a direct child of a level. Override any of the four hooks, which run on the server only:

- `_round_started()`: once, after the level and its players exist.
- `_player_joined(info)`: a player joined mid-round.
- `_player_died(victim, killer)`: kills and deaths are already counted on each `PlayerInfo`. A fall is a death by the player's own hand, so `killer` equals `victim`.
- `_tick(delta)`: each physics frame while the round plays.

Call `end_round(winner_peer, text)` to finish: everyone sees the text, damage turns off, and after `result_seconds` the server loads `return_level` (the lobby when blank or unknown). `scores()` gives each player's kills, and `seconds_left` is synced for a clock; leave it at `NO_CLOCK` for a round without one and the scoreboard shows none. In `Deathmatch`, a `kill_limit` or `round_seconds` of 0 means no such limit. Add `game_modes/scoreboard.tscn` to a wall to show it all. `game_modes/deathmatch/deathmatch.gd` is the example, in about 40 lines.

Every death schedules a respawn `respawn_delay` seconds later (`config/game_config.tres`), and there is no setting to turn respawns off: a mode without respawns (last player standing, limited lives) has to change `Lives._kill` in `player/lives.gd`.

Joining a game replaces the tree's `MultiplayerAPI`, so a node that lives across sessions and connects to `multiplayer.peer_connected` and the like once in `_ready` stops hearing them after a join. Listen to the session's own `player_joined`, `player_left` and `session_started` signals instead (`GameSession.of(node)`).

## Voice

Voice is always on and positional: each player hears the others from their heads, out to `voice_hearing_distance` in `config/game_config.tres`. The mic only sends while it hears something. The project's audio mix rate stays at 48000 Hz (Project Settings > Audio > Driver), the only rate the Opus addon takes. Android ignores it and runs at 44100 Hz, so the capture resamples to 48000 Hz there; the addon's warning about the mix rate on a Quest is expected.

Players mute themselves on the wrist panel and mute others on a roster board. From code, with `session` found by `GameSession.of(node)`: `session.voice.muted = true` mutes yourself, and `session.voice.set_peer_muted(peer_id, true)` mutes another player for you only. There is no voice in the menu room.

## Desktop development without a headset

When OpenXR cannot start (no headset runtime), a windowed run logs a warning and drives the same player rig from keyboard and mouse with the vendored XR simulator. The simulator only runs from an editor build of Godot (the `editor` feature), so exported builds without a headset run without XR. Headless instances start neither.

```sh
$GODOT_BIN --path . -- --host --player=Ada
```

Simulator controls:

- Mouse turns the head; scroll raises or lowers it. `Esc` releases the cursor; click to capture it again.
- `WASD` is the left stick (move), arrow keys the right stick (turn).
- Hold `Q` for the left controller, `E` for the right. While held: mouse moves it, scroll moves it nearer or farther, `Shift` plus mouse rotates it, `Shift` plus scroll rolls it, left click is trigger, right click is grip.
- To grab a cube, hold `E` (or `Q`), move the hand onto the cube, and hold right click; release right click to drop or throw it, left click while holding uses it.
- To press a button, hold `E` and move the hand until its fingertip, just ahead of the hand, meets the cap. To pull a lever, put the hand on its handle, hold right click and move the hand.
- At the join console, hold `E`, aim the right hand at the screen and left click to click.
- With a controller held, keys press buttons (with `E`, `2` jumps and `1` toggles the crouch): `1` by_button, `2` ax_button, `3` by_touch, `4` ax_touch, `5` trigger_touch, `6` grip_touch, `7` secondary_click, `8` secondary_touch, `-` primary_click, `=` primary_touch, `Enter` menu_button.

## Known limitations

What a modified (cheating) client can and cannot do:

- The server checks every request against its own view: a modified client cannot take an item from another player's hand (unless the item is `stealable`), grab, press or pull beyond reach, hit harder, farther or more often than the weapon allows, act on a level it is not in, run the station unless it is the host, or change anyone's health, score or roster entry.
- It controls its own body, so it can walk through walls, fly or teleport (a head jump of more than 2 m only costs it reach for 0.5 s), and skip fall damage by sending no poses while it falls.
- It can report any head height, so turning jump or crouch off in the config only removes the buttons from honest clients: the server cannot tell a button crouch from a real one, or a jump from a step up. A head reported low makes the head's hit volume low with it, but the torso's hit volume keeps its centre at least 0.3 m above the floor under the head, so a player lying on the floor can still be hit there. A head reported below the floor has no floor under it, so both hit volumes sink with it.
- The server does not check the gun's line of sight or the sword's swing speed, so a modified client can shoot through walls and hit with a sword without swinging, within the weapon's range and rate.
- Two cooperating modified clients can drop an item where they like, because a holder who leaves or dies drops it where they last said it was, and can pass a `stealable` item beyond reach the same way.

Everything else:

- There is no host migration: when a player host leaves, the session ends for everyone.
- Taking a Quest headset off is expected to pause the app (Android's pause and resume), which nobody has verified yet; the next three items follow from that and have not been observed.
- A Quest host taking the headset off is expected to stop the game for everyone: the server pauses with it, and after 10 to 20 s the other players are sent to the menu room with "The host ended the session." A dedicated server or a desktop host does not have this.
- A client paused for less than 10 s stays in. Paused for 10 to 20 s, it probes the server with short timeouts on resume: if the server is still there the session carries on, and if the server dropped it, it is back in the menu room within about 5 s with "The game was paused too long, and the server let you go." Paused for more than 20 s, it leaves at once with that reason.
- On resume, voice captured or buffered before the pause is dropped, but packets that queued up in the network during the pause can still play, up to 0.2 s of old speech per speaker.
- OpenXR's `session_loss_pending` (the runtime asking the app to end its XR session) is not handled.
- Server-side trigger volumes cannot see remote players (their bodies have no collider on the server); the station and the other controls use touch instead.
- A client cannot ask the server to forgive a teleport, so XR Tools teleport locomotion costs the player 0.5 s of reach after each teleport (see "Teleport locomotion").
- A room-scale player whose head starts more than 3 m from their spawn point stays at the spawn point in the server's view for up to 1 s, then loses reach for 0.5 s.
- The template sends a fixed, small amount of unreliable data per player (poses, item sync, voice) and does not back off on a congested link: ENet's packet throttle is turned off, because a peer that stalls would otherwise lose every unreliable packet for up to a second.
- Level loading is synchronous: a peer loading a level freezes until it is done. The server gives a joining or loading peer a long timeout, so a slow load does not drop it.
- If a Quest does not receive LAN broadcasts, its board shows no LAN games and, after 5 s, "No LAN games found. Join by address."; joining by address still works.
- A headless `--join` to a host name looks the name up on the main thread; the menu's joins look it up in the background.
- Fall damage reads a little low when the server receives few pose updates from the falling player (a 4 m fall read 7.45 m/s at 9 updates a second).
- Remote clients take slightly less fall damage than a host for the same fall, since their poses reach the server about 20 times a second.
- The public server list needs a repository service that does not exist yet; `addons/server_repository/README.md` holds the contract one must follow.
- Updating godot-xr-tools may need matching changes here: the join console mirrors the node tree of its 2D-in-3D viewport scene, and some tests reach into its internals.
- On Quest, foveation and MSAA cannot be used together (see "Build for Quest").
- Nothing has been tested on a PC VR headset yet.

## Planned

Phase 5, planned and not built: PC VR through SteamVR (a Windows export preset, controller bindings beyond Touch, desktop GPU settings, mixed sessions with Quest players), then the Steam Frame as a streamed PC VR headset. Running standalone on the Steam Frame is shelved.

## License and credits

The template's own code is under the MIT license (`LICENSE`). Each addon in `addons/` keeps its own license; `addons/README.md` lists the sources and versions.

- [gdUnit4](https://github.com/MikeSchulze/gdUnit4): MIT. Tests only.
- [godot-opus](https://github.com/Godot-Opus/libopus-gdnative): MIT, with [libopus](https://opus-codec.org) under its BSD license.
- [LANServerBroadcast](https://github.com/Darkrock-Studios/LANServerBroadcast): MIT. The copy here includes changes proposed upstream and not yet merged.
- [Godot XR Tools](https://github.com/GodotVR/godot-xr-tools): MIT.
- [Godot OpenXR Vendors](https://github.com/GodotVR/godot_openxr_vendors): MIT for the plugin. Its Meta build (`.bin/android/*/godotopenxr-meta-*.aar`, which the Quest export packs into the APK) is under the Oculus SDK License Agreement (`meta/LICENSE-SDK`), which anyone shipping a Quest app accepts; the OpenXR loader is under Apache 2.0 (`meta/LICENSE-LOADER`). The other vendor folders carry their own licenses.
- [Godot XR Simulator](https://github.com/zoyter/godot-xr-simulator), a fork of [godot-vr-simulator](https://github.com/Cafezinhu/godot-vr-simulator): MIT. Editor runs only.
- `addons/server_repository` is part of this template, under its MIT license.
