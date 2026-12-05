# Networking

Dedicated servers, the optional public server list and voice chat.

Back to the [README](../../README.md).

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

The repository service does not exist yet. The client is its own addon, and [`addons/server_repository/README.md`](../../addons/server_repository/README.md) holds the HTTP contract a service must follow.

## Voice

Voice is always on and positional: each player hears the others from their heads, out to `voice_hearing_distance` in `config/game_config.tres`. The mic only sends while it hears something. The project's audio mix rate stays at 48000 Hz (Project Settings > Audio > Driver), the only rate the Opus addon takes. Android ignores it and runs at 44100 Hz, so the capture resamples to 48000 Hz there; the addon's warning about the mix rate on a Quest is expected.

Players mute themselves on the wrist panel and mute others on a roster board. From code, with `session` found by `GameSession.of(node)`: `session.voice.muted = true` mutes yourself, and `session.voice.set_peer_muted(peer_id, true)` mutes another player for you only. There is no voice in the menu room.
