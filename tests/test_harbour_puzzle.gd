extends RefCounted

const RoomPlay := preload("res://tests/room_play.gd")
const ROOM := "res://rooms/harbour_puzzle.tscn"
const PLAN_POSITIONS := {
	"Bridge1": Vector3(1, 0, 0.75),
	"Bridge2": Vector3(1, 0, 2.25),
	"Bridge3": Vector3(1, 0, 3.75),
	"Bridge4": Vector3(1, 0, 5.25),
	"Gate": Vector3(1, 0, 6.8),
	"Pillar": Vector3(0, 0, 3),
}
const ALL_LIT: Array[String] = ["Bridge1", "Bridge2", "Bridge3", "Bridge4", "Gate"]
const GATE_FRONT := 6.65
const PUSH_FRAMES := 60
const SETTLE_FRAMES := 20

func _load_room(t) -> Room:
	var room: Room = load(ROOM).instantiate()
	t.root.add_child(room)
	return room

func _wait(t, frames: int) -> void:
	for i in frames:
		await t.physics_frame

func _solid(room: Room, names: Array[String]) -> Array:
	return names.map(func(name): return room.get_node(name).solid)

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
	var play := RoomPlay.new(t, ROOM)
	var hero: Player = play.hero
	var started := Engine.get_physics_frames()
	await play.wait(5)
	await play.push(Vector3.BACK, 2 * PUSH_FRAMES)
	t.eq(hero.global_position.z < -8.0, true, "rubble blocks the corridor, hero at %s" % hero.global_position)
	await play.throw_at(hero.global_position + Vector3.BACK * Lantern.MIN_THROW)
	t.eq(play.is_solid("Rubble"), false, "light removes the rubble")
	await play.walk_to(Vector3(1, 0, -5))
	await play.recall()
	t.eq(play.is_solid("Rubble"), true, "rubble is back")
	await play.walk_to(Vector3(1, 0, -2.5))
	await play.throw_at(PLAN_POSITIONS["Pillar"])
	t.eq(play.solid(ALL_LIT), [true, true, true, true, true], "pillar throw lights everything")
	await play.walk_to(Vector3(1, 0, 0.5))
	await play.walk_to(Vector3(1, 0, 6))
	await play.push(Vector3.BACK, PUSH_FRAMES)
	t.eq(hero.global_position.z < GATE_FRONT, true, "gate blocks, hero at %s" % hero.global_position)
	await play.recall()
	t.eq(play.solid(ALL_LIT), [false, false, false, false, false], "recall removes the bridge and the gate")
	t.eq(hero.is_on_floor() and absf(hero.global_position.y) < 0.02, true, "hero waits safely at the gate, at %s" % hero.global_position)
	t.eq(play.room.result.visible, false, "not done yet")
	await play.walk_to(play.room.exit.global_position)
	var seconds := (Engine.get_physics_frames() - started) / 60.0
	t.eq(absf(play.room.elapsed - seconds) < 0.5, true, "took %s s, shows %s s" % [seconds, play.room.elapsed])
	play.check_finished()
	var shown: String = play.room.result.text
	await play.wait(80)
	t.eq(play.room.result.text, shown, "time stops at the exit")
	play.close()

func test_crosses_the_bridge_at_an_angle_with_a_still_mouse(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	await play.place(Vector3(0, 0, -3))
	await play.shine(PLAN_POSITIONS["Pillar"])
	for i in SETTLE_FRAMES:
		play.hero._snap_camera()
		await play.face(Vector3(1.25, 0, 6.5) - play.hero.global_position)
	Input.action_press(&"move_up")
	var lowest := 0.0
	for i in 2 * PUSH_FRAMES:
		await t.physics_frame
		lowest = minf(lowest, play.hero.global_position.y)
	await play.stop()
	t.eq(lowest > -0.02, true, "stays on the bridge, lowest at %s" % lowest)
	t.eq(play.hero.global_position.z > 6.0 and play.hero.global_position.z < GATE_FRONT, true, "reaches the gate, at %s" % play.hero.global_position)
	play.close()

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
