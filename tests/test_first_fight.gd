extends RefCounted

const FightPlay := preload("res://tests/fight_play.gd")
const FRAME_LIMIT := 12000
const START := Vector3(0, 0, -6)
const FAR_CORNER := Vector3(-9.3, 0, -9.3)
const WAKE_FRAMES := 186
const GRAZES := [
	[Vector3(1.000363, 0, -0.10931), Vector3(0.913549, 0, 2.771371)],
	[Vector3(1.145535, 0, -0.585488), Vector3(0.803248, 0, 2.25821)],
	[Vector3(1.080135, 0, -0.051908), Vector3(0.665026, 0, 2.69335)],
]

func _load_room(t) -> Room:
	var room: Room = load("res://rooms/first_fight.tscn").instantiate()
	t.root.add_child(room)
	return room

func _hero(room: Room) -> Player:
	return room.get_node("Hero")

func _walkers(room: Room) -> Array:
	return ["Walker1", "Walker2", "Walker3"].map(func(name): return room.get_node(name))

func _states(room: Room) -> Array:
	return _walkers(room).map(func(walker): return GreyWalker.State.keys()[walker.state])

func _dormant(room: Room) -> Array:
	return _walkers(room).map(func(walker): return walker.dormant)

func _wait(t, frames: int) -> void:
	for i in frames:
		await t.physics_frame

func _shine(room: Room, point: Vector3) -> void:
	room.light.position = point
	room.light.radius = Lantern.LIGHT_RADIUS

func _wake(t, room: Room, walker: GreyWalker) -> void:
	_shine(room, walker.global_position)
	await _wait(t, WAKE_FRAMES)
	room.light.radius = 0.0
	await _wait(t, 2)

func _wake_all(t, room: Room) -> void:
	for walker in _walkers(room):
		await _wake(t, room, walker)
		_hero(room).hearts = Player.MAX_HEARTS

func _blocks_exit(room: Room) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(Vector3(0, 0.5, 9), room.exit.global_position + Vector3.UP * 0.5, 1)
	return not room.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func test_light_covers_little_of_the_floor(t) -> void:
	var room := _load_room(t)
	var floor_size: Vector3 = room.get_node("Floor/Mesh").mesh.size
	var share := PI * Lantern.LIGHT_RADIUS ** 2 / (floor_size.x * floor_size.z)
	t.eq(share < 0.15, true, "lights %d%% of the floor" % int(share * 100.0))
	var statues := _walkers(room).slice(1)
	var apart: float = statues[0].global_position.distance_to(statues[1].global_position)
	t.eq(apart > 2.0 * Lantern.LIGHT_RADIUS, true, "statues stand %s m apart" % apart)
	room.free()

func test_statues_wait_for_the_first_walker(t) -> void:
	var room := _load_room(t)
	var hero := _hero(room)
	var walkers := _walkers(room)
	t.eq(_dormant(room), [false, true, true], "one Walker and two statues")
	_shine(room, walkers[0].global_position)
	hero.global_position = walkers[1].global_position
	await _wait(t, 100)
	t.eq(_states(room), ["CALMED", "CHASE", "CHASE"], "only the first is calmed")
	_shine(room, walkers[1].global_position)
	await _wait(t, 1)
	hero.global_position = walkers[1].global_position
	t.eq(walkers[1].get_node("Ring").visible, false, "no ring on a lit statue")
	_shine(room, walkers[0].global_position)
	await _wait(t, 120)
	t.eq(_dormant(room), [false, true, true], "statues stay stone")
	t.eq(hero.hearts, 3, "statues never hurt")
	await _wait(t, 70)
	t.eq(_dormant(room), [false, false, false], "both come alive together")
	room.free()

func test_statue_leaves_light_that_was_already_there(t) -> void:
	var room := _load_room(t)
	var hero := _hero(room)
	var walkers := _walkers(room)
	var statue: GreyWalker = walkers[2]
	var spot := statue.global_position + Vector3(1, 0, -2)
	hero.global_position = spot + Vector3(0, 0, -1)
	walkers[0].global_position = spot + Vector3(2, 0, 0)
	_shine(room, spot)
	await _wait(t, WAKE_FRAMES)
	t.eq(_states(room)[0], "AWAKE", "first is awake")
	t.eq([statue.dormant, statue.state], [false, GreyWalker.State.CHASE], "comes alive, not calmed")
	var attacked_from_light := false
	var frames := 0
	while statue.state != GreyWalker.State.LUNGE and frames < 600:
		attacked_from_light = attacked_from_light or (statue.state == GreyWalker.State.WINDUP and room.light.contains(statue.global_position))
		await t.physics_frame
		frames += 1
	t.eq([statue.state, attacked_from_light], [GreyWalker.State.LUNGE, false], "attacks from outside after %d frames" % frames)
	hero.global_position = FAR_CORNER
	while statue.state != GreyWalker.State.RECOVER:
		await t.physics_frame
	_shine(room, statue.global_position)
	await _wait(t, 2)
	t.eq(statue.state, GreyWalker.State.CALMED, "calmed like any other from then on")
	room.free()

func test_exit_opens_when_all_are_awake(t) -> void:
	var room := _load_room(t)
	var hero := _hero(room)
	var walkers := _walkers(room)
	await _wait(t, 2)
	t.eq([_blocks_exit(room), room.gate.visible, room.exit.visible], [true, true, false], "closed at first")
	await _wake(t, room, walkers[0])
	hero.hearts = 3
	await _wake(t, room, walkers[1])
	hero.global_position = room.exit.global_position
	await _wait(t, 5)
	t.eq([_blocks_exit(room), room.gate.visible, room.result.visible], [true, true, false], "closed with two awake")
	hero.hearts = 3
	hero.global_position = FAR_CORNER
	await _wake(t, room, walkers[2])
	t.eq(_states(room), ["AWAKE", "AWAKE", "AWAKE"], "all awake")
	t.eq([_blocks_exit(room), room.gate.visible, room.exit.visible], [false, false, true], "open")
	t.eq(room.result.visible, false, "not done yet")
	hero.global_position = room.exit.global_position
	await _wait(t, 5)
	t.eq(room.result.text, "done\n0:%02d" % int(room.elapsed), "shows its own time")
	t.eq(room.result.visible, true, "done")
	room.free()

func test_last_heart_restarts_the_first_wave(t) -> void:
	var room := _load_room(t)
	var hero := _hero(room)
	var starts := _walkers(room).map(func(walker): return walker.global_position)
	await _wait(t, 2)
	await _wake_all(t, room)
	t.eq(room.gate.visible, false, "exit is open")
	while hero.is_in_grace():
		await t.physics_frame
	hero.hearts = 1
	hero.hurt()
	await _wait(t, 1)
	t.eq(hero.hearts, 3, "hearts")
	t.eq(hero.global_position.distance_to(START) < 0.01, true, "hero is at the start")
	t.eq(_states(room), ["CHASE", "CHASE", "CHASE"], "nobody is awake")
	t.eq(_dormant(room), [false, true, true], "first wave")
	for i in starts.size():
		t.eq(_walkers(room)[i].global_position.distance_to(starts[i]) < 0.1, true, "Walker %d is back" % (i + 1))
	t.eq([_blocks_exit(room), room.gate.visible, room.exit.visible], [true, true, false], "exit is closed")
	t.eq(room.elapsed < 0.1, true, "time starts over")
	room.free()

func test_hearts_are_shown(t) -> void:
	var room := _load_room(t)
	var hero := _hero(room)
	await _wait(t, 2)
	t.eq(hero.heart_shapes.size(), 3, "three shapes")
	hero.hurt()
	t.eq(hero.heart_shapes.map(func(shape): return shape.self_modulate.a == 1.0), [true, true, false], "one is lost")
	room.restart()
	t.eq(hero.heart_shapes.map(func(shape): return shape.self_modulate.a == 1.0), [true, true, true], "back after a restart")
	room.free()

func test_pillars_stop_lunges_and_lantern(t) -> void:
	var room := _load_room(t)
	var hero := _hero(room)
	var walker: GreyWalker = _walkers(room)[0]
	var pillar: Vector3 = room.get_node("Pillar1").global_position
	await _wait(t, 2)
	hero.global_position = pillar + Vector3(0, 0, -1.2)
	t.eq(hero.lantern.find_landing(pillar + Vector3(0, 0, 3)).point.z < pillar.z, true, "lantern stays on the hero's side")
	walker.global_position = pillar + Vector3(0, 0, 2)
	walker.rotation.y = 0.0
	walker.state = GreyWalker.State.LUNGE
	await _wait(t, 30)
	t.eq(hero.hearts, 3, "lunge does not go through")
	t.eq(walker.global_position.z > pillar.z, true, "stays behind the pillar")
	room.free()

func test_walker_finds_a_hero_behind_any_pillar(t) -> void:
	var room := _load_room(t)
	var hero := _hero(room)
	var walker: GreyWalker = _walkers(room)[0]
	for number in [1, 2, 3, 4]:
		room.restart()
		var pillar: Vector3 = room.get_node("Pillar%d" % number).global_position
		hero.global_position = pillar + Vector3(0, 0, -1)
		walker.global_position = pillar + Vector3(0, 0, 1.1)
		var frames := 0
		while hero.hearts == 3 and frames < 280:
			await t.physics_frame
			frames += 1
		t.eq(hero.hearts, 2, "pillar %d: reached after %d frames" % [number, frames])
	room.free()

func test_standing_beside_the_lantern_loses(t) -> void:
	var room := _load_room(t)
	var hero := _hero(room)
	var defeats := [0]
	hero.defeated.connect(func(): defeats[0] += 1)
	await _wait(t, 2)
	hero.lantern.throw_to(START + Vector3(0, 0, 2))
	var frames := 0
	while defeats[0] == 0 and frames < 1100:
		await t.physics_frame
		frames += 1
	t.eq(defeats[0], 1, "defeated after %.1f s, with %s" % [frames / 60.0, _states(room)])
	room.free()

func test_standing_with_the_lantern_up_loses(t) -> void:
	var play := FightPlay.new(t, "res://rooms/first_fight.tscn")
	await play.check_raising_loses(12)
	play.close()

func test_grazing_a_pillar_does_not_stop_a_lunge(t) -> void:
	var room := _load_room(t)
	var hero := _hero(room)
	var walker: GreyWalker = _walkers(room)[0]
	await _wait(t, 2)
	var pillar: Vector3 = room.get_node("Pillar1").global_position
	for spots in GRAZES:
		room.restart()
		hero.global_position = pillar + spots[0]
		walker.global_position = pillar + spots[1]
		while walker.state != GreyWalker.State.LUNGE:
			await t.physics_frame
		while walker.state == GreyWalker.State.LUNGE:
			await t.physics_frame
		t.eq(hero.hearts, 2, "from %s, ended at %s" % [spots[1], walker.global_position])
	room.free()
