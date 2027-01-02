extends RefCounted

const RoomPlay := preload("res://tests/room_play.gd")
const ROOM := "res://rooms/narrow_reach.tscn"
const BRIDGE := ["Bridge1", "Bridge2", "Bridge3", "Bridge4"]
const PILLAR := Vector3(-2.4, 0, 2.4)
const GATE_FRONT := 4.6

func test_plays_from_start_to_exit(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	await play.wait(5)
	await play.walk_to(Vector3(0, 0, -0.6))
	await play.throw_at(PILLAR)
	t.eq(play.solid(BRIDGE + ["Gate"]), [true, true, true, true, false], "whole bridge, no gate")
	await play.walk_to(play.room.exit.global_position)
	play.check_finished()
	play.close()

func test_only_one_spot_lights_the_bridge_without_the_gate(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	var found := await play.landings(play.spots_in(Rect2(-1.9, -2.4, 3.8, 2.4), 0.4))
	var whole := found.filter(func(landing): return play.has_all(landing.lit, BRIDGE))
	var open := whole.filter(func(landing): return not "Gate" in landing.lit)
	t.eq(open.size() > 20 and whole.size() > open.size(), true, "%d of %d whole bridges have no gate" % [open.size(), whole.size()])
	t.eq(open.all(func(landing): return landing.point.distance_to(PILLAR) < 0.01), true, "all from one pillar")
	play.close()

func test_pillars_differ(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	t.eq(play.lit_from(play.room.get_node("PillarNear/Rest").global_position), ["Bridge1", "Bridge2", "Bridge3"], "too near: too little")
	t.eq(play.lit_from(play.room.get_node("PillarLow/Rest").global_position), BRIDGE, "the right one")
	t.eq(play.lit_from(play.room.get_node("PillarHigh/Rest").global_position), BRIDGE + ["Gate"], "both")
	t.eq(play.lit_from(play.room.get_node("PillarFar/Rest").global_position), ["Bridge2", "Bridge3", "Bridge4", "Gate"], "too far: gate and too little")
	play.close()

func test_recall_at_the_gate_drops_him(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	await play.walk_to(Vector3(0, 0, -0.6))
	await play.throw_at(play.room.get_node("PillarHigh").global_position * Vector3(1, 0, 1))
	await play.push(Vector3.BACK, 90)
	t.eq(play.hero.global_position.z < GATE_FRONT, true, "the gate blocks, hero at %s" % play.hero.global_position)
	t.eq(play.hero.global_position.z > 4.0, true, "on the bridge")
	await play.recall_and_run()
	t.eq(play.hero.global_position.z < 0.3 and play.hero.is_on_floor(), true, "back on the near bank, at %s" % play.hero.global_position)
	play.close()
