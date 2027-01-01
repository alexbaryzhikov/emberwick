extends RefCounted

func _box(parent: Node3D, center: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	var body := StaticBody3D.new()
	body.add_child(collision)
	body.position = center
	parent.add_child(body)

func _floor(parent: Node3D, from_z: float, to_z: float) -> void:
	_box(parent, Vector3(0, -0.5, (from_z + to_z) / 2.0), Vector3(20, 1, to_z - from_z))

func _wall(parent: Node3D, near_z: float) -> void:
	_box(parent, Vector3(0, 1.5, near_z + 0.1), Vector3(20, 3, 0.2))

func _rest(parent: Node3D, point: Vector3) -> void:
	var marker := Marker3D.new()
	marker.position = point
	marker.add_to_group("lantern_rest")
	parent.add_child(marker)

func _world(t) -> Node3D:
	var world := Node3D.new()
	t.root.add_child(world)
	return world

func _lantern(world: Node3D, holder_position := Vector3.ZERO) -> Lantern:
	var holder := Node3D.new()
	holder.position = holder_position
	world.add_child(holder)
	var lantern := Lantern.new()
	lantern.light = LightField.new()
	lantern.holder = holder
	world.add_child(lantern)
	return lantern

func _settle(t, lantern: Lantern) -> void:
	while lantern.state == Lantern.State.FLYING or lantern.state == Lantern.State.RETURNING:
		await t.physics_frame

func _near(a: Vector3, b: Vector3) -> bool:
	return a.distance_to(b) < 0.001

func test_throw_distance(t) -> void:
	t.eq(Lantern.throw_distance(0.0), 2.0, "tap")
	t.eq(Lantern.throw_distance(0.4), 5.0, "half")
	t.eq(Lantern.throw_distance(0.8), 8.0, "full")
	t.eq(Lantern.throw_distance(5.0), 8.0, "held too long")

func test_light_only_when_landed(t) -> void:
	var world := _world(t)
	_floor(world, -10, 10)
	var lantern := _lantern(world)
	await t.physics_frame
	t.eq(lantern.state, Lantern.State.CARRIED, "starts carried")
	t.eq(lantern.light.radius, 0.0, "dark while carried")
	t.eq(lantern.recall(), false, "nothing to recall while carried")
	t.eq(lantern.throw_to(Vector3(0, 0, 5)), true, "throw accepted")
	while lantern.state == Lantern.State.FLYING:
		t.eq(lantern.light.radius, 0.0, "dark while flying")
		await t.physics_frame
	t.eq(lantern.state, Lantern.State.LANDED, "landed")
	t.eq(lantern.light.radius, 4.0, "lit once landed")
	t.eq(_near(lantern.light.position, Vector3(0, 0, 5)), true, "light is on the ground")
	t.eq(lantern.recall(), true, "recall accepted")
	while lantern.state == Lantern.State.RETURNING:
		t.eq(lantern.light.radius, 0.0, "dark while returning")
		await t.physics_frame
	t.eq(lantern.state, Lantern.State.CARRIED, "back in hand")
	t.eq(lantern.light.radius, 0.0, "dark again")
	world.free()

func test_throw_ignored_in_flight(t) -> void:
	var world := _world(t)
	_floor(world, -10, 10)
	var lantern := _lantern(world)
	await t.physics_frame
	lantern.throw_to(Vector3(0, 0, 5))
	await t.physics_frame
	t.eq(lantern.throw_to(Vector3(3, 0, 0)), false, "second throw refused")
	t.eq(lantern.recall(), false, "recall refused in flight")
	await _settle(t, lantern)
	t.eq(_near(lantern.light.position, Vector3(0, 0, 5)), true, "first target kept")
	t.eq(lantern.throw_to(Vector3(3, 0, 0)), false, "no throw while landed")
	lantern.recall()
	t.eq(lantern.throw_to(Vector3(3, 0, 0)), false, "no throw while returning")
	world.free()

func test_wall_stops_lantern(t) -> void:
	var world := _world(t)
	_floor(world, -10, 10)
	_wall(world, 3)
	_rest(world, Vector3(0, 0, 3.4))
	var lantern := _lantern(world)
	await t.physics_frame
	lantern.throw_to(Vector3(0, 0, 6))
	await _settle(t, lantern)
	t.eq(lantern.state, Lantern.State.LANDED, "lands in front of the wall")
	var z := lantern.light.position.z
	t.eq(z > 2.0 and z < 3.0, true, "stays on the hero's side, got z = %s" % z)
	var hugging := _lantern(world, Vector3(0, 0, 2.64))
	hugging.throw_to(Vector3(0, 0, 8.64))
	await _settle(t, hugging)
	t.eq(hugging.light.position.z < 3.0, true, "cannot be pushed through a wall the hero touches")
	world.free()

func test_drop_returns_lantern(t) -> void:
	var world := _world(t)
	_floor(world, -10, 2)
	var lantern := _lantern(world)
	await t.physics_frame
	t.eq(lantern.find_landing(Vector3(0, 0, 5)).has_ground, false, "preview knows it is a drop")
	t.eq(lantern.throw_to(Vector3(0, 0, 5)), true, "throw accepted")
	await _settle(t, lantern)
	t.eq(lantern.state, Lantern.State.CARRIED, "back in hand")
	t.eq(lantern.light.radius, 0.0, "never lit")
	world.free()

func test_snaps_to_rest(t) -> void:
	var world := _world(t)
	_floor(world, -10, 2)
	_box(world, Vector3(0, -0.5, 5), Vector3(1, 1, 1))
	_rest(world, Vector3(0, 0, 5))
	var lantern := _lantern(world)
	await t.physics_frame
	var over_drop := Vector3(0, 0, 5.9)
	t.eq(_near(lantern.find_landing(over_drop).point, Vector3(0, 0, 5)), true, "preview snaps")
	lantern.throw_to(over_drop)
	await _settle(t, lantern)
	t.eq(lantern.state, Lantern.State.LANDED, "lands on the resting spot")
	t.eq(_near(lantern.light.position, Vector3(0, 0, 5)), true, "exactly on it")
	lantern.recall()
	await _settle(t, lantern)
	_floor(world, 6, 12)
	await t.physics_frame
	lantern.throw_to(Vector3(0, 0, 6.1))
	await _settle(t, lantern)
	t.eq(_near(lantern.light.position, Vector3(0, 0, 6.1)), true, "too far to snap")
	world.free()

func test_room_shares_light(t) -> void:
	var room := Room.new()
	var nested := Node3D.new()
	var lantern := Lantern.new()
	nested.add_child(lantern)
	room.add_child(nested)
	t.root.add_child(room)
	await t.physics_frame
	t.eq(room.light != null, true, "room has a light")
	t.eq(lantern.light == room.light, true, "lantern uses it")
	room.free()
