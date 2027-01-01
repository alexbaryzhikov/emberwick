class_name GreyWalker
extends CharacterBody3D

signal woke

enum State { CHASE, WINDUP, LUNGE, RECOVER, CALMED, AWAKE }

const GROUP := &"grey_walkers"
const TOUCH_DISTANCE := 0.85
const PERSONAL_SPACE := 1.2
const LIGHT_GAP := 0.05
const ARRIVED := 0.05
const UNBLOCKED := 0.9
const REPLAN_SECONDS := 0.15
const LEAN_RATE := deg_to_rad(180)
const LEANS := {
	State.WINDUP: deg_to_rad(40),
	State.LUNGE: deg_to_rad(-35),
	State.RECOVER: deg_to_rad(-15),
}
const STONE := Color("6b7876")
const GREY := Color("2c3634")

@export var chase_speed := 2.5
@export var windup_range := 4.5
@export var windup_time := 0.6
@export var lunge_distance := 5.0
@export var lunge_time := 0.4
@export var recovery_time := 1.0
@export var wake_time := 3.0
@export_range(0, 1440, 1, "radians_as_degrees") var turn_rate := deg_to_rad(540)
@export var target: Player
@export var follows: GreyWalker

var state := State.CHASE
var light: LightField
var dormant := false

var _state_seconds := 0.0
var _is_leaving_light := false
var _start: Transform3D
var _grid: WalkGrid
var _goal: Vector3
var _turn: Vector3
var _until_replan := 0.0
var _seen_light := Vector4.ZERO

@onready var _shape: CollisionShape3D = $Collision
@onready var _pivot: Node3D = $Pivot
@onready var _face: MeshInstance3D = $Pivot/Face
@onready var _ring: MeshInstance3D = $Ring
@onready var _clay: StandardMaterial3D = $Pivot/Body.material_override

func _ready() -> void:
	add_to_group(GROUP)
	_start = global_transform
	reset_to_start()

func reset_to_start() -> void:
	global_transform = _start
	velocity = Vector3.ZERO
	dormant = follows != null
	_is_leaving_light = false
	_enter(State.CHASE)
	_pivot.rotation.x = 0.0
	_show_state(0.0)
	reset_physics_interpolation()

func _physics_process(delta: float) -> void:
	if not _grid:
		_grid = WalkGrid.new()
		_grid.survey(self, _shape)
	if dormant and follows.state == State.AWAKE:
		dormant = false
		_is_leaving_light = true
	_is_leaving_light = _is_leaving_light and light.contains(global_position)
	if not dormant and state != State.AWAKE:
		_state_seconds += delta
		_act(delta)
	_show_state(delta)

func _act(delta: float) -> void:
	if state == State.LUNGE:
		_lunge(delta)
	elif light.contains(global_position) and not _is_leaving_light:
		_stay_calm()
	else:
		match state:
			State.CALMED:
				_enter(State.CHASE)
			State.CHASE:
				_chase(delta)
			State.WINDUP:
				_face_towards(_to_target(), delta)
				if _state_seconds >= windup_time:
					_enter(State.LUNGE)
			State.RECOVER:
				if _state_seconds >= recovery_time:
					_enter(State.CHASE)

func _enter(next: State) -> void:
	state = next
	_state_seconds = 0.0
	_until_replan = 0.0
	_seen_light = Vector4.INF

func _stay_calm() -> void:
	if state != State.CALMED:
		_enter(State.CALMED)
	elif _state_seconds >= wake_time:
		_enter(State.AWAKE)
		woke.emit()

func _lunge(delta: float) -> void:
	var lunge := -global_basis.z * lunge_distance / lunge_time
	velocity = lunge
	move_and_slide()
	var blocked := get_position_delta().dot(lunge) < UNBLOCKED * lunge.length_squared() * delta
	if _to_target().length() <= TOUCH_DISTANCE:
		target.hurt()
	if blocked or _state_seconds + delta * 0.5 >= lunge_time:
		_enter(State.CALMED if light.contains(global_position) else State.RECOVER)

func _chase(delta: float) -> void:
	_plan(delta)
	if not _is_leaving_light and _is_in_range() and _can_lunge_from(global_position):
		_face_towards(_to_target(), delta)
		if _is_my_turn():
			_enter(State.WINDUP)
		return
	var step := (_turn - global_position).limit_length(chase_speed * delta) / delta
	velocity = _keep_out_of_light((step + _push_from_others() * chase_speed).limit_length(chase_speed), delta)
	_face_towards(velocity, delta)
	move_and_slide()

func _is_in_range() -> bool:
	var distance := _to_target().length()
	if global_position.distance_to(_goal) <= ARRIVED:
		return distance <= _reach()
	return distance <= windup_range

func _reach() -> float:
	return lunge_distance + TOUCH_DISTANCE

func _is_my_turn() -> bool:
	return not target.is_in_grace() and not _others().any(func(other: GreyWalker) -> bool: return other.state in [State.WINDUP, State.LUNGE])

func _plan(delta: float) -> void:
	_until_replan -= delta
	var shining := Vector4(light.position.x, light.position.y, light.position.z, light.radius)
	if shining != _seen_light:
		_seen_light = shining
		_grid.refresh(light, global_position)
		_until_replan = 0.0
	if _until_replan > 0.0 and global_position.distance_to(_turn) > ARRIVED:
		return
	_until_replan = REPLAN_SECONDS
	_goal = _choose_goal()
	_turn = _grid.next_turn(global_position, _goal)

func _choose_goal() -> Vector3:
	var others := _others()
	for point in _grid.points_by_distance(target.global_position, _reach()):
		var is_taken := others.any(func(other: GreyWalker) -> bool: return other.global_position.distance_to(point) < PERSONAL_SPACE)
		if not is_taken and _can_lunge_from(point):
			return point
	return _grid.nearest_point(target.global_position)

func _can_lunge_from(point: Vector3) -> bool:
	var path := (target.global_position - point) * Vector3(1, 0, 1)
	var motion := path.limit_length(maxf(path.length() - TOUCH_DISTANCE, 0.0))
	return not test_move(Transform3D(Basis.IDENTITY, point + WalkGrid.ABOVE_GROUND), motion)

func _keep_out_of_light(wanted: Vector3, delta: float) -> Vector3:
	var away := (global_position + wanted * delta - light.position) * Vector3(1, 0, 1)
	var limit := light.radius + LIGHT_GAP
	if light.radius <= 0.0 or _is_leaving_light or away.length() >= limit:
		return wanted
	var edge := light.position + away.normalized() * limit
	return ((edge - global_position) * Vector3(1, 0, 1) / delta).limit_length(chase_speed)

func _push_from_others() -> Vector3:
	var push := Vector3.ZERO
	for other in _others():
		var away := (global_position - other.global_position) * Vector3(1, 0, 1)
		if away.length() < PERSONAL_SPACE:
			var direction := away.normalized() if away.length() > 0.01 else Vector3.RIGHT * signf(get_index() - other.get_index())
			push += direction.rotated(Vector3.UP, PI / 4.0) * (1.0 - away.length() / PERSONAL_SPACE)
	return push

func _others() -> Array[GreyWalker]:
	var others: Array[GreyWalker] = []
	for walker: GreyWalker in get_tree().get_nodes_in_group(GROUP):
		if walker != self and walker.state != State.AWAKE:
			others.append(walker)
	return others

func _to_target() -> Vector3:
	return (target.global_position - global_position) * Vector3(1, 0, 1)

func _face_towards(direction: Vector3, delta: float) -> void:
	if direction.length() > 0.01:
		rotation.y = rotate_toward(rotation.y, atan2(-direction.x, -direction.z), turn_rate * delta)

func _show_state(delta: float) -> void:
	_pivot.rotation.x = move_toward(_pivot.rotation.x, LEANS.get(state, 0.0), LEAN_RATE * delta)
	_clay.albedo_color = Player.WARM if state == State.AWAKE else STONE if dormant else GREY
	_face.visible = not dormant
	_ring.visible = state == State.CALMED
	_ring.set_instance_shader_parameter(&"filled", _state_seconds / wake_time if state == State.CALMED else 0.0)
