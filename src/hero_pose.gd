class_name HeroPose
extends Node3D

const BODY_RADIUS := 0.35
const LANTERN_RADIUS := 0.2
const SPACE_RATE := 20.0
const STRAIN_IN_SECONDS := 0.15

@export_range(0, 60, 1, "radians_as_degrees") var windup_lean := deg_to_rad(32)
@export var windup_hand := Vector3(0.35, 1.4, 0.65)
@export_range(0, 90, 1, "radians_as_degrees") var windup_tilt := deg_to_rad(35)
@export_range(0, 10, 0.1, "radians_as_degrees") var tremble_lean := deg_to_rad(2)
@export var tremble_hand := 0.05
@export var tremble_rate := 11.0
@export_range(0, 60, 1, "radians_as_degrees") var release_lean := deg_to_rad(12)
@export_range(0, 60, 1, "radians_as_degrees") var raised_lean := deg_to_rad(8)
@export var raised_hand := Vector3(0.1, 1.45, 0.0)
@export_range(0, 60, 1, "radians_as_degrees") var lift_bend := deg_to_rad(12)
@export var spring_stiffness := 320.0
@export var spring_damping := 22.0
@export_range(0, 720, 1, "radians_as_degrees") var catch_lean_speed := deg_to_rad(200)
@export var catch_hand_speed := Vector3(0, -2, 3)
@export_range(0, 1440, 1, "radians_as_degrees") var catch_tilt_speed := deg_to_rad(600)

var hand := Lantern.CARRY_OFFSET
var hand_tilt := 0.0

var _lean_speed := 0.0
var _hand_speed := Vector3.ZERO
var _tilt_speed := 0.0
var _space_behind := 1.0
var _from_lean := 0.0
var _from_hand := Lantern.CARRY_OFFSET
var _from_tilt := 0.0

func reset() -> void:
	rotation.x = 0.0
	hand = Lantern.CARRY_OFFSET
	hand_tilt = 0.0
	_stop()

func begin_windup() -> void:
	_space_behind = _measure_space_behind()
	_remember()

func begin_release() -> void:
	_remember()

func begin_lift() -> void:
	_remember()

func wind_up(held_seconds: float, delta: float) -> void:
	_space_behind = lerpf(_space_behind, _measure_space_behind(), 1.0 - exp(-SPACE_RATE * delta))
	var draw := smoothstep(0.0, 1.0, held_seconds / Lantern.FULL_THROW_SECONDS)
	var strained := maxf(held_seconds - Lantern.FULL_THROW_SECONDS, 0.0)
	var tremble := sin(TAU * tremble_rate * strained) * minf(strained / STRAIN_IN_SECONDS, 1.0)
	rotation.x = lerpf(_from_lean, windup_lean * _space_behind, draw) + tremble_lean * tremble
	hand = _from_hand.lerp(windup_hand * Vector3(1, 1, _space_behind), draw) + Vector3.UP * tremble_hand * tremble
	hand_tilt = lerpf(_from_tilt, windup_tilt, draw)
	_stop()

func whip(seconds: float, release_time: float, launch_velocity: Vector3) -> void:
	var progress := minf(seconds / release_time, 1.0)
	rotation.x = lerpf(_from_lean, -release_lean, progress * progress)
	_lean_speed = 2.0 * progress * (-release_lean - _from_lean) / release_time
	hand = _from_hand.bezier_interpolate(_from_hand, Lantern.RELEASE_OFFSET - launch_velocity * release_time / 3.0, Lantern.RELEASE_OFFSET, progress)
	hand_tilt = lerpf(_from_tilt, 0.0, progress * progress)

func lift(seconds: float, raise_time: float, delta: float) -> void:
	if seconds >= raise_time:
		_spring_to(raised_lean, raised_hand, delta)
		return
	var progress := seconds / raise_time
	var draw := progress * progress * (2.0 - progress)
	var draw_speed := progress * (4.0 - 3.0 * progress) / raise_time
	rotation.x = lerpf(_from_lean, raised_lean, draw) - lift_bend * sin(PI * progress)
	_lean_speed = (raised_lean - _from_lean) * draw_speed - lift_bend * PI * cos(PI * progress) / raise_time
	hand = _from_hand.lerp(raised_hand, draw)
	_hand_speed = (raised_hand - _from_hand) * draw_speed
	hand_tilt = lerpf(_from_tilt, 0.0, draw)
	_tilt_speed = 0.0

func settle(delta: float) -> void:
	_spring_to(0.0, Lantern.CARRY_OFFSET, delta)

func _spring_to(lean: float, place: Vector3, delta: float) -> void:
	_lean_speed -= (spring_stiffness * (rotation.x - lean) + spring_damping * _lean_speed) * delta
	rotation.x += _lean_speed * delta
	_hand_speed -= (spring_stiffness * (hand - place) + spring_damping * _hand_speed) * delta
	hand += _hand_speed * delta
	_tilt_speed -= (spring_stiffness * hand_tilt + spring_damping * _tilt_speed) * delta
	hand_tilt += _tilt_speed * delta

func catch_lantern() -> void:
	_lean_speed += catch_lean_speed
	_hand_speed += catch_hand_speed
	_tilt_speed += catch_tilt_speed

func _stop() -> void:
	_lean_speed = 0.0
	_hand_speed = Vector3.ZERO
	_tilt_speed = 0.0

func _remember() -> void:
	_from_lean = rotation.x
	_from_hand = hand
	_from_tilt = hand_tilt

func _measure_space_behind() -> float:
	var wanted := windup_hand.z + LANTERN_RADIUS
	var from := global_position + Vector3.UP * Lantern.HAND_HEIGHT
	var to := from + get_parent_node_3d().global_basis.z * wanted
	var wall := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, Lantern.WORLD_LAYER))
	if wall.is_empty():
		return 1.0
	return clampf(inverse_lerp(BODY_RADIUS, wanted, from.distance_to(wall.position)), 0.0, 1.0)
