extends RefCounted

const PLAN_POSITIONS := {
	"Bridge1": Vector3(1, 0, 0.75),
	"Bridge2": Vector3(1, 0, 2.25),
	"Bridge3": Vector3(1, 0, 3.75),
	"Bridge4": Vector3(1, 0, 5.25),
	"Gate": Vector3(1, 0, 6.8),
	"Pillar": Vector3(0, 0, 3),
}
const ALL_LIT: Array[String] = ["Bridge1", "Bridge2", "Bridge3", "Bridge4", "Gate"]
const MOVES: Array[StringName] = [&"move_left", &"move_right", &"move_up", &"move_down"]
const FORWARD := Vector3(0, 0, 1)
const GATE_FRONT := 6.65
const FACING_DEGREES := 1.0
const WALKING_DEGREES := 20.0
const TURN_LIMIT := 120
const RELEASE_FRAMES := 6
const SETTLE_FRAMES := 20
const PUSH_FRAMES := 60
const WALK_LIMIT := 300

func _load_room(t) -> Room:
	var room: Room = load("res://rooms/harbour_puzzle.tscn").instantiate()
	t.root.add_child(room)
	return room

func _wait(t, frames: int) -> void:
	for i in frames:
		await t.physics_frame

func _solid(room: Room, names: Array[String]) -> Array:
	return names.map(func(name): return room.get_node(name).solid)

func _angle_to(hero: Player, direction: Vector3) -> float:
	return rad_to_deg((-hero.global_basis.z).signed_angle_to(direction * Vector3(1, 0, 1), Vector3.UP))

func _steer(hero: Player, direction: Vector3) -> float:
	var angle := _angle_to(hero, direction)
	_hold(&"move_left", angle > FACING_DEGREES)
	_hold(&"move_right", angle < -FACING_DEGREES)
	return absf(angle)

func _hold(action: StringName, held: bool) -> void:
	if held:
		Input.action_press(action)
	else:
		Input.action_release(action)

func _face(t, hero: Player, direction: Vector3) -> void:
	var frames := 0
	while _steer(hero, direction) > FACING_DEGREES and frames < TURN_LIMIT:
		await t.physics_frame
		frames += 1
	await _stop(t)
	t.eq(frames < TURN_LIMIT, true, "faces %s, %s degrees off" % [direction, _angle_to(hero, direction)])

func _stop(t) -> void:
	for action in MOVES:
		Input.action_release(action)
	await _wait(t, 2)

func _push_towards(t, hero: Player, direction: Vector3, frames: int) -> void:
	await _face(t, hero, direction)
	Input.action_press(&"move_up")
	await _wait(t, frames)
	await _stop(t)

func _walk_to(t, hero: Player, goal: Vector3) -> void:
	var frames := 0
	while (goal - hero.global_position).slide(Vector3.UP).length() > 0.06 and frames < WALK_LIMIT:
		_hold(&"move_up", _steer(hero, goal - hero.global_position) < WALKING_DEGREES)
		await t.physics_frame
		frames += 1
	await _stop(t)
	t.eq(frames < WALK_LIMIT, true, "reaches %s, stopped at %s" % [goal, hero.global_position])

func _press_throw(t, hero: Player, frames: int) -> void:
	Input.action_press(&"throw")
	await _wait(t, frames)
	Input.action_release(&"throw")
	await _wait(t, RELEASE_FRAMES)
	while hero.lantern.state in [Lantern.State.FLYING, Lantern.State.RETURNING]:
		await t.physics_frame
	await _wait(t, SETTLE_FRAMES)

func _throw_at(t, hero: Player, target: Vector3) -> void:
	await _face(t, hero, target - hero.global_position)
	var distance := hero.global_position.distance_to(target)
	var strength := inverse_lerp(Lantern.MIN_THROW, Lantern.MAX_THROW, distance)
	await _press_throw(t, hero, roundi(strength * Lantern.FULL_THROW_SECONDS * Engine.physics_ticks_per_second))

func test_layout_matches_rules(t) -> void:
	var room := _load_room(t)
	for name in PLAN_POSITIONS:
		var node: Node3D = room.get_node_or_null(name)
		t.eq(node != null and node.global_position.is_equal_approx(PLAN_POSITIONS[name]), true, "%s is at %s" % [name, PLAN_POSITIONS[name]])
	for name in ALL_LIT:
		var object := room.get_node_or_null(name) as Remembered
		t.eq(object != null and object.mode == LightField.Mode.PAST_ONLY, true, "%s is past only" % name)
	room.free()

func test_pillar_lights_everything(t) -> void:
	var room := _load_room(t)
	var hero: Player = room.get_node("Hero")
	hero.global_position = Vector3(1, 0, -1)
	await _wait(t, 3)
	hero.lantern.throw_to(Vector3(-0.45, 0, 2.55))
	await _wait(t, 40)
	t.eq(hero.lantern.state, Lantern.State.LANDED, "lands on the pillar")
	t.eq(_solid(room, ALL_LIT), [true, true, true, true, true], "whole bridge and gate")
	room.free()

func test_plays_from_start_to_exit(t) -> void:
	var room := _load_room(t)
	var hero: Player = room.get_node("Hero")
	var rubble: Remembered = room.get_node("Rubble")
	var started := Engine.get_physics_frames()
	await _wait(t, 5)
	await _push_towards(t, hero, FORWARD, 2 * PUSH_FRAMES)
	t.eq(hero.global_position.z < -8.0, true, "rubble blocks the corridor, hero at %s" % hero.global_position)
	await _press_throw(t, hero, 2)
	t.eq(rubble.solid, false, "light removes the rubble")
	await _walk_to(t, hero, Vector3(1, 0, -5))
	await _press_throw(t, hero, 2)
	t.eq([hero.lantern.state, rubble.solid], [Lantern.State.CARRIED, true], "recalled, rubble is back")
	await _walk_to(t, hero, Vector3(1, 0, -2.5))
	await _throw_at(t, hero, PLAN_POSITIONS["Pillar"])
	t.eq(_solid(room, ALL_LIT), [true, true, true, true, true], "pillar throw lights everything")
	await _walk_to(t, hero, Vector3(1, 0, 0.5))
	await _walk_to(t, hero, Vector3(1, 0, 6))
	await _push_towards(t, hero, FORWARD, PUSH_FRAMES)
	t.eq(hero.global_position.z < GATE_FRONT, true, "gate blocks, hero at %s" % hero.global_position)
	await _press_throw(t, hero, 2)
	t.eq(_solid(room, ALL_LIT), [false, false, false, false, false], "recall removes the bridge and the gate")
	t.eq(hero.is_on_floor() and absf(hero.global_position.y) < 0.02, true, "hero waits safely at the gate, at %s" % hero.global_position)
	t.eq(room.result.visible, false, "not done yet")
	await _walk_to(t, hero, room.exit.global_position)
	var seconds := (Engine.get_physics_frames() - started) / 60.0
	t.eq(room.result.visible, true, "done")
	t.eq(absf(room.elapsed - seconds) < 0.5, true, "took %s s, shows %s s" % [seconds, room.elapsed])
	t.eq(room.result.text, "done\n0:%02d" % int(room.elapsed), "shows the time")
	var shown: String = room.result.text
	await _wait(t, 90)
	t.eq(room.result.text, shown, "time stops at the exit")
	t.eq(hero.hearts, Player.MAX_HEARTS, "no heart lost")
	room.free()

func test_crosses_the_bridge_with_one_small_turn(t) -> void:
	var room := _load_room(t)
	var hero: Player = room.get_node("Hero")
	hero.global_position = Vector3(0, 0, -3)
	room.light.position = PLAN_POSITIONS["Pillar"]
	room.light.radius = Lantern.LIGHT_RADIUS
	await _wait(t, SETTLE_FRAMES)
	Input.action_press(&"move_left")
	await _wait(t, 7)
	await _stop(t)
	var turned := _angle_to(hero, FORWARD)
	t.eq(absf(turned) > 5.0 and absf(turned) < 12.0, true, "a small turn, %s degrees" % turned)
	Input.action_press(&"move_up")
	var lowest := 0.0
	for i in 2 * PUSH_FRAMES:
		await t.physics_frame
		lowest = minf(lowest, hero.global_position.y)
	await _stop(t)
	t.eq(lowest > -0.02, true, "stays on the bridge, lowest at %s" % lowest)
	t.eq(hero.global_position.z > 6.0 and hero.global_position.z < GATE_FRONT, true, "reaches the gate, at %s" % hero.global_position)
	room.free()

func test_restart_clears_the_result(t) -> void:
	var room := _load_room(t)
	var hero: Player = room.get_node("Hero")
	await _wait(t, 65)
	hero.global_position = room.exit.global_position
	await _wait(t, 5)
	t.eq([room.result.visible, room.result.text], [true, "done\n0:01"], "finished")
	room.restart()
	await _wait(t, 5)
	t.eq([room.result.visible, room.elapsed < 0.2], [false, true], "starts over")
	hero.global_position = room.exit.global_position
	await _wait(t, 5)
	t.eq([room.result.visible, room.result.text], [true, "done\n0:00"], "can finish again")
	room.free()

func test_exit_leads_to_the_fight(t) -> void:
	var room := _load_room(t)
	t.current_scene = room
	await _wait(t, 5)
	room.get_node("Hero").global_position = room.exit.global_position
	await _wait(t, 80)
	t.eq(t.current_scene == room and room.result.visible, true, "result stays for a moment")
	await _wait(t, 20)
	var fight: Room = t.current_scene
	t.eq(fight.scene_file_path, "res://rooms/first_fight.tscn", "the fight follows")
	t.eq(fight.elapsed < 0.5, true, "with its own time")
	t.eq(fight.result.visible, false, "and no result yet")
	fight.free()
