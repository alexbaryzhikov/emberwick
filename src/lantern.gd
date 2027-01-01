class_name Lantern
extends Node3D

signal landed
signal returned

enum State { CARRIED, FLYING, LANDED, RETURNING }

class Landing:
	var point: Vector3
	var surface: Vector3
	var has_ground: bool

const LIGHT_RADIUS := 4.0
const LIGHT_SWEEP_SECONDS := 0.25
const MIN_THROW := 2.0
const MAX_THROW := 8.0
const FULL_THROW_SECONDS := 0.8
const SNAP_RADIUS := 1.0
const WALL_CLEARANCE := 0.25
const MAX_DROP := 3.0
const HAND_HEIGHT := 0.8
const CARRY_OFFSET := Vector3(0.45, 0.45, -0.2)
const WORLD_LAYER := 1

@export var flight_time := 0.5
@export var recall_time := 0.35
@export var arc_height := 1.2
@export var holder: Node3D

var state := State.CARRIED
var light: LightField
var shown_radius: float:
	set(value):
		shown_radius = value
		RenderingServer.global_shader_parameter_set(&"light_radius", value)

var _elapsed: float
var _start: Vector3
var _landing: Landing

func _ready() -> void:
	shown_radius = 0.0
	_follow_hand()

static func throw_distance(held_seconds: float) -> float:
	return lerpf(MIN_THROW, MAX_THROW, clampf(held_seconds / FULL_THROW_SECONDS, 0.0, 1.0))

func find_landing(target: Vector3) -> Landing:
	var landing := Landing.new()
	landing.point = _snap_to_rest(_stop_at_wall(target))
	landing.surface = landing.point
	var above := landing.point + Vector3.UP * HAND_HEIGHT
	var below := landing.point + Vector3.DOWN * MAX_DROP
	var ground := _raycast(above, below)
	if ground:
		landing.surface = ground.position
	var dissolved: Array[RID] = []
	while ground and _would_dissolve(ground.collider, ground.position):
		dissolved.append(ground.rid)
		ground = _raycast(above, below, dissolved)
	landing.has_ground = not ground.is_empty()
	if landing.has_ground:
		landing.point = ground.position
	return landing

func throw_to(target: Vector3) -> bool:
	if state != State.CARRIED:
		return false
	_landing = find_landing(target)
	_begin_travel(State.FLYING, _carry_position())
	return true

func recall() -> bool:
	if state != State.LANDED:
		return false
	light.radius = 0.0
	_begin_travel(State.RETURNING, global_position)
	return true

func reset_to_start() -> void:
	state = State.CARRIED
	light.radius = 0.0
	shown_radius = 0.0
	follow_teleport()

func follow_teleport() -> void:
	if state == State.CARRIED:
		_follow_hand()
		reset_physics_interpolation()

func _physics_process(delta: float) -> void:
	_elapsed += delta
	if shown_radius != light.radius:
		shown_radius = move_toward(shown_radius, light.radius, LIGHT_RADIUS / LIGHT_SWEEP_SECONDS * delta)
	match state:
		State.CARRIED:
			_follow_hand()
		State.FLYING:
			_fly()
		State.RETURNING:
			_return()

func _begin_travel(travel_state: State, from: Vector3) -> void:
	state = travel_state
	_start = from
	_elapsed = 0.0

func _fly() -> void:
	var progress := minf(_elapsed / flight_time, 1.0)
	var arc := arc_height * 4.0 * progress * (1.0 - progress)
	global_position = _start.lerp(_landing.point, progress) + Vector3.UP * arc
	if progress < 1.0:
		return
	if not _landing.has_ground:
		_begin_travel(State.RETURNING, global_position)
		return
	state = State.LANDED
	light.position = _landing.point
	RenderingServer.global_shader_parameter_set(&"light_pos", light.position)
	light.radius = LIGHT_RADIUS
	landed.emit()

func _return() -> void:
	var progress := minf(_elapsed / recall_time, 1.0)
	global_position = _start.lerp(_carry_position(), progress)
	if progress == 1.0:
		state = State.CARRIED
		returned.emit()

func _follow_hand() -> void:
	if holder:
		global_position = _carry_position()

func _carry_position() -> Vector3:
	return holder.to_global(CARRY_OFFSET)

func _throw_origin() -> Vector3:
	return holder.global_position + Vector3.UP * HAND_HEIGHT

func _would_dissolve(body: Object, light_position: Vector3) -> bool:
	if not body is Remembered:
		return false
	var landed_light := LightField.new()
	landed_light.position = light_position
	landed_light.radius = LIGHT_RADIUS
	return not landed_light.exists(body.mode, body.global_position)

func _stop_at_wall(target: Vector3) -> Vector3:
	var origin := _throw_origin()
	var wall := _raycast(origin, _at_hand_height(target))
	if wall.is_empty():
		return target
	var to_wall: Vector3 = wall.position - origin
	var stop := origin + to_wall.normalized() * maxf(to_wall.length() - WALL_CLEARANCE, 0.0)
	return Vector3(stop.x, target.y, stop.z)

func _snap_to_rest(point: Vector3) -> Vector3:
	var nearest := point
	var nearest_distance := SNAP_RADIUS
	for rest: Node3D in get_tree().get_nodes_in_group(&"lantern_rest"):
		var distance := point.distance_to(rest.global_position)
		if distance <= nearest_distance and _is_reachable(rest.global_position):
			nearest = rest.global_position
			nearest_distance = distance
	return nearest

func _is_reachable(point: Vector3) -> bool:
	return _raycast(_throw_origin(), _at_hand_height(point)).is_empty()

func _at_hand_height(point: Vector3) -> Vector3:
	return Vector3(point.x, _throw_origin().y, point.z)

func _raycast(from: Vector3, to: Vector3, exclude: Array[RID] = []) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, WORLD_LAYER, exclude))
