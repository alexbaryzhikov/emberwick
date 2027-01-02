extends RefCounted

const FightPlay := preload("res://tests/fight_play.gd")
const ROOM := "res://rooms/vanishing_cover.tscn"
const FRAME_LIMIT := 9000

func test_rules(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.check_rules([true, true, true, false])
	play.close()

func test_all_cover_is_rubble(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.wait(2)
	t.eq(play.remembered().size() >= 5, true, "%d pieces" % play.remembered().size())
	for body in play.remembered():
		var size: Vector3 = body.get_node("Collision").shape.size
		t.eq([body.mode, body.solid, size.y > Lantern.HAND_HEIGHT], [LightField.Mode.PRESENT_ONLY, true, true], "%s stands in the dark" % body.name)
	play.close()

func test_light_takes_the_cover_away(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.wait(2)
	var walker: GreyWalker = play.walkers()[0]
	play.shut_out([walker])
	for body in play.remembered():
		var across: Vector3 = Vector3.RIGHT if body.get_node("Collision").shape.size.x < body.get_node("Collision").shape.size.z else Vector3.BACK
		for is_lit in [false, true]:
			play.room.restart()
			play.shut_out([walker])
			await play.place(body.global_position - across * 1.2)
			if is_lit:
				play.room.light.position = body.global_position + across * 1.5
				play.room.light.radius = Lantern.LIGHT_RADIUS
				await play.wait(3)
			play.put(walker, body.global_position + across * 1.2)
			walker.look_at(play.hero.global_position)
			walker.state = GreyWalker.State.LUNGE
			walker._state_seconds = 0.0
			walker._lunge_start = walker.global_position
			await play.wait(25)
			t.eq(play.hero.hearts, 2 if is_lit else 3, "%s, lit %s" % [body.name, is_lit])
			play.room.light.radius = 0.0
	play.close()

func test_cover_returns_when_the_lantern_does(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.wait(2)
	play.shut_out()
	var spot: Vector3 = play.remembered()[0].global_position
	await play.place(spot + Vector3(0, 0, -1.5))
	play.hero.lantern.throw_to(play.hero.global_position + Vector3(0, 0, -2))
	await play.wait(50)
	t.eq(play.remembered()[0].solid, false, "gone")
	await play.recall()
	t.eq(play.remembered()[0].solid, true, "back")
	play.close()

func test_no_cover_hides_him_for_long(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.wait(2)
	var walker: GreyWalker = play.walkers()[0]
	for body in play.remembered():
		for side in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
			var size: Vector3 = body.get_node("Collision").shape.size
			var out := absf(side.dot(size)) / 2.0 + 0.45
			play.room.restart()
			play.shut_out([walker])
			await play.place(body.global_position + side * out)
			play.put(walker, body.global_position - side * (out + 0.3))
			var frames := 0
			while walker.state != GreyWalker.State.LUNGE and frames < 300:
				await t.physics_frame
				frames += 1
			t.eq(walker.state, GreyWalker.State.LUNGE, "%s, %s: attacked after %d frames" % [body.name, side, frames])
	play.close()

func test_passive_play_loses(t) -> void:
	for throws_first in [false, true]:
		var play := FightPlay.new(t, ROOM)
		await play.check_standing_still_loses(throws_first)
		play.close()

func test_plays_to_the_exit(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.fight_to_the_end()
	await play.leave(Vector3(0, 0, 7))
	play.close()

func test_restart(t) -> void:
	var play := FightPlay.new(t, ROOM)
	await play.check_restart()
	play.close()
