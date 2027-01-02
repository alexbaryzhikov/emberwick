extends RefCounted

const RoomPlay := preload("res://tests/room_play.gd")
const ROOM := "res://rooms/through_the_gap.tscn"
const BRIDGE := ["Bridge1", "Bridge2", "Bridge3", "Bridge4"]
const PILLAR := Vector3(0, 0, 3)
const PLACE := Vector3(-5.3, 0, -0.75)
const PLACE_REACH := 2.0

func test_plays_from_start_to_exit(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	await play.wait(5)
	await play.walk_to(PLACE)
	await play.throw_at(PILLAR)
	t.eq(play.hero.lantern.global_position.distance_to(PILLAR) < 0.01, true, "rests on the pillar, at %s" % play.hero.lantern.global_position)
	t.eq(play.solid(BRIDGE), [true, true, true, true], "whole bridge")
	await play.walk_to(Vector3(3.1, 0, -0.9))
	await play.walk_to(Vector3(3.1, 0, 5.8))
	await play.walk_to(play.room.exit.global_position)
	play.check_finished()
	play.close()

func test_pillar_is_reached_from_one_place(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	var hits := 0
	var farthest := 0.0
	var spots := play.spots_in(Rect2(-6.6, -5.6, 11.2, 5), 0.2)
	await play.wait(2)
	for spot in spots:
		play.hero.global_position = spot
		if play.hero.lantern._is_reachable(PILLAR) and spot.distance_to(PILLAR) <= Lantern.MAX_THROW + Lantern.SNAP_RADIUS:
			hits += 1
			farthest = maxf(farthest, spot.distance_to(PLACE))
	t.eq(hits > 10 and hits < 0.05 * spots.size(), true, "%d of %d places see the pillar" % [hits, spots.size()])
	t.eq(farthest < PLACE_REACH, true, "all within %s m of one place" % farthest)
	play.close()

func test_nothing_else_lights_the_whole_bridge(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	var found := await play.landings(play.spots_in(Rect2(-6.5, -5.5, 11, 5), 0.5))
	var near := found.filter(func(landing): return landing.lit.size() > 0)
	t.eq(near.size() > 20, true, "%d of %d landings light some of it" % [near.size(), found.size()])
	var whole := found.filter(func(landing): return play.has_all(landing.lit, BRIDGE) and landing.point.distance_to(PILLAR) > 1.0)
	t.eq(whole, [], "whole bridge from elsewhere")
	play.close()

func test_other_windows_end_at_the_inner_wall(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	await play.wait(2)
	for x in [-2.2, 0.0, 3.1]:
		play.hero.global_position = Vector3(x, 0, -0.8)
		var landing := play.hero.lantern.find_landing(PILLAR)
		t.eq(landing.point.distance_to(PILLAR) > 1.0, true, "from %s it ends at %s" % [x, landing.point])
	play.close()
