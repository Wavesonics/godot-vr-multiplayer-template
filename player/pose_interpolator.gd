class_name PoseInterpolator
extends RefCounted

const SNAP_DISTANCE := 2.0
const RATE := 15.0


static func step(current: Transform3D, target: Transform3D, delta: float) -> Transform3D:
	if not target.is_finite():
		return current
	if not current.is_finite() or current.origin.distance_to(target.origin) > SNAP_DISTANCE:
		return target
	var weight := 1.0 - exp(-RATE * delta)
	var from := current.basis.orthonormalized().get_rotation_quaternion()
	var to := target.basis.orthonormalized().get_rotation_quaternion()
	return Transform3D(Basis(from.slerp(to, weight)), current.origin.lerp(target.origin, weight))
