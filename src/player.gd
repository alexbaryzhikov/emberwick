class_name Player
extends CharacterBody3D

signal defeated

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
@export_range(0, 1440, 1, "radians_as_degrees") var move_turn_rate := deg_to_rad(900)
@export_range(0, 1440, 1, "radians_as_degrees") var aim_turn_rate := deg_to_rad(180)
@export var camera_smoothing := 6.0
@export_range(0, 1) var camera_lean := 0.35
@export var lantern: Lantern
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

var _aiming := false
var _held_seconds := 0.0
var _start: Transform3D
var _aim_point: Vector3
var _grace_left := 0.0

func _ready() -> void:
	_start = global_transform
	last_safe = global_position
	_stop_aiming()
	_snap_camera()

func reset_to_start() -> void:
	global_transform = _start
	velocity = Vector3.ZERO
	hearts = MAX_HEARTS
	last_safe = global_position
	_set_grace(0.0)
	reset_physics_interpolation()
	_stop_aiming()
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
	var direction := _screen_direction()
	_handle_throw(delta)
	_turn_towards(direction, (aim_turn_rate if _aiming else move_turn_rate) * delta)
	if _aiming:
		direction = Vector3.ZERO
		_update_aim()
	velocity = direction * move_speed + Vector3.UP * velocity.y + get_gravity() * delta
	move_and_slide()
	if _is_on_safe_ground():
		last_safe = global_position
	elif global_position.y < last_safe.y - FALL_LIMIT:
		_return_to_safe_spot()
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
	reset_physics_interpolation()
	_stop_aiming()
	if lantern:
		lantern.follow_teleport()

func _handle_throw(delta: float) -> void:
	if _aiming:
		if Input.is_action_pressed("throw"):
			_held_seconds += delta
		else:
			lantern.throw_to(_throw_target())
			_stop_aiming()
	elif lantern and Input.is_action_just_pressed("throw"):
		match lantern.state:
			Lantern.State.CARRIED:
				_aiming = true
				_held_seconds = 0.0
			Lantern.State.LANDED:
				lantern.recall()

func _stop_aiming() -> void:
	_aiming = false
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

func _turn_towards(direction: Vector3, max_angle: float) -> void:
	if direction.is_zero_approx():
		return
	rotation.y = rotate_toward(rotation.y, atan2(-direction.x, -direction.z), max_angle)

func _screen_direction() -> Vector3:
	var input := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var right := Vector3.RIGHT
	if camera:
		right = (camera.global_basis.x * Vector3(1, 0, 1)).normalized()
	return right * input.x + right.cross(Vector3.UP) * input.y

func _camera_goal() -> Vector3:
	return global_position + _focus_lean() + camera.global_basis.z * CAMERA_DISTANCE

func _focus_lean() -> Vector3:
	var target := global_position
	if _aiming or (lantern and lantern.state == Lantern.State.FLYING):
		target = _aim_point
	elif lantern and lantern.state != Lantern.State.CARRIED:
		target = lantern.global_position
	var offset := (target - global_position) * Vector3(1, 0, 1)
	return offset.limit_length(Lantern.MAX_THROW) * camera_lean

func _snap_camera() -> void:
	if camera:
		camera.global_position = global_position + camera.global_basis.z * CAMERA_DISTANCE
		camera.reset_physics_interpolation()
