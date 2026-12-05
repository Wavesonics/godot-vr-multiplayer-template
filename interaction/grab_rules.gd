class_name GrabRules
extends RefCounted

## Server-side checks on what a peer reports about the item it grabs or throws.

const REACH := 1.0
const MAX_LINEAR_SPEED := 20.0
const MAX_ANGULAR_SPEED := 30.0


static func in_reach(hand: Vector3, item: Vector3) -> bool:
	return hand.is_finite() and item.is_finite() and hand.distance_to(item) <= REACH


## The reported transform if it is near the holder's hand, otherwise `fallback`. Scale is dropped.
static func release_transform(reported: Transform3D, hand: Vector3, fallback: Transform3D) -> Transform3D:
	var cleaned := reported.orthonormalized()
	if cleaned.is_finite() and is_equal_approx(cleaned.basis.determinant(), 1.0) and in_reach(hand, cleaned.origin):
		return cleaned
	return fallback


static func clamp_speed(velocity: Vector3, max_speed: float) -> Vector3:
	if not velocity.is_finite():
		return Vector3.ZERO
	return velocity.limit_length(max_speed)
