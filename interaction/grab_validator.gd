class_name GrabValidator
extends RefCounted

## Server-side checks of one item's grab, release and use requests. Uses the session's arbiter and
## the server's own view of the players' hands, never what the requester says about itself.

var _item: Grabbable
var _session: GameSession


func _init(item: Grabbable, session: GameSession) -> void:
	_item = item
	_session = session


## Records the grab in the arbiter if the requester is alive, its reach is trusted, its hand is near
## the item and the arbiter allows it.
func grab(peer: int, hand: int) -> bool:
	var body := _body(peer)
	var info := _session.get_player(peer)
	if body == null or info == null or (hand != 0 and hand != 1):
		return false
	if not info.alive or not body.reach_trusted():
		return false
	if not GrabRules.in_reach(body.hand(hand).global_position, _item.global_position):
		return false
	return _session.grabs.request(_item.item_id(), peer, hand, _item.stealable)


## Where the item should be let go: `at` if the holder's hand is near it, else held_transform().
## Call before release(), while the arbiter still knows the hand.
func release_transform(at: Transform3D) -> Transform3D:
	var held := held_transform()
	var fallback := held if held.is_finite() else _item.finite_transform()
	return GrabRules.release_transform(at, held.origin, fallback)


## The holder's hand as the server sees it, which is within arm's reach of the holder's head. The
## item's own transform is not used: while the item is held its holder syncs it, so between that
## sync and the item's next physics step it is wherever the holder claims. Not finite when nobody
## holds the item or the holder has no body.
func held_transform() -> Transform3D:
	var unknown := Transform3D(Basis.IDENTITY, Vector3.INF)
	var item_id := _item.item_id()
	var body := _body(_session.grabs.holder_of(item_id))
	var hand := _session.grabs.hand_of(item_id)
	if body == null or hand < 0:
		return unknown
	var pose := body.hand(hand).global_transform
	return pose if pose.is_finite() else unknown


## Frees the item in the arbiter. False if `peer` does not hold it in `hand`.
func release(peer: int, hand: int) -> bool:
	if _session.grabs.hand_of(_item.item_id()) != hand:
		return false
	return _session.grabs.release(_item.item_id(), peer)


func may_use(peer: int) -> bool:
	return peer != 0 and _session.grabs.holder_of(_item.item_id()) == peer


func _body(peer: int) -> Player:
	return _session.get_body(peer)
