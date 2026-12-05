class_name PoseRules
extends RefCounted

## Server-side checks on the head and hand poses a peer reports.

const ARM_REACH := 1.2
const MAX_HEAD_STEP := 2.0
## Seconds a peer's reach is not trusted after its head jumps.
const JUMP_PENALTY := 0.5
## How much farther than MAX_HEAD_STEP from the expected feet an expected jump may land.
const LANDING_SLACK := 1.0


## A received axis shorter than this, squared, has no direction to keep.
const MIN_AXIS_LENGTH_SQUARED := 1e-12
## Below this, the received axes, scaled to unit length, are too close to flat to take a rotation from.
const MIN_UNIT_DETERMINANT := 0.1


## `pose` with its origin and only the rotation of its basis: a proper rotation, so a scaled, sheared
## or mirrored basis loses its scale, shear and mirroring. A basis with an axis that is not finite,
## nearly zero or too long to square in 32 bits, or whose axes are nearly flat once scaled to unit
## length, becomes the identity. Those checks come first because orthonormalizing such a basis logs an
## engine error for every pose, which a peer could send many times a second. The origin is kept as it is.
static func clean_pose(pose: Transform3D) -> Transform3D:
	var units: Array[Vector3] = []
	for axis: Vector3 in [pose.basis.x, pose.basis.y, pose.basis.z]:
		var length_squared := axis.length_squared()
		if not is_finite(length_squared) or length_squared < MIN_AXIS_LENGTH_SQUARED:
			return Transform3D(Basis.IDENTITY, pose.origin)
		units.append(axis / sqrt(length_squared))
	var unit := Basis(units[0], units[1], units[2])
	if absf(unit.determinant()) < MIN_UNIT_DETERMINANT:
		return Transform3D(Basis.IDENTITY, pose.origin)
	return Transform3D(Basis(unit.get_rotation_quaternion()), pose.origin)


static func clamp_hand(head: Vector3, hand: Vector3) -> Vector3:
	if not hand.is_finite():
		return head
	return head + (hand - head).limit_length(ARM_REACH)


## Whether a head that jumped landed where the server expects the feet, a spawn point say.
static func lands_near(head: Vector3, feet: Vector3) -> bool:
	return head.is_finite() and feet.is_finite() and head.distance_to(feet) <= MAX_HEAD_STEP + LANDING_SLACK


static func is_jump(from: Vector3, to: Vector3) -> bool:
	return not from.is_finite() or not to.is_finite() or from.distance_to(to) > MAX_HEAD_STEP
