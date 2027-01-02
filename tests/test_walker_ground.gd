extends RefCounted

const WALKER := "res://src/grey_walker.tscn"
const BASE := "res://rooms/room_base.tscn"
const PAST := LightField.Mode.PAST_ONLY
const PRESENT := LightField.Mode.PRESENT_ONLY
const MOVING := [GreyWalker.State.LUNGE, GreyWalker.State.REBOUND, GreyWalker.State.HOP]
const STATE_LIMIT := 480
const WALKER_RADIUS := 0.4
const TOLERANCE := 0.06
const GAP := 2.4
const PLANK := 1.2

func _room(t, hero_point: Vector3, walker_points: Array, islands: Array[Rect2], remembered: Array = []) -> Room:
	var room: Room = load(BASE).instantiate()
	var hero := _hero(room)
	hero.position = hero_point
	for island in islands:
		_add_box(room, StaticBody3D.new(), island, -1.0, 1.0)
	for i in remembered.size():
		var body := Remembered.new()
		body.name = "Remembered%d" % (i + 1)
		body.mode = remembered[i][0]
		_add_box(room, body, remembered[i][1], -0.3 if body.mode == PAST else 0.0, 0.3 if body.mode == PAST else 1.2)
	for i in walker_points.size():
		var walker: GreyWalker = load(WALKER).instantiate()
		walker.name = "Walker%d" % (i + 1)
		walker.position = walker_points[i]
		walker.target = hero
		room.add_child(walker)
	t.root.add_child(room)
	return room

func _add_box(room: Room, body: StaticBody3D, area: Rect2, bottom: float, height: float) -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(area.size.x, height, area.size.y)
	shape.position.y = bottom + height / 2.0
	body.add_child(shape)
	body.position = Vector3(area.get_center().x, 0, area.get_center().y)
	room.add_child(body)

func _bridge(from_z: float, width: float) -> Array:
	return [0, 1].map(func(i): return [PAST, Rect2(-width / 2.0, from_z + i * PLANK, width, PLANK)])

func _hero(room: Room) -> Player:
	return room.get_node("Hero")

func _walker(room: Room, number := 1) -> GreyWalker:
	return room.get_node("Walker%d" % number)

func _wait(t, frames: int) -> void:
	for i in frames:
		await t.physics_frame

func _shine(room: Room, point: Vector3) -> void:
	room.light.position = point
	room.light.radius = Lantern.LIGHT_RADIUS

func _darken(room: Room) -> void:
	room.light.radius = 0.0

func _until(t, walker: GreyWalker, state: GreyWalker.State, limit := STATE_LIMIT) -> int:
	var frames := 0
	while walker.state != state and frames < limit:
		await t.physics_frame
		frames += 1
	return frames

func _state_name(walker: GreyWalker) -> String:
	return GreyWalker.State.keys()[walker.state]

func _stands_well(walker: GreyWalker, islands: Array[Rect2], remembered: Array = []) -> bool:
	var spot := Vector2(walker.global_position.x, walker.global_position.z)
	var has_ground := islands.any(func(island): return island.grow(0.01).has_point(spot))
	var rubble := remembered.filter(func(entry): return entry[0] == PRESENT)
	var is_clear := rubble.all(func(entry): return spot.distance_to(spot.clamp(entry[1].position, entry[1].end)) > WALKER_RADIUS - TOLERANCE)
	return has_ground and is_clear and absf(walker.global_position.y) < 0.01

func test_never_stands_on_a_bridge(t) -> void:
	var islands: Array[Rect2] = [Rect2(-3, -6, 6, 6), Rect2(-3, GAP, 6, 6)]
	var room := _room(t, Vector3(0, 0, -2), [Vector3(-1, 0, 5), Vector3(1, 0, 5)], islands, _bridge(0.0, 6.0))
	var hero := _hero(room)
	var bad := []
	var on_bridge := 0
	for frame in 900:
		hero.hearts = 3
		if frame % 180 == 0:
			_shine(room, Vector3(3, 0, -1.5 if frame % 360 == 0 else 1.2))
		elif frame % 180 == 120:
			_darken(room)
		hero.global_position = Vector3(2.5 * sin(frame / 50.0), 0, -1.5 + 1.4 * cos(frame / 70.0))
		await t.physics_frame
		for number in [1, 2]:
			var walker := _walker(room, number)
			if walker.state not in MOVING and not _stands_well(walker, islands):
				bad.append([frame, _state_name(walker), walker.global_position])
			if walker.state == GreyWalker.State.LUNGE and walker.global_position.z < GAP and walker.global_position.z > 0.0:
				on_bridge += 1
	t.eq(bad.slice(0, 3), [], "%d frames away from real ground" % bad.size())
	t.eq(on_bridge > 0, true, "lunges do cross the gap")
	room.free()

func test_lunge_that_ends_over_a_drop_springs_back(t) -> void:
	var islands: Array[Rect2] = [Rect2(-3, -2.5, 6, 3.5), Rect2(-3, 1.0 + GAP, 6, 5)]
	var room := _room(t, Vector3(0, 0, -0.5), [Vector3(0, 0, 4)], islands)
	var walker := _walker(room)
	await _until(t, walker, GreyWalker.State.LUNGE)
	var from := walker.global_position
	_hero(room).global_position = Vector3(2.7, 0, 0.5)
	var farthest := 0.0
	while walker.state == GreyWalker.State.LUNGE:
		farthest = minf(farthest, walker.global_position.z)
		await t.physics_frame
	t.eq([farthest < -2.5, _state_name(walker)], [true, "REBOUND"], "flies out over the drop, to %s" % farthest)
	await _until(t, walker, GreyWalker.State.RECOVER, 60)
	t.eq(walker.global_position.distance_to(from) < 0.1, true, "back where it began, at %s" % walker.global_position)
	t.eq(_hero(room).hearts, 3, "missed")
	room.free()

func test_light_that_lands_on_a_lunge_never_leaves_it_on_a_bridge(t) -> void:
	var islands: Array[Rect2] = [Rect2(-3, -7, 6, 2), Rect2(-3, -2.6, 6, 8)]
	var room := _room(t, Vector3(0, 0, -1), [Vector3(0, 0, 3)], islands, _bridge(-5.0, 6.0))
	var walker := _walker(room)
	await _until(t, walker, GreyWalker.State.LUNGE)
	_hero(room).global_position = Vector3(2.7, 0, 0)
	await _wait(t, 15)
	_shine(room, Vector3(0, 0, -2.8))
	while walker.state == GreyWalker.State.LUNGE:
		await t.physics_frame
	t.eq([room.get_node("Remembered1").solid, _state_name(walker)], [true, "REBOUND"], "ends on a lit bridge, at %s" % walker.global_position)
	await _until(t, walker, GreyWalker.State.RECOVER, 60)
	_darken(room)
	await _wait(t, 5)
	t.eq(_stands_well(walker, islands), true, "on real ground without the light, at %s" % walker.global_position)
	room.free()

func test_hops_to_a_hero_it_cannot_reach(t) -> void:
	var islands: Array[Rect2] = [Rect2(-2.5, -10, 5, 5), Rect2(-2.5, -5 + GAP, 5, 5), Rect2(-2.5, 2 * GAP, 5, 5)]
	var room := _room(t, Vector3(0, 0, -9), [Vector3(0, 0, 8.5), Vector3(0, 0, 0)], islands)
	var walker := _walker(room)
	_walker(room, 2).follows = walker
	room.restart()
	var hero := _hero(room)
	var hops := 0
	var highest := 0.0
	var bad := 0
	var was_hopping := false
	var frames := 0
	while walker.state != GreyWalker.State.LUNGE and frames < STATE_LIMIT:
		await t.physics_frame
		frames += 1
		var is_hopping := walker.state == GreyWalker.State.HOP
		hops += 1 if is_hopping and not was_hopping else 0
		was_hopping = is_hopping
		highest = maxf(highest, walker.get_node("Pivot").position.y)
		bad += 1 if not is_hopping and not _stands_well(walker, islands) else 0
	t.eq([hops, bad], [1, 0], "one hop, always on ground in between")
	t.eq(highest > 0.5, true, "the body rises, %s m" % highest)
	t.eq(walker.get_node("Pivot").position.y, 0.0, "and comes down again")
	t.eq([hero.hearts, _state_name(walker)], [3, "LUNGE"], "then attacks after %d frames" % frames)
	room.free()

func test_hopping_never_hurts(t) -> void:
	var islands: Array[Rect2] = [Rect2(-2.5, -10, 5, 5), Rect2(-2.5, -5 + GAP, 5, 5), Rect2(-2.5, 2 * GAP, 5, 5)]
	var room := _room(t, Vector3(0, 0, -9), [Vector3(0, 0, 8.5), Vector3(0, 0, 0)], islands)
	var walker := _walker(room)
	_walker(room, 2).follows = walker
	room.restart()
	var hero := _hero(room)
	await _until(t, walker, GreyWalker.State.HOP)
	while walker.state == GreyWalker.State.HOP:
		hero.global_position = walker.global_position
		await t.physics_frame
	t.eq(hero.hearts, 3, "not even in its way")
	room.free()

func test_restarting_during_a_hop_puts_it_back_on_the_ground(t) -> void:
	var islands: Array[Rect2] = [Rect2(-2.5, -10, 5, 5), Rect2(-2.5, -5 + GAP, 5, 5), Rect2(-2.5, 2 * GAP, 5, 5)]
	var room := _room(t, Vector3(0, 0, -9), [Vector3(0, 0, 8.5), Vector3(0, 0, 0)], islands)
	var walker := _walker(room)
	_walker(room, 2).follows = walker
	room.restart()
	await _until(t, walker, GreyWalker.State.HOP)
	await _wait(t, 15)
	t.eq(walker.get_node("Pivot").position.y > 0.3, true, "in the air")
	room.restart()
	t.eq([walker.get_node("Pivot").position.y, walker.global_position], [0.0, Vector3(0, 0, 8.5)], "at its start")
	room.free()

func test_never_hops_into_light_that_is_already_there(t) -> void:
	var islands: Array[Rect2] = [Rect2(-2.5, -10, 5, 5), Rect2(-2.5, -5 + GAP, 5, 5), Rect2(-2.5, 2 * GAP, 5, 5)]
	var lit_landings := 0
	for start_z in [7.6, 7.8, 8.0, 8.2, 8.4, 8.6, 8.8, 9.0]:
		var room := _room(t, Vector3(0, 0, -9), [Vector3(0, 0, start_z), Vector3(0, 0, 0)], islands)
		var walker := _walker(room)
		_walker(room, 2).follows = walker
		room.restart()
		while not walker._landing.is_finite() or walker.global_position.distance_to(walker._goal) > 0.1:
			await t.physics_frame
		_shine(room, walker._landing)
		for i in 10:
			await t.physics_frame
			lit_landings += 1 if walker.state == GreyWalker.State.HOP and room.light.contains(walker._landing) else 0
		room.free()
	t.eq(lit_landings, 0, "frames hopping towards the light")

func test_light_on_the_landing_catches_a_hop(t) -> void:
	var islands: Array[Rect2] = [Rect2(-2.5, -10, 5, 5), Rect2(-2.5, -5 + GAP, 5, 5), Rect2(-2.5, 2 * GAP, 5, 5)]
	var room := _room(t, Vector3(0, 0, -9), [Vector3(0, 0, 8.5), Vector3(0, 0, 0)], islands)
	var walker := _walker(room)
	_walker(room, 2).follows = walker
	room.restart()
	await _until(t, walker, GreyWalker.State.HOP)
	_shine(room, Vector3.ZERO)
	while walker.state == GreyWalker.State.HOP:
		await t.physics_frame
	t.eq([_state_name(walker), _stands_well(walker, islands)], ["CALMED", true], "calmed on the island, at %s" % walker.global_position)
	room.free()

func test_rubble_blocks_lunges_until_the_light_removes_it(t) -> void:
	for is_lit in [false, true]:
		var ground: Array[Rect2] = [Rect2(-1.2, -8, 2.4, 16)]
		var rubble := [[PRESENT, Rect2(-1.2, -0.5, 2.4, 1)]]
		var room := _room(t, Vector3(0, 0, -2), [Vector3(0, 0, 4.5)], ground, rubble)
		await _wait(t, 2)
		if is_lit:
			_shine(room, Vector3.ZERO)
		await _wait(t, 180)
		t.eq(_hero(room).hearts < 3, is_lit, "hit, with light %s" % is_lit)
		room.free()

func test_lunge_through_vanished_rubble_never_stays_in_its_place(t) -> void:
	var ground: Array[Rect2] = [Rect2(-4, -8, 8, 16)]
	var rubble := [[PRESENT, Rect2(-4, -4.5, 8, 3.5)]]
	var room := _room(t, Vector3(0, 0, 0), [Vector3(0, 0, 4.4)], ground, rubble)
	var walker := _walker(room)
	await _until(t, walker, GreyWalker.State.LUNGE)
	_hero(room).global_position = Vector3(3.5, 0, 0.5)
	await _wait(t, 12)
	_shine(room, Vector3(0, 0, -1))
	while walker.state == GreyWalker.State.LUNGE:
		await t.physics_frame
	t.eq([_state_name(walker), walker.global_position.z < -1.0], ["REBOUND", true], "ends where the rubble was, at %s" % walker.global_position)
	await _until(t, walker, GreyWalker.State.RECOVER, 60)
	_darken(room)
	await _wait(t, 5)
	t.eq([room.get_node("Remembered1").solid, _stands_well(walker, ground, rubble)], [true, true], "clear of it when it comes back, at %s" % walker.global_position)
	room.free()

func test_rubble_returning_around_a_lunge_traps_nobody(t) -> void:
	var ground: Array[Rect2] = [Rect2(-4, -8, 8, 16)]
	var rubble := [[PRESENT, Rect2(-4, 1, 8, 2)]]
	for frames_in in [4, 8, 12]:
		var room := _room(t, Vector3(0, 0, 0), [Vector3(0, 0, 4.4)], ground, rubble)
		var walker := _walker(room)
		await _wait(t, 2)
		_shine(room, Vector3(0, 0, 0))
		await _until(t, walker, GreyWalker.State.LUNGE)
		await _wait(t, frames_in)
		_darken(room)
		await _wait(t, 40)
		t.eq([room.get_node("Remembered1").solid, _stands_well(walker, ground, rubble)], [true, true], "%d frames into the lunge: clear of it, at %s" % [frames_in, walker.global_position])
		var spot := walker.global_position
		_hero(room).global_position = Vector3(3, 0, 7)
		await _wait(t, 60)
		t.eq(walker.global_position.distance_to(spot) > 0.5, true, "%d frames into the lunge: free to move" % frames_in)
		room.free()

func test_walks_round_rubble_that_is_gone_for_now(t) -> void:
	var ground: Array[Rect2] = [Rect2(-8, -8, 16, 16)]
	var rubble := [[PRESENT, Rect2(-1, -1, 7, 2)]]
	var room := _room(t, Vector3(5, 0, -3), [Vector3(5, 0, 3)], ground, rubble)
	var hero := _hero(room)
	var walker := _walker(room)
	await _wait(t, 2)
	hero._set_grace(60.0)
	_shine(room, Vector3(-1.2, 0, 0))
	await _wait(t, 3)
	t.eq(room.get_node("Remembered1").solid, false, "gone, though part of it was outside the light")
	var bad := 0
	for frame in 600:
		if frame % 100 == 50:
			_darken(room)
		elif frame % 100 == 0:
			_shine(room, Vector3(-1.2, 0, 0))
		hero.global_position = Vector3(5, 0, -3 if frame % 300 < 150 else 3)
		await t.physics_frame
		if walker.state not in MOVING and not _stands_well(walker, ground, rubble):
			bad += 1
	t.eq(bad, 0, "frames in its place")
	room.free()

func test_warns_longer_beside_a_drop(t) -> void:
	var seconds := []
	var extra := 0.0
	for x in [0.0, 2.7]:
		var islands: Array[Rect2] = [Rect2(-3, -6, 6, 12)]
		var room := _room(t, Vector3(x, 0, -2), [Vector3(x, 0, 2)], islands)
		var walker := _walker(room)
		await _until(t, walker, GreyWalker.State.WINDUP)
		seconds.append(await _until(t, walker, GreyWalker.State.LUNGE) / 60.0)
		extra = walker.pinned_extra_time
		room.free()
	t.eq(absf(seconds[1] - seconds[0] - extra) < 0.05, true, "in the middle and at the edge: %s s" % [seconds])

func test_a_falling_hero_is_left_alone(t) -> void:
	var islands: Array[Rect2] = [Rect2(-3, -3, 6, 9)]
	var room := _room(t, Vector3(0, 0, -2.5), [Vector3(0, 0, 2)], islands)
	var hero := _hero(room)
	var walker := _walker(room)
	await _until(t, walker, GreyWalker.State.WINDUP)
	hero.global_position = Vector3(0, -0.6, -3.6)
	await _wait(t, 3)
	t.eq(_state_name(walker), "CHASE", "stops winding up")
	var attacks := 0
	while hero.global_position.y < -0.1:
		attacks += 1 if walker.state in [GreyWalker.State.WINDUP, GreyWalker.State.LUNGE] else 0
		await t.physics_frame
	t.eq([attacks, hero.hearts], [0, 3], "until he is back")
	await _until(t, walker, GreyWalker.State.WINDUP)
	t.eq(_state_name(walker), "WINDUP", "then it attacks again")
	room.free()

func test_a_lunge_passes_over_a_falling_hero(t) -> void:
	var islands: Array[Rect2] = [Rect2(-3, -1, 6, 8)]
	var room := _room(t, Vector3(0, 0, 0), [Vector3(0, 0, 4)], islands)
	var hero := _hero(room)
	var walker := _walker(room)
	await _until(t, walker, GreyWalker.State.LUNGE)
	hero.global_position = Vector3(0, -1, -1.6)
	while walker.state == GreyWalker.State.LUNGE:
		await t.physics_frame
	t.eq(hero.hearts, 3, "falling costs no heart")
	room.free()
