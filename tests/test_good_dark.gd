extends RefCounted

const RoomPlay := preload("res://tests/room_play.gd")
const ROOM := "res://rooms/good_dark.tscn"
const FRAME_LIMIT := 2400
const FIRST := Vector3(0, 0, 8.6)
const SECOND := Vector3(0, 0, 11.7)
const START_EDGE := 0.3

func test_plays_from_start_to_exit(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	await play.wait(5)
	await play.walk_to(Vector3(0, 0, 3.3))
	await play.throw_at(FIRST)
	t.eq(play.solid(["DarkA3", "RubbleA", "BridgeA1"]), [true, false, true], "floor stays, rubble goes, bridge appears")
	await play.walk_to(Vector3(0, 0, 9))
	await play.recall()
	await play.throw_at(SECOND)
	t.eq(play.solid(["BridgeB1", "BridgeB2", "GateB", "DarkB1"]), [true, true, false, true], "bridge without the gate")
	await play.walk_to(Vector3(0, 0, 24))
	await play.recall()
	await play.walk_to(Vector3(0, 0, 29.9))
	await play.throw_at(Vector3(3.5, 0, 32.95))
	t.eq(play.solid(["DarkC3", "RubbleC", "BridgeC1", "BridgeC2", "GateC", "DarkD1"]), [true, false, true, true, false, true], "only the middle pillar does it all")
	await play.walk_to(play.room.exit.global_position + Vector3(0, 0, -0.5))
	play.check_finished()
	play.close()

func test_light_too_close_takes_the_floor(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	await play.walk_to(Vector3(0, 0, 3.3))
	await play.throw_at(Vector3(0, 0, 7.5))
	t.eq(play.solid(["DarkA3", "RubbleA", "BridgeA1"]), [false, false, true], "floor is gone")
	await play.wait(60)
	t.eq(play.hero.global_position.z < START_EDGE and play.hero.is_on_floor(), true, "back at the start, at %s" % play.hero.global_position)
	t.eq(play.hero.hearts, Player.MAX_HEARTS, "costs nothing")
	play.close()

func test_light_too_far_leaves_the_rubble(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	await play.walk_to(Vector3(0, 0, 3.3))
	await play.throw_at(Vector3(0, 0, 10))
	t.eq(play.solid(["DarkA3", "RubbleA", "BridgeA1"]), [true, true, true], "rubble still blocks")
	play.close()

func test_light_near_the_edge_locks_the_second_gate(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	t.eq(play.lit_from(Vector3(0, 0, 12.8)), ["BridgeB1", "BridgeB2", "GateB"], "too close: gate")
	t.eq(play.lit_from(SECOND), ["BridgeB1", "BridgeB2"], "right: bridge only")
	t.eq("BridgeB2" in play.lit_from(Vector3(0, 0, 10.8)), false, "too far: half a bridge")
	play.close()

func test_pillars_differ_by_distance(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	t.eq(play.lit_from(play.room.get_node("PillarClose/Rest").global_position), ["DarkC3", "RubbleC", "BridgeC1", "BridgeC2", "GateC"], "close: floor and gate too")
	t.eq(play.lit_from(play.room.get_node("PillarMiddle/Rest").global_position), ["RubbleC", "BridgeC1", "BridgeC2"], "middle")
	t.eq(play.lit_from(play.room.get_node("PillarFar/Rest").global_position), [], "far: nothing")
	play.close()

func test_rubble_returns_in_front_of_him_at_the_broken_edge(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	await play.place(Vector3(0, 0, 2))
	await play.shine(Vector3(0, 0, 7.5))
	await play.place(Vector3(0, 0, 3.24))
	t.eq(play.hero.is_on_floor(), true, "stands on the last plank's edge")
	await play.recall()
	t.eq(play.solid(["DarkA3", "RubbleA"]), [true, true], "both are back")
	await play.push(Vector3.BACK, 60)
	t.eq(play.hero.global_position.z < 3.9, true, "no way through, hero at %s" % play.hero.global_position)
	play.close()

func test_recall_at_a_gate_drops_him(t) -> void:
	var play := RoomPlay.new(t, ROOM)
	for gate in [[Vector3(0, 0, 13), Vector3(0, 0, 12.8), "GateB", 13.5], [Vector3(0, 0, 32), Vector3(-2.5, 0, 32.95), "GateC", 32.8]]:
		await play.place(gate[0])
		await play.shine(gate[1])
		await play.push(Vector3.BACK, 45)
		t.eq([play.is_solid(gate[2]), play.hero.global_position.z > gate[0].z + 0.5], [true, true], "%s stops him at %s" % [gate[2], play.hero.global_position])
		await play.recall_and_run()
		t.eq(play.hero.global_position.z < gate[3], true, "%s: back before the bridge, at %s" % [gate[2], play.hero.global_position])
	play.close()
