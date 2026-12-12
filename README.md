# VR Multiplayer Template

A Godot 4.7 project template for small multiplayer VR games. Players start in a menu room, host or find a game on the LAN (or on an optional public list), see each other as tracked heads and hands, talk, pass physics objects between them, and fight a round of deathmatch, with every control an object you touch in the world. The plumbing (rig, sessions, voice, networked grabbing) is ordinary project code meant to be read and edited; add levels, items and game modes on top of it.

![The lobby, with the level select station and the item table](screenshots/lobby_station.png)

Quest standalone and PC VR (Windows and Linux via OpenXR) are the targets, with Quest 3 tested on real hardware so far (see [Tested on hardware](#tested-on-hardware)); on a desktop with no headset, an XR simulator drives the same rig from keyboard and mouse.

## Requirements

- Godot 4.7 (developed on 4.7.2), standard build, with the 4.7 export templates for exporting.
- A Meta Quest 3, a PC VR headset (Windows or Linux through SteamVR or another OpenXR runtime), or neither: with no headset the desktop simulator runs the game from the editor. Only the Quest 3 has been tried on real hardware; PC VR is untested.
- For Quest builds: Godot's Android export set up once (Android SDK, Java and a debug keystore in Editor Settings, as Godot's "Exporting for Android" page describes) and `adb` on the path.

## Quick start

In the editor: open the project and press Play. You stand in the menu room, where you host a game, join one from the server board or type an address at the join console. With no headset, the XR simulator drives the rig from keyboard and mouse.

On a Quest: put the headset in developer mode, connect it by USB, change the package name in the "Quest" export preset, then from the project folder:

```sh
export GODOT_BIN=/path/to/Godot_v4.7.2-stable_linux.x86_64
tools/quest.sh all
```

[Getting started](docs/guide/getting-started.md), [Quest](docs/guide/quest.md) and [PC VR](docs/guide/pc-vr.md) cover the details.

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

The code is grouped by feature: `boot/`, `net/`, `player/`, `interaction/`, `items/`, `levels/`, `game_modes/`, `voice/` and `config/`. `test/` mirrors them, `tools/` holds the scripts and `addons/` the addons.

## Guides

### Getting started

Press Play and the menu room opens: host, join from the server board, or join by address at the console. Two instances run side by side from the command line (`--host`, `--join=127.0.0.1`) or from the editor's run instances. Without a headset, the XR simulator drives the rig from keyboard and mouse. See [Getting started](docs/guide/getting-started.md).

### Quest

`tools/quest.sh` builds a debug APK with the "Quest" export preset, installs it, runs it and shows its log. The guide lists the steps, the Android permissions and the settings that matter on Quest (refresh rate, foveation, MSAA, the debug report lines). See [Quest](docs/guide/quest.md).

### PC VR

Export presets for Windows and Linux, OpenXR controller bindings (Touch, Valve Index, Steam Frame, Vive wands, HP Reverb G2, WMR), desktop GPU settings (Forward+, 4x MSAA, foveation off) and mixed sessions with Quest players. See [PC VR](docs/guide/pc-vr.md).

### Controls

Sticks move and turn, grip grabs, trigger uses, A jumps and B crouches. The guide also covers the lobby, the level select station, the arena's round, the wrist panel and the roster board. See [Controls](docs/guide/controls.md).

### Networking

Run a headless dedicated server with `--server`, list games on an optional public server list by setting `repository_url`, and tune or mute the always-on positional voice. See [Networking](docs/guide/networking.md).

### Configuration

`config/game_config.tres` holds the values most games change: name, port, player limit, health, voice, fall damage, jump and crouch. The guide also covers per-level settings, the player's settings file, the collision layers and what teleport locomotion needs. See [Configuration](docs/guide/configuration.md).

### Levels

A level is a scene with a `Level` root and spawn points, registered in `levels/level_registry.tres`; tick `selectable` to offer it at the level select station. See [Levels](docs/guide/levels.md).

### Buttons and levers

Instance `interaction/push_button.tscn` or `interaction/lever.tscn` in a level scene and connect `pressed` or `pulled`, which fire on the server. See [Interactables](docs/guide/interactables.md).

### Items and weapons

An item is a scene inheriting `interaction/grabbable.tscn`, placed in a level scene; a `Weapon` child makes it hurt, with the server checking every hit. See [Items and weapons](docs/guide/items.md).

### Game modes

Extend `GameMode`, override its server-side hooks and call `end_round` to finish; `Deathmatch` is the example. See [Game modes](docs/guide/game-modes.md).

### Testing

`tools/test.sh` runs the GdUnit4 suite in parallel headless processes; `./addons/gdUnit4/runtest.sh` runs one folder or file. See [Testing](docs/guide/testing.md).

## Tested on hardware

On a Quest 3, debug builds start, render, track, get the microphone permission and survive the headset coming off and on. Hosting alone as a player host works, including the station, grabbing, the gun, falls and jumps, at 90 Hz. Anything with two headsets, LAN discovery from a Quest and PC VR are untried; [Quest](docs/guide/quest.md#tested-on-hardware) has the full account.

## Known limitations

- There is no host migration: when a player host leaves, the session ends for everyone.
- A modified client controls its own body (walls, flying, skipping fall damage), and the server does not check the gun's line of sight or the sword's swing speed.
- A Quest host taking the headset off is expected to stop the game for everyone.
- The public server list needs a repository service that does not exist yet.

The full list is in [Known limitations](docs/guide/limitations.md).

## License and credits

The template's own code is under the MIT license (`LICENSE`). Each addon in `addons/` keeps its own license; `addons/README.md` lists the sources and versions.

- [gdUnit4](https://github.com/MikeSchulze/gdUnit4): MIT. Tests only.
- [godot-opus](https://github.com/Godot-Opus/libopus-gdnative): MIT, with [libopus](https://opus-codec.org) under its BSD license.
- [LANServerBroadcast](https://github.com/Darkrock-Studios/LANServerBroadcast): MIT. The copy here includes changes proposed upstream and not yet merged.
- [Godot XR Tools](https://github.com/GodotVR/godot-xr-tools): MIT.
- [Godot OpenXR Vendors](https://github.com/GodotVR/godot_openxr_vendors): MIT for the plugin. Its Meta build (`.bin/android/*/godotopenxr-meta-*.aar`, which the Quest export packs into the APK) is under the Oculus SDK License Agreement (`meta/LICENSE-SDK`), which anyone shipping a Quest app accepts; the OpenXR loader is under Apache 2.0 (`meta/LICENSE-LOADER`). The other vendor folders carry their own licenses.
- [Godot XR Simulator](https://github.com/zoyter/godot-xr-simulator), a fork of [godot-vr-simulator](https://github.com/Cafezinhu/godot-vr-simulator): MIT. Editor runs only.
- `addons/server_repository` is part of this template, under its MIT license.

## 🪨 Dark Rock Studios

[**Dark Rock Studios**](https://darkrock.studio/) is all about building **Free and Open Source Software**.

🐛 Found bugs?  
💡 Have suggestions?  
📚 Want to help translate?  
🎮 Interested in our other apps?  
👉 Join our community of Open Source enthusiasts on [**Discord**](https://discord.gg/49Kj5mMj6d)!
