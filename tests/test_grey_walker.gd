extends RefCounted

const WALKER := "res://src/grey_walker.tscn"
const EDGE := 4.0
const LUNGE_LIMIT := 480
const REACTION_FRAMES := 15
const QUARTER_TURN := deg_to_rad(85)

func _room(t, hero_point: Vector3, walker_points: Array) -> Room:
	var room: Room = load("res://tests/plain_room.tscn").instantiate()
	var hero: Player = room.get_node("Hero")
	hero.position = hero_point
	for i in walker_points.size():
		var walker: GreyWalker = load(WALKER).instantiate()
		walker.name = "Walker%d" % (i + 1)
		walker.position = walker_points[i]
		walker.target = hero
		room.add_child(walker)
	t.root.add_child(room)
	return room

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

func _state_name(walker: GreyWalker) -> String:
	return GreyWalker.State.keys()[walker.state]

func _around(degrees: float, distance: float) -> Vector3:
	return Vector3(distance, 0, 0).rotated(Vector3.UP, deg_to_rad(degrees))

func _lunge_at(t, walker: GreyWalker) -> bool:
	var frames := 0
	while walker.state != GreyWalker.State.LUNGE and frames < LUNGE_LIMIT:
		await t.physics_frame
		frames += 1
	return walker.state == GreyWalker.State.LUNGE

func _finish_lunge(t, walker: GreyWalker) -> void:
	while walker.state == GreyWalker.State.LUNGE:
		await t.physics_frame

func test_wakes_after_three_seconds(t) -> void:
	var room := _room(t, Vector3.ZERO, [Vector3(0, 0, 7)])
	var woken := [0]
	_walker(room).woke.connect(func(): woken[0] += 1)
	_shine(room, Vector3(0, 0, 7))
	await _wait(t, 174)
	t.eq(_state_name(_walker(room)), "CALMED", "after 2.9 s")
	t.eq(woken[0], 0, "not woken yet")
	await _wait(t, 12)
	t.eq(_state_name(_walker(room)), "AWAKE", "after 3.1 s")
	t.eq(woken[0], 1, "woken once")
	room.free()

func test_leaving_light_resets(t) -> void:
	var room := _room(t, Vector3(0, 0, -8), [Vector3(0, 0, 7)])
	_shine(room, Vector3(0, 0, 7))
	await _wait(t, 120)
	t.eq(_state_name(_walker(room)), "CALMED", "lit for 2 s")
	_darken(room)
	await _wait(t, 3)
	t.eq(_state_name(_walker(room)), "CHASE", "dark")
	_shine(room, Vector3(0, 0, 7))
	await _wait(t, 174)
	t.eq(_state_name(_walker(room)), "CALMED", "lit again for 2.9 s")
	await _wait(t, 12)
	t.eq(_state_name(_walker(room)), "AWAKE", "lit again for 3.1 s")
	room.free()

func test_awake_is_permanent(t) -> void:
	var room := _room(t, Vector3(0, 0, 5), [Vector3(0, 0, 7)])
	_shine(room, Vector3(0, 0, 7))
	await _wait(t, 186)
	t.eq(_state_name(_walker(room)), "AWAKE", "woken")
	_darken(room)
	await _wait(t, 180)
	t.eq(_state_name(_walker(room)), "AWAKE", "after the light is gone")
	_hero(room).global_position = Vector3(0, 0, 7)
	await _wait(t, 120)
	t.eq(_hero(room).hearts, 3, "never hurts again")
	t.eq(_walker(room).global_position, Vector3(0, 0, 7), "stays where it woke")
	room.free()

func test_calmed_never_hurts(t) -> void:
	var room := _room(t, Vector3(0, 0, 6.3), [Vector3(0, 0, 7)])
	_shine(room, Vector3(0, 0, 7))
	await _wait(t, 170)
	t.eq(_state_name(_walker(room)), "CALMED", "still calmed")
	t.eq(_hero(room).hearts, 3, "no heart lost")
	t.eq(_walker(room).global_position, Vector3(0, 0, 7), "stands still")
	room.free()

func test_light_interrupts_a_windup(t) -> void:
	var room := _room(t, Vector3.ZERO, [Vector3(0, 0, 4)])
	var walker := _walker(room)
	while walker.state != GreyWalker.State.WINDUP:
		await t.physics_frame
	await _wait(t, 10)
	_shine(room, Vector3(0, 0, 7))
	await _wait(t, 2)
	t.eq(_state_name(walker), "CALMED", "calmed at once")
	await _wait(t, 60)
	t.eq(_hero(room).hearts, 3, "no lunge follows")
	room.free()

func _check_edge(t, degrees: float) -> void:
	var room := _room(t, _around(degrees, 1.0), [Vector3(0, 0, 8)])
	var walker := _walker(room)
	_shine(room, Vector3.ZERO)
	var closest := INF
	var frames := 0
	while walker.state != GreyWalker.State.LUNGE and frames < LUNGE_LIMIT:
		closest = minf(closest, walker.global_position.length())
		await t.physics_frame
		frames += 1
	t.eq(closest > EDGE, true, "%s degrees: stays out, came within %s m" % [degrees, closest])
	t.eq(_state_name(walker), "LUNGE", "%s degrees: attacks, from %s" % [degrees, walker.global_position])
	room.free()

func test_waits_at_edge(t) -> void:
	for degrees in [270, 315, 0]:
		await _check_edge(t, degrees)

func test_circles_to_the_far_side(t) -> void:
	for degrees in [45, 90, 135]:
		await _check_edge(t, degrees)

func test_lunge_reaches_into_light(t) -> void:
	var room := _room(t, Vector3(0, 0, -1), [Vector3(0, 0, 8)])
	var hero := _hero(room)
	var walker := _walker(room)
	await _wait(t, 2)
	hero.lantern.throw_to(Vector3.ZERO)
	t.eq(await _lunge_at(t, walker), true, "lunges from the edge")
	t.eq(room.light.contains(walker.global_position), false, "starts in the dark")
	await _finish_lunge(t, walker)
	t.eq(hero.hearts, 2, "one heart lost")
	t.eq(_state_name(walker), "REBOUND", "springs back after the hit")
	room.free()

func test_lunge_keeps_its_direction(t) -> void:
	var room := _room(t, Vector3.ZERO, [Vector3(0, 0, 4)])
	var hero := _hero(room)
	var walker := _walker(room)
	t.eq(await _lunge_at(t, walker), true, "lunges")
	hero.global_position = Vector3(3, 0, 0)
	_shine(room, Vector3(0, 0, 3.5))
	await _wait(t, 2)
	t.eq(_state_name(walker), "LUNGE", "light does not stop it")
	_darken(room)
	await _finish_lunge(t, walker)
	t.eq(walker.global_position.distance_to(Vector3(0, 0, 4.0 - walker.lunge_distance)) < 0.05, true, "straight ahead all the way, at %s" % walker.global_position)
	t.eq(hero.hearts, 3, "missed")
	t.eq(_state_name(walker), "RECOVER", "recovers in the dark")
	await _wait(t, int(walker.recovery_time * 60.0) - 5)
	t.eq(_state_name(walker), "RECOVER", "for a while")
	await _wait(t, 8)
	t.eq(_state_name(walker) in ["CHASE", "WINDUP"], true, "then attacks again")
	room.free()

func _hearts_after_a_lunge(t, first_moves: Array) -> int:
	var room := _room(t, Vector3.ZERO, [Vector3(0, 0, 4)])
	var hero := _hero(room)
	var walker := _walker(room)
	hero.rotation.y = PI
	while walker.state != GreyWalker.State.WINDUP:
		await t.physics_frame
	await _wait(t, REACTION_FRAMES)
	for action in first_moves:
		Input.action_press(action)
	while walker.state in [GreyWalker.State.WINDUP, GreyWalker.State.LUNGE]:
		await t.physics_frame
		if first_moves and absf(angle_difference(PI, hero.rotation.y)) >= QUARTER_TURN:
			Input.action_release(&"move_left")
			Input.action_press(&"move_up")
	for action in [&"move_left", &"move_up"]:
		Input.action_release(action)
	var hearts := hero.hearts
	room.free()
	return hearts

func test_hero_facing_a_walker_can_dodge_its_lunge(t) -> void:
	t.eq(await _hearts_after_a_lunge(t, []), 2, "hit when standing still")
	t.eq(await _hearts_after_a_lunge(t, [&"move_left"]), 3, "turns, then walks clear")
	t.eq(await _hearts_after_a_lunge(t, [&"move_left", &"move_up"]), 3, "walks clear in a curve")

func test_hurt_grace_period(t) -> void:
	var room := _room(t, Vector3.ZERO, [])
	var hero := _hero(room)
	await _wait(t, 2)
	hero.hurt()
	hero.hurt()
	t.eq(hero.hearts, 2, "second hit ignored")
	await _wait(t, 55)
	hero.hurt()
	t.eq(hero.hearts, 2, "ignored for a second")
	await _wait(t, 10)
	hero.hurt()
	t.eq(hero.hearts, 1, "then hurts again")
	room.free()

func test_restart_resets_lantern(t) -> void:
	var starts := [Vector3(0, 0, 8), Vector3(8, 0, 0)]
	var room := _room(t, Vector3(0, 0, -8), starts)
	var hero := _hero(room)
	_shine(room, starts[0])
	await _wait(t, 186)
	_darken(room)
	await _wait(t, 2)
	t.eq(_state_name(_walker(room)), "AWAKE", "one is awake")
	hero.lantern.throw_to(Vector3(0, 0, -2))
	await _wait(t, 40)
	t.eq([hero.lantern.state, room.light.radius], [Lantern.State.LANDED, 4.0], "lantern is out")
	while hero.is_in_grace():
		await t.physics_frame
	hero.hearts = 1
	hero.hurt()
	await _wait(t, 1)
	t.eq(hero.hearts, 3, "hearts")
	t.eq(hero.global_position.distance_to(Vector3(0, 0, -8)) < 0.01, true, "hero is back")
	t.eq([hero.lantern.state, room.light.radius, hero.lantern.shown_radius], [Lantern.State.CARRIED, 0.0, 0.0], "lantern in hand, no light")
	for i in starts.size():
		t.eq(_state_name(_walker(room, i + 1)), "CHASE", "Walker %d chases" % (i + 1))
		t.eq(_walker(room, i + 1).global_position.distance_to(starts[i]) < 0.1, true, "Walker %d is back" % (i + 1))
	hero.hurt()
	t.eq(hero.hearts, 2, "no grace left over")
	room.free()

func test_dying_cancels_aiming(t) -> void:
	var room := _room(t, Vector3.ZERO, [])
	var hero := _hero(room)
	await _wait(t, 2)
	hero.hearts = 1
	Input.action_press("throw")
	await _wait(t, 20)
	t.eq(hero.landing_marker.visible, true, "aiming")
	hero.hurt()
	await _wait(t, 5)
	t.eq(hero.landing_marker.visible, false, "not aiming after the restart")
	Input.action_press("move_up")
	await _wait(t, 20)
	t.eq(hero.global_position.length() > 1.0, true, "free to walk with throw still held")
	Input.action_release("move_up")
	Input.action_release("throw")
	await _wait(t, 5)
	t.eq(hero.lantern.state, Lantern.State.CARRIED, "nothing thrown")
	room.free()

func test_hits_from_two_walkers_both_count(t) -> void:
	var room := _room(t, Vector3.ZERO, [Vector3(0, 0, 6), Vector3(0, 0, -6)])
	_shine(room, Vector3(0.5, 0, 0))
	var frames := 0
	var hit := {}
	while hit.size() < 2 and frames < LUNGE_LIMIT:
		await t.physics_frame
		frames += 1
		for number in [1, 2]:
			if _state_name(_walker(room, number)) == "REBOUND":
				hit[number] = true
	t.eq([hit.size(), _hero(room).hearts], [2, 1], "two hearts lost in %d frames" % frames)
	room.free()

func test_walkers_pass_each_other(t) -> void:
	var room := _room(t, Vector3(0, 0, -7), [Vector3(0, 0, 8), Vector3(0, 0, 4)])
	_shine(room, Vector3(0, 0, 4))
	await _wait(t, 20)
	t.eq(_state_name(_walker(room, 2)), "CALMED", "one stands in the way")
	room.light.position = Vector3(0, 0, 9)
	_walker(room).global_position = Vector3(0, 0, -1)
	_walker(room, 2).global_position = Vector3(0, 0, -1)
	_darken(room)
	await _wait(t, 30)
	var gap := _walker(room).global_position.distance_to(_walker(room, 2).global_position)
	t.eq(gap > 0.3, true, "two in one place move apart, %s m" % gap)
	room.free()

func test_hero_and_lantern_pass_through(t) -> void:
	var room := _room(t, Vector3.ZERO, [Vector3(0, 0, 4)])
	var hero := _hero(room)
	_shine(room, Vector3(0, 0, 4))
	await _wait(t, 3)
	var landing := hero.lantern.find_landing(Vector3(0, 0, 4))
	t.eq(landing.point.distance_to(Vector3(0, 0, 4)) < 0.01, true, "lantern lands at its feet, at %s" % landing.point)
	hero.global_position = Vector3(0, 0, 4)
	hero.velocity = Vector3.ZERO
	await _wait(t, 20)
	t.eq(hero.global_position.distance_to(Vector3(0, 0, 4)) < 0.02, true, "hero is not pushed, at %s" % hero.global_position)
	Input.action_press("move_up")
	await _wait(t, 30)
	Input.action_release("move_up")
	t.eq(hero.global_position.distance_to(Vector3(0, 0, 4)) > 2.0, true, "hero is not trapped")
	room.free()

func test_body_shows_its_state(t) -> void:
	var room := _room(t, Vector3.ZERO, [Vector3(0, 0, 4)])
	var walker := _walker(room)
	var pivot: Node3D = walker.get_node("Pivot")
	var ring: MeshInstance3D = walker.get_node("Ring")
	var leaned := 0.0
	while walker.state != GreyWalker.State.LUNGE:
		leaned = maxf(leaned, (pivot.global_basis.y).dot(walker.global_position.direction_to(Vector3(0, 0, 99))))
		await t.physics_frame
	t.eq(leaned > 0.4, true, "leans away from the hero, %s" % leaned)
	t.eq(ring.visible, false, "no ring in the dark")
	await _finish_lunge(t, walker)
	_shine(room, walker.global_position)
	while walker.state != GreyWalker.State.CALMED:
		await t.physics_frame
	await _wait(t, 90)
	t.eq(ring.visible, true, "ring in the light")
	t.eq(absf(ring.get_instance_shader_parameter(&"filled") - 0.5) < 0.05, true, "half full after 1.5 s, %s" % ring.get_instance_shader_parameter(&"filled"))
	room.free()

func test_hearts_and_flash_are_shown(t) -> void:
	var room := _room(t, Vector3.ZERO, [])
	var hero := _hero(room)
	await _wait(t, 2)
	t.eq(hero.hurt_flash.visible, false, "no flash at first")
	hero.hurt()
	await _wait(t, 2)
	t.eq(hero.hurt_flash.visible, true, "flashes when hurt")
	await _wait(t, 20)
	t.eq(hero.hurt_flash.visible, false, "flash is short")
	room.free()
