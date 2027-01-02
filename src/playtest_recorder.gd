class_name PlaytestRecorder
extends Node

const FOLDER := "user://playtests"
const SAMPLE_FRAMES := 6
const HEARTBEAT_FRAMES := 60
const AFTER_EVERYTHING := 1000
const FALL_DEPTH := 0.5
const FLAT := Vector3(1, 0, 1)

class WalkerMemory:
	var name: String
	var state: GreyWalker.State
	var dormant: bool
	var closest: float

var path: String:
	get:
		return _file.path if _file else ""

var _file: PlaytestFile
var _actions: Array[StringName]
var _scene_id := 0
var _room: Room
var _hero: Player
var _lantern: Lantern
var _walkers: Dictionary[GreyWalker, WalkerMemory]
var _remembered: Dictionary[Remembered, bool]
var _states: Dictionary[String, String]
var _hero_states := PlaytestFormat.state_properties(Player)
var _lantern_states := PlaytestFormat.state_properties(Lantern)

var _attempt := 0
var _is_running := false
var _was_finished := false
var _was_restarted := false
var _tries: Dictionary[String, int]
var _start_frame := 0
var _throw := 0
var _windup_frame := 0
var _light_frame := 0
var _is_light_on := false
var _hearts := 0
var _is_falling := false
var _stood_at: Vector3
var _is_exit_open := false
var _last_sample := []
var _last_sample_frame := 0

static func is_wanted(is_editor_build: bool, display: String, main_loop_script: Script) -> bool:
	return is_editor_build and display != "headless" and main_loop_script == null

func _ready() -> void:
	process_physics_priority = AFTER_EVERYTHING
	process_mode = PROCESS_MODE_ALWAYS
	set_physics_process(false)
	if is_wanted(OS.has_feature("editor"), DisplayServer.get_name(), get_tree().get_script()):
		start(FOLDER)

func start(folder: String) -> void:
	_file = PlaytestFile.create(folder)
	if not _file:
		return
	_actions = PlaytestFormat.own_actions()
	_write("session", PlaytestFormat.describe_session())
	set_physics_process(true)

func stop() -> void:
	if not _file:
		return
	_end_attempt("quit")
	_write("session_end")
	_file.close()
	_file = null
	set_physics_process(false)

func _exit_tree() -> void:
	stop()

func _notification(what: int) -> void:
	if _file and what in [NOTIFICATION_WM_WINDOW_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		_write("focus", {"focused": what == NOTIFICATION_WM_WINDOW_FOCUS_IN})

func _physics_process(_delta: float) -> void:
	_watch_input()
	_follow_scene()
	if _is_running:
		_watch_room()
	_file.flush_when_due()

func _write(event: String, details := {}) -> void:
	var line := {"t": snappedf(Time.get_ticks_usec() / 1e6, 0.001), "f": Engine.get_physics_frames()}
	if _is_running:
		line["a"] = _attempt
	line["e"] = event
	line.merge(details)
	_file.write(line)

func _watch_input() -> void:
	var pressed: Array[StringName] = []
	var released: Array[StringName] = []
	for action in _actions:
		if Input.is_action_just_pressed(action):
			pressed.append(action)
		if Input.is_action_just_released(action):
			released.append(action)
	if pressed:
		_write("press", {"actions": pressed})
	if released:
		_write("release", {"actions": released})

func _follow_scene() -> void:
	var scene := get_tree().current_scene
	var scene_id := scene.get_instance_id() if scene else 0
	if scene_id != _scene_id:
		_end_attempt("left")
		_scene_id = scene_id
		_room = scene as Room
		if _room:
			_enter_room()
		elif scene:
			_write("scene", {"scene": scene.scene_file_path})
	elif _was_finished:
		_end_attempt("finished")
	elif _was_restarted:
		_end_attempt("restarted")
		_begin_attempt()
	_was_finished = false
	_was_restarted = false

func _enter_room() -> void:
	_room.finished.connect(func() -> void: _was_finished = true)
	_room.restarted.connect(func() -> void: _was_restarted = true)
	_hero = null
	_walkers.clear()
	_remembered.clear()
	for hero: Player in _room.find_children("*", "Player", true, false):
		_hero = hero
	for walker: GreyWalker in _room.find_children("*", "GreyWalker", true, false):
		_walkers[walker] = WalkerMemory.new()
		_walkers[walker].name = _room.get_path_to(walker)
	for thing: Remembered in _room.find_children("*", "Remembered", true, false):
		_remembered[thing] = thing.solid
	if not _hero or not _hero.lantern:
		return
	_lantern = _hero.lantern
	if not _tries.has(_room.scene_file_path):
		_write("room", PlaytestFormat.describe_room(_room))
	_begin_attempt()

func _begin_attempt() -> void:
	var room_path := _room.scene_file_path
	_tries[room_path] = _tries.get(room_path, 0) + 1
	_attempt += 1
	_is_running = true
	_start_frame = Engine.get_physics_frames()
	_throw = 0
	_is_light_on = false
	_is_falling = false
	_hearts = _hero.hearts
	_stood_at = _hero.global_position
	_is_exit_open = _can_leave()
	_last_sample = []
	_states = _read_states()
	for walker in _walkers:
		_walkers[walker].state = walker.state
		_walkers[walker].dormant = walker.dormant
	for thing in _remembered:
		_remembered[thing] = thing.solid
	_write("attempt", {
		"room": room_path,
		"title": PlaytestFormat.title(_room),
		"try": _tries[room_path],
		"walkers": _walkers.values().map(func(memory: WalkerMemory) -> String: return memory.name),
		"exit_open": _is_exit_open,
	})

func _end_attempt(how: String) -> void:
	if not _is_running:
		return
	_write("attempt_end", {"how": how, "seconds": _seconds_since(_start_frame), "hearts": _hearts})
	_is_running = false

func _watch_room() -> void:
	var switched := _watch_remembered()
	_watch_states(switched)
	_watch_light()
	_watch_hero()
	_watch_exit()
	_watch_samples()
	if _hearts <= 0:
		_write("defeat", {"at": PlaytestFormat.point(_hero.global_position)})
		_end_attempt("defeated")

func _watch_remembered() -> Dictionary:
	var appeared: Array[String] = []
	var vanished: Array[String] = []
	for thing in _remembered:
		if thing.solid != _remembered[thing]:
			_remembered[thing] = thing.solid
			(appeared if thing.solid else vanished).append(String(_room.get_path_to(thing)))
	return {"appeared": appeared, "vanished": vanished}

func _read_states() -> Dictionary[String, String]:
	var states: Dictionary[String, String] = {}
	for property in _hero_states:
		states["hero." + property.trim_prefix("_")] = PlaytestFormat.state_name(_hero_states[property], _hero.get(property))
	for property in _lantern_states:
		states["lantern." + property.trim_prefix("_")] = PlaytestFormat.state_name(_lantern_states[property], _lantern.get(property))
	return states

func _watch_states(switched: Dictionary) -> void:
	var before := _states
	_states = _read_states()
	for state in _states:
		if _states[state] != before[state]:
			_write("state", {"who": state, "from": before[state], "to": _states[state]})
	_watch_windup(_hero_action(before), _hero_action(_states))
	var has_told := _watch_lantern(before["lantern.state"], _states["lantern.state"], switched)
	if not has_told and (switched.appeared or switched.vanished):
		_write("switch", switched)

func _hero_action(states: Dictionary[String, String]) -> String:
	for property in _hero_states:
		if _hero_states[property].has("AIMING"):
			return states["hero." + property.trim_prefix("_")]
	return ""

func _watch_windup(from: String, to: String) -> void:
	if from == to:
		return
	if to == "AIMING":
		_throw += 1
		_windup_frame = Engine.get_physics_frames()
		_write("windup", {"throw": _throw, "at": PlaytestFormat.point(_hero.global_position), "facing": PlaytestFormat.degrees(_hero.global_rotation.y)})
	elif from == "AIMING" and to == "RELEASING":
		_write("let_go", {"throw": _throw, "hold": _seconds_since(_windup_frame)})
	elif from == "AIMING" or (from == "RELEASING" and _states["lantern.state"] != "FLYING"):
		_write("windup_cancelled", {"throw": _throw, "hold": _seconds_since(_windup_frame)})

func _watch_lantern(from: String, to: String, switched: Dictionary) -> bool:
	if from == to:
		return false
	var at := {"throw": _throw, "at": PlaytestFormat.point(_lantern.global_position)}
	match [from, to]:
		[_, "FLYING"]:
			_write("throw", _describe_throw())
		[_, "LANDED"]:
			_light_frame = Engine.get_physics_frames()
			_is_light_on = true
			_write("land", at.merged(switched).merged({"in_light": _walkers_in_light()}))
			return true
		["FLYING", "RETURNING"]:
			_write("turn_back", at)
		["LANDED", "RETURNING"]:
			_is_light_on = false
			_write("recall", at.merged(switched).merged({"hero_at": PlaytestFormat.point(_hero.global_position), "light_seconds": _seconds_since(_light_frame)}))
			return true
		["RETURNING", "CARRIED"]:
			_write("catch", {"throw": _throw, "at": PlaytestFormat.point(_hero.global_position)})
	return false

func _describe_throw() -> Dictionary:
	var details := {"throw": _throw, "from": PlaytestFormat.point(_hero.global_position)}
	var aimed: Variant = _hero.get(&"_target")
	var landing: Lantern.Landing = _lantern.get(&"_landing")
	if aimed is Vector3:
		details["aimed"] = PlaytestFormat.point(aimed)
	if landing:
		details["landing"] = PlaytestFormat.point(landing.point)
		details["ground"] = landing.has_ground
	return details

func _watch_light() -> void:
	var is_on := _room.light.radius > 0.0
	if is_on == _is_light_on:
		return
	_is_light_on = is_on
	var details := {"at": PlaytestFormat.point(_room.light.position), "radius": PlaytestFormat.metres(_room.light.radius)}
	if is_on:
		_light_frame = Engine.get_physics_frames()
	else:
		details["light_seconds"] = _seconds_since(_light_frame)
	_write("light_on" if is_on else "light_off", details)

func _walkers_in_light() -> Dictionary:
	var inside := {}
	for walker in _walkers:
		if not walker.dormant and walker.state != GreyWalker.State.AWAKE and _room.light.contains(walker.global_position):
			inside[_walkers[walker].name] = GreyWalker.State.find_key(walker.state)
	return inside

func _watch_hero() -> void:
	var is_hurt := _hero.hearts < _hearts
	_hearts = _hero.hearts
	var attackers: Array[String] = []
	for walker in _walkers:
		if _watch_walker(walker, is_hurt):
			attackers.append(_walkers[walker].name)
	if is_hurt:
		_write("hurt", {
			"hearts": _hearts,
			"by": attackers,
			"at": PlaytestFormat.point(_hero.global_position),
			"facing": PlaytestFormat.degrees(_hero.global_rotation.y),
		}.merged(_states))
	_watch_fall()

func _watch_walker(walker: GreyWalker, is_hurt: bool) -> bool:
	var memory := _walkers[walker]
	var distance := ((walker.global_position - _hero.global_position) * FLAT).length()
	if memory.dormant and not walker.dormant:
		_write("joined", {"who": memory.name, "at": PlaytestFormat.point(walker.global_position)})
	memory.dormant = walker.dormant
	var from := memory.state
	memory.closest = minf(memory.closest, distance) if from == GreyWalker.State.LUNGE else distance
	if walker.state == from:
		return false
	memory.state = walker.state
	var details := {
		"who": memory.name,
		"from": PlaytestFormat.state_name(GreyWalker.State, from),
		"to": PlaytestFormat.state_name(GreyWalker.State, walker.state),
		"at": PlaytestFormat.point(walker.global_position),
		"hero_distance": PlaytestFormat.metres(distance),
	}
	var has_hit := from == GreyWalker.State.LUNGE and is_hurt and distance <= GreyWalker.TOUCH_DISTANCE
	if from == GreyWalker.State.LUNGE:
		details["closest"] = PlaytestFormat.metres(memory.closest)
		details["hit"] = has_hit
	_write("walker", details)
	if walker.state == GreyWalker.State.AWAKE:
		_write("woke", {"who": memory.name, "left": _walkers.keys().filter(func(other: GreyWalker) -> bool: return other.state != GreyWalker.State.AWAKE).size()})
	return has_hit

func _watch_fall() -> void:
	var position := _hero.global_position
	if _hero.is_on_floor():
		_stood_at = position
		_is_falling = false
	elif _is_falling and position.is_equal_approx(_hero.last_safe):
		_is_falling = false
		_write("rescued", {"to": PlaytestFormat.point(position)})
	elif not _is_falling and position.y < _hero.last_safe.y - FALL_DEPTH:
		_is_falling = true
		_write("fall", {"at": PlaytestFormat.point(_stood_at)})

func _can_leave() -> bool:
	return _room.exit != null and _room.exit.monitoring

func _watch_exit() -> void:
	var is_open := _can_leave()
	if is_open and not _is_exit_open:
		_write("exit_open")
	_is_exit_open = is_open

func _watch_samples() -> void:
	var frame := Engine.get_physics_frames()
	var is_last := _hearts <= 0
	if (frame - _start_frame) % SAMPLE_FRAMES != 0 and not is_last:
		return
	var sample := [_sample_hero(), _walkers.keys().map(_sample_walker)]
	if sample == _last_sample and frame - _last_sample_frame < HEARTBEAT_FRAMES:
		return
	_last_sample = sample
	_last_sample_frame = frame
	_write("sample", {"v": sample[0], "w": sample[1]})

func _sample_hero() -> Array:
	var values := PlaytestFormat.point(_hero.global_position)
	values.append(PlaytestFormat.degrees(_hero.global_rotation.y))
	values.append_array(PlaytestFormat.point(_hero.velocity))
	values.append(_hero.hearts)
	values.append_array(_states.values())
	values.append_array(PlaytestFormat.point(_lantern.global_position))
	values.append_array(PlaytestFormat.point(_room.light.position))
	values.append(PlaytestFormat.metres(_room.light.radius))
	values.append_array(_sample_cursor())
	return values

func _sample_cursor() -> Array:
	var cursor := get_viewport().get_mouse_position()
	var values := [roundi(cursor.x), roundi(cursor.y), null, null]
	var camera := get_viewport().get_camera_3d()
	if camera:
		var ground := Plane(Vector3.UP, _hero.last_safe.y)
		var hit: Variant = ground.intersects_ray(camera.project_ray_origin(cursor), camera.project_ray_normal(cursor))
		if hit != null:
			values[2] = PlaytestFormat.metres(hit.x)
			values[3] = PlaytestFormat.metres(hit.z)
	return values

func _sample_walker(walker: GreyWalker) -> Array:
	return PlaytestFormat.point(walker.global_position) + [PlaytestFormat.degrees(walker.global_rotation.y), PlaytestFormat.state_name(GreyWalker.State, walker.state), 1 if walker.dormant else 0]

func _seconds_since(frame: int) -> float:
	return snappedf(float(Engine.get_physics_frames() - frame) / Engine.physics_ticks_per_second, 0.001)
