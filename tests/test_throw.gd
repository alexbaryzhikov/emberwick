extends RefCounted

const Mouse := preload("res://tests/mouse.gd")
const FULL_HOLD := 52
const LAUNCH_LIMIT := 6
const FULL_THROW_LIMIT := 0.9
const SETTLE_FRAMES := 45
const TICK := 1.0 / 60.0
const RADIUS := 0.35
const SIDES: Array[float] = [0.0, 45.0, 90.0, 135.0, 180.0, 225.0, 270.0, 315.0]

func _load_room(t, path := "res://tests/plain_room.tscn") -> Room:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	t.root.add_child(viewport)
	Mouse.center(viewport)
	var room: Room = load(path).instantiate()
	viewport.add_child(room)
	await _wait(t, 3)
	return room

func _free_room(room: Room) -> void:
	for action in [&"throw", &"move_up"]:
		Input.action_release(action)
	room.get_parent().free()

func _hero(room: Room) -> Player:
	return room.get_node("Hero")

func _wait(t, frames: int) -> void:
	for i in frames:
		await t.physics_frame

func _box(room: Room, center: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	var body := StaticBody3D.new()
	body.add_child(collision)
	body.position = center
	room.add_child(body)

func _hold(t, frames: int) -> void:
	Input.action_press(&"throw")
	await _wait(t, frames)

func _launch(t, hero: Player) -> int:
	Input.action_release(&"throw")
	var frames := 0
	while hero.lantern.state == Lantern.State.CARRIED and frames < 60:
		await t.physics_frame
		frames += 1
	return frames

func _fly(t, hero: Player) -> Array[Vector3]:
	var path: Array[Vector3] = []
	while hero.lantern.state == Lantern.State.FLYING:
		path.append(hero.lantern.global_position)
		await t.physics_frame
	return path

func _return(t, hero: Player) -> Array[float]:
	var distances: Array[float] = []
	while hero.lantern.state == Lantern.State.RETURNING:
		distances.append(hero.lantern.global_position.distance_to(hero.to_global(Lantern.CARRY_OFFSET)))
		await t.physics_frame
	return distances

func _lean(hero: Player) -> float:
	var up: Vector3 = hero.find_child("Body", true, false).global_basis.y
	return rad_to_deg(atan2(up.dot(hero.global_basis.z), up.y))

func _in_hand(hero: Player) -> Vector3:
	return hero.to_local(hero.lantern.global_position)

func _drawn_lantern(hero: Player) -> Node3D:
	return hero.lantern.find_child("Mesh", true, false)

func _head(hero: Player) -> Vector3:
	var body: Node3D = hero.find_child("Body", true, false)
	return body.to_global(Vector3.UP * 0.6)

func _is_normal(hero: Player) -> Array:
	return [
		absf(_lean(hero)) < 0.01,
		_in_hand(hero).distance_to(Lantern.CARRY_OFFSET) < 0.001,
		_drawn_lantern(hero).global_basis.y.y > 0.9999,
		hero.lantern.state == Lantern.State.CARRIED,
		hero.lantern.light.radius == 0.0,
		not hero.landing_marker.visible,
		(hero.velocity * Vector3(1, 0, 1)).length() < 0.001,
	]

func test_falls_with_constant_acceleration(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	var pulls: Array[float] = []
	for hold in [2, 26, FULL_HOLD]:
		room.restart()
		await _hold(t, hold)
		await _launch(t, hero)
		var path := await _fly(t, hero)
		t.eq(path.size() > 10, true, "%d frames held: flies for %d frames" % [hold, path.size()])
		var weakest := INF
		var strongest := -INF
		var sideways := 0.0
		for i in range(2, path.size()):
			var change := (path[i] - 2.0 * path[i - 1] + path[i - 2]) / TICK / TICK
			weakest = minf(weakest, -change.y)
			strongest = maxf(strongest, -change.y)
			sideways = maxf(sideways, (change * Vector3(1, 0, 1)).length())
		t.eq(weakest > 9.0 and strongest - weakest < 0.1, true, "%d frames held: gravity from %s to %s" % [hold, weakest, strongest])
		t.eq(sideways < 0.1, true, "%d frames held: no push sideways, got %s" % [hold, sideways])
		pulls.append(weakest)
	t.eq(pulls.max() - pulls.min() < 0.1, true, "the same gravity for every throw, got %s" % [pulls])
	_free_room(room)

func test_farther_throws_are_faster_and_longer(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	var last_speed := 0.0
	var last_frames := 0
	for hold in [1, 13, 25, 37, FULL_HOLD]:
		room.restart()
		await _hold(t, hold)
		var launched := await _launch(t, hero)
		var path := await _fly(t, hero)
		var speed := path[0].distance_to(path[1]) / TICK
		t.eq(speed > last_speed + 0.5, true, "%d frames held: leaves at %s m/s, shorter throw at %s" % [hold, speed, last_speed])
		t.eq(path.size() > last_frames, true, "%d frames held: flies %d frames, shorter throw %d" % [hold, path.size(), last_frames])
		t.eq((launched + path.size()) * TICK < FULL_THROW_LIMIT, true, "%d frames held: light after %s s" % [hold, (launched + path.size()) * TICK])
		last_speed = speed
		last_frames = path.size()
	_free_room(room)

func test_lands_on_the_marker_and_lights_at_first_contact(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	for height in [0.0, 0.5, -1.0]:
		var step: float = absf(height)
		if height > 0.0:
			_box(room, Vector3(0, step / 2.0, -5.5), Vector3(4, step, 9))
		elif height < 0.0:
			_box(room, Vector3(8, step / 2.0, 0), Vector3(1.5, step, 1.5))
		for hold in [2, 16, 33, FULL_HOLD]:
			room.restart()
			if height < 0.0:
				hero.global_position = Vector3(8, step, 0)
				hero.rotation.y = deg_to_rad(90)
			await _hold(t, hold)
			var marked := hero.landing_marker.global_position
			var label := "height %s, %d frames held" % [height, hold]
			t.eq(absf(marked.y - maxf(height, 0.0)) < 0.01, true, "%s: marker is on the ground, at %s" % [label, marked])
			await _launch(t, hero)
			while hero.lantern.state == Lantern.State.FLYING:
				t.eq(hero.lantern.light.radius, 0.0, "%s: dark in flight" % label)
				await t.physics_frame
			t.eq([hero.lantern.state, hero.lantern.light.radius], [Lantern.State.LANDED, 4.0], "%s: lit at once" % label)
			t.eq(hero.lantern.light.position.distance_to(marked) < 0.001, true, "%s: light is at %s, marker was at %s" % [label, hero.lantern.light.position, marked])
			t.eq(hero.lantern.global_position.distance_to(marked) < 0.001, true, "%s: lantern is there too" % label)
	_free_room(room)

func test_bounce_is_only_drawn(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	var rest := _drawn_lantern(hero).position
	await _hold(t, FULL_HOLD)
	await _launch(t, hero)
	await _fly(t, hero)
	var point := hero.lantern.global_position
	var highest := 0.0
	var lowest := 0.0
	for i in SETTLE_FRAMES:
		var lift := _drawn_lantern(hero).position.y - rest.y
		highest = maxf(highest, lift)
		lowest = minf(lowest, lift)
		t.eq([hero.lantern.global_position, hero.lantern.light.position], [point, point], "stays on the spot")
		await t.physics_frame
	t.eq(highest > 0.05 and highest < 0.4, true, "bounces %s m" % highest)
	t.eq(lowest > -0.001, true, "never sinks in, lowest %s" % lowest)
	t.eq(_drawn_lantern(hero).position.distance_to(rest) < 0.001, true, "comes to rest")
	t.eq(_drawn_lantern(hero).global_basis.y.y > 0.9999, true, "upright")
	_free_room(room)

func _check_arcs(t, room: Room, spots: Array, holds: Array) -> void:
	var hero := _hero(room)
	var space := room.get_world_3d().direct_space_state
	for walker in room.find_children("*", "GreyWalker", true, false):
		walker.process_mode = Node.PROCESS_MODE_DISABLED
	for spot in spots:
		for hold in holds:
			room.restart()
			hero.global_position = spot[0]
			hero.rotation.y = deg_to_rad(spot[1])
			await _wait(t, 1)
			hero.lantern.throw_to(hero.global_position - hero.global_basis.z * Lantern.throw_distance(hold))
			var before := hero.to_global(Vector3.UP * 0.8)
			var through := ""
			while hero.lantern.state in [Lantern.State.FLYING, Lantern.State.RETURNING] and through == "":
				await t.physics_frame
				var now := hero.lantern.global_position + Vector3.UP * 0.02
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(before, now, 1))
				if hit:
					through = "%s at %s" % [hit.collider.name, hit.position]
				before = now
			t.eq(through, "", "from %s at %s degrees, %s s held" % [spot[0], spot[1], hold])

func test_fight_throws_clear_everything(t) -> void:
	var room := await _load_room(t, "res://rooms/first_fight.tscn")
	await _check_arcs(t, room, [
		[Vector3(-7.5, 0, -8), 90.0],
		[Vector3(-7.5, 0, 0), 70.0],
		[Vector3(-4, 0, -5), 180.0],
		[Vector3(-4, 0, -3.95), 180.0],
		[Vector3(0, 0, 6), 180.0],
		[Vector3(-7, 0, 7), 180.0],
		[Vector3(-6, 0, 0.5), 180.0],
		[Vector3(4, 0, -0.5), 270.0],
	], [0.1, 0.25, 0.8])
	_free_room(room)

func test_puzzle_throws_clear_everything(t) -> void:
	var room := await _load_room(t, "res://rooms/harbour_puzzle.tscn")
	await _check_arcs(t, room, [
		[Vector3(1, 0, -12), 180.0],
		[Vector3(1, 0, -3), 90.0],
		[Vector3(1, 0, -2.5), 169.7],
		[Vector3(-1, 0, 4.9), 180.0],
		[Vector3(1, 0, 8), 180.0],
	], [0.05, 0.15, 0.4, 0.8])
	_free_room(room)

func test_solutions_throw_clear_of_everything(t) -> void:
	for throws in [
		["airlock", [[Vector3(-0.5, 0, 1.1), Vector3(2.6, 0, 1.1)]]],
		["good_dark", [[Vector3(0, 0, 3.3), Vector3(0, 0, 8.6)], [Vector3(0, 0, 9), Vector3(0, 0, 11.7)], [Vector3(0, 0, 29.9), Vector3(3.5, 0, 32.95)]]],
		["islands", [[Vector3(0, 0, 12.8), Vector3(0, 0, 17.2)], [Vector3(1.5, 0, 23.2), Vector3(6.3, 0, 20.7)]]],
		["narrow_reach", [[Vector3(0, 0, -0.6), Vector3(-2.4, 0, 2.4)]]],
		["through_the_gap", [[Vector3(-5.3, 0, -0.75), Vector3(0, 0, 3)]]],
	]:
		var room := await _load_room(t, "res://rooms/%s.tscn" % throws[0])
		for spots in throws[1]:
			var path: Vector3 = spots[1] - spots[0]
			var degrees := rad_to_deg(atan2(-path.x, -path.z))
			var hold := inverse_lerp(Lantern.MIN_THROW, Lantern.MAX_THROW, path.length()) * Lantern.FULL_THROW_SECONDS
			await _check_arcs(t, room, [[spots[0], degrees]], [hold])
			t.eq(_hero(room).lantern.global_position.distance_to(spots[1]) < 0.05, true, "%s: lands on %s" % [throws[0], spots[1]])
		_free_room(room)

func test_windup_grows_while_held(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	var steps: Array[float] = []
	Input.action_press(&"throw")
	var last_lean := _lean(hero)
	var last_behind := _in_hand(hero).z
	for part in 4:
		var before := last_lean
		for i in 12:
			await t.physics_frame
			steps.append(_lean(hero) - before)
			before = _lean(hero)
		t.eq(_lean(hero) > last_lean + 1.0, true, "%s s: leans back %s degrees, before %s" % [(part + 1) * 0.2, _lean(hero), last_lean])
		t.eq(_in_hand(hero).z > last_behind + 0.02, true, "%s s: lantern %s m behind, before %s" % [(part + 1) * 0.2, _in_hand(hero).z, last_behind])
		last_lean = _lean(hero)
		last_behind = _in_hand(hero).z
	t.eq(last_lean > 15.0, true, "full lean of %s degrees" % last_lean)
	t.eq(_in_hand(hero).y > 1.0 and _in_hand(hero).z > 0.4, true, "lantern is up and behind, at %s" % _in_hand(hero))
	t.eq(steps.max() > 2.0 * absf(steps[2]), true, "gathers speed, from %s to %s degrees per frame" % [steps[2], steps.max()])
	await _wait(t, 6)
	var least := INF
	var most := -INF
	var reversals := 0
	var moved := 0.0
	for i in 60:
		var lean := _lean(hero)
		await t.physics_frame
		var now := _lean(hero) - lean
		reversals += 1 if now * moved < 0.0 else 0
		moved = now
		least = minf(least, lean)
		most = maxf(most, lean)
	t.eq(reversals >= 8 and most - least > 1.0 and most - least < 6.0, true, "trembles %d times by %s degrees" % [reversals, most - least])
	t.eq(absf(least - last_lean) < 5.0, true, "stays at full stretch, %s degrees" % least)
	_free_room(room)

func test_windup_reads_from_every_side(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	for side in SIDES:
		room.restart()
		hero.rotation.y = deg_to_rad(side)
		await _wait(t, 2)
		var camera := hero.camera
		var head := camera.unproject_position(_head(hero)) - camera.unproject_position(hero.global_position)
		var gap := camera.unproject_position(_drawn_lantern(hero).global_position) - camera.unproject_position(_head(hero))
		await _hold(t, FULL_HOLD)
		var head_moved := head.distance_to(camera.unproject_position(_head(hero)) - camera.unproject_position(hero.global_position))
		var gap_changed := gap.distance_to(camera.unproject_position(_drawn_lantern(hero).global_position) - camera.unproject_position(_head(hero)))
		t.eq(gap_changed > 50.0 and maxf(head_moved, gap_changed) > 60.0, true, "%s degrees: head moves %s px, lantern %s px against it" % [side, head_moved, gap_changed])
		await _launch(t, hero)
	_free_room(room)

func test_windup_stays_out_of_a_wall_behind(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	var face := RADIUS + 0.01
	_box(room, Vector3(0, 1.25, face + 0.25), Vector3(6, 2.5, 0.5))
	await _hold(t, FULL_HOLD)
	t.eq(_head(hero).z < face, true, "head at %s, wall at %s" % [_head(hero).z, face])
	t.eq(_drawn_lantern(hero).global_position.z < face, true, "lantern at %s, wall at %s" % [_drawn_lantern(hero).global_position.z, face])
	t.eq(_in_hand(hero).y > 1.0, true, "still raised, at %s" % _in_hand(hero))
	_free_room(room)

func test_animation_moves_only_what_is_drawn(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	var collision: Node3D = hero.get_node("Collision")
	var place := hero.global_transform
	var shape := collision.global_transform
	Input.action_press(&"throw")
	for i in 260:
		if i == FULL_HOLD:
			Input.action_release(&"throw")
		if i == 170:
			hero.lantern.recall()
		await t.physics_frame
		t.eq(hero.global_transform.is_equal_approx(place) and collision.global_transform.is_equal_approx(shape), true, "frame %d: hero at %s" % [i, hero.global_transform])
	t.eq(hero.lantern.state, Lantern.State.CARRIED, "thrown and caught")
	_free_room(room)

func test_he_can_turn_while_winding_up(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	await _hold(t, 20)
	Mouse.face(hero, Vector3.LEFT)
	await _wait(t, 1)
	t.eq(absf(hero.rotation.y - PI / 2.0) < 0.02, true, "turned %s degrees" % rad_to_deg(hero.rotation.y))
	await _wait(t, 20)
	t.eq(_lean(hero) > 5.0, true, "still winding up")
	_free_room(room)

func test_launches_right_after_the_release(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	for hold in [1, 20, FULL_HOLD, 90]:
		room.restart()
		await _hold(t, hold)
		var wound := _lean(hero)
		var frames := await _launch(t, hero)
		t.eq(frames <= LAUNCH_LIMIT, true, "%d frames held: leaves the hand after %d frames" % [hold, frames])
		t.eq(_lean(hero) < wound, true, "%d frames held: whips forward from %s to %s" % [hold, wound, _lean(hero)])
		var furthest := 0.0
		for i in SETTLE_FRAMES:
			furthest = minf(furthest, _lean(hero))
			await t.physics_frame
		t.eq(furthest < -8.0, true, "%d frames held: follows through by %s degrees" % [hold, furthest])
		t.eq(absf(_lean(hero)) < 1.0, true, "%d frames held: upright again, at %s" % [hold, _lean(hero)])
	_free_room(room)

func test_presses_during_the_release_do_nothing(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	await _hold(t, 30)
	var marked := hero.landing_marker.global_position
	Input.action_release(&"throw")
	var launches := 0
	for i in 90:
		var before := hero.lantern.state
		if i < 8:
			if i % 2 == 1:
				Input.action_press(&"throw")
			else:
				Input.action_release(&"throw")
		await t.physics_frame
		launches += 1 if before != Lantern.State.FLYING and hero.lantern.state == Lantern.State.FLYING else 0
	Input.action_release(&"throw")
	t.eq(launches, 1, "one throw")
	t.eq(hero.lantern.state, Lantern.State.LANDED, "not recalled")
	t.eq(hero.lantern.global_position.distance_to(marked) < 0.001, true, "on the first marker, at %s" % hero.lantern.global_position)
	t.eq(hero.landing_marker.visible, false, "not aiming")
	_free_room(room)

func test_turning_during_the_release_keeps_the_marked_spot(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	await _hold(t, 40)
	var marked := hero.landing_marker.global_position
	Input.action_release(&"throw")
	await _wait(t, 2)
	Mouse.face(hero, Vector3.LEFT)
	await _launch(t, hero)
	t.eq(hero.rotation.y > 1.0, true, "turned")
	await _fly(t, hero)
	t.eq(hero.lantern.global_position.distance_to(marked) < 0.001, true, "lands at %s, marker was at %s" % [hero.lantern.global_position, marked])
	_free_room(room)

func test_recall_accelerates_into_the_hand(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	for hold in [2, FULL_HOLD]:
		room.restart()
		await _hold(t, hold)
		await _launch(t, hero)
		await _fly(t, hero)
		await _wait(t, SETTLE_FRAMES)
		hero.lantern.recall()
		var distances := await _return(t, hero)
		var steps: Array[float] = []
		for i in range(1, distances.size()):
			steps.append(distances[i - 1] - distances[i])
		t.eq(steps.size() > 4, true, "%d frames held: takes %d frames" % [hold, distances.size()])
		t.eq(steps[0] < 0.25 * steps[-1], true, "%d frames held: starts slowly, %s then %s m per frame" % [hold, steps[0], steps[-1]])
		t.eq(range(1, steps.size()).all(func(i): return steps[i] > steps[i - 1]), true, "%d frames held: only speeds up, %s" % [hold, steps])
		t.eq(distances.size() * TICK < 0.5, true, "%d frames held: back in %s s" % [hold, distances.size() * TICK])
	_free_room(room)

func test_recall_works_from_anywhere(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	_box(room, Vector3(0, 1.5, -5), Vector3(20, 3, 0.5))
	for spot in [Vector3(0, 0, -9), Vector3(9, 0, 9), Vector3(0, 0, -2)]:
		room.restart()
		hero.lantern.throw_to(Vector3(0, 0, -2))
		await _wait(t, 1)
		await _fly(t, hero)
		hero.global_position = spot
		await _wait(t, 2)
		t.eq(hero.lantern.recall(), true, "%s: accepted" % spot)
		var frames := (await _return(t, hero)).size()
		t.eq(frames < 60 and hero.lantern.state == Lantern.State.CARRIED, true, "%s: back after %d frames" % [spot, frames])
	_free_room(room)

func test_he_reacts_to_the_catch(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	await _hold(t, 20)
	await _launch(t, hero)
	await _fly(t, hero)
	await _wait(t, SETTLE_FRAMES)
	hero.lantern.recall()
	await _return(t, hero)
	var lean := 0.0
	var dip := 0.0
	for i in SETTLE_FRAMES:
		await t.physics_frame
		lean = maxf(lean, absf(_lean(hero)))
		dip = maxf(dip, _in_hand(hero).distance_to(Lantern.CARRY_OFFSET))
	t.eq(lean > 2.0 and lean < 15.0, true, "leans by %s degrees" % lean)
	t.eq(dip > 0.03 and dip < 0.3, true, "hand gives by %s m" % dip)
	await _wait(t, SETTLE_FRAMES)
	t.eq(_is_normal(hero).count(true), 7, "normal again, %s" % [_is_normal(hero)])
	_free_room(room)

func _reach_stage(t, hero: Player, stage: String) -> void:
	await _hold(t, FULL_HOLD)
	if stage == "windup":
		return
	Input.action_release(&"throw")
	await _wait(t, 3)
	if stage == "release":
		t.eq(hero.lantern.state, Lantern.State.CARRIED, "release: not launched yet")
		return
	await _launch(t, hero)
	await _wait(t, 8)
	if stage == "flight":
		t.eq(hero.lantern.state, Lantern.State.FLYING, "flight: in the air")
		return
	await _fly(t, hero)
	await _wait(t, 4)
	if stage == "landing":
		return
	hero.lantern.recall()
	await _wait(t, 8)
	if stage == "recall":
		t.eq(hero.lantern.state, Lantern.State.RETURNING, "recall: on its way")
		return
	await _return(t, hero)
	await _wait(t, 3)

func test_restart_and_death_clear_every_stage(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	for stage in ["windup", "release", "flight", "landing", "recall", "catch"]:
		for cause in ["restart", "death"]:
			room.restart()
			await _wait(t, 1)
			await _reach_stage(t, hero, stage)
			if cause == "restart":
				room.restart()
			else:
				hero.hearts = 1
				hero.hurt()
				await _wait(t, 1)
			t.eq(_is_normal(hero).count(true), 7, "%s, %s: at once, %s" % [stage, cause, _is_normal(hero)])
			await _wait(t, 10)
			t.eq(_is_normal(hero).count(true), 7, "%s, %s: later, %s" % [stage, cause, _is_normal(hero)])
			Input.action_release(&"throw")
			await _wait(t, 2)
			t.eq(_is_normal(hero).count(true), 7, "%s, %s: nothing thrown, %s" % [stage, cause, _is_normal(hero)])
	_free_room(room)

func test_a_fall_clears_every_stage(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	for stage in ["windup", "release", "catch"]:
		room.restart()
		await _wait(t, 2)
		await _reach_stage(t, hero, stage)
		hero.global_position = Vector3(0, -4.5, 50)
		await _wait(t, 2)
		t.eq(hero.global_position.length() < 0.1, true, "%s: back on safe ground" % stage)
		t.eq(_is_normal(hero).count(true), 7, "%s: at once, %s" % [stage, _is_normal(hero)])
		Input.action_release(&"throw")
		await _wait(t, 12)
		t.eq(_is_normal(hero).count(true), 7, "%s: later, %s" % [stage, _is_normal(hero)])
	room.restart()
	await _reach_stage(t, hero, "flight")
	hero.global_position = Vector3(0, -4.5, 50)
	await _wait(t, 2)
	t.eq([absf(_lean(hero)) < 0.01, hero.landing_marker.visible], [true, false], "flight: normal pose")
	_free_room(room)

func test_a_restart_does_not_draw_the_pose_sliding_back(t) -> void:
	var room := await _load_room(t)
	var hero := _hero(room)
	for teleport in ["restart", "fall"]:
		await _reach_stage(t, hero, "windup")
		if teleport == "restart":
			room.restart()
		else:
			hero.global_position = Vector3(0, -4.5, 50)
			await _wait(t, 1)
			while hero.global_position.y < -1.0:
				await t.physics_frame
		await t.process_frame
		for drawn: Node3D in [hero.find_child("Body", true, false), _drawn_lantern(hero)]:
			var shown := drawn.get_global_transform_interpolated()
			t.eq(shown.is_equal_approx(drawn.global_transform), true, "%s: %s is drawn at %s, is at %s" % [teleport, drawn.name, shown, drawn.global_transform])
		Input.action_release(&"throw")
		await _wait(t, 5)
	_free_room(room)
