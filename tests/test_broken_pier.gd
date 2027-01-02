extends RefCounted

const FightPlay := preload("res://tests/fight_play.gd")
const ROOM := "res://rooms/broken_pier.tscn"
const FRAME_LIMIT := 12000
const ARM := 7.9
const CENTER := Vector3.ZERO
const CENTER_EDGE := 2.3
const ARM_EDGE := 5.5
const ARMS := {
	"North": Vector3(0, 0, -ARM),
	"East": Vector3(ARM, 0, 0),
	"South": Vector3(0, 0, ARM),
	"West": Vector3(-ARM, 0, 0),
}

func _spans(play, side: String) -> Array:
	return play.remembered().filter(func(body): return String(body.name).begins_with(side)).map(func(body): return String(body.name))

func test_rules(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.check_rules([true, false, false, false])
	play.close()

func test_light_is_the_way_across_from_both_ends(t) -> void:
	for side in ARMS:
		for way in [[CENTER, ARMS[side]], [ARMS[side], CENTER]]:
			var play := FightPlay.new(t, ROOM)
			await play.wait(2)
			play.shut_out()
			var spans := _spans(play, side)
			await play.place(way[0])
			t.eq(play.solid(spans).count(true), 0, "%s: no bridge in the dark" % side)
			await play.throw_at(ARMS[side].normalized() * (CENTER_EDGE if way[0] == CENTER else ARM_EDGE))
			t.eq(play.solid(spans).count(false), 0, "%s: whole in the light" % side)
			await play.walk_to(way[1])
			await play.recall()
			t.eq([play.hero.is_on_floor(), play.solid(spans).count(true)], [true, 0], "%s: across, and it is gone again" % side)
			play.close()

func test_a_gap_cannot_be_run_across(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.wait(2)
	play.shut_out()
	await play.place(ARMS.North)
	await play.push(Vector3.BACK, 70)
	t.eq(play.hero.global_position.y < -0.5, true, "falls, at %s" % play.hero.global_position)
	await play.wait(50)
	t.eq([play.hero.hearts, play.hero.is_on_floor(), play.hero.global_position.z < -5.0], [3, true, true], "back on his island with every heart")
	play.close()

func test_recalling_on_a_bridge_drops_him_and_costs_nothing(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.wait(2)
	play.shut_out()
	await play.place(ARMS.North)
	await play.throw_at(Vector3(0, 0, -5.6))
	await play.walk_to(Vector3(0, 0, -4))
	play.hero.lantern.recall()
	await play.wait(30)
	t.eq(play.hero.global_position.y < -0.5, true, "the floor goes with the light")
	await play.wait(50)
	t.eq([play.hero.hearts, play.hero.is_on_floor(), play.hero.global_position.z < -5.0], [3, true, true], "back on his island with every heart")
	play.close()

func test_walkers_reach_him_on_every_island(t) -> void:
	for side in ARMS:
		for corner in [Vector3.ZERO, Vector3(2.2, 0, 2.2), Vector3(-2.2, 0, 2.2), Vector3(2.2, 0, -2.2), Vector3(-2.2, 0, -2.2)]:
			var play := FightPlay.new(t, ROOM)
			await play.wait(2)
			var walker: GreyWalker = play.walkers()[0]
			play.shut_out([walker])
			await play.place(ARMS[side] + corner)
			play.put(walker, -ARMS[side])
			var frames := 0
			while walker.state != GreyWalker.State.LUNGE and frames < 420:
				await t.physics_frame
				frames += 1
			t.eq(walker.state, GreyWalker.State.LUNGE, "%s, %s: attacked after %d frames" % [side, corner, frames])
			play.check_fight()
			play.close()

func test_passive_play_loses(t) -> void:
	for throws_first in [false, true]:
		var play := FightPlay.new(t, ROOM)
		await play.check_standing_still_loses(throws_first)
		play.close()

func test_plays_to_the_exit(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.fight_to_the_end()
	await play.walk_to(ARMS.North)
	await play.throw_at(Vector3(0, 0, -ARM_EDGE))
	await play.walk_to(Vector3(0, 0, -1))
	await play.recall()
	await play.walk_to(CENTER)
	await play.throw_at(Vector3(0, 0, CENTER_EDGE))
	await play.leave(ARMS.South)
	play.close()

func test_restart(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.check_restart()
	play.close()
