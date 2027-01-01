class_name LightField
extends RefCounted

enum Mode { PAST_ONLY, PRESENT_ONLY, BOTH }

var position: Vector3
var radius: float

func contains(point: Vector3) -> bool:
	return radius > 0.0 and position.distance_to(point) <= radius

func exists(mode: Mode, anchor: Vector3) -> bool:
	match mode:
		Mode.PAST_ONLY:
			return contains(anchor)
		Mode.PRESENT_ONLY:
			return not contains(anchor)
		_:
			return true
