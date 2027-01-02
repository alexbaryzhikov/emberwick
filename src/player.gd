class_name Player
extends CharacterBody3D

signal defeated

enum Throw { NONE, AIMING, RELEASING }

const MAX_HEARTS := 3
const CAMERA_DISTANCE := 20.0
const FALL_LIMIT := 4.0
const GROUND_PROBE := 0.2
const GRACE_SECONDS := 1.0
const FLASH_SECONDS := 0.2
const LOST_HEART_ALPHA := 0.15
const WARM := Color("f0b54a")
const COOL := Color("6fb3b0")

@export var move_speed := 5.0
@export var backward_speed := 2.5
@export_range(0, 1440, 1, "radians_as_degrees") var move_turn_rate := deg_to_rad(540)
@export_range(0, 7200, 1, "radians_as_degrees") var turn_acceleration := deg_to_rad(1080)
@export_range(0, 1440, 1, "radians_as_degrees") var aim_turn_rate := deg_to_rad(180)
@export var camera_smoothing := 6.0
@export_range(0, 1) var camera_lean := 0.35
@export var release_time := 0.08
@export var lantern: Lantern
@export var pose: HeroPose
@export var camera: Camera3D
@export var landing_marker: MeshInstance3D
@export var hurt_flash: MeshInstance3D
@export var heart_shapes: Array[CanvasItem]

var hearts: int = MAX_HEARTS:
	set(value):
		hearts = value
		for i in heart_shapes.size():
			heart_shapes[i].self_modulate.a = 1.0 if i < hearts else LOST_HEART_ALPHA
var last_safe: Vector3

var _throw := Throw.NONE
var _held_seconds := 0.0
var _release_seconds := 0.0
var _target: Vector3
var _launch_velocity: Vector3
var _start: Transform3D
var _aim_point: Vector3
var _grace_left := 0.0
var _turn_speed := 0.0

func _ready() -> void:
	_start = global_transform
	last_safe = global_position
	_stop_aiming()
	_snap_camera()
	if lantern and pose:
		lantern.returned.connect(pose.catch_lantern)

func reset_to_start() -> void:
	global_transform = _start
	velocity = Vector3.ZERO
	_turn_speed = 0.0
	hearts = MAX_HEARTS
	last_safe = global_position
	_set_grace(0.0)
	_cancel_throw()
	reset_physics_interpolation()
	_snap_camera()

func hurt() -> void:
	if hearts == 0 or is_in_grace():
		return
	hearts -= 1
	_set_grace(GRACE_SECONDS)
	if hearts == 0:
		defeated.emit()

func is_in_grace() -> bool:
	return _grace_left > 0.0

func _set_grace(seconds: float) -> void:
	_grace_left = maxf(seconds, 0.0)
	if hurt_flash:
		hurt_flash.visible = _grace_left > GRACE_SECONDS - FLASH_SECONDS

func _physics_process(delta: float) -> void:
	_set_grace(_grace_left - delta)
	var input := _move_input()
	_handle_throw(delta)
	_turn(input.x * (move_turn_rate if _throw == Throw.NONE else aim_turn_rate), delta)
	var walk_speed := input.y * (move_speed if input.y > 0.0 else backward_speed)
	if _throw != Throw.NONE:
		walk_speed = 0.0
	if _throw == Throw.AIMING:
		_update_aim()
	velocity = -global_basis.z * walk_speed + Vector3.UP * velocity.y + get_gravity() * delta
	move_and_slide()
	if _is_on_safe_ground():
		last_safe = global_position
	elif global_position.y < last_safe.y - FALL_LIMIT:
		_return_to_safe_spot()
	if lantern and pose:
		_move_pose(delta)
	if camera:
		camera.global_position = camera.global_position.lerp(_camera_goal(), 1.0 - exp(-camera_smoothing * delta))

func _is_on_safe_ground() -> bool:
	if not is_on_floor() or not _is_centre_over_ground():
		return false
	for i in get_slide_collision_count():
		if get_slide_collision(i).get_collider() is Remembered:
			return false
	return true

func _is_centre_over_ground() -> bool:
	var probe := Vector3.UP * GROUND_PROBE
	var ray := PhysicsRayQueryParameters3D.create(global_position + probe, global_position - probe, collision_mask, [get_rid()])
	return not get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _return_to_safe_spot() -> void:
	global_position = last_safe
	velocity = Vector3.ZERO
	_turn_speed = 0.0
	_cancel_throw()
	reset_physics_interpolation()
	if lantern:
		lantern.follow_teleport()

func _handle_throw(delta: float) -> void:
	match _throw:
		Throw.AIMING:
			if Input.is_action_pressed("throw"):
				_held_seconds += delta
			else:
				_begin_release()
				_release(delta)
		Throw.RELEASING:
			_release(delta)
		Throw.NONE:
			if lantern and Input.is_action_just_pressed("throw"):
				_press_throw()

func _press_throw() -> void:
	match lantern.state:
		Lantern.State.CARRIED:
			_throw = Throw.AIMING
			_held_seconds = 0.0
			if pose:
				pose.begin_windup()
		Lantern.State.LANDED:
			lantern.recall()

func _begin_release() -> void:
	_throw = Throw.RELEASING
	_release_seconds = 0.0
	_target = _throw_target()
	_launch_velocity = lantern.launch_velocity(_target)
	if pose:
		pose.begin_release()

func _release(delta: float) -> void:
	_release_seconds += delta
	if _release_seconds >= release_time:
		lantern.throw_to(_target)
		_stop_aiming()

func _move_pose(delta: float) -> void:
	match _throw:
		Throw.AIMING:
			pose.wind_up(_held_seconds, delta)
		Throw.RELEASING:
			pose.whip(_release_seconds, release_time, _launch_velocity * global_basis)
		Throw.NONE:
			pose.settle(delta)
	_place_hand()

func _place_hand() -> void:
	lantern.hand_offset = pose.hand
	lantern.hand_tilt = pose.hand_tilt

func _cancel_throw() -> void:
	_stop_aiming()
	if lantern and pose:
		pose.reset()
		_place_hand()

func _stop_aiming() -> void:
	_throw = Throw.NONE
	if landing_marker:
		landing_marker.hide()

func _update_aim() -> void:
	var landing := lantern.find_landing(_throw_target())
	_aim_point = landing.point
	if landing_marker:
		_show_marker(landing)

func _show_marker(landing: Lantern.Landing) -> void:
	landing_marker.global_position = landing.surface
	var material: StandardMaterial3D = landing_marker.material_override
	material.albedo_color = WARM if landing.has_ground else COOL
	if not landing_marker.visible:
		landing_marker.show()
		landing_marker.reset_physics_interpolation()

func _throw_target() -> Vector3:
	return global_position - global_basis.z * Lantern.throw_distance(_held_seconds)

func _turn(wanted_speed: float, delta: float) -> void:
	var gained := absf(_turn_speed) if _turn_speed * wanted_speed > 0.0 else 0.0
	_turn_speed = minf(gained + turn_acceleration * delta, absf(wanted_speed)) * signf(wanted_speed)
	rotation.y += _turn_speed * delta

func _move_input() -> Vector2:
	var stick := Input.get_vector("move_right", "move_left", "move_down", "move_up", 0.0)
	if stick.is_zero_approx():
		return Vector2.ZERO
	var stretched := stick * stick.length() / maxf(absf(stick.x), absf(stick.y))
	return Vector2(_beyond_deadzone(stretched.x), _beyond_deadzone(stretched.y))

func _beyond_deadzone(amount: float) -> float:
	var deadzone := InputMap.action_get_deadzone("move_up")
	return signf(amount) * clampf(inverse_lerp(deadzone, 1.0, absf(amount)), 0.0, 1.0)

func _camera_goal() -> Vector3:
	return global_position + _focus_lean() + camera.global_basis.z * CAMERA_DISTANCE

func _focus_lean() -> Vector3:
	var target := global_position
	if _throw != Throw.NONE or (lantern and lantern.state == Lantern.State.FLYING):
		target = _aim_point
	elif lantern and lantern.state != Lantern.State.CARRIED:
		target = lantern.global_position
	var offset := (target - global_position) * Vector3(1, 0, 1)
	return offset.limit_length(Lantern.MAX_THROW) * camera_lean

func _snap_camera() -> void:
	if camera:
		camera.global_position = global_position + camera.global_basis.z * CAMERA_DISTANCE
		camera.reset_physics_interpolation()
