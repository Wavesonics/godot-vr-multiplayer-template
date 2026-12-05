class_name TouchRules
extends RefCounted

## Metres past the touching spheres that the server still counts a hand as touching a control: the
## server's view of a hand trails the hand itself, so a hand moving onto a control is seen short of it.
const REACH := 0.15
## The fingertip a hand touches with: a sphere of TIP_RADIUS at TIP_OFFSET in the hand's own space.
const TIP_OFFSET := Vector3(0, 0, -0.08)
const TIP_RADIUS := 0.03


static func in_touch(hand: Vector3, center: Vector3, radius: float) -> bool:
	return hand.is_finite() and center.is_finite() and hand.distance_to(center) <= radius + REACH


## Whether the fingertip of a hand at `hand` touches a control of `radius` at `center`, allowing REACH.
static func tip_in_touch(hand: Transform3D, center: Vector3, radius: float) -> bool:
	return in_touch(tip_of(hand), center, radius + TIP_RADIUS)


## Where the fingertip of a hand at `hand` is. Only the basis's rotation counts: a hand pose comes
## from its player, who could scale or shear it to put the tip anywhere. A basis with no rotation to
## recover puts the tip at the hand.
static func tip_of(hand: Transform3D) -> Vector3:
	var basis := hand.basis
	if not basis.is_finite() or absf(basis.determinant()) < 0.000001:
		return hand.origin
	var tip := hand.origin + basis.orthonormalized() * TIP_OFFSET
	return tip if tip.is_finite() else hand.origin
