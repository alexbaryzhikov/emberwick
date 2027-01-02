extends RefCounted

const FAR_AWAY := Vector3(0, 0, 50)
const SWEEP_FRAMES := 18
const FALL_FRAMES := 90
const WALKS_TO_FORWARD := { &"move_up": PI, &"move_down": 0.0 }
const PAST := LightField.Mode.PAST_ONLY
const PRESENT := LightField.Mode.PRESENT_ONLY

func _world(t) -> Node3D:
	var world := Node3D.new()
	t.root.add_child(world)
	return world

func _wait(t, frames: int) -> void:
	for i in frames:
		await t.physics_frame

func _fill_box(body: StaticBody3D, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	var box := BoxMesh.new()
	box.size = size
	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	mesh.mesh = box
	body.add_child(mesh)

func _ground(parent: Node3D, from_z: float, to_z: float) -> void:
	var body := StaticBody3D.new()
	_fill_box(body, Vector3(20, 1, to_z - from_z))
	body.position = Vector3(0, -0.5, (from_z + to_z) / 2.0)
	parent.add_child(body)

func _remembered(parent: Node3D, mode: LightField.Mode, center: Vector3, size: Vector3, light: LightField) -> Remembered:
	var object := Remembered.new()
	object.mode = mode
	object.light = light
	_fill_box(object, size)
	object.position = center
	parent.add_child(object)
	return object

func _hero(parent: Node3D, point: Vector3) -> Player:
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.2
	var collision := CollisionShape3D.new()
	collision.shape = capsule
	collision.position.y = 0.6
	var hero := Player.new()
	hero.collision_layer = 2
	hero.add_child(collision)
	hero.position = point
	parent.add_child(hero)
	return hero

func _lantern(parent: Node3D, hero: Player, light: LightField) -> Lantern:
	var lantern := Lantern.new()
	lantern.light = light
	lantern.holder = hero
	hero.lantern = lantern
	parent.add_child(lantern)
	return lantern

func _shine(light: LightField, point: Vector3) -> void:
	light.position = point
	light.radius = Lantern.LIGHT_RADIUS

func _blocks(object: Remembered) -> bool:
	var above := object.global_position + Vector3.UP * 5
	var query := PhysicsRayQueryParameters3D.create(above, object.global_position, Lantern.WORLD_LAYER)
	return object.get_world_3d().direct_space_state.intersect_ray(query).get("collider") == object

func _drawn_reach(object: Remembered) -> float:
	return object.get_node("Mesh").get_instance_shader_parameter(&"reach")

func _farthest_corner(object: Remembered, size: Vector3, from: Vector3) -> float:
	var farthest := 0.0
	for x in [-0.5, 0.5]:
		for y in [-0.5, 0.5]:
			for z in [-0.5, 0.5]:
				farthest = maxf(farthest, from.distance_to(object.to_global(size * Vector3(x, y, z))))
	return farthest

func _drawn_offset(node: Node3D) -> float:
	return node.get_global_transform_interpolated().origin.distance_to(node.global_position)

func test_past_object_solid_only_in_light(t) -> void:
	var world := _world(t)
	var light := LightField.new()
	var past := _remembered(world, PAST, Vector3.ZERO, Vector3.ONE, light)
	var present := _remembered(world, PRESENT, Vector3(2, 0, 0), Vector3.ONE, light)
	await _wait(t, 2)
	t.eq([past.solid, _blocks(past)], [false, false], "past, dark")
	t.eq([present.solid, _blocks(present)], [true, true], "present, dark")
	_shine(light, Vector3(1, 0, 0))
	await _wait(t, 2)
	t.eq([past.solid, _blocks(past)], [true, true], "past, lit")
	t.eq([present.solid, _blocks(present)], [false, false], "present, lit")
	light.radius = 0.0
	await _wait(t, 2)
	t.eq([past.solid, _blocks(past)], [false, false], "past, dark again")
	t.eq([present.solid, _blocks(present)], [true, true], "present, dark again")
	world.free()

func test_waits_for_hero_to_leave(t) -> void:
	var world := _world(t)
	_ground(world, -10, 10)
	var light := LightField.new()
	var gate := _remembered(world, PAST, Vector3(0, 1, 0), Vector3(2, 2, 2), light)
	var hero := _hero(world, Vector3.ZERO)
	await _wait(t, 5)
	_shine(light, Vector3.ZERO)
	await _wait(t, SWEEP_FRAMES)
	t.eq([gate.solid, _blocks(gate)], [false, false], "waits for the hero")
	t.eq([gate.reach, _drawn_reach(gate)], [0.0, 0.0], "undrawn while it waits")
	hero.global_position = Vector3(0, 0, 3)
	await _wait(t, SWEEP_FRAMES)
	t.eq([gate.solid, _blocks(gate)], [true, true], "solid once the hero is out")
	t.eq(_drawn_reach(gate) > 0.0, true, "drawn once the hero is out")
	world.free()

func test_present_object_waits_for_hero_to_leave(t) -> void:
	var world := _world(t)
	_ground(world, -10, 10)
	var light := LightField.new()
	var size := Vector3(2, 2, 2)
	var rubble := _remembered(world, PRESENT, Vector3(0, 1, 0), size, light)
	_shine(light, Vector3.ZERO)
	await _wait(t, 2)
	var hero := _hero(world, Vector3.ZERO)
	await _wait(t, SWEEP_FRAMES)
	light.radius = 0.0
	await _wait(t, SWEEP_FRAMES)
	t.eq([rubble.solid, _blocks(rubble)], [false, false], "waits for the hero")
	t.eq(_drawn_reach(rubble) >= _farthest_corner(rubble, size, light.position), true, "undrawn while it waits")
	_shine(light, Vector3(0, 0, 9))
	await _wait(t, 2)
	t.eq(_drawn_reach(rubble) >= _farthest_corner(rubble, size, light.position), true, "still undrawn when the light lands elsewhere")
	hero.global_position = Vector3(0, 0, 3)
	await _wait(t, SWEEP_FRAMES)
	t.eq([rubble.solid, _blocks(rubble)], [true, true], "solid once the hero is out")
	t.eq(_drawn_reach(rubble), 0.0, "fully drawn once the hero is out")
	world.free()

func test_waiting_object_never_flashes_when_the_light_moves(t) -> void:
	var world := _world(t)
	_ground(world, -10, 10)
	var light := LightField.new()
	var size := Vector3(2, 2, 2)
	var rubble := _remembered(world, PRESENT, Vector3(0, 1, 0), size, light)
	_shine(light, Vector3.ZERO)
	await _wait(t, 2)
	var hero := _hero(world, Vector3.ZERO)
	var lantern := _lantern(world, hero, light)
	await _wait(t, SWEEP_FRAMES)
	light.radius = 0.0
	await _wait(t, 2)
	lantern.throw_to(Vector3(0, 0, 8))
	var undrawn := true
	for i in 60:
		await t.process_frame
		undrawn = undrawn and _drawn_reach(rubble) >= _farthest_corner(rubble, size, light.position)
	t.eq(lantern.state, Lantern.State.LANDED, "landed")
	t.eq(undrawn, true, "undrawn in every frame")
	world.free()

func test_forms_under_a_hero_at_the_edge(t) -> void:
	for overhang in [-0.1, 0.0, 0.1, 0.2, 0.24]:
		var world := _world(t)
		_ground(world, -10, 0)
		var light := LightField.new()
		var bridge := _remembered(world, PAST, Vector3(0, -0.1, 0.75), Vector3(2, 0.2, 1.5), light)
		var hero := _hero(world, Vector3(0, 0, overhang))
		await _wait(t, 20)
		t.eq(hero.is_on_floor(), true, "%s m over: stands on the bank" % overhang)
		_shine(light, Vector3(0, 0, 2))
		await _wait(t, SWEEP_FRAMES)
		t.eq(bridge.solid, true, "%s m over: bridge forms" % overhang)
		t.eq(absf(hero.global_position.y) < 0.02, true, "%s m over: hero stands on top, at y = %s" % [overhang, hero.global_position.y])
		world.free()

func test_fall_returns_to_safe_spot(t) -> void:
	var world := _world(t)
	_ground(world, -10, 2)
	var light := LightField.new()
	_remembered(world, PAST, Vector3(0, -0.5, 3.5), Vector3(2, 1, 3), light)
	_shine(light, Vector3(0, 0, 3.5))
	var hero := _hero(world, Vector3(0, 0, -1))
	await _wait(t, 5)
	hero.global_position = Vector3(0, 0, 1)
	await _wait(t, 5)
	var safe := hero.last_safe
	t.eq(safe.distance_to(Vector3(0, 0, 1)) < 0.01, true, "plain ground is safe")
	hero.global_position = Vector3(0, 0, 3.5)
	await _wait(t, 10)
	t.eq(hero.is_on_floor(), true, "stands on the remembered box")
	t.eq(hero.last_safe, safe, "remembered ground is not safe")
	light.radius = 0.0
	var frames := 0
	var lowest := 0.0
	while hero.global_position.z > 2.0 and frames < FALL_FRAMES:
		lowest = minf(lowest, hero.global_position.y)
		await t.process_frame
		frames += 1
	t.eq(lowest < -3.5, true, "falls about 4 m first, fell to %s" % lowest)
	var slide := _drawn_offset(hero)
	t.eq(slide < 0.05, true, "does not slide back, drawn %s m away" % slide)
	await _wait(t, 5)
	t.eq(hero.global_position.distance_to(safe) < 0.01, true, "back at the safe spot")
	t.eq(hero.velocity.length() < 0.01, true, "stopped")
	t.eq(hero.hearts, 3, "no heart lost")
	world.free()

func test_walking_off_a_ledge_returns_to_stable_ground(t) -> void:
	for walk in WALKS_TO_FORWARD:
		var world := _world(t)
		_ground(world, -10, 0)
		var hero := _hero(world, Vector3(0, 0, -1.03))
		hero.rotation.y = WALKS_TO_FORWARD[walk]
		await _wait(t, 5)
		Input.action_press(walk)
		while hero.global_position.y > -1.0:
			await t.physics_frame
		Input.action_release(walk)
		await _wait(t, 2 * FALL_FRAMES)
		t.eq(hero.is_on_floor(), true, "%s: stays on the ledge" % walk)
		t.eq(hero.global_position.distance_to(hero.last_safe) < 0.01, true, "%s: at the safe spot" % walk)
		world.free()

func _check_slipping(t, walk: StringName) -> void:
	for degrees in [0, 15, 30, 45, 60]:
		var world := _world(t)
		_ground(world, -10, 0)
		var hero := _hero(world, Vector3(0, 0, -1.2))
		hero.rotation.y = WALKS_TO_FORWARD[walk] + deg_to_rad(degrees)
		await _wait(t, 5)
		Input.action_press(walk)
		await _wait(t, FALL_FRAMES)
		Input.action_release(walk)
		await _wait(t, FALL_FRAMES)
		t.eq(hero.is_on_floor(), true, "%s at %s degrees: stands again, at %s" % [walk, degrees, hero.global_position])
		t.eq(hero.last_safe.z <= 0.0, true, "%s at %s degrees: safe spot is over the ground, at %s" % [walk, degrees, hero.last_safe])
		world.free()

func test_slipping_off_a_rim_does_not_repeat(t) -> void:
	await _check_slipping(t, &"move_up")

func test_backing_off_a_rim_does_not_repeat(t) -> void:
	await _check_slipping(t, &"move_down")

func test_falling_keeps_the_lantern_state(t) -> void:
	var world := _world(t)
	_ground(world, -10, 10)
	var light := LightField.new()
	var hero := _hero(world, Vector3.ZERO)
	var lantern := _lantern(world, hero, light)
	var just_above_return := FAR_AWAY + Vector3.DOWN * 3.9
	await _wait(t, 5)
	hero.global_position = just_above_return
	await _wait(t, 2)
	while hero.global_position.z > 10:
		await t.process_frame
	t.eq(_drawn_offset(lantern) < 0.05, true, "carried lantern does not slide back")
	t.eq(lantern.state, Lantern.State.CARRIED, "still carried")
	t.eq(lantern.global_position.distance_to(hero.global_position) < 1.0, true, "still in hand")
	t.eq(lantern.throw_to(Vector3(0, 0, 5)), true, "can still throw")
	hero.global_position = just_above_return
	await _wait(t, 15)
	t.eq(hero.global_position.z < 10, true, "returned during the flight")
	t.eq(lantern.state, Lantern.State.FLYING, "still flying")
	await _wait(t, 30)
	t.eq(lantern.state, Lantern.State.LANDED, "landed anyway")
	t.eq(light.position.distance_to(Vector3(0, 0, 5)) < 0.01, true, "where it was thrown")
	hero.global_position = just_above_return
	await _wait(t, 15)
	t.eq(hero.global_position.z < 10, true, "returned while it was out")
	t.eq([lantern.state, light.radius], [Lantern.State.LANDED, 4.0], "still landed and lit")
	t.eq(lantern.recall(), true, "can still recall")
	hero.global_position = just_above_return
	await _wait(t, 30)
	t.eq(lantern.state, Lantern.State.CARRIED, "back in hand")
	t.eq(lantern.global_position.distance_to(hero.global_position) < 1.0, true, "beside the hero")
	world.free()

func test_falling_cancels_aiming(t) -> void:
	var world := _world(t)
	_ground(world, -10, 10)
	var hero := _hero(world, Vector3.ZERO)
	var lantern := _lantern(world, hero, LightField.new())
	await _wait(t, 5)
	Input.action_press("throw")
	await _wait(t, 5)
	hero.global_position = FAR_AWAY + Vector3.DOWN * 3.9
	await _wait(t, 15)
	Input.action_release("throw")
	await _wait(t, 5)
	t.eq(hero.global_position.z < 10, true, "returned")
	t.eq(lantern.state, Lantern.State.CARRIED, "nothing thrown")
	world.free()

func test_whole_object_forms(t) -> void:
	var world := _world(t)
	var light := LightField.new()
	var size := Vector3(2, 2, 0.3)
	var gate := _remembered(world, PAST, Vector3(3.5, 1, 0), size, light)
	gate.rotation.y = 0.4
	await _wait(t, 2)
	t.eq(gate.reach, 0.0, "nothing formed in the dark")
	_shine(light, Vector3.ZERO)
	var corner := _farthest_corner(gate, size, light.position)
	t.eq(corner > 4.0, true, "far corner is outside the light")
	await _wait(t, 5)
	t.eq(gate.reach > 0.0 and gate.reach < corner, true, "sweeps out")
	await _wait(t, SWEEP_FRAMES - 5)
	t.eq(gate.reach >= corner, true, "covers the far corner")
	t.eq(_drawn_reach(gate), gate.reach, "drawn as far as it reaches")
	light.radius = 0.0
	await _wait(t, SWEEP_FRAMES)
	t.eq([gate.reach, _drawn_reach(gate)], [0.0, 0.0], "gone again")
	world.free()

func test_lantern_lands_below_what_it_dissolves(t) -> void:
	var world := _world(t)
	_ground(world, -10, 10)
	var light := LightField.new()
	var hero := _hero(world, Vector3.ZERO)
	var lantern := _lantern(world, hero, light)
	var low := _remembered(world, PRESENT, Vector3(0, 0.25, 5), Vector3(2, 0.5, 2), light)
	var lower := _remembered(world, PRESENT, Vector3(0, 0.1, 5), Vector3(3, 0.2, 3), light)
	var wide := _remembered(world, PRESENT, Vector3(8, 0.25, 0), Vector3(12, 0.5, 2), light)
	await _wait(t, 3)
	lantern.throw_to(Vector3(0, 0, 5))
	await _wait(t, 40)
	t.eq(lantern.state, Lantern.State.LANDED, "landed")
	t.eq([low.solid, lower.solid], [false, false], "both dissolved")
	t.eq(lantern.global_position.distance_to(Vector3(0, 0, 5)) < 0.01, true, "rests on the ground, at %s" % lantern.global_position)
	t.eq(light.position.distance_to(Vector3(0, 0, 5)) < 0.01, true, "light is on the ground")
	lantern.recall()
	await _wait(t, 30)
	lantern.throw_to(Vector3(3, 0, 0))
	await _wait(t, 40)
	t.eq(wide.solid, true, "anchor outside the light stays")
	t.eq(absf(lantern.global_position.y - 0.5) < 0.01, true, "rests on top of it")
	world.free()

func test_marker_stays_on_what_the_lantern_will_dissolve(t) -> void:
	var world := _world(t)
	_ground(world, -10, 10)
	var light := LightField.new()
	var hero := _hero(world, Vector3.ZERO)
	var lantern := _lantern(world, hero, light)
	_remembered(world, PRESENT, Vector3(0, 0.25, 5), Vector3(2, 0.5, 2), light)
	await _wait(t, 3)
	var landing := lantern.find_landing(Vector3(0, 0, 5))
	t.eq(absf(landing.surface.y - 0.5) < 0.01, true, "marker is on top, where it can be seen")
	t.eq(absf(landing.point.y) < 0.01, true, "lantern goes to the ground")
	world.free()

func test_drawn_light_follows_the_lantern(t) -> void:
	var world := _world(t)
	_ground(world, -10, 10)
	var light := LightField.new()
	var hero := _hero(world, Vector3.ZERO)
	var lantern := _lantern(world, hero, light)
	await _wait(t, 3)
	t.eq(lantern.shown_radius, 0.0, "dark while carried")
	lantern.throw_to(Vector3(0, 0, 5))
	while lantern.state == Lantern.State.FLYING:
		await t.physics_frame
	await _wait(t, 5)
	t.eq(lantern.shown_radius > 0.0 and lantern.shown_radius < 4.0, true, "grows, at %s" % lantern.shown_radius)
	await _wait(t, SWEEP_FRAMES)
	t.eq(lantern.shown_radius, 4.0, "fully lit")
	lantern.recall()
	await _wait(t, 5)
	t.eq(lantern.shown_radius > 0.0 and lantern.shown_radius < 4.0, true, "shrinks, at %s" % lantern.shown_radius)
	await _wait(t, SWEEP_FRAMES)
	t.eq(lantern.shown_radius, 0.0, "dark again")
	world.free()

func test_restart_leaves_nothing_lit(t) -> void:
	var room := Room.new()
	_ground(room, -10, 10)
	var past := _remembered(room, PAST, Vector3(2, 0.5, 5), Vector3.ONE, null)
	var present := _remembered(room, PRESENT, Vector3(-2, 0.5, 5), Vector3.ONE, null)
	var hero := _hero(room, Vector3.ZERO)
	var lantern := _lantern(room, hero, null)
	t.root.add_child(room)
	await _wait(t, 3)
	lantern.throw_to(Vector3(0, 0, 5))
	await _wait(t, 60)
	t.eq([past.solid, present.solid, lantern.shown_radius], [true, false, 4.0], "lit before the restart")
	room.restart()
	t.eq([past.solid, _blocks(past), _drawn_reach(past)], [false, false, 0.0], "past object gone at once")
	t.eq([present.solid, _blocks(present), _drawn_reach(present)], [true, true, 0.0], "present object back at once")
	t.eq(lantern.shown_radius, 0.0, "no light drawn")
	await _wait(t, 5)
	t.eq([past.solid, past.reach], [false, 0.0], "past object stays gone")
	t.eq([present.solid, present.reach], [true, 0.0], "present object stays")
	room.free()
