extends RefCounted

const WALKER := "res://src/grey_walker.tscn"
const REACTION_FRAMES := 18
const WINDUP_LIMIT := 360
const ATTACKING := [GreyWalker.State.WINDUP, GreyWalker.State.LUNGE]
const MOVES: Array[StringName] = [&"move_left", &"move_right", &"move_up", &"move_down"]
const WALKS: Array[StringName] = [&"move_up", &"move_down"]
const TURNS: Array[StringName] = [&"move_left", &"move_right"]
const TURN_FRAMES := [0, 15, 24, 60]

func _room(t, hero_point: Vector3, walker_points: Array) -> Room:
	var room: Room = load("res://tests/plain_room.tscn").instantiate()
	var hero := _hero(room)
	hero.position = hero_point
	for i in walker_points.size():
		var walker: GreyWalker = load(WALKER).instantiate()
		walker.name = "Walker%d" % (i + 1)
		walker.position = walker_points[i]
		walker.target = hero
		room.add_child(walker)
	t.root.add_child(room)
	return room

func _add_box(room: Room, center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	body.position = center
	room.add_child(body)

func _hero(room: Room) -> Player:
	return room.get_node("Hero")

func _walker(room: Room, number := 1) -> GreyWalker:
	return room.get_node("Walker%d" % number)

func _wait(t, frames: int) -> void:
	for i in frames:
		await t.physics_frame

func _state_name(walker: GreyWalker) -> String:
	return GreyWalker.State.keys()[walker.state]

func _shine(room: Room, point: Vector3) -> void:
	room.light.position = point
	room.light.radius = Lantern.LIGHT_RADIUS

func _hold(actions: Array) -> void:
	for action in MOVES:
		if action in actions:
			Input.action_press(action)
		else:
			Input.action_release(action)

func _until(t, walker: GreyWalker, state: GreyWalker.State, limit := WINDUP_LIMIT) -> int:
	var frames := 0
	while walker.state != state and frames < limit:
		await t.physics_frame
		frames += 1
	return frames

func _while_attacking(t, walker: GreyWalker) -> int:
	var frames := 0
	while walker.state in ATTACKING:
		await t.physics_frame
		frames += 1
	return frames

func _bearing_gap(room: Room, first: GreyWalker, second: GreyWalker) -> float:
	var hero := _hero(room).global_position
	return rad_to_deg((first.global_position - hero).angle_to(second.global_position - hero))

func test_keeps_up_with_a_hero_who_runs_straight_away(t) -> void:
	var room := _room(t, Vector3(0, 0, 1), [Vector3(0, 0, 6)])
	_hold([&"move_up"])
	await _wait(t, 20)
	var hero := _hero(room)
	var walker := _walker(room)
	var before := hero.global_position.distance_to(walker.global_position)
	var seen := {}
	for i in 90:
		await t.physics_frame
		seen[_state_name(walker)] = true
	_hold([])
	var gained := hero.global_position.distance_to(walker.global_position) - before
	t.eq(gained < 1.0, true, "gained %s m in 1.5 s" % gained)
	t.eq(seen.keys(), ["CHASE"], "no lunge is wasted on a hero out of reach")
	room.free()

func test_lunge_goes_where_the_hero_is_heading(t) -> void:
	for stops in [false, true]:
		var room := _room(t, Vector3(-3, 0, 0), [Vector3(0, 0, 4.5)])
		var hero := _hero(room)
		hero.rotation.y = -PI / 2.0
		_hold([&"move_up"])
		var walker := _walker(room)
		await _until(t, walker, GreyWalker.State.WINDUP)
		await _wait(t, REACTION_FRAMES)
		if stops:
			_hold([])
		await _while_attacking(t, walker)
		_hold([])
		t.eq(hero.hearts, 3 if stops else 2, "stops in time" if stops else "keeps running")
		room.free()

func test_springs_back_out_of_the_light_after_a_hit(t) -> void:
	var room := _room(t, Vector3.ZERO, [Vector3(0, 0, 8)])
	var hero := _hero(room)
	var walker := _walker(room)
	_shine(room, Vector3.ZERO)
	await _until(t, walker, GreyWalker.State.LUNGE)
	var from := walker.global_position
	await _until(t, walker, GreyWalker.State.REBOUND, 60)
	t.eq(hero.hearts, 2, "hit in the light")
	await _until(t, walker, GreyWalker.State.RECOVER, 60)
	t.eq(walker.global_position.distance_to(from) < 0.1, true, "back where the lunge began, at %s" % walker.global_position)
	t.eq(room.light.contains(walker.global_position), false, "out of the light")
	room.free()

func test_missed_lunge_springs_back_out_of_the_light(t) -> void:
	var room := _room(t, Vector3.ZERO, [Vector3(0, 0, 8)])
	var hero := _hero(room)
	var walker := _walker(room)
	_shine(room, Vector3.ZERO)
	await _until(t, walker, GreyWalker.State.LUNGE)
	hero.global_position = Vector3(2, 0, 0)
	await _while_attacking(t, walker)
	t.eq([hero.hearts, _state_name(walker)], [3, "REBOUND"], "standing beside the lantern baits nobody")
	await _until(t, walker, GreyWalker.State.RECOVER, 60)
	t.eq([_state_name(walker), room.light.contains(walker.global_position)], ["RECOVER", false], "out of the light")
	room.free()

func test_light_catches_a_lunging_walker_only_where_it_lands(t) -> void:
	for lands_on_it in [true, false]:
		var room := _room(t, Vector3.ZERO, [Vector3(0, 0, 4.5)])
		var hero := _hero(room)
		var walker := _walker(room)
		await _until(t, walker, GreyWalker.State.LUNGE)
		hero.global_position = Vector3(3, 0, 0)
		await _wait(t, 10)
		_shine(room, walker.global_position + Vector3(0, 0, -3.5 if lands_on_it else -4.5))
		await _while_attacking(t, walker)
		t.eq([hero.hearts, _state_name(walker)], [3, "CALMED" if lands_on_it else "REBOUND"], "lands on it" if lands_on_it else "lands ahead of it")
		room.free()

func test_pair_spreads_to_different_sides(t) -> void:
	var room := _room(t, Vector3.ZERO, [Vector3(0.7, 0, 8), Vector3(-0.7, 0, 8)])
	var hero := _hero(room)
	await _wait(t, 2)
	hero._set_grace(10.0)
	await _wait(t, 180)
	var apart := _walker(room).global_position.distance_to(_walker(room, 2).global_position)
	t.eq(_bearing_gap(room, _walker(room), _walker(room, 2)) > 100.0, true, "%s degrees apart" % _bearing_gap(room, _walker(room), _walker(room, 2)))
	t.eq(apart > 2.0 * Lantern.LIGHT_RADIUS, true, "one light can't hold both, %s m apart" % apart)
	room.free()

func test_five_surround_the_hero(t) -> void:
	var starts := range(5).map(func(i): return Vector3(i - 2.0, 0, 8))
	var room := _room(t, Vector3.ZERO, starts)
	await _wait(t, 2)
	_hero(room)._set_grace(10.0)
	await _wait(t, 240)
	var bearings := range(1, 6).map(func(number): return atan2(_walker(room, number).global_position.x, _walker(room, number).global_position.z))
	bearings.sort()
	var widest := 0.0
	for i in bearings.size():
		widest = maxf(widest, rad_to_deg(fposmod(bearings[(i + 1) % 5] - bearings[i], TAU)))
	t.eq(widest < 150.0, true, "widest opening is %s degrees" % widest)
	room.free()

func test_second_walker_attacks_while_the_first_is_calmed(t) -> void:
	var room := _room(t, Vector3.ZERO, [Vector3(0, 0, 8), Vector3(0, 0, -8)])
	_shine(room, Vector3(0, 0, 9))
	var frames := await _until(t, _walker(room, 2), GreyWalker.State.LUNGE)
	t.eq(_state_name(_walker(room)), "CALMED", "one is calmed")
	t.eq(frames < 110, true, "the other lunges after %d frames" % frames)
	room.free()

func test_attacks_follow_each_other_closely_but_never_together(t) -> void:
	for interval in [0.7, 1.5]:
		var room := _room(t, Vector3.ZERO, [Vector3(0, 0, 6), Vector3(0, 0, -6), Vector3(6, 0, 0)])
		var hero := _hero(room)
		var walkers := [1, 2, 3].map(func(number): return _walker(room, number))
		var was_winding := {}
		var starts: Array[int] = []
		for walker in walkers:
			walker.attack_interval = interval
		for frame in 480:
			await t.physics_frame
			hero.hearts = 3
			hero._set_grace(0.0)
			for walker in walkers:
				var is_winding: bool = walker.state == GreyWalker.State.WINDUP
				if is_winding and not was_winding.get(walker, false):
					starts.append(frame)
				was_winding[walker] = is_winding
		var gaps := range(1, starts.size()).map(func(i): return starts[i] - starts[i - 1])
		t.eq(gaps.min() >= int(interval * 60.0) - 2, true, "%s s: at least %d frames apart" % [interval, gaps.min()])
		t.eq(starts.size() >= int(8.0 / (interval + 0.4)), true, "%s s: %d attacks in 8 s" % [interval, starts.size()])
		room.free()

func test_everyone_gets_a_turn(t) -> void:
	var starts := range(5).map(func(i): return Vector3(0, 0, 6).rotated(Vector3.UP, TAU * i / 5.0))
	var room := _room(t, Vector3.ZERO, starts)
	var hero := _hero(room)
	var attacks := {}
	for frame in 900:
		await t.physics_frame
		hero.hearts = 3
		for number in range(1, 6):
			if _walker(room, number).state == GreyWalker.State.LUNGE:
				attacks[number] = true
	t.eq(attacks.size(), 5, "attackers in 15 s")
	room.free()

func test_warns_longer_up_close(t) -> void:
	for distance in [1.0, 2.5, 4.5]:
		var room := _room(t, Vector3.ZERO, [Vector3(0, 0, distance)])
		var walker := _walker(room)
		await _until(t, walker, GreyWalker.State.WINDUP)
		var frames := 0
		while _hero(room).hearts == 3 and frames < 120:
			await t.physics_frame
			frames += 1
		t.eq(frames >= int(walker.warning_time * 60.0) - 2 and frames < 80, true, "%s m away: hit after %d frames" % [distance, frames])
		room.free()

func test_warns_longer_beside_a_wall(t) -> void:
	var seconds := []
	var extra := 0.0
	for hero_point in [Vector3.ZERO, Vector3(-6.3, 0, 0)]:
		var room := _room(t, hero_point, [hero_point + Vector3(0, 0, 4)])
		_add_box(room, Vector3(-7, 1, 0), Vector3(0.5, 2, 20))
		await _until(t, _walker(room), GreyWalker.State.WINDUP)
		seconds.append(await _until(t, _walker(room), GreyWalker.State.LUNGE) / 60.0)
		extra = _walker(room).pinned_extra_time
		room.free()
	t.eq(absf(seconds[1] - seconds[0] - extra) < 0.05, true, "open and pinned: %s s" % [seconds])

func test_windup_shows_from_every_side(t) -> void:
	var room := _room(t, Vector3.ZERO, [Vector3(0, 0, 8)])
	var walker := _walker(room)
	var clay: StandardMaterial3D = walker.get_node("Pivot/Body").material_override
	await _wait(t, 5)
	var calm := clay.albedo_color.get_luminance()
	await _until(t, walker, GreyWalker.State.WINDUP)
	await _wait(t, 12)
	t.eq(clay.albedo_color.get_luminance() > calm + 0.25, true, "brightens within 0.2 s, from %s to %s" % [calm, clay.albedo_color.get_luminance()])
	await _until(t, walker, GreyWalker.State.RECOVER)
	await _wait(t, 2)
	t.eq(absf(clay.albedo_color.get_luminance() - calm) < 0.01, true, "dark again afterwards")
	room.free()

func test_never_winds_up_off_screen(t) -> void:
	var room := _room(t, Vector3.ZERO, [])
	var hero := _hero(room)
	var walker: GreyWalker = load(WALKER).instantiate()
	walker.position = Vector3(-7, 0, -7)
	walker.target = hero
	room.add_child(walker)
	walker.light = room.light
	walker.grids = room.grids
	var far_ahead := Vector3(5.6, 0, 5.6)
	hero.lantern.throw_to(far_ahead)
	var hidden := 0
	var frames := 0
	while walker.state != GreyWalker.State.LUNGE and frames < WINDUP_LIMIT:
		await t.physics_frame
		frames += 1
		if walker.state == GreyWalker.State.WINDUP and not Rect2(Vector2.ZERO, Vector2(1920, 1080)).has_point(hero.camera.unproject_position(walker.global_position)):
			hidden += 1
	t.eq(hero.lantern.state, Lantern.State.LANDED, "the camera leans away from the Walker")
	t.eq([_state_name(walker), hidden], ["LUNGE", 0], "still attacks, from %s" % walker.global_position)
	room.free()

func test_calls_off_a_windup_that_leaves_the_screen(t) -> void:
	var room := _room(t, Vector3.ZERO, [Vector3(0, 0, 4.5)])
	var hero := _hero(room)
	var walker := _walker(room)
	await _until(t, walker, GreyWalker.State.WINDUP)
	hero.global_position = Vector3(-7, 0, -9.5)
	hero._snap_camera()
	await _wait(t, 2)
	t.eq(Rect2(0, 0, 1920, 1080).has_point(hero.camera.unproject_position(walker.global_position)), false, "out of view")
	t.eq(_state_name(walker), "CHASE", "chases again")
	room.free()

func test_joins_some_time_after_the_one_it_follows(t) -> void:
	var room := _room(t, Vector3(0, 0, -8), [Vector3(0, 0, 8), Vector3(8, 0, 8)])
	var second := _walker(room, 2)
	second.follows = _walker(room)
	second.join_delay = 1.0
	room.restart()
	_shine(room, Vector3(0, 0, 8))
	await _until(t, _walker(room), GreyWalker.State.AWAKE)
	await _wait(t, 50)
	t.eq(second.dormant, true, "still stone after 0.8 s")
	await _wait(t, 15)
	t.eq(second.dormant, false, "joins after a second")
	room.restart()
	t.eq(second.dormant, true, "stone again after a restart")
	room.free()

func test_walkers_share_one_map(t) -> void:
	var room := _room(t, Vector3.ZERO, [Vector3(0, 0, 8), Vector3(8, 0, 0), Vector3(-8, 0, 0)])
	await _wait(t, 3)
	t.eq(room.grids.size(), 1, "one floor, one map")
	room.free()

func test_waits_on_an_island_it_cannot_leave(t) -> void:
	var room := _room(t, Vector3(0, 0, -4), [Vector3(0, 0, 20)])
	_add_box(room, Vector3(0, -0.5, 20), Vector3(3, 1, 3))
	await _wait(t, 60)
	var place := _walker(room).global_position
	t.eq(absf(place.x) < 1.6 and absf(place.z - 20.0) < 1.6, true, "stays on it, at %s" % place)
	room.free()

func _hearts_after_dodge(t, hero_point: Vector3, facing: float, walker_point: Vector3, dodge: Array, turn_frames := 0, in_corner := false) -> int:
	var room := _room(t, hero_point, [walker_point])
	if in_corner:
		_add_box(room, hero_point + Vector3(-0.65, 1, 0), Vector3(0.5, 2, 20))
		_add_box(room, hero_point + Vector3(0, 1, -0.65), Vector3(20, 2, 0.5))
	var hero := _hero(room)
	hero.rotation.y = facing
	var walker := _walker(room)
	await _until(t, walker, GreyWalker.State.WINDUP)
	await _wait(t, REACTION_FRAMES)
	_hold(dodge)
	var frames := 0
	while walker.state in ATTACKING:
		await t.physics_frame
		frames += 1
		if frames == turn_frames:
			_hold(dodge.slice(0, 1))
	_hold([])
	var hearts := hero.hearts
	room.free()
	return hearts

func _can_dodge(t, hero_point: Vector3, facing: float, walker_point: Vector3, in_corner: bool) -> bool:
	for turn_frames in TURN_FRAMES:
		for walk in WALKS:
			for turn in TURNS:
				var dodge := [walk, turn] if turn_frames > 0 else [walk]
				if await _hearts_after_dodge(t, hero_point, facing, walker_point, dodge, turn_frames, in_corner) == 3:
					return true
	return false

func _check_dodges(t, hero_point: Vector3, walker_offset: Vector3, in_corner := false) -> void:
	for quarter in 4:
		var facing := quarter * PI / 2.0 + atan2(-walker_offset.x, -walker_offset.z)
		t.eq(await _can_dodge(t, hero_point, facing, hero_point + walker_offset, in_corner), true, "%s from %s, facing %d degrees off" % [hero_point, walker_offset, quarter * 90])

func test_lunge_from_afar_can_be_dodged(t) -> void:
	await _check_dodges(t, Vector3.ZERO, Vector3(0, 0, 4.5))

func test_lunge_from_up_close_can_be_dodged(t) -> void:
	await _check_dodges(t, Vector3.ZERO, Vector3(0, 0, 1.2))

func test_lunge_into_a_corner_can_be_dodged(t) -> void:
	await _check_dodges(t, Vector3.ZERO, Vector3(3, 0, 3), true)

func test_backing_away_is_not_a_dodge(t) -> void:
	var hearts := await _hearts_after_dodge(t, Vector3.ZERO, PI, Vector3(0, 0, 4.5), [&"move_down"])
	t.eq(hearts, 2, "hit while backing away")
