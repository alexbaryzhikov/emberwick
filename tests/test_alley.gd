extends RefCounted

const FightPlay := preload("res://tests/fight_play.gd")
const ROOM := "res://rooms/alley.tscn"
const FRAME_LIMIT := 9000
const HALF_WIDTH := 2.5
const HALF_LENGTH := 12.0

func test_rules(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.check_rules([true, true, false, false])
	play.close()

func test_walkers_come_from_both_ends(t) -> void:
	var play := FightPlay.new(t, ROOM)
	var hero_z := play.hero.global_position.z
	for pair: Array in [[0, 1], [2, 3]]:
		var sides: Array = pair.map(func(i): return signf(play.walkers()[i].global_position.z - hero_z))
		sides.sort()
		t.eq(sides, [-1.0, 1.0], "pair %s" % [pair])
	await play.wait(2)
	play.hero._set_grace(20.0)
	await play.wait(240)
	var now := play.walkers().slice(0, 2).map(func(walker): return signf(walker.global_position.z - play.hero.global_position.z))
	now.sort()
	t.eq(now, [-1.0, 1.0], "still one on each side after 4 s")
	play.close()

func test_light_closes_the_whole_width(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.wait(2)
	play.room.light.position = Vector3(0, 0, 4)
	play.room.light.radius = Lantern.LIGHT_RADIUS
	for x in [-HALF_WIDTH, 0.0, HALF_WIDTH]:
		t.eq(play.room.light.contains(Vector3(x, 0, 4)), true, "lit at x = %s" % x)
	t.eq(play.room.light.contains(Vector3(0, 0, HALF_LENGTH)), false, "but not the far end")
	play.close()

func test_passive_play_loses(t) -> void:
	for throws_first in [false, true]:
		var play := FightPlay.new(t, ROOM)
		await play.check_standing_still_loses(throws_first)
		play.close()

func test_plays_to_the_exit(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.fight_to_the_end()
	await play.leave(Vector3(0, 0, 11))
	play.close()

func test_restart(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.check_restart()
	play.close()
