class_name Lantern
extends Node3D

signal landed
signal returned

enum State { CARRIED, FLYING, LANDED, RETURNING, RAISED }

class Landing:
	var point: Vector3
	var surface: Vector3
	var has_ground: bool

class Flight:
	var start: Vector3
	var end: Vector3
	var velocity: Vector3
	var seconds: float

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
const RELEASE_OFFSET := Vector3(0, 1.3, 0)
const MIN_FALL := 0.1
const MIN_BOUNCE_SPEED := 0.5
const WORLD_LAYER := 1

@export var throw_gravity := 26.0
@export_range(0, 80, 1, "radians_as_degrees") var launch_angle := deg_to_rad(30)
@export_range(0, 3) var tumble_turns := 1
@export_range(0, 1) var bounciness := 0.3
@export var recall_acceleration := 120.0
@export var holder: Node3D
@export var mesh: Node3D

var state := State.CARRIED
var light: LightField
var shown_radius: float:
	set(value):
		shown_radius = value
		RenderingServer.global_shader_parameter_set(&"light_radius", value)

var hand_offset := CARRY_OFFSET
var hand_tilt := 0.0

var _elapsed: float
var _start: Vector3
var _landing: Landing
var _flight: Flight
var _recall_seconds: float
var _bounce_height := 0.0
var _bounce_speed := 0.0

@onready var _mesh_rest := mesh.position if mesh else Vector3.ZERO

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
	_flight = _plan_flight(_landing)
	state = State.FLYING
	_elapsed = 0.0
	return true

func launch_velocity(target: Vector3) -> Vector3:
	return _plan_flight(find_landing(target)).velocity

func recall() -> bool:
	if state != State.LANDED:
		return false
	light.radius = 0.0
	_begin_return()
	return true

func raise(ground_below: Vector3) -> bool:
	if state != State.CARRIED:
		return false
	state = State.RAISED
	_shine_from(ground_below)
	return true

func lower() -> bool:
	if state != State.RAISED:
		return false
	state = State.CARRIED
	light.radius = 0.0
	return true

func reset_to_start() -> void:
	state = State.CARRIED
	light.radius = 0.0
	shown_radius = 0.0
	hand_offset = CARRY_OFFSET
	hand_tilt = 0.0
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
		State.CARRIED, State.RAISED:
			_follow_hand()
		State.FLYING:
			_fly()
		State.LANDED:
			_bounce(delta)
		State.RETURNING:
			_return()

func _plan_flight(landing: Landing) -> Flight:
	var flight := Flight.new()
	flight.start = holder.to_global(RELEASE_OFFSET)
	flight.end = landing.point if landing.has_ground else landing.point + Vector3.UP * HAND_HEIGHT
	var path := flight.end - flight.start
	var fall := (path * Vector3(1, 0, 1)).length() * tan(launch_angle) - path.y
	flight.seconds = sqrt(2.0 * maxf(fall, MIN_FALL) / throw_gravity)
	flight.velocity = path / flight.seconds + Vector3.UP * throw_gravity * flight.seconds / 2.0
	return flight

func _fly() -> void:
	if _elapsed < _flight.seconds:
		global_position = _flight.start + _flight.velocity * _elapsed + Vector3.DOWN * throw_gravity * _elapsed * _elapsed / 2.0
		_tumble(_elapsed / _flight.seconds)
		return
	global_position = _flight.end
	_draw(0.0, Basis.IDENTITY)
	if _landing.has_ground:
		_land()
	else:
		_begin_return()

func _land() -> void:
	state = State.LANDED
	_shine_from(_landing.point)
	_bounce_height = 0.0
	_bounce_speed = (throw_gravity * _flight.seconds - _flight.velocity.y) * bounciness
	landed.emit()

func _shine_from(ground: Vector3) -> void:
	light.position = ground
	RenderingServer.global_shader_parameter_set(&"light_pos", light.position)
	light.radius = LIGHT_RADIUS

func _tumble(progress: float) -> void:
	var axis := Vector3.UP.cross(_flight.velocity).normalized()
	if axis.is_normalized():
		_draw(0.0, Basis(axis, TAU * tumble_turns * (1.0 - pow(1.0 - progress, 2.0))))

func _bounce(delta: float) -> void:
	_bounce_speed -= throw_gravity * delta
	_bounce_height += _bounce_speed * delta
	if _bounce_height <= 0.0:
		_bounce_height = 0.0
		_bounce_speed = -_bounce_speed * bounciness if -_bounce_speed * bounciness > MIN_BOUNCE_SPEED else 0.0
	_draw(_bounce_height, Basis.IDENTITY)

func _draw(height: float, turned: Basis) -> void:
	if mesh:
		mesh.position = _mesh_rest + Vector3.UP * height
		mesh.basis = turned

func _begin_return() -> void:
	state = State.RETURNING
	_start = global_position
	_elapsed = 0.0
	_recall_seconds = sqrt(2.0 * _start.distance_to(_carry_position()) / recall_acceleration)
	_draw(0.0, Basis.IDENTITY)

func _return() -> void:
	if _elapsed < _recall_seconds:
		global_position = _start.lerp(_carry_position(), pow(_elapsed / _recall_seconds, 2.0))
		return
	state = State.CARRIED
	_follow_hand()
	returned.emit()

func _follow_hand() -> void:
	if holder:
		global_position = _carry_position()
		_draw(0.0, Basis(holder.global_basis.x, hand_tilt))

func _carry_position() -> Vector3:
	return holder.to_global(hand_offset)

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
