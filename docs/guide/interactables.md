# Interactables

Adding push buttons and levers to a level.

Back to the [README](../../README.md).

## Add a button

Instance `interaction/push_button.tscn` in a level scene and connect its `pressed(peer_id)` signal. Like items, a button must be part of the level scene, so it has the same path on every peer. The toucher's machine notices the touch and asks the server, which checks the fingertip of its own copy of that hand; `pressed` then fires on the server only, so act there. Its exports: `text` (the label), `color`, and `local_only`. From code: `enabled` (on the server this decides whether presses count) and `lit` (brightens the cap, on this peer only). For feedback on every peer, its `Touchable` child, reached with `button.touchable()`, emits `touch_shown(peer_id)` for each accepted press; the cap dip and click are built in. To show what a press changed on every peer, change a property a `MultiplayerSynchronizer` syncs, as the station does with `selected` and `countdown`, or send an RPC that clients accept only from the server, as its `_denied` does with `_from_server()`. `levels/menu/menu_room.gd` (the Host button) and `levels/lobby/level_station.gd` are examples.

A hand resting on a button does not press it again; it has to leave and come back. A button that appears under a resting hand (a level loading, a row redrawn), or that is enabled while a hand rests on it, is ignored until the hand leaves and returns.

Tick `local_only` for a control that belongs to the local player alone: there is no request, and `pressed` fires on the touching machine only. The menu room's `TurnButton`, `player/wrist_panel.gd` and the server board's rows (`levels/menu/server_board.gd`) are examples.

## Add a lever

Instance `interaction/lever.tscn` in a level scene and connect `pulled(peer_id)`, which fires on the server when the arm reaches the pulled angle, and not again until it has dropped back. A player grips the handle with the grip button; the server decides who holds it, and the arm follows the server's view of that hand, so no lever state is sent by a client. `pull_shown(peer_id)` fires on every peer for each pull and `holder_changed(peer_id, hand)` when the holder changes. The arm swings from straight up toward the lever node's +Z, so a pull brings the handle toward a player standing on that side. Untick `enabled` to refuse grips; `arm_length` sets its size. On the server, set `may_grip` to a `Callable` that takes a peer id to choose who may hold it: a grip it refuses fires `grip_refused(peer_id)` on the server, and a holder it stops allowing is let go. The station uses it so only the host holds its lever. Keep grabbable items out of reach of the handle: one grip takes both. The station's `StartLever` and the menu room's `QuitLever` are examples.
