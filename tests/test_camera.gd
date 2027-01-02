extends RefCounted

const SCREEN := Vector2i(1920, 1080)
const MARGIN := 40.0
const FULL_THROW_FRAMES := 52
const RELEASE_FRAMES := 6
const SETTLE_FRAMES := 30

func _load_room(t) -> Room:
	var viewport := SubViewport.new()
	viewport.size = SCREEN
	t.root.add_child(viewport)
	var room: Room = load("res://tests/plain_room.tscn").instantiate()
	viewport.add_child(room)
	return room

func _wait(t, frames: int) -> void:
	for i in frames:
		await t.physics_frame

func _in_view(camera: Camera3D, point: Vector3) -> bool:
	return Rect2(Vector2.ZERO, SCREEN).grow(-MARGIN).has_point(camera.unproject_position(point))

func _count_out_of_view(hero: Player) -> int:
	return [hero.lantern.global_position, hero.landing_marker.global_position, hero.global_position].filter(func(point): return not _in_view(hero.camera, point)).size()

func _check_full_throw(t, room: Room, screen_angle: int) -> void:
	room.restart()
	var hero: Player = room.get_node("Hero")
	var right := hero.camera.global_basis.x
	var direction := right.rotated(Vector3.UP, deg_to_rad(screen_angle))
	hero.rotation.y = atan2(-direction.x, -direction.z)
	Input.action_press("throw")
	await _wait(t, FULL_THROW_FRAMES)
	t.eq(hero.landing_marker.visible, true, "%s degrees: aiming" % screen_angle)
	t.eq(_in_view(hero.camera, hero.landing_marker.global_position), true, "%s degrees: marker in view" % screen_angle)
	Input.action_release("throw")
	var out_of_view := 0
	for i in RELEASE_FRAMES:
		await t.physics_frame
		out_of_view += _count_out_of_view(hero)
	while hero.lantern.state == Lantern.State.FLYING:
		await t.physics_frame
		out_of_view += _count_out_of_view(hero)
	for i in SETTLE_FRAMES:
		await t.physics_frame
		out_of_view += _count_out_of_view(hero)
	t.eq(out_of_view, 0, "%s degrees: lantern, marker and hero in view all the way" % screen_angle)
	t.eq(hero.lantern.state, Lantern.State.LANDED, "%s degrees: landed" % screen_angle)
	t.eq(hero.lantern.global_position.distance_to(hero.global_position) > 7.9, true, "%s degrees: full strength" % screen_angle)
	t.eq(_in_view(hero.camera, hero.lantern.global_position), true, "%s degrees: lantern in view" % screen_angle)
	t.eq(_in_view(hero.camera, hero.global_position), true, "%s degrees: hero in view" % screen_angle)

func test_throw_down_the_screen_stays_in_view(t) -> void:
	var room := _load_room(t)
	await t.physics_frame
	await _check_full_throw(t, room, 270)
	room.get_parent().free()

func test_other_throws_stay_in_view(t) -> void:
	var room := _load_room(t)
	await t.physics_frame
	for screen_angle in [0, 45, 90, 135, 180, 225, 315]:
		await _check_full_throw(t, room, screen_angle)
	room.get_parent().free()

func _drawn_offsets(t, nodes: Array[Node3D]) -> Array:
	await t.process_frame
	return nodes.map(func(node: Node3D): return node.get_global_transform_interpolated().origin.distance_to(node.global_position))

func test_teleports_do_not_slide(t) -> void:
	var room := _load_room(t)
	var hero: Player = room.get_node("Hero")
	var moving: Array[Node3D] = [hero, hero.lantern, hero.camera]
	var marker: Array[Node3D] = [hero.landing_marker]
	t.eq(room.get_tree().physics_interpolation, true, "interpolation is on")
	await _wait(t, 3)
	var marker_offset: float = (await _drawn_offsets(t, marker))[0]
	Input.action_press("throw")
	while not hero.landing_marker.visible:
		marker_offset = (await _drawn_offsets(t, marker))[0]
	t.eq(marker_offset < 0.001, true, "marker appears in place, drawn %s m away" % marker_offset)
	Input.action_release("throw")
	Input.action_press("move_up")
	await _wait(t, 40)
	t.eq((await _drawn_offsets(t, moving))[0] > 0.01, true, "walking is smoothed")
	Input.action_release("move_up")
	await t.physics_frame
	room.restart()
	var offsets: Array = await _drawn_offsets(t, moving)
	for i in moving.size():
		t.eq(offsets[i] < 0.001, true, "%s restarts in place, drawn %s m away" % [moving[i].name, offsets[i]])
	room.get_parent().free()

func _lean(hero: Player) -> float:
	var focus := hero.camera.global_position - hero.camera.global_basis.z * Player.CAMERA_DISTANCE
	return focus.distance_to(hero.global_position)

func test_camera_does_not_swing_back_in_flight(t) -> void:
	var room := _load_room(t)
	var hero: Player = room.get_node("Hero")
	await _wait(t, 3)
	Input.action_press("throw")
	await _wait(t, FULL_THROW_FRAMES)
	Input.action_release("throw")
	var furthest := _lean(hero)
	var pulled_back := 0.0
	for i in 2 * SETTLE_FRAMES:
		await t.physics_frame
		furthest = maxf(furthest, _lean(hero))
		pulled_back = maxf(pulled_back, furthest - _lean(hero))
	t.eq(hero.lantern.state, Lantern.State.LANDED, "landed")
	t.eq(pulled_back < 0.02, true, "camera pulled back %s m" % pulled_back)
	room.get_parent().free()
