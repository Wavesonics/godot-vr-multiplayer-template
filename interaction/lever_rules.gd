class_name LeverRules
extends RefCounted

## A lever's arm in its own space: it pivots at the origin, points up +Y at rest and is pulled
## toward +Z, turning about +X.

## Radians: fully pulled.
const MAX_ANGLE := 1.2
## The angle that counts as a pull, and the one the arm must drop under before the next.
const PULL_ANGLE := 1.0
const REARM_ANGLE := 0.2
## Metres from the handle that a hand still grips it. The server's view of a hand trails the hand
## itself by a few centimetres while it moves.
const GRIP_REACH := 0.3


## The arm angle that points at a hand at `hand_local`, clamped to 0 to MAX_ANGLE.
static func angle_for(hand_local: Vector3) -> float:
	if not hand_local.is_finite():
		return 0.0
	return clampf(atan2(hand_local.z, hand_local.y), 0.0, MAX_ANGLE)


## Where the handle is at `angle`.
static func tip(angle: float, arm_length: float) -> Vector3:
	return Vector3(0, cos(angle), sin(angle)) * arm_length


static func still_gripping(hand_local: Vector3, angle: float, arm_length: float) -> bool:
	return hand_local.is_finite() and hand_local.distance_to(tip(angle, arm_length)) <= GRIP_REACH
