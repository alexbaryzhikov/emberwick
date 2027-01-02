class_name Player
extends CharacterBody3D

signal defeated

enum Action { NONE, AIMING, RELEASING, RAISING }

const MAX_HEARTS := 3
const CAMERA_DISTANCE := 20.0
const NEAREST_CURSOR := 0.4
const STICK_NOTICED := 0.3
const FALL_NOTICED := 0.5
const FALL_LIMIT := 4.0
const GROUND_PROBE := 0.2
const GRACE_SECONDS := 1.0
const FLASH_SECONDS := 0.2
const LOST_HEART_ALPHA := 0.15
const WARM := Color("f0b54a")
const COOL := Color("6fb3b0")

static var uses_gamepad := false

@export var move_speed := 5.0
@export var backward_speed := 2.5
@export var camera_smoothing := 6.0
@export_range(0, 1) var camera_lean := 0.45
@export var release_time := 0.08
@export var raise_time := 0.2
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

var _action := Action.NONE
var _held_seconds := 0.0
var _release_seconds := 0.0
var _raise_seconds := 0.0
var _raise_height := 0.0
var _needs_new_raise_press := true
var _target: Vector3
var _launch_velocity: Vector3
var _start: Transform3D
var _lean := Vector3.ZERO
var _fall_offset := Vector3.ZERO
var _grace_left := 0.0

func _ready() -> void:
	_start = global_transform
	last_safe = global_position
	_stop_aiming()
	_snap_camera()
	if lantern and pose:
		lantern.returned.connect(pose.catch_lantern)

func _input(event: InputEvent) -> void:
	notice_device(event)

static func notice_device(event: InputEvent) -> void:
	if event is InputEventMouse or event is InputEventKey:
		uses_gamepad = false
	elif event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > STICK_NOTICED):
		uses_gamepad = true

func reset_to_start() -> void:
	global_transform = _start
	velocity = Vector3.ZERO
	hearts = MAX_HEARTS
	last_safe = global_position
	_set_grace(0.0)
	_cancel_action()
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
	if camera:
		_face_pointer()
	_handle_throw(delta)
	_handle_raise(delta)
	var walk := _walk_velocity() if _action == Action.NONE else Vector3.ZERO
	if _action == Action.AIMING:
		_update_aim()
	velocity = walk + Vector3.UP * velocity.y + get_gravity() * delta
	var height := global_position.y
	move_and_slide()
	_fall_offset.y += height - global_position.y
	if _is_on_safe_ground():
		last_safe = global_position
	elif global_position.y < last_safe.y - FALL_LIMIT:
		_return_to_safe_spot()
	if lantern and pose:
		_move_pose(delta)
	if camera:
		var progress := 1.0 - exp(-camera_smoothing * delta)
		_lean = _lean.lerp(_lean_to_pointer(), progress)
		_fall_offset = _fall_offset.lerp(Vector3.ZERO, progress)
		_place_camera()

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
	_fall_offset += global_position - last_safe
	global_position = last_safe
	velocity = Vector3.ZERO
	_cancel_action()
	reset_physics_interpolation()
	if lantern:
		lantern.follow_teleport()

func _handle_throw(delta: float) -> void:
	match _action:
		Action.AIMING:
			if Input.is_action_pressed("throw"):
				_held_seconds += delta
			else:
				_begin_release()
				_release(delta)
		Action.RELEASING:
			_release(delta)
		Action.NONE:
			if lantern and Input.is_action_just_pressed("throw") and not _is_clicking_a_control():
				_press_throw()

func _is_clicking_a_control() -> bool:
	return Input.get_mouse_button_mask() != 0 and get_viewport().gui_get_hovered_control() != null

func _press_throw() -> void:
	match lantern.state:
		Lantern.State.CARRIED:
			_action = Action.AIMING
			_held_seconds = 0.0
			if pose:
				pose.begin_windup()
		Lantern.State.LANDED:
			lantern.recall()

func _handle_raise(delta: float) -> void:
	if not Input.is_action_pressed("raise_lantern"):
		_needs_new_raise_press = false
		if _action == Action.RAISING:
			_lower_lantern()
	elif _action == Action.RAISING:
		_keep_raising(delta)
	elif _can_raise():
		_action = Action.RAISING
		_raise_seconds = 0.0
		_raise_height = global_position.y
		if pose:
			pose.begin_lift()

func _can_raise() -> bool:
	return _action == Action.NONE and not _needs_new_raise_press and is_on_floor() and lantern and lantern.state == Lantern.State.CARRIED and not _is_clicking_a_control()

func _keep_raising(delta: float) -> void:
	_raise_seconds += delta
	if global_position.y < _raise_height - FALL_NOTICED:
		_lower_lantern()
		_needs_new_raise_press = true
	elif _raise_seconds >= raise_time:
		lantern.raise(global_position)

func _lower_lantern() -> void:
	_action = Action.NONE
	lantern.lower()

func _begin_release() -> void:
	_action = Action.RELEASING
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
	match _action:
		Action.AIMING:
			pose.wind_up(_held_seconds, delta)
		Action.RELEASING:
			pose.whip(_release_seconds, release_time, _launch_velocity * global_basis)
		Action.RAISING:
			pose.lift(_raise_seconds, raise_time, delta)
		Action.NONE:
			pose.settle(delta)
	_place_hand()

func _place_hand() -> void:
	lantern.hand_offset = pose.hand
	lantern.hand_tilt = pose.hand_tilt

func _cancel_action() -> void:
	_stop_aiming()
	_needs_new_raise_press = true
	if lantern:
		lantern.lower()
		if pose:
			pose.reset()
			_place_hand()

func _stop_aiming() -> void:
	_action = Action.NONE
	if landing_marker:
		landing_marker.hide()

func _update_aim() -> void:
	var landing := lantern.find_landing(_throw_target())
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

func _walk_velocity() -> Vector3:
	var input := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	return global_basis.x * input.x * move_speed + global_basis.z * input.y * (move_speed if input.y < 0.0 else backward_speed)

func _face_pointer() -> void:
	var direction := _across_ground(_stick()) if uses_gamepad else _offset_to_cursor()
	if direction.length() > NEAREST_CURSOR:
		rotation.y = atan2(-direction.x, -direction.z)

func _stick() -> Vector2:
	return Input.get_vector("aim_left", "aim_right", "aim_up", "aim_down")

func _cursor() -> Vector2:
	var screen := get_viewport().get_visible_rect()
	return get_viewport().get_mouse_position().clamp(screen.position, screen.end)

func _offset_to_cursor() -> Vector3:
	var eye := _lean + camera.global_basis.z * CAMERA_DISTANCE
	var ray := camera.project_ray_normal(_cursor())
	return eye - ray * eye.y / ray.y

func _pointer_from_center() -> Vector2:
	if uses_gamepad:
		return _stick()
	var half_screen := get_viewport().get_visible_rect().size / 2.0
	return (_cursor() - half_screen) / half_screen.y

func _across_ground(half_screens: Vector2) -> Vector3:
	var half_height := CAMERA_DISTANCE * tan(deg_to_rad(camera.fov) / 2.0)
	var across_view := (camera.global_basis.x * half_screens.x - camera.global_basis.y * half_screens.y) * half_height
	return across_view - camera.global_basis.z * across_view.y / camera.global_basis.z.y

func _lean_to_pointer() -> Vector3:
	return _across_ground(_pointer_from_center()) * camera_lean

func _place_camera() -> void:
	camera.global_position = global_position + _lean + _fall_offset + camera.global_basis.z * CAMERA_DISTANCE

func _snap_camera() -> void:
	if camera:
		_lean = _lean_to_pointer()
		_fall_offset = Vector3.ZERO
		_place_camera()
		camera.reset_physics_interpolation()
