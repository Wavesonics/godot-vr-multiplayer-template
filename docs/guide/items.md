# Items and weapons

Adding grabbable items and making them weapons.

Back to the [README](../../README.md).

## Add an item

Make a scene that inherits `interaction/grabbable.tscn` (like `items/cube/cube.tscn`), give it a collision shape and a mesh, and instance it inside a level scene. Items must be part of the level scene: an item's id is a hash of its path in the level, and a late joiner asks the server for the state of each item it finds in its own copy of the level. An item spawned at runtime would need its own `MultiplayerSpawner` and the same node names on every peer. Set `stealable` to let another player take it from a holder's hand, and `use_interval` to limit how often it can be used.

For game logic, add a child node with a script that connects to the item's `grabbed`, `released` and `used` signals. `used(peer_id)` fires when the holder pulls the trigger: at once on the holder's machine, and on the server and everyone else only after the server has checked the use, so act on it on the server when it changes the world. `items/gun/gun.gd` is a short example of a child that listens to `used`. For an item that changes the world on the server, see the key and door: `items/key/key.gd` (class `DoorKey`, a `Grabbable` with a `key_id`) and `items/door/door.gd`, which the server opens for everyone when a held key with the same `key_id` reaches its lock.

## Add a weapon

Add a `Weapon` node (`items/weapon.gd`) as a child of the item, and something that reports hits through it with `report_hit(victim_peer_id)` on the holder's machine. The server checks each hit before it applies damage. Its three values:

- `damage`: health taken per hit (players have 100).
- `max_range`: metres from the item to the victim, as the server sees them.
- `hit_interval`: least seconds between hits.

Tick `hit_per_use` when each hit must follow a use, like a shot. Tick `hits_holder` when the item can hurt the player holding it: the gun can shoot its holder (its ray passes through the shooter's own body but can hit their head and torso; a muzzle already inside their torso fires out of it, and one inside their head hits it when pointing into it, a gun to the temple, but fires out when aimed away from the face), and a death from it counts as a fall does, with no kill for anyone; the sword, which would keep cutting a holder who carries it at their side, cannot. The `Weapon` listens to `used` from `_enter_tree`, so a sibling that reports hits from `used` must connect in `_ready` or later, as the gun does, to report after the use is recorded. `items/gun/gun.tscn` (a ray on each trigger pull) and `items/sword/sword.tscn` (a blade that hits above a swing speed) are the two examples.
