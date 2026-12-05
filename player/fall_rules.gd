class_name FallRules
extends RefCounted

## Health lost to a fall, from the head's downward speed at landing.

## Caps the product before rounding, so a huge finite speed cannot overflow an int.
const MAX_DAMAGE := 1000000.0


## 0 at or below `safe_speed`, for a non-finite or negative input, or when `per_speed` or `scale` is
## 0 or less; otherwise `per_speed` health per metre per second above the safe speed, times `scale`.
static func damage(impact_speed: float, safe_speed: float, per_speed: float, scale: float) -> int:
	for value: float in [impact_speed, safe_speed, per_speed, scale]:
		if not is_finite(value) or value < 0.0:
			return 0
	if per_speed <= 0.0 or scale <= 0.0 or impact_speed <= safe_speed:
		return 0
	return roundi(minf((impact_speed - safe_speed) * per_speed * scale, MAX_DAMAGE))
