class_name GrabArbiter
extends RefCounted

## Item ids are never 0, which marks an empty hand or a free item.

var _holder: Dictionary[int, int] = {}
var _hand: Dictionary[int, int] = {}
var _item_at: Dictionary[Vector2i, int] = {}


func request(item_id: int, peer: int, hand: int, stealable: bool) -> bool:
	if item_id == 0 or peer == 0 or (hand != 0 and hand != 1):
		return false
	var in_hand := item_in_hand(peer, hand)
	if in_hand == item_id:
		return true
	if in_hand != 0:
		return false
	var holder := holder_of(item_id)
	if holder != 0 and holder != peer and not stealable:
		return false
	if holder != 0:
		_item_at.erase(Vector2i(holder, _hand[item_id]))
	_holder[item_id] = peer
	_hand[item_id] = hand
	_item_at[Vector2i(peer, hand)] = item_id
	return true


func release(item_id: int, peer: int) -> bool:
	if holder_of(item_id) != peer or peer == 0:
		return false
	_item_at.erase(Vector2i(peer, _hand[item_id]))
	_holder.erase(item_id)
	_hand.erase(item_id)
	return true


func release_all_for(peer: int) -> Array[int]:
	var dropped: Array[int] = []
	for item_id: int in _holder:
		if _holder[item_id] == peer:
			dropped.append(item_id)
	dropped.sort()
	for item_id: int in dropped:
		release(item_id, peer)
	return dropped


func holder_of(item_id: int) -> int:
	return _holder.get(item_id, 0)


func hand_of(item_id: int) -> int:
	return _hand.get(item_id, -1)


func item_in_hand(peer: int, hand: int) -> int:
	return _item_at.get(Vector2i(peer, hand), 0)


func clear() -> void:
	_holder.clear()
	_hand.clear()
	_item_at.clear()
