extends RefCounted

const Mouse := preload("res://tests/mouse.gd")
const SCREEN := Vector2i(1920, 1080)
const MARGIN := 40.0
const CURSOR_MARGIN := 80.0
const FULL_THROW_FRAMES := 52
const LEAN_FRAMES := 40
const RELEASE_FRAMES := 6
const SETTLE_FRAMES := 30

func _load_room(t) -> Room:
	var viewport := SubViewport.new()
	viewport.size = SCREEN
	t.root.add_child(viewport)
	Mouse.center(viewport)
	var room: Room = load("res://tests/plain_room.tscn").instantiate()
	viewport.add_child(room)
	return room

func _wait(t, frames: int) -> void:
	for i in frames:
		await t.physics_frame

func _in_view(camera: Camera3D, point: Vector3, margin := MARGIN) -> bool:
	return Rect2(Vector2.ZERO, SCREEN).grow(-margin).has_point(camera.unproject_position(point))

func _count_out_of_view(hero: Player) -> int:
	return [hero.lantern.global_position, hero.landing_marker.global_position, hero.global_position].filter(func(point): return not _in_view(hero.camera, point)).size()

func _point_at(t, hero: Player, target: Vector3, frames: int) -> void:
	for i in frames:
		Mouse.point_at(hero, target)
		await t.physics_frame

func _check_full_throw(t, room: Room, screen_angle: int) -> void:
	room.restart()
	var hero: Player = room.get_node("Hero")
	var target := hero.global_position + hero.camera.global_basis.x.rotated(Vector3.UP, deg_to_rad(screen_angle)) * Lantern.MAX_THROW
	await _point_at(t, hero, target, LEAN_FRAMES)
	t.eq(_in_view(hero.camera, target, CURSOR_MARGIN), true, "%s degrees: cursor is well inside the screen, at %s" % [screen_angle, hero.camera.unproject_position(target)])
	Input.action_press("throw")
	await _point_at(t, hero, target, FULL_THROW_FRAMES)
	t.eq(hero.landing_marker.visible, true, "%s degrees: aiming" % screen_angle)
	t.eq(hero.landing_marker.global_position.distance_to(target) < 0.1, true, "%s degrees: the marker is under the cursor" % screen_angle)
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
	t.eq(hero.lantern.global_position.distance_to(target) < 0.1, true, "%s degrees: full strength" % screen_angle)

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

func test_hero_stays_in_view_wherever_the_cursor_is(t) -> void:
	var room := _load_room(t)
	var hero: Player = room.get_node("Hero")
	for x in [0.0, 0.5, 1.0]:
		for y in [0.0, 0.5, 1.0]:
			Mouse.move_to(room.get_viewport(), Vector2(SCREEN) * Vector2(x, y))
			room.restart()
			await _wait(t, 2)
			t.eq(_in_view(hero.camera, hero.global_position) and _in_view(hero.camera, hero.global_position + Vector3.UP * 1.3), true, "cursor at %s, %s: hero at %s" % [x, y, hero.camera.unproject_position(hero.global_position)])
	room.get_parent().free()

func _lean(hero: Player) -> Vector3:
	return hero.camera.global_position - hero.camera.global_basis.z * Player.CAMERA_DISTANCE - hero.global_position

func test_leans_in_proportion_to_the_cursor(t) -> void:
	var room := _load_room(t)
	var hero: Player = room.get_node("Hero")
	var middle := Vector2(SCREEN) / 2.0
	for way in [Vector2(400, 0), Vector2(-400, 0), Vector2(0, 400), Vector2(0, -400), Vector2(300, -250)]:
		var leans: Array[Vector3] = []
		for share in [0.0, 0.5, 1.0]:
			Mouse.move_to(room.get_viewport(), middle + way * share)
			room.restart()
			await _wait(t, 2)
			leans.append(_lean(hero))
		t.eq(leans[0].length() < 0.001, true, "%s: none in the centre" % way)
		t.eq(leans[1].distance_to(leans[2] / 2.0) < 0.001 and leans[2].length() > 1.0, true, "%s: %s halfway, %s" % [way, leans[1], leans[2]])
		var shown := hero.camera.unproject_position(hero.global_position + leans[2]) - hero.camera.unproject_position(hero.global_position)
		t.eq(absf(shown.angle_to(way)) < deg_to_rad(5), true, "%s: towards the cursor, %s" % [way, shown])
	room.get_parent().free()

func test_leaning_is_smooth(t) -> void:
	var room := _load_room(t)
	var hero: Player = room.get_node("Hero")
	await _wait(t, 3)
	Mouse.move_to(room.get_viewport(), Vector2(1800, 200))
	await _wait(t, 1)
	var steps: Array[float] = []
	for i in 90:
		var before := _lean(hero)
		await t.physics_frame
		steps.append(before.distance_to(_lean(hero)))
	var whole := _lean(hero).length()
	t.eq(steps.max() < 0.15 * whole, true, "largest step %s of %s m" % [steps.max(), whole])
	t.eq(steps[-1] < 0.001, true, "comes to rest")
	room.get_parent().free()

func test_throwing_and_recalling_leave_the_view_alone(t) -> void:
	var room := _load_room(t)
	var hero: Player = room.get_node("Hero")
	Mouse.move_to(room.get_viewport(), Vector2(1500, 300))
	room.restart()
	await _wait(t, 2)
	var view := hero.camera.global_position
	var moved := 0.0
	Input.action_press("throw")
	for i in 200:
		if i == FULL_THROW_FRAMES:
			Input.action_release("throw")
		if i == 150:
			hero.lantern.recall()
		await t.physics_frame
		moved = maxf(moved, hero.camera.global_position.distance_to(view))
	t.eq(hero.lantern.state, Lantern.State.CARRIED, "thrown and recalled")
	t.eq(moved < 0.001, true, "view moved %s m" % moved)
	room.get_parent().free()

func test_view_glides_back_after_a_fall(t) -> void:
	var room := _load_room(t)
	var hero: Player = room.get_node("Hero")
	Mouse.move_to(room.get_viewport(), Vector2(SCREEN) / 2.0 + Vector2(120, 40))
	room.restart()
	await _wait(t, 3)
	var facing := hero.rotation.y
	var at_rest := _lean(hero)
	var turned := 0.0
	hero.global_position = Vector3(12, 0, 0)
	await _wait(t, 2)
	var widest := 0.0
	var returned := false
	for i in 150:
		var before := hero.camera.global_position
		var height := hero.global_position.y
		await t.physics_frame
		returned = returned or hero.global_position.y > height + 1.0
		turned = maxf(turned, absf(angle_difference(facing, hero.rotation.y)))
		widest = maxf(widest, before.distance_to(hero.camera.global_position))
	t.eq(returned, true, "fell and came back")
	t.eq(widest < 2.0, true, "never jumps, largest step %s m" % widest)
	t.eq(_lean(hero).distance_to(at_rest) < 0.01, true, "back where it was")
	t.eq(turned < 0.001, true, "he does not turn under a still mouse, by %s" % turned)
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
