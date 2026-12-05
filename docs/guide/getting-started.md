# Getting started

Running the template from the editor or the command line, one instance or two, with or without a headset.

Back to the [README](../../README.md).

## Press Play

Open the project in Godot 4.7 and press Play. You stand in the menu room (`levels/menu/menu.tscn`, script `levels/menu/menu_room.gd`). With no headset, the desktop simulator drives the rig (see [Desktop development without a headset](#desktop-development-without-a-headset)). The room holds:

- **Host a game**, a button: you host on port 31000 and move to the lobby as its host. The game is announced on the LAN.
- **The server board** on a wall (`levels/menu/server_board.gd`): the games found, six rows a page. Each row shows the game's name, where it was found (`LAN` or `Public`), its players, and `Full` or `Other version` when it cannot be joined. Touch a row's button to join. LAN games come first. When it has heard no LAN game for 5 s, it says "No LAN games found. Join by address."
- **The join console** (`levels/menu/join_console.gd`): a screen with a name field, an address field, the last five addresses and a virtual keyboard. With your right hand empty, point it at the screen (a laser appears on the screen) and pull the trigger to click. An address is `host`, `host:port`, `[ipv6]` or `[ipv6]:port`; a host name is looked up in the background ("Looking up <name>" on the sign) and fails after 5 s. The name you type is the one you play under, hosting or joining, unless the game was started with `--player=<name>`, which wins; left blank, you are "Player". The fields take keys while you stand within 3.5 m of the console, beyond the pointer's 3 m reach.
- **Snap turn / Smooth turn**, a button that switches how the right stick turns you.
- **List publicly**, a button that is there only when a public list is configured (see [Public server list](networking.md#public-server-list)).
- **Quit**, a lever: pull it to close the game.
- **A notice sign** that says why your last session ended, or that no headset was found.

Joining keeps you in the menu room, with "Connecting to <address>" on the sign, until the server lets you in. An address with nobody answering fails in about 7.5 s, and a refusal (full server, other version) shows its reason; you can try again at once. Whenever a session ends (the host quits, the connection drops, you leave), you come back to the menu room and the sign says why.

## Running two instances

```sh
$GODOT_BIN --path . -- --host --player=Ada
$GODOT_BIN --path . -- --join=127.0.0.1 --player=Bob
```

`--host` and `--join` skip the menu room's buttons: the host goes straight to the lobby, and the joiner waits in the menu room until it is let in. Add `--port=<n>` to both to use a port other than 31000, and `--level=test_room` to the host to start in the test room. `--server` instead of `--host` runs a dedicated server (see [Dedicated server](networking.md#dedicated-server)).

Only one process on a machine can listen for LAN games. Press Play twice and the second instance's board says "Another game on this computer is already listening" until the first one leaves the menu room (it tries again every 2 s). So host from the first instance: once it is in the lobby, the second instance's board hears its game. Or give the second instance `--join=127.0.0.1`, or type the address on its console. Both instances share `user://settings.cfg` (name, mute, turn mode), so give each its own `--player=<name>`.

In the editor and in debug builds a headless run also takes `--menu-level=<id>`, the level it falls back to when its session ends; a release export ignores it.

Project arguments must come after a `--` separator; anything before it is read by the engine and never reaches the game. With no project arguments (plain Play in the editor) a windowed run opens the menu room, and a headless run warns and starts nothing.

From the editor: open Debug > Customize Run Instances, tick Enable Multiple Instances, set the number of instances to 2, tick Override Main Run Args for both, and give them these Launch Arguments:

```
-- --host --player=Ada
-- --join=127.0.0.1 --player=Bob
```

The editor passes these arguments to the engine as typed and adds no separator of its own (this was read from the Godot editor source, not tried in the 4.7.2 editor), so the leading `--` is needed. The same goes for the single-instance Main Run Args in Project Settings (Editor > Run).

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
