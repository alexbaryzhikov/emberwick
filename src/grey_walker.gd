class_name GreyWalker
extends CharacterBody3D

signal woke

enum State { CHASE, WINDUP, LUNGE, RECOVER, CALMED, AWAKE, REBOUND, HOP }

const GROUP := &"grey_walkers"
const TOUCH_DISTANCE := 0.85
const PERSONAL_SPACE := 1.2
const SIDESTEP := 1.3
const STAND_OFF := 0.8
const RINGS: Array[float] = [0.55, 0.75, 0.95, 1.1]
const RING_BEARINGS := 24
const SPREAD_WEIGHT := 2.0
const CIRCLE_STEP := PI / 4.0
const CIRCLE_REACH := 1.5
const PURSUIT_SECONDS := 0.5
const SCREEN_MARGIN := 120.0
const HEIGHT := 1.6
const LEVELS_PER_METRE := 10.0
const LIGHT_GAP := 0.05
const ARRIVED := 0.05
const SLOW := 0.5
const UNBLOCKED := 0.9
const REPLAN_SECONDS := 0.15
const LEAN_RATE := deg_to_rad(180)
const LEANS := {
	State.WINDUP: deg_to_rad(40),
	State.LUNGE: deg_to_rad(-35),
	State.RECOVER: deg_to_rad(-15),
	State.HOP: deg_to_rad(-20),
}
const STONE := Color("6b7876")
const GREY := Color("2c3634")
const GLOW := Color("c8f5ef")
const BRIGHTEN_SECONDS := 0.15
const STEP_DEPTH := 0.5
const SQUEEZE := 0.05
const HOP_SPEED := 9.0
const HOP_HEIGHT := 1.0
const HOP_CLEARANCE := 2.0

@export var chase_speed := 5.0
@export var windup_range := 5.5
@export var windup_time := 0.5
@export var warning_time := 0.79
@export var pinned_extra_time := 0.2
@export var aim_time := 0.25
@export_range(0, 1) var lead := 1.0
@export var lunge_distance := 7.0
@export var lunge_time := 0.5
@export var recovery_time := 0.3
@export var attack_interval := 1.1
@export var spacing := 9.0
@export var wake_time := 3.0
@export_range(0, 1440, 1, "radians_as_degrees") var turn_rate := deg_to_rad(540)
@export var target: Player
@export var follows: GreyWalker
@export var join_delay := 0.0

var state := State.CHASE
var light: LightField
var grids: Dictionary[int, WalkGrid]
var dormant := false

var _state_seconds := 0.0
var _is_leaving_light := false
var _start: Transform3D
var _grid: WalkGrid
var _goal: Vector3
var _turn: Vector3
var _until_replan := 0.0
var _joining_seconds := 0.0
var _seconds_since_windup := INF
var _windup_seconds := 0.0
var _can_attack := false
var _aim: Vector3
var _lunge_start: Vector3
var _was_light_out := false
var _is_caught := false
var _hop_start: Vector3
var _landing := Vector3.INF

@onready var _shape: CollisionShape3D = $Collision
@onready var _pivot: Node3D = $Pivot
@onready var _face: MeshInstance3D = $Pivot/Face
@onready var _ring: MeshInstance3D = $Ring
@onready var _clay: StandardMaterial3D = $Pivot/Body.material_override
@onready var _place := _create_place()

func _ready() -> void:
	add_to_group(GROUP)
	_start = global_transform
	reset_to_start()

func reset_to_start() -> void:
	global_transform = _start
	velocity = Vector3.ZERO
	dormant = follows != null
	_is_leaving_light = false
	_joining_seconds = 0.0
	_seconds_since_windup = INF
	_enter(State.CHASE)
	_pivot.rotation.x = 0.0
	_pivot.position.y = 0.0
	_landing = Vector3.INF
	_show_state(0.0)
	reset_physics_interpolation()

func _physics_process(delta: float) -> void:
	if not _grid:
		_grid = grids.get_or_add(roundi(global_position.y * LEVELS_PER_METRE), WalkGrid.new())
		_grid.survey(self, _shape, global_position)
		_grid.survey(self, _shape, target.global_position)
	if dormant and follows.state == State.AWAKE:
		_joining_seconds += delta
		if _joining_seconds >= join_delay:
			dormant = false
			_is_leaving_light = true
	_is_leaving_light = _is_leaving_light and light.contains(global_position)
	if not dormant and state != State.AWAKE:
		_state_seconds += delta
		_seconds_since_windup += delta
		_act(delta)
	_show_state(delta)

func _act(delta: float) -> void:
	if state == State.LUNGE:
		_lunge(delta)
	elif state == State.REBOUND:
		_rebound(delta)
	elif state == State.HOP:
		_hop()
	elif light.contains(global_position) and not _is_leaving_light:
		_stay_calm()
	else:
		match state:
			State.CALMED:
				_enter(State.CHASE)
			State.CHASE:
				_chase(delta)
			State.WINDUP:
				_wind_up(delta)
			State.RECOVER:
				if _state_seconds >= recovery_time:
					_enter(State.CHASE)

func _enter(next: State) -> void:
	state = next
	_state_seconds = 0.0
	_until_replan = 0.0
	_can_attack = false

func _stay_calm() -> void:
	if state != State.CALMED:
		_enter(State.CALMED)
	elif _state_seconds >= wake_time:
		_enter(State.AWAKE)
		woke.emit()

func _wind_up(delta: float) -> void:
	if _is_target_falling() or not _is_on_screen(global_position, 0.0):
		_enter(State.CHASE)
		return
	if _state_seconds <= aim_time:
		_take_aim()
	_face_towards(_flat(_aim - global_position), delta)
	if _state_seconds >= _windup_seconds:
		_lunge_start = global_position
		_was_light_out = light.radius > 0.0
		_is_caught = false
		_enter(State.LUNGE)

func _take_aim() -> void:
	var travel := _travel_seconds(target.global_position)
	_aim = _expect_target_in(maxf(windup_time, warning_time - travel) - _state_seconds + travel)
	if _flat(_aim - global_position).length() < TOUCH_DISTANCE:
		_aim = target.global_position
	_windup_seconds = maxf(windup_time, warning_time - _travel_seconds(_aim))
	if _is_target_pinned():
		_windup_seconds += pinned_extra_time

func _travel_seconds(point: Vector3) -> float:
	return maxf(_flat(point - global_position).length() - TOUCH_DISTANCE, 0.0) * lunge_time / lunge_distance

func _expect_target_in(seconds: float) -> Vector3:
	var motion := _flat(target.velocity) * seconds * lead
	var obstacle := KinematicCollision3D.new()
	if target.test_move(_lifted(target.global_transform), motion, obstacle):
		motion = obstacle.get_travel()
	return target.global_position + _flat(motion)

func _is_target_pinned() -> bool:
	var sideways := _flat(_aim - global_position).normalized().rotated(Vector3.UP, PI / 2.0) * SIDESTEP
	var from := _lifted(target.global_transform)
	return [sideways, -sideways].any(func(step: Vector3) -> bool: return target.test_move(from, step) or _ground_below(target.global_position + step).is_empty())

func _lunge(delta: float) -> void:
	var lunge := -global_basis.z * lunge_distance / lunge_time
	velocity = lunge
	move_and_slide()
	_notice_light()
	var blocked := get_position_delta().dot(lunge) < UNBLOCKED * lunge.length_squared() * delta
	if _to_target().length() <= TOUCH_DISTANCE and not _is_target_falling():
		target.hurt()
		_enter(State.REBOUND)
	elif blocked or _state_seconds + delta * 0.5 >= lunge_time:
		if (light.contains(global_position) and not _is_caught) or not _can_stay(global_position):
			_enter(State.REBOUND)
		else:
			_settle()

func _notice_light() -> void:
	var is_light_out := light.radius > 0.0
	if is_light_out and not _was_light_out:
		_is_caught = light.contains(global_position)
	_was_light_out = is_light_out

func _rebound(delta: float) -> void:
	global_position = global_position.move_toward(_lunge_start, lunge_distance / lunge_time * delta)
	if global_position.distance_to(_lunge_start) <= ARRIVED:
		_settle()

func _hop() -> void:
	var progress := minf(_state_seconds * HOP_SPEED / _hop_start.distance_to(_landing), 1.0)
	global_position = _hop_start.lerp(_landing, progress)
	_pivot.position.y = HOP_HEIGHT * sin(PI * progress) if progress < 1.0 else 0.0
	if progress >= 1.0:
		_settle()

func _settle() -> void:
	_enter(State.CALMED if light.contains(global_position) else State.RECOVER)

func _chase(delta: float) -> void:
	_plan(delta)
	_can_attack = not _is_leaving_light and _is_in_range()
	if _can_attack and _is_my_turn():
		_enter(State.WINDUP)
		_seconds_since_windup = 0.0
		_wind_up(delta)
		return
	if _landing.is_finite() and global_position.distance_to(_goal) <= ARRIVED:
		_hop_start = global_position
		_enter(State.HOP)
		return
	var step := (_turn - global_position).limit_length(chase_speed * delta) / delta
	var wanted := _keep_out_of_light((step + _push_from_others() * chase_speed).limit_length(chase_speed), delta)
	velocity = _keep_to_real_ground(wanted, delta)
	_face_towards(velocity if velocity.length() > SLOW else _to_target(), delta)
	move_and_slide()

func _is_in_range() -> bool:
	if _to_target().length() > _reach() + 1.0:
		return false
	var travel := _travel_seconds(target.global_position)
	var expected := _expect_target_in(maxf(windup_time, warning_time - travel) + travel)
	var is_settled := global_position.distance_to(_goal) <= ARRIVED
	return _flat(expected - global_position).length() <= (_reach() if is_settled else windup_range) and _can_lunge(global_position, expected)

func _reach() -> float:
	return lunge_distance + TOUCH_DISTANCE

func _is_my_turn() -> bool:
	return not target.is_in_grace() and not _is_target_falling() and not _others().any(_goes_before)

func _goes_before(other: GreyWalker) -> bool:
	return other._seconds_since_windup < attack_interval or (other._can_attack and other._seconds_since_windup > _seconds_since_windup)

func _plan(delta: float) -> void:
	_until_replan -= delta
	_grid.refresh(light)
	if _until_replan > 0.0 and global_position.distance_to(_turn) > ARRIVED and not light.contains(_turn):
		return
	_until_replan = REPLAN_SECONDS
	var area := _grid.area_at(global_position)
	_goal = _choose_goal(area)
	_turn = _grid.next_turn(global_position, _step_around_target(area))

func _choose_goal(area: int) -> Vector3:
	_landing = Vector3.INF
	var others := _others()
	var center := _expect_target_in(PURSUIT_SECONDS)
	var costs: Dictionary[Vector3, float] = {}
	for ring in RINGS:
		for i in RING_BEARINGS:
			var point := _grid.snap(center + Vector3.FORWARD.rotated(Vector3.UP, TAU * i / RING_BEARINGS) * ring * windup_range)
			if _grid.is_open(point, area) and not costs.has(point):
				costs[point] = absf(ring - STAND_OFF) * windup_range + point.distance_to(global_position) + _crowding(point, others)
	var points := costs.keys()
	points.sort_custom(func(a: Vector3, b: Vector3) -> bool: return costs[a] < costs[b])
	for point in points + _grid.points_by_distance(target.global_position, _reach(), area):
		if not _is_taken(point, others) and _can_lunge(point, target.global_position):
			return point
	var closest := _grid.nearest_point(target.global_position, area)
	_landing = _choose_landing(closest, others)
	return closest

func _choose_landing(from: Vector3, others: Array[GreyWalker]) -> Vector3:
	var gap := _flat(target.global_position - from).length()
	for point in _grid.landings(from, lunge_distance, target.global_position):
		var left := _flat(target.global_position - point).length()
		if left >= gap:
			break
		if left >= HOP_CLEARANCE and not _is_taken(point, others) and not test_move(_lifted(Transform3D(Basis.IDENTITY, from)), _flat(point - from)):
			return point
	return Vector3.INF

func _crowding(point: Vector3, others: Array[GreyWalker]) -> float:
	var cost := 0.0
	for other in others:
		if not other.dormant and other.state != State.CALMED:
			cost += maxf(spacing - point.distance_to(other.global_position), 0.0) * SPREAD_WEIGHT
	return cost

func _is_taken(point: Vector3, others: Array[GreyWalker]) -> bool:
	return others.any(func(other: GreyWalker) -> bool: return other.global_position.distance_to(point) < PERSONAL_SPACE)

func _step_around_target(area: int) -> Vector3:
	var from := -_to_target()
	var angle := from.signed_angle_to(_flat(_goal - target.global_position), Vector3.UP)
	if absf(angle) <= CIRCLE_STEP or from.length() > CIRCLE_REACH * windup_range:
		return _goal
	var step := target.global_position + from.normalized().rotated(Vector3.UP, signf(angle) * CIRCLE_STEP) * maxf(from.length(), STAND_OFF * windup_range)
	return step if _grid.is_open(step, area) else _goal

func _can_lunge(from: Vector3, to: Vector3) -> bool:
	var path := _flat(to - from)
	var motion := path.limit_length(maxf(path.length() - TOUCH_DISTANCE, 0.0))
	return _is_on_screen(from) and not test_move(_lifted(Transform3D(Basis.IDENTITY, from)), motion)

func _is_on_screen(point: Vector3, margin := SCREEN_MARGIN) -> bool:
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return true
	var screen := get_viewport().get_visible_rect().grow(-margin)
	return screen.has_point(camera.unproject_position(point)) and screen.has_point(camera.unproject_position(point + Vector3.UP * HEIGHT))

func _lifted(place: Transform3D) -> Transform3D:
	return place.translated(WalkGrid.ABOVE_GROUND)

func _flat(vector: Vector3) -> Vector3:
	return vector * Vector3(1, 0, 1)

func _keep_out_of_light(wanted: Vector3, delta: float) -> Vector3:
	var away := (global_position + wanted * delta - light.position) * Vector3(1, 0, 1)
	var limit := light.radius + LIGHT_GAP
	if light.radius <= 0.0 or _is_leaving_light or away.length() >= limit:
		return wanted
	var edge := light.position + away.normalized() * limit
	return ((edge - global_position) * Vector3(1, 0, 1) / delta).limit_length(chase_speed)

func _keep_to_real_ground(wanted: Vector3, delta: float) -> Vector3:
	for step: Vector3 in [wanted, wanted * Vector3.RIGHT, wanted * Vector3.BACK]:
		if _can_stay(global_position + step * delta):
			return step
	return Vector3.ZERO

func _can_stay(point: Vector3) -> bool:
	var ground := _ground_below(point)
	if ground.is_empty() or ground.collider is Remembered:
		return false
	_place.transform.origin = point + WalkGrid.ABOVE_GROUND + _shape.position
	return get_world_3d().direct_space_state.intersect_shape(_place, 1).is_empty()

func _ground_below(point: Vector3) -> Dictionary:
	var down := PhysicsRayQueryParameters3D.create(point + WalkGrid.ABOVE_GROUND, point - WalkGrid.ABOVE_GROUND, collision_mask)
	return get_world_3d().direct_space_state.intersect_ray(down)

func _create_place() -> PhysicsShapeQueryParameters3D:
	var place := PhysicsShapeQueryParameters3D.new()
	place.shape = _shape.shape.duplicate()
	place.shape.radius -= SQUEEZE
	place.collision_mask = Remembered.PLACE_LAYER
	return place

func _is_target_falling() -> bool:
	return target.global_position.y < global_position.y - STEP_DEPTH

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
	_clay.albedo_color = _body_colour()
	_face.visible = not dormant
	_ring.visible = state == State.CALMED
	_ring.set_instance_shader_parameter(&"filled", _state_seconds / wake_time if state == State.CALMED else 0.0)

func _body_colour() -> Color:
	match state:
		State.AWAKE:
			return Player.WARM
		State.WINDUP:
			return GREY.lerp(GLOW, minf(_state_seconds / BRIGHTEN_SECONDS, 1.0))
		State.LUNGE:
			return GLOW
	return STONE if dormant else GREY
