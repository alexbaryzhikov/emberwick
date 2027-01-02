extends RefCounted

const MOVES: Array[StringName] = [&"move_left", &"move_right", &"move_up", &"move_down"]
const FACING_DEGREES := 1.0
const WALKING_DEGREES := 20.0
const ARRIVED := 0.08
const TURN_LIMIT := 120
const WALK_LIMIT := 300
const RELEASE_FRAMES := 6
const SETTLE_FRAMES := 18
const BEARINGS := 36
const DISTANCE_STEP := 0.5

var t
var room: Room
var hero: Player

func _init(runner, path: String) -> void:
	t = runner
	room = load(path).instantiate()
	t.root.add_child(room)
	hero = room.get_node("Hero")

func close() -> void:
	for action in MOVES + [&"throw"]:
		Input.action_release(action)
	room.free()

func wait(frames: int) -> void:
	for i in frames:
		await t.physics_frame

func place(spot: Vector3) -> void:
	hero.global_position = spot
	hero.reset_physics_interpolation()
	await wait(3)

func solid(names: Array) -> Array:
	return names.map(func(name): return room.get_node(name).solid)

func is_solid(name: String) -> bool:
	return room.get_node(name).solid

func face(direction: Vector3) -> void:
	var frames := 0
	while _steer(direction) > FACING_DEGREES and frames < TURN_LIMIT:
		await t.physics_frame
		frames += 1
	await stop()
	t.eq(frames < TURN_LIMIT, true, "faces %s" % direction)

func stop() -> void:
	for action in MOVES:
		Input.action_release(action)
	await wait(2)

func walk_to(goal: Vector3) -> void:
	var frames := 0
	while (goal - hero.global_position).slide(Vector3.UP).length() > ARRIVED and frames < WALK_LIMIT:
		_hold(&"move_up", _steer(goal - hero.global_position) < WALKING_DEGREES)
		await t.physics_frame
		frames += 1
	await stop()
	t.eq(frames < WALK_LIMIT, true, "reaches %s, stopped at %s" % [goal, hero.global_position])

func push(direction: Vector3, frames: int) -> void:
	await face(direction)
	Input.action_press(&"move_up")
	await wait(frames)
	await stop()

func throw_at(target: Vector3) -> void:
	await face(target - hero.global_position)
	var strength := inverse_lerp(Lantern.MIN_THROW, Lantern.MAX_THROW, hero.global_position.distance_to(target))
	await _press_throw(clampi(roundi(strength * Lantern.FULL_THROW_SECONDS * Engine.physics_ticks_per_second), 1, 60))
	t.eq(hero.lantern.state, Lantern.State.LANDED, "lands near %s" % target)

func recall() -> void:
	await _press_throw(2)
	t.eq(hero.lantern.state, Lantern.State.CARRIED, "recalled")

func recall_and_run() -> void:
	Input.action_press(&"move_up")
	hero.lantern.recall()
	await wait(30)
	t.eq(hero.global_position.y < -0.5, true, "falls, at %s" % hero.global_position)
	await stop()
	await wait(40)

func shine(point: Vector3) -> void:
	room.light.position = point
	room.light.radius = Lantern.LIGHT_RADIUS
	hero.lantern.state = Lantern.State.LANDED
	hero.lantern.global_position = point
	await wait(SETTLE_FRAMES)

func lit_from(point: Vector3) -> Array[String]:
	var light := LightField.new()
	light.position = point
	light.radius = Lantern.LIGHT_RADIUS
	var names: Array[String] = []
	for object in room.find_children("*", "StaticBody3D", true, false):
		if object is Remembered and light.contains(object.global_position):
			names.append(String(object.name))
	return names

func landings(spots: Array[Vector3]) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	await wait(2)
	for spot in spots:
		hero.global_position = spot
		for i in BEARINGS:
			var direction := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / BEARINGS)
			for distance in _distances():
				var landing := hero.lantern.find_landing(spot + direction * distance)
				if landing.has_ground:
					found.append({"from": spot, "point": landing.point, "lit": lit_from(landing.point)})
	return found

func spots_in(area: Rect2, step: float) -> Array[Vector3]:
	var spots: Array[Vector3] = []
	for i in floori(area.size.x / step) + 1:
		for j in floori(area.size.y / step) + 1:
			spots.append(Vector3(area.position.x + i * step, 0, area.position.y + j * step))
	return spots

func has_all(lit: Array[String], names: Array) -> bool:
	return names.all(func(name): return name in lit)

func check_finished() -> void:
	t.eq([room.result.visible, room.result.text], [true, "done\n" + RoomList.format_time(room.elapsed)], "done, hero at %s" % hero.global_position)
	t.eq(hero.hearts, Player.MAX_HEARTS, "no heart lost")

func _distances() -> Array:
	return range(roundi((Lantern.MAX_THROW - Lantern.MIN_THROW) / DISTANCE_STEP) + 1).map(func(i): return Lantern.MIN_THROW + i * DISTANCE_STEP)

func _steer(direction: Vector3) -> float:
	var angle := rad_to_deg((-hero.global_basis.z).signed_angle_to(direction * Vector3(1, 0, 1), Vector3.UP))
	var degrees_per_frame := rad_to_deg(hero.move_turn_rate) / Engine.physics_ticks_per_second
	var strength := lerpf(InputMap.action_get_deadzone(&"move_left"), 1.0, minf(absf(angle) / degrees_per_frame, 1.0))
	_hold(&"move_left", angle > FACING_DEGREES, strength)
	_hold(&"move_right", angle < -FACING_DEGREES, strength)
	return absf(angle)

func _hold(action: StringName, held: bool, strength := 1.0) -> void:
	if held:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)

func _press_throw(frames: int) -> void:
	Input.action_press(&"throw")
	await wait(frames)
	Input.action_release(&"throw")
	await wait(RELEASE_FRAMES)
	while hero.lantern.state in [Lantern.State.FLYING, Lantern.State.RETURNING]:
		await t.physics_frame
	await wait(SETTLE_FRAMES)
