class_name WalkGrid
extends RefCounted

const CELL := 0.5
const SAMPLE := 0.2
const LIGHT_MARGIN := 0.15
const MAX_CELLS := 8000
const NO_AREA := -1
const ABOVE_GROUND := Vector3(0, 0.05, 0)
const SIDES: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]

var _origin: Vector3
var _islands: Dictionary[Vector2i, int]
var _island_count := 0
var _areas: Dictionary[Vector2i, int]
var _paths := AStarGrid2D.new()
var _seen_light := Vector4.INF

func survey(walker: CollisionObject3D, shape: CollisionShape3D, from: Vector3) -> void:
	_origin = Vector3(0, walker.global_position.y, 0)
	var start := _to_cell(from)
	var has_room := _has_room_for.bind(walker, shape, shape.global_position - walker.global_position)
	var is_known := true
	for seed_cell in _ring_of_cells(start, 0) + _ring_of_cells(start, 1):
		if not _islands.has(seed_cell) and has_room.call(seed_cell):
			is_known = false
			for cell in _flood(seed_cell, has_room):
				_islands[cell] = _island_count
			_island_count += 1
	if is_known:
		return
	var region := Rect2i(start, Vector2i.ZERO)
	for cell in _islands:
		region = region.expand(cell)
	_paths.region = region.grow(1)
	_paths.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_paths.update()
	_seen_light = Vector4.INF

func refresh(light: LightField) -> void:
	var shining := Vector4(light.position.x, light.position.y, light.position.z, light.radius)
	if shining == _seen_light:
		return
	_seen_light = shining
	var dark: Dictionary[Vector2i, bool] = {}
	_areas = {}
	_paths.fill_solid_region(_paths.region, true)
	for cell in _islands:
		if not _is_near_light(light, to_point(cell)):
			dark[cell] = true
			_paths.set_point_solid(cell, false)
	var is_dark := func(cell: Vector2i) -> bool: return dark.has(cell)
	var area := 0
	for cell in dark:
		if not _areas.has(cell):
			for found in _flood(cell, is_dark):
				_areas[found] = area
			area += 1

func area_at(point: Vector3) -> int:
	return _areas.get(_nearest_open(point), NO_AREA)

func is_open(point: Vector3, area: int) -> bool:
	return area != NO_AREA and _areas.get(_to_cell(point), NO_AREA) == area

func snap(point: Vector3) -> Vector3:
	return to_point(_to_cell(point))

func points_by_distance(center: Vector3, reach: float, area: int) -> Array[Vector3]:
	var points: Array[Vector3] = []
	var middle := _to_cell(center)
	var span := ceili(reach / CELL)
	for x in range(middle.x - span, middle.x + span + 1):
		for y in range(middle.y - span, middle.y + span + 1):
			var point := to_point(Vector2i(x, y))
			if point.distance_to(center) <= reach and is_open(point, area):
				points.append(point)
	points.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_squared_to(center) < b.distance_squared_to(center))
	return points

func landings(from: Vector3, reach: float, goal: Vector3) -> Array[Vector3]:
	var points: Array[Vector3] = []
	if _island_count < 2:
		return points
	var island: int = _islands.get(_nearest_open(from), NO_AREA)
	for cell in _areas:
		var point := to_point(cell)
		if _islands[cell] != island and point.distance_to(from) <= reach:
			points.append(point)
	points.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_squared_to(goal) < b.distance_squared_to(goal))
	return points

func nearest_point(point: Vector3, area: int) -> Vector3:
	return point if area == NO_AREA else to_point(_nearest_open(point, area))

func next_turn(from: Vector3, goal: Vector3) -> Vector3:
	var start := _nearest_open(from)
	if not _areas.has(start):
		return from
	var path := _paths.get_id_path(start, _to_cell(goal))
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

func _nearest_open(point: Vector3, area := NO_AREA) -> Vector2i:
	var region := _paths.region
	var own := _to_cell(point).clamp(region.position, region.end - Vector2i.ONE)
	var nearest := own
	var nearest_distance := INF
	var farthest := maxi(region.size.x, region.size.y)
	var ring := 0
	while ring <= farthest and ring * CELL <= nearest_distance + CELL:
		for cell in _ring_of_cells(own, ring):
			if _areas.has(cell) and (area == NO_AREA or _areas[cell] == area):
				var distance := to_point(cell).distance_to(point)
				if distance < nearest_distance:
					nearest = cell
					nearest_distance = distance
		ring += 1
	return nearest

func _ring_of_cells(center: Vector2i, ring: int) -> Array[Vector2i]:
	if ring == 0:
		return [center]
	var cells: Array[Vector2i] = []
	for i in range(-ring, ring):
		cells.append(center + Vector2i(i, -ring))
		cells.append(center + Vector2i(ring, i))
		cells.append(center + Vector2i(-i, ring))
		cells.append(center + Vector2i(-ring, -i))
	return cells

func _is_straight(from: Vector3, to: Vector3) -> bool:
	var samples := ceili(from.distance_to(to) / SAMPLE)
	for i in range(1, samples):
		if not _areas.has(_to_cell(from.lerp(to, float(i) / samples))):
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
	var found := space.intersect_ray(ground)
	if found.is_empty() or found.collider is Remembered:
		return false
	var body := PhysicsShapeQueryParameters3D.new()
	body.shape = shape.shape
	body.transform.origin = point + shape_offset
	body.collision_mask = walker.collision_mask | Remembered.PLACE_LAYER
	return space.intersect_shape(body, 1).is_empty()
