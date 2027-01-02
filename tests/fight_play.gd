extends "res://tests/room_play.gd"

const MOVING := [GreyWalker.State.LUNGE, GreyWalker.State.REBOUND, GreyWalker.State.HOP]
const WALKER_RADIUS := 0.4
const TOLERANCE := 0.06
const FIGHT_LIMIT := 7200
const SIGHT := 3.0
const THROW_SPACE := 2.5
const WAKE_FRAMES := 186
const STAND_LIMIT := 3600
const START_SPREAD := 1.5

var misplaced: Array = []
var hidden: Array = []
var hurt := 0
var lifts := 0

func _init(runner, path: String) -> void:
	super(runner, path)
	t.physics_frame.connect(_watch)

func close() -> void:
	t.physics_frame.disconnect(_watch)
	super()

func walkers() -> Array:
	return room.find_children("*", "GreyWalker", true, false)

func remembered() -> Array:
	return room.find_children("*", "StaticBody3D", true, false).filter(func(body): return body is Remembered)

func dormant() -> Array:
	return walkers().map(func(walker): return walker.dormant)

func is_over() -> bool:
	return walkers().all(func(walker): return walker.state == GreyWalker.State.AWAKE)

func is_listed() -> bool:
	return room.scene_file_path in RoomList.FIGHTS.values()

func is_exit_blocked() -> bool:
	var goal := room.exit.global_position + Vector3.UP * 0.5
	var ray := PhysicsRayQueryParameters3D.create(goal + Vector3(0, 0, -2.5), goal, Lantern.WORLD_LAYER)
	return not room.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func put(walker: GreyWalker, spot: Vector3) -> void:
	walker.global_position = spot
	walker._enter(GreyWalker.State.CHASE)
	walker.reset_physics_interpolation()

func shut_out(except: Array = []) -> void:
	for walker in walkers():
		if walker not in except:
			walker.state = GreyWalker.State.AWAKE

func wake_everyone() -> void:
	for walker in walkers():
		while walker.dormant:
			await t.physics_frame
		hero.global_position = walker.global_position + Vector3(0, 0, 0.5)
		while walker.state != GreyWalker.State.AWAKE:
			hero.hearts = Player.MAX_HEARTS
			if walker.state not in MOVING and not room.light.contains(walker.global_position):
				room.light.position = walker.global_position
				room.light.radius = Lantern.LIGHT_RADIUS
			await t.physics_frame
		room.light.radius = 0.0
		await wait(2)

func fight_to_the_end() -> void:
	var frames := [0]
	var count := func(): frames[0] += 1
	t.physics_frame.connect(count)
	await wait(2)
	while not is_over() and frames[0] < FIGHT_LIMIT:
		hero.hearts = Player.MAX_HEARTS
		var target := _best_target()
		if target and hero.lantern.state == Lantern.State.CARRIED:
			await aim_and_throw(_reachable(target.global_position))
		elif hero.lantern.state == Lantern.State.LANDED and not _holds_anyone() and not _is_anyone_moving():
			await recall()
		elif hero.lantern.state == Lantern.State.CARRIED:
			await _step_closer()
		else:
			await wait(1)
	t.physics_frame.disconnect(count)
	hero.hearts = Player.MAX_HEARTS
	t.eq(is_over(), true, "everyone is awake after %d s" % (frames[0] / 60))
	if hero.lantern.state == Lantern.State.LANDED:
		await recall()

func go_to(goal: Vector3) -> void:
	var grid: WalkGrid = room.grids.values()[0]
	var frames := 0
	while (goal - hero.global_position).slide(Vector3.UP).length() > 0.5 and frames < WALK_LIMIT * 3:
		grid.refresh(room.light)
		head_for(grid.next_turn(hero.global_position, goal))
		await t.physics_frame
		frames += 1
	await stop()
	t.eq(frames < WALK_LIMIT * 3, true, "finds a way to %s, stopped at %s" % [goal, hero.global_position])

func leave(before_the_gate: Vector3) -> void:
	await go_to(before_the_gate)
	await walk_to(room.exit.global_position)
	check_finished()
	check_fight()

func check_fight() -> void:
	t.eq(misplaced.slice(0, 3), [], "%d frames with a Walker where it can't stay" % misplaced.size())
	t.eq(hidden.slice(0, 3), [], "%d frames with an attack off screen" % hidden.size())

func check_rules(first_wave: Array) -> void:
	await wait(2)
	t.eq(is_listed(), true, "in the list")
	t.eq([hero.hearts, hero.heart_shapes.size()], [3, 3], "three hearts, all shown")
	t.eq(dormant(), first_wave.map(func(is_active): return not is_active), "first wave")
	t.eq([is_exit_blocked(), room.gate.visible, room.exit.visible], [true, true, false], "exit is closed")
	t.eq(walkers().all(func(walker): return walker.wake_time == 3.0 and walker.warning_time >= 0.79), true, "wakes after 3 s, warns for 0.79 s")
	for body in room.find_children("*", "StaticBody3D", true, false):
		if String(body.name).begins_with("Curb"):
			t.eq(body.get_node("Collision").shape.size.y <= 0.5, true, "%s hides no floor" % body.name)

func check_restart() -> void:
	await wait(2)
	var starts := walkers().map(func(walker): return walker.global_position)
	var start := hero.global_position
	var first_wave := dormant()
	var solid_at_first := remembered().map(func(body): return body.solid)
	for way in ["last heart", "button"]:
		await wake_everyone()
		t.eq([is_exit_blocked(), room.gate.visible, room.exit.visible], [false, false, true], "%s: exit was open" % way)
		var throw := hero.global_position + Vector3(0, 0, 2)
		await wait(30)
		hero.lantern.throw_to(throw)
		await wait(50)
		if way == "button":
			Input.action_press(&"restart_room")
			await wait(2)
			Input.action_release(&"restart_room")
		else:
			while hero.is_in_grace():
				await t.physics_frame
			hero.hearts = 1
			hero.hurt()
			await wait(2)
		t.eq(hero.hearts, 3, "%s: hearts" % way)
		t.eq(hero.global_position.distance_to(start) < 0.05, true, "%s: hero" % way)
		t.eq([hero.lantern.state, room.light.radius], [Lantern.State.CARRIED, 0.0], "%s: lantern" % way)
		t.eq(walkers().map(func(walker): return walker.state), starts.map(func(_start): return GreyWalker.State.CHASE), "%s: nobody is awake" % way)
		t.eq(dormant(), first_wave, "%s: first wave" % way)
		for i in starts.size():
			t.eq(walkers()[i].global_position.distance_to(starts[i]) < 0.25, true, "%s: Walker %d" % [way, i + 1])
		t.eq(remembered().map(func(body): return body.solid), solid_at_first, "%s: bridges and rubble" % way)
		t.eq([is_exit_blocked(), room.gate.visible, room.exit.visible], [true, true, false], "%s: exit is closed" % way)

func check_standing_still_loses(throws_first: bool) -> void:
	var defeats := [0]
	hero.defeated.connect(func(): defeats[0] += 1)
	await wait(2)
	if throws_first:
		hero.lantern.throw_to(hero.global_position - hero.global_basis.z * 2.0)
	var frames := 0
	while defeats[0] == 0 and frames < 1500:
		await t.physics_frame
		frames += 1
	t.eq(defeats[0], 1, "defeated after %.1f s, lantern %s" % [frames / 60.0, "out" if throws_first else "in hand"])

func wins_by_raising(seed_number: int, near: float) -> bool:
	var random := RandomNumberGenerator.new()
	random.seed = seed_number
	room.restart()
	hero.global_position += Vector3(random.randf_range(-START_SPREAD, START_SPREAD), 0, random.randf_range(-START_SPREAD, START_SPREAD))
	await wait(2)
	lifts = 0
	var defeats := [0]
	var count := func(): defeats[0] += 1
	hero.defeated.connect(count)
	var frames := 0
	var was_up := false
	while defeats[0] == 0 and not is_over() and frames < STAND_LIMIT:
		var is_up := hero.lantern.state == Lantern.State.RAISED
		lifts += 1 if is_up and not was_up else 0
		was_up = is_up
		_hold(&"raise_lantern", _nearest_distance() < near)
		await t.physics_frame
		frames += 1
	_hold(&"raise_lantern", false)
	hero.defeated.disconnect(count)
	await wait(2)
	return defeats[0] == 0 and is_over()

func check_raising_loses(fights: int) -> void:
	var wins := 0
	for i in fights:
		wins += 1 if await wins_by_raising(i, [5.0, 6.0, INF][i % 3]) else 0
		t.eq(lifts > 0, true, "lifts it in fight %d" % i)
	t.eq(wins <= fights / 10, true, "won %d of %d by standing still with the lantern up" % [wins, fights])

func _hold(action: StringName, held: bool) -> void:
	if held:
		Input.action_press(action)
	else:
		Input.action_release(action)

func _nearest_distance() -> float:
	var nearest := 1000.0
	for walker in walkers():
		if not walker.dormant and walker.state != GreyWalker.State.AWAKE:
			nearest = minf(nearest, walker.global_position.distance_to(hero.global_position))
	return nearest

func _watch() -> void:
	if not is_instance_valid(room) or room.elapsed < 0.05:
		return
	for walker in walkers():
		if walker.state not in MOVING and not _stands_well(walker):
			misplaced.append([walker.name, GreyWalker.State.keys()[walker.state], walker.global_position])
		if walker.state == GreyWalker.State.WINDUP and not t.root.get_visible_rect().has_point(hero.camera.unproject_position(walker.global_position + Vector3.UP * 0.8)):
			hidden.append([walker.name, walker.global_position, hero.global_position])

func _stands_well(walker: GreyWalker) -> bool:
	var has_ground := false
	for body in room.find_children("*", "StaticBody3D", true, false):
		var child: CollisionShape3D = body.get_node("Collision")
		var size: Vector3 = child.shape.size
		var top := child.global_position.y + size.y / 2.0
		var offset := walker.global_position - child.global_position
		var outside := Vector2(maxf(absf(offset.x) - size.x / 2.0, 0.0), maxf(absf(offset.z) - size.z / 2.0, 0.0)).length()
		if body is Remembered:
			if top > 0.3 and outside < WALKER_RADIUS - TOLERANCE:
				return false
		elif absf(top) < 0.01 and outside <= 0.01:
			has_ground = true
	return has_ground

func _best_target() -> GreyWalker:
	var best: GreyWalker = null
	for walker in walkers():
		if walker.dormant or walker.state in [GreyWalker.State.AWAKE, GreyWalker.State.LUNGE, GreyWalker.State.HOP]:
			continue
		var distance: float = walker.global_position.distance_to(hero.global_position)
		if best and distance >= best.global_position.distance_to(hero.global_position):
			continue
		var landing := hero.lantern.find_landing(_reachable(walker.global_position))
		if landing.has_ground and landing.point.distance_to(walker.global_position) < SIGHT:
			best = walker
	return best

func _is_anyone_moving() -> bool:
	return walkers().any(func(walker): return walker.state in MOVING)

func _reachable(point: Vector3) -> Vector3:
	var offset := (point - hero.global_position) * Vector3(1, 0, 1)
	return hero.global_position + offset.normalized() * clampf(offset.length(), THROW_SPACE, Lantern.MAX_THROW)

func _step_closer() -> void:
	var nearest: GreyWalker = null
	for walker in walkers():
		if not walker.dormant and walker.state != GreyWalker.State.AWAKE and (not nearest or walker.global_position.distance_to(hero.global_position) < nearest.global_position.distance_to(hero.global_position)):
			nearest = walker
	if nearest and nearest.global_position.distance_to(hero.global_position) > THROW_SPACE:
		var grid: WalkGrid = room.grids.values()[0]
		grid.refresh(room.light)
		var turn := grid.next_turn(hero.global_position, grid.nearest_point(nearest.global_position, grid.area_at(hero.global_position)))
		if turn.distance_to(hero.global_position) > 0.5:
			head_for(turn)
	await wait(1)
	Input.action_release(&"move_up")

func _holds_anyone() -> bool:
	return walkers().any(func(walker): return walker.state == GreyWalker.State.CALMED)
