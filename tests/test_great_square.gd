extends RefCounted

const FightPlay := preload("res://tests/fight_play.gd")
const ROOM := "res://rooms/great_square.tscn"
const FRAME_LIMIT := 12000
const AREA := 30.0 * 30.0

func test_rules(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.check_rules([true, true, true, true, true])
	play.close()

func test_five_start_far_apart(t) -> void:
	var play := FightPlay.new(t, ROOM)
	var walkers := play.walkers()
	t.eq(walkers.size(), 5, "Walkers")
	var closest := INF
	for i in walkers.size():
		for k in i:
			closest = minf(closest, walkers[i].global_position.distance_to(walkers[k].global_position))
	t.eq(closest > 2.0 * Lantern.LIGHT_RADIUS, true, "no light reaches two, %s m apart" % closest)
	t.eq(PI * Lantern.LIGHT_RADIUS ** 2 / AREA < 0.06, true, "light covers under 6% of the floor")
	play.close()

func test_all_five_take_part(t) -> void:
	var play := FightPlay.new(t, ROOM)
	var attacked := {}
	for frame in 1500:
		play.hero.hearts = 3
		await t.physics_frame
		for walker in play.walkers():
			if walker.state == GreyWalker.State.LUNGE:
				attacked[walker.name] = true
	t.eq(attacked.size(), 5, "attackers in 25 s")
	play.close()

func test_passive_play_loses(t) -> void:
	for throws_first in [false, true]:
		var play := FightPlay.new(t, ROOM)
		await play.check_standing_still_loses(throws_first)
		play.close()

func test_standing_with_the_lantern_up_loses(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.check_raising_loses(12)
	play.close()

func test_plays_to_the_exit(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.fight_to_the_end()
	await play.leave(Vector3(0, 0, 14))
	play.close()

func test_restart(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.check_restart()
	play.close()
