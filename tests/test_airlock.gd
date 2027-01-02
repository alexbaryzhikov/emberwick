extends RefCounted

const RoomPlay := preload("res://tests/room_play.gd")
const ROOM := "res://rooms/airlock.tscn"
const IN_FRONT_OF_RUBBLE := Vector3(3.8, 0, 1.2)
const BETWEEN := Vector3(3.3, 0, 3.25)
const GATE_FRONT := 2.4

func test_plays_from_start_to_exit(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	await play.wait(5)
	await play.walk_to(Vector3(-0.5, 0, 1.1))
	await play.throw_at(Vector3(2.6, 0, 1.1))
	t.eq(play.solid(["Rubble", "Gate"]), [false, true], "light clears the rubble and locks the gate")
	await play.walk_to(IN_FRONT_OF_RUBBLE)
	await play.walk_to(Vector3(3.8, 0, 3.25))
	await play.push(Vector3.LEFT, 40)
	t.eq(play.hero.global_position.x > GATE_FRONT, true, "the gate blocks, hero at %s" % play.hero.global_position)
	await play.recall()
	t.eq(play.solid(["Rubble", "Gate"]), [true, false], "recall opens the gate behind closed rubble")
	t.eq(play.room.result.visible, false, "not done yet")
	await play.walk_to(play.room.exit.global_position)
	play.check_finished()
	play.close()

func test_no_landing_spot_clears_the_rubble_alone(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	var spots := play.spots_in(Rect2(-1.1, -1.8, 5.2, 3.4), 0.4)
	spots = spots.filter(func(spot): return spot.z > 0.7 or spot.x < 0.2)
	var found := await play.landings(spots)
	var clearing := found.filter(func(landing): return "Rubble" in landing.lit)
	t.eq(clearing.size() > 100, true, "%d of %d landings clear the rubble" % [clearing.size(), found.size()])
	var alone := clearing.filter(func(landing): return not "Gate" in landing.lit)
	t.eq(alone, [], "none leaves the gate open")
	play.close()

func test_corners_of_the_floor_light_both(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	for corner in [Vector3(4.5, 0.45, 0), Vector3(4.5, 0, 0.3), Vector3(0.8, 0.45, -0.4)]:
		t.eq(play.lit_from(corner), ["Rubble", "Gate"], "from %s" % corner)
	play.close()

func test_rubble_blocks_in_the_dark(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	await play.place(IN_FRONT_OF_RUBBLE)
	await play.push(Vector3.BACK, 60)
	t.eq(play.hero.global_position.z < 1.8, true, "hero stays in front, at %s" % play.hero.global_position)
	play.close()

func test_recall_inside_the_rubble_lets_him_out(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	await play.place(IN_FRONT_OF_RUBBLE)
	await play.shine(IN_FRONT_OF_RUBBLE)
	await play.place(Vector3(3.8, 0, 2.15))
	await play.recall()
	t.eq(play.is_solid("Rubble"), false, "rubble waits for him")
	await play.walk_to(BETWEEN)
	await play.wait(5)
	t.eq(play.is_solid("Rubble"), true, "and closes behind him")
	play.close()
