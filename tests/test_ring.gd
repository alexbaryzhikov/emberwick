extends RefCounted

const FightPlay := preload("res://tests/fight_play.gd")
const ROOM := "res://rooms/ring.tscn"
const FRAME_LIMIT := 9000
const LANE := 6.25

func test_rules(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.check_rules([true, true, false, false])
	play.close()

func test_walkers_come_round_both_sides(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.wait(2)
	play.hero._set_grace(20.0)
	for spot in [Vector3(0, 0, -LANE), Vector3(0, 0, LANE)]:
		play.hero.global_position = spot
		for i in 2:
			play.put(play.walkers()[i], Vector3(0.6 - 1.2 * i, 0, -spot.z))
		await play.wait(220)
		var sides := play.walkers().slice(0, 2).map(func(walker): return signf(walker.global_position.x))
		sides.sort()
		t.eq(sides, [-1.0, 1.0], "one from each side of a hero at %s" % spot)
	play.close()

func test_block_stops_lunges_and_lantern(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.wait(2)
	var walker: GreyWalker = play.walkers()[0]
	play.shut_out([walker])
	await play.place(Vector3(0, 0, -4.2))
	t.eq(play.hero.lantern.find_landing(Vector3(0, 0, 3.8)).point.z < -3.0, true, "lantern stays on his side")
	play.put(walker, Vector3(0, 0, 4.2))
	walker.rotation.y = 0.0
	walker.state = GreyWalker.State.LUNGE
	await play.wait(25)
	t.eq([play.hero.hearts, walker.global_position.z > 3.0], [3, true], "lunge stops at the block")
	play.close()

func test_far_side_is_out_of_view(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.place(Vector3(-LANE, 0, -LANE))
	await play.wait(90)
	var screen: Rect2 = t.root.get_visible_rect()
	t.eq(screen.has_point(play.hero.camera.unproject_position(play.hero.global_position)), true, "hero is in view")
	t.eq(screen.has_point(play.hero.camera.unproject_position(Vector3(LANE, 0, LANE))), false, "the opposite corner is not")
	play.close()

func test_running_in_circles_is_cut_off(t) -> void:
	var play := FightPlay.new(t, ROOM)
	var corners := [Vector3(LANE, 0, -LANE), Vector3(LANE, 0, LANE), Vector3(-LANE, 0, LANE), Vector3(-LANE, 0, -LANE)]
	var defeats := [0]
	play.hero.defeated.connect(func(): defeats[0] += 1)
	var next := 0
	for frame in 1800:
		if defeats[0] > 0:
			break
		if play.hero.global_position.distance_to(corners[next]) < 1.0:
			next = (next + 1) % 4
		Input.action_press(&"move_up")
		play._steer(corners[next] - play.hero.global_position)
		await t.physics_frame
	t.eq(defeats[0], 1, "defeated within 30 s")
	play.close()

func test_passive_play_loses(t) -> void:
	for throws_first in [false, true]:
		var play := FightPlay.new(t, ROOM)
		await play.check_standing_still_loses(throws_first)
		play.close()

func test_plays_to_the_exit(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.fight_to_the_end()
	await play.leave(Vector3(0, 0, 8))
	play.close()

func test_restart(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.check_restart()
	play.close()
