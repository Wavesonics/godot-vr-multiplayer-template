# Known limitations

What the template does not do or has not verified, and what a modified client can get away with.

Back to the [README](../../README.md).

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
- A client cannot ask the server to forgive a teleport, so XR Tools teleport locomotion costs the player 0.5 s of reach after each teleport (see [Teleport locomotion](configuration.md#teleport-locomotion)).
- A room-scale player whose head starts more than 3 m from their spawn point stays at the spawn point in the server's view for up to 1 s, then loses reach for 0.5 s.
- The template sends a fixed, small amount of unreliable data per player (poses, item sync, voice) and does not back off on a congested link: ENet's packet throttle is turned off, because a peer that stalls would otherwise lose every unreliable packet for up to a second.
- Level loading is synchronous: a peer loading a level freezes until it is done. The server gives a joining or loading peer a long timeout, so a slow load does not drop it.
- If a Quest does not receive LAN broadcasts, its board shows no LAN games and, after 5 s, "No LAN games found. Join by address."; joining by address still works.
- A headless `--join` to a host name looks the name up on the main thread; the menu's joins look it up in the background.
- Fall damage reads a little low when the server receives few pose updates from the falling player (a 4 m fall read 7.45 m/s at 9 updates a second).
- Remote clients take slightly less fall damage than a host for the same fall, since their poses reach the server about 20 times a second.
- The public server list needs a repository service that does not exist yet; [`addons/server_repository/README.md`](../../addons/server_repository/README.md) holds the contract one must follow.
- Updating godot-xr-tools may need matching changes here: the join console mirrors the node tree of its 2D-in-3D viewport scene, and some tests reach into its internals.
- On Quest, foveation and MSAA cannot be used together (see [Build for Quest](quest.md#build-for-quest)).
- Nothing has been tested on a PC VR headset yet.
