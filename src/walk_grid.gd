class_name WalkGrid
extends RefCounted

const CELL := 0.5
const SAMPLE := 0.2
const LIGHT_MARGIN := 0.15
const MAX_CELLS := 4000
const ABOVE_GROUND := Vector3(0, 0.05, 0)
const SIDES: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]

var _origin: Vector3
var _ground: Dictionary[Vector2i, bool]
var _open: Dictionary[Vector2i, bool]
var _paths := AStarGrid2D.new()

func survey(walker: CollisionObject3D, shape: CollisionShape3D) -> void:
	_origin = walker.global_position
	_ground = _flood(Vector2i.ZERO, _has_room_for.bind(walker, shape, shape.global_position - _origin))
	var region := Rect2i()
	for cell in _ground:
		region = region.expand(cell)
	_paths.region = region.grow(1)
	_paths.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_paths.update()

func refresh(light: LightField, from: Vector3) -> void:
	var is_dark := func(cell: Vector2i) -> bool: return _ground.has(cell) and not _is_near_light(light, to_point(cell))
	var dark: Array[Vector2i] = _ground.keys().filter(is_dark)
	_open = {}
	_paths.fill_solid_region(_paths.region, true)
	if dark.is_empty():
		return
	_open = _flood(_nearest(dark, from), is_dark)
	for cell in _open:
		_paths.set_point_solid(cell, false)

func points_by_distance(center: Vector3, reach: float) -> Array[Vector3]:
	var points: Array[Vector3] = []
	for cell in _open:
		var point := to_point(cell)
		if point.distance_to(center) <= reach:
			points.append(point)
	points.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_squared_to(center) < b.distance_squared_to(center))
	return points

func nearest_point(point: Vector3) -> Vector3:
	return point if _open.is_empty() else to_point(_nearest(_open.keys(), point))

func next_turn(from: Vector3, goal: Vector3) -> Vector3:
	if _open.is_empty():
		return from
	var path := _paths.get_id_path(_nearest(_open.keys(), from), _to_cell(goal))
	for i in range(path.size() - 1, 0, -1):
		var turn := to_point(path[i])
		if _is_straight(from, turn):
			return turn
	return from if path.is_empty() else to_point(path[mini(1, path.size() - 1)])

func to_point(cell: Vector2i) -> Vector3:
	return _origin + Vector3(cell.x, 0, cell.y) * CELL

func _to_cell(point: Vector3) -> Vector2i:
	var offset := (point - _origin) / CELL
	return Vector2i(roundi(offset.x), roundi(offset.z))

func _nearest(cells: Array[Vector2i], point: Vector3) -> Vector2i:
	var own := _to_cell(point)
	var nearest := cells[0]
	var nearest_distance := INF
	for cell in cells:
		if cell == own:
			return own
		var distance := to_point(cell).distance_squared_to(point)
		if distance < nearest_distance:
			nearest = cell
			nearest_distance = distance
	return nearest

func _is_straight(from: Vector3, to: Vector3) -> bool:
	var samples := ceili(from.distance_to(to) / SAMPLE)
	for i in range(1, samples):
		if not _open.has(_to_cell(from.lerp(to, float(i) / samples))):
			return false
	return true

func _is_near_light(light: LightField, point: Vector3) -> bool:
	return light.radius > 0.0 and light.position.distance_to(point) < light.radius + LIGHT_MARGIN

func _flood(start: Vector2i, is_free: Callable) -> Dictionary[Vector2i, bool]:
	var found: Dictionary[Vector2i, bool] = { start: true }
	var queue: Array[Vector2i] = [start]
	var next := 0
	while next < queue.size() and queue.size() < MAX_CELLS:
		for side in SIDES:
			var cell := queue[next] + side
			if not found.has(cell) and is_free.call(cell):
				found[cell] = true
				queue.append(cell)
		next += 1
	return found

func _has_room_for(cell: Vector2i, walker: CollisionObject3D, shape: CollisionShape3D, shape_offset: Vector3) -> bool:
	var point := to_point(cell) + ABOVE_GROUND
	var space := walker.get_world_3d().direct_space_state
	var ground := PhysicsRayQueryParameters3D.create(point, point - 2.0 * ABOVE_GROUND, walker.collision_mask)
	if space.intersect_ray(ground).is_empty():
		return false
	var body := PhysicsShapeQueryParameters3D.new()
	body.shape = shape.shape
	body.transform.origin = point + shape_offset
	body.collision_mask = walker.collision_mask
	return space.intersect_shape(body, 1).is_empty()
