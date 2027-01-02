extends RefCounted

const RoomPlay := preload("res://tests/room_play.gd")
const ROOM := "res://rooms/islands.tscn"
const FRAME_LIMIT := 3600
const PATH := [
	[Vector3(0, 0, 1.5), Vector3(0, 0, 7), ["BridgeA1", "BridgeA2", "BridgeA3"], [Vector3(0, 0, 9)]],
	[Vector3(0, 0, 12.8), Vector3(0, 0, 17.2), ["BridgeB1", "BridgeB2", "BridgeC1", "BridgeC2"], [Vector3(0, 0, 22.5)]],
	[Vector3(1.5, 0, 23.2), Vector3(6.3, 0, 20.7), ["BridgeD1", "BridgeD2", "BridgeD3", "BridgeD4", "BridgeD5"], [Vector3(2.2, 0, 23.6), Vector3(11, 0, 23.6)]],
	[Vector3(13.5, 0, 23.6), Vector3(17.8, 0, 26.5), ["BridgeF1", "BridgeF2", "BridgeF3", "BridgeF4"], [Vector3(22.2, 0, 23.6)]],
	[Vector3(23.2, 0, 19.3), Vector3(23.2, 0, 13.6), ["BridgeG1", "BridgeG2", "BridgeG3"], [Vector3(23.2, 0, 12)]],
	[Vector3(23.2, 0, 10), Vector3(23.2, 0, 5.5), ["BridgeH1", "BridgeH2", "BridgeI1", "BridgeI2"], [Vector3(23.2, 0, 0)]],
	[Vector3(22, 0, -0.5), Vector3(17.2, 0, -3.4), ["BridgeJ1", "BridgeJ2", "BridgeJ3", "BridgeJ4", "BridgeJ5"], [Vector3(13.6, 0, -0.5)]],
]
const BROKEN := ["BridgeBroken1", "BridgeBroken2", "BridgeBroken3", "BridgeBroken4", "BridgeBroken5", "BridgeBroken6"]
const DEAD_END := Vector3(10.9, 0, 11.5)

func test_plays_from_start_to_exit(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	await play.wait(5)
	for hop in PATH:
		await play.walk_to(hop[0])
		await play.throw_at(hop[1])
		t.eq(play.solid(hop[2]).count(false), 0, "%s is whole" % [hop[2]])
		for spot in hop[3]:
			await play.walk_to(spot)
		t.eq(play.room.result.visible, false, "not done yet")
		await play.recall()
		t.eq(play.solid(hop[2]).count(true), 0, "%s is gone behind him" % [hop[2]])
	await play.walk_to(play.room.exit.global_position)
	play.check_finished()
	play.close()

func test_dead_end_can_be_walked_back_from(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	var pillar := Vector3(5.7, 0, 8.9)
	await play.place(Vector3(1.5, 0, 11.8))
	await play.throw_at(pillar)
	await play.walk_to(DEAD_END)
	await play.recall()
	await play.walk_to(Vector3(9.4, 0, 11.8))
	await play.throw_at(pillar)
	await play.walk_to(Vector3(1.5, 0, 11.8))
	t.eq(play.hero.is_on_floor(), true, "back on the island before")
	play.close()

func test_no_light_mends_the_broken_bridge(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	var spots := play.spots_in(Rect2(9.2, 10.6, 3.4, 3.4), 0.5) + play.spots_in(Rect2(10.3, 9.5, 1.2, 0.8), 0.4)
	var found := await play.landings(spots)
	var most := 0
	for landing in found:
		most = maxi(most, BROKEN.filter(func(name): return name in landing.lit).size())
	t.eq(most, 3, "at most half of it from %d landings" % found.size())
	play.close()

func test_half_a_bridge_drops_him_back_on_the_island(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	await play.place(DEAD_END)
	await play.shine(Vector3(10.9, 0, 9.7))
	t.eq(play.solid(BROKEN), [false, false, false, true, true, true], "the near half")
	await play.push(Vector3.FORWARD, 90)
	t.eq(play.hero.global_position.y < -0.5, true, "falls off its end, at %s" % play.hero.global_position)
	await play.wait(50)
	t.eq(play.hero.global_position.z > 9.2 and play.hero.is_on_floor(), true, "back on the island, at %s" % play.hero.global_position)
	play.close()

func test_goal_is_in_view_from_the_start(t) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	t.root.add_child(viewport)
	var play := RoomPlay.new(t, ROOM)
	play.room.reparent(viewport)
	await play.wait(3)
	var seen := play.hero.camera.unproject_position(play.room.exit.global_position)
	t.eq(Rect2(0, 0, 1920, 1080).grow(-50).has_point(seen), true, "exit is drawn at %s" % seen)
	play.close()
	viewport.free()
