extends RefCounted

const Mouse := preload("res://tests/mouse.gd")
const FRAME_LIMIT := 2400
const MOVES: Array[StringName] = [&"move_left", &"move_right", &"move_up", &"move_down"]
const STICKS: Array[JoyAxis] = [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]
const WINDOWS: Array[Vector2i] = [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(1024, 768), Vector2i(960, 540), Vector2i(2560, 1080)]
const ODD_ANGLES := [0.0, 23.0, 37.0, 101.0, -58.0, -163.0]
const SETTLE_FRAMES := 15
const AIM_FRAMES := 120
const FULL_SPEED := 5.0
const BACKWARD_SPEED := 2.5
const SMALL_TARGET := 0.25

func _room(t) -> Room:
	var room: Room = load("res://tests/plain_room.tscn").instantiate()
	t.root.add_child(room)
	await _wait(t, 3)
	return room

func _close(room: Room) -> void:
	for action in MOVES + [&"throw"]:
		Input.action_release(action)
	for axis in STICKS:
		_push_stick(axis, 0.0)
	Mouse.center(room.get_viewport())
	room.free()

func _hero(room: Room) -> Player:
	return room.get_node("Hero")

func _wait(t, frames: int) -> void:
	for i in frames:
		await t.physics_frame

func _heading(degrees: float) -> Vector3:
	return Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(degrees))

func _flat(point: Vector3) -> Vector3:
	return point * Vector3(1, 0, 1)

func _forward(hero: Player) -> Vector3:
	return -hero.global_basis.z

func _degrees_between(first: Vector3, second: Vector3) -> float:
	return rad_to_deg(_flat(first).angle_to(_flat(second)))

func _settle_towards(t, hero: Player, direction: Vector3) -> void:
	for i in SETTLE_FRAMES:
		Mouse.face(hero, direction)
		hero._snap_camera()
		await t.physics_frame

func _walk(t, hero: Player, actions: Array, frames: int) -> Vector3:
	var from := hero.global_position
	for action in actions:
		Input.action_press(action)
	await _wait(t, frames)
	for action in actions:
		Input.action_release(action)
	await _wait(t, 1)
	return _flat(hero.global_position - from)

func _push_stick(axis: JoyAxis, amount: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = amount
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _push_sticks(left: Vector2, right := Vector2.ZERO) -> void:
	var amounts := [left.x, left.y, right.x, right.y]
	for i in STICKS.size():
		_push_stick(STICKS[i], amounts[i])

func _spots(size: Vector2) -> Array[Vector2]:
	var spots: Array[Vector2] = []
	for x in [0.0, 0.1, 0.3, 0.45, 0.6, 0.8, 1.0]:
		for y in [0.0, 0.15, 0.4, 0.7, 0.9, 1.0]:
			spots.append(Vector2(x, y) * size)
	return spots

func test_faces_the_cursor_at_once_in_every_window(t) -> void:
	for window in WINDOWS:
		t.root.size = window
		await _wait(t, 2)
		var room := await _room(t)
		var hero := _hero(room)
		var worst := 0.0
		for spot in _spots(t.root.get_visible_rect().size):
			Mouse.move_to(t.root, spot)
			var direction := Mouse.ground_point(hero, spot) - hero.global_position
			await t.physics_frame
			worst = maxf(worst, _degrees_between(_forward(hero), direction))
		t.eq(worst < 1.0, true, "%s: after one frame, %s degrees off" % [window, worst])
		worst = 0.0
		for spot in _spots(t.root.get_visible_rect().size):
			Mouse.move_to(t.root, spot)
			room.restart()
			await _wait(t, 2)
			worst = maxf(worst, _degrees_between(_forward(hero), Mouse.ground_point(hero, spot) - hero.global_position))
		t.eq(worst < 1.0, true, "%s: with the view at rest, %s degrees off" % [window, worst])
		_close(room)
	t.root.size = WINDOWS[0]
	await _wait(t, 2)

func test_forward_is_a_straight_line_with_a_still_mouse(t) -> void:
	var room := await _room(t)
	var hero := _hero(room)
	for degrees in ODD_ANGLES:
		room.restart()
		await _settle_towards(t, hero, _heading(degrees))
		var from := hero.global_position
		var turned := 0.0
		var widest := 0.0
		Input.action_press(&"move_up")
		for i in 60:
			await t.physics_frame
			widest = maxf(widest, _flat(hero.global_position - from).slide(_heading(degrees)).length())
			turned = maxf(turned, _degrees_between(_forward(hero), _heading(degrees)))
		Input.action_release(&"move_up")
		var along := (hero.global_position - from).dot(_heading(degrees))
		t.eq(absf(along - FULL_SPEED) < 0.1, true, "%s degrees: 5 m ahead in a second, went %s m" % [degrees, along])
		t.eq(widest < 0.02, true, "%s degrees: stays on the line, strayed %s m" % [degrees, widest])
		t.eq(turned < 0.2, true, "%s degrees: does not turn, by %s" % [degrees, turned])
	_close(room)

func test_steps_sideways_and_backs_up_without_turning(t) -> void:
	var room := await _room(t)
	var hero := _hero(room)
	for degrees in ODD_ANGLES:
		for step in [[&"move_right", -90.0, FULL_SPEED], [&"move_left", 90.0, FULL_SPEED], [&"move_down", 180.0, BACKWARD_SPEED]]:
			room.restart()
			await _settle_towards(t, hero, _heading(degrees))
			var wanted: Vector3 = _heading(degrees + step[1]) * step[2]
			var walked := await _walk(t, hero, [step[0]], 60)
			t.eq(walked.distance_to(wanted) < 0.1, true, "%s at %s degrees: went %s, wanted %s" % [step[0], degrees, walked, wanted])
			t.eq(_degrees_between(_forward(hero), _heading(degrees)) < 0.2, true, "%s at %s degrees: does not turn" % [step[0], degrees])
	_close(room)

func test_diagonals_are_never_faster(t) -> void:
	var room := await _room(t)
	var hero := _hero(room)
	await _settle_towards(t, hero, _heading(37.0))
	for pair in [[&"move_up", &"move_left"], [&"move_up", &"move_right"], [&"move_down", &"move_left"], [&"move_down", &"move_right"]]:
		for action in pair:
			Input.action_press(action)
		await _wait(t, 3)
		var speed := _flat(hero.velocity).length()
		var ahead := hero.velocity.dot(_forward(hero))
		var aside := hero.velocity.dot(hero.global_basis.x)
		for action in pair:
			Input.action_release(action)
		t.eq(speed > 3.0 and speed < FULL_SPEED + 0.01, true, "%s: %s m/s" % [pair, speed])
		t.eq([signf(ahead), signf(aside)], [1.0 if pair[0] == &"move_up" else -1.0, 1.0 if pair[1] == &"move_right" else -1.0], "%s: goes both ways" % [pair])
	_close(room)

func test_starts_and_stops_at_once(t) -> void:
	var room := await _room(t)
	var hero := _hero(room)
	await _settle_towards(t, hero, _heading(37.0))
	for move in [[&"move_up", FULL_SPEED], [&"move_left", FULL_SPEED], [&"move_right", FULL_SPEED], [&"move_down", BACKWARD_SPEED]]:
		Input.action_press(move[0])
		await _wait(t, 1)
		await t.process_frame
		t.eq(absf(_flat(hero.velocity).length() - move[1]) < 0.01, true, "%s: %s m/s in the first frame" % [move[0], _flat(hero.velocity).length()])
		Input.action_release(move[0])
		await _wait(t, 1)
		await t.process_frame
		t.eq(_flat(hero.velocity).length() < 0.001, true, "%s: stops in one frame" % move[0])
	_close(room)

func test_follows_the_cursor_while_walking(t) -> void:
	var room := await _room(t)
	var hero := _hero(room)
	Input.action_press(&"move_up")
	var worst := 0.0
	for i in 90:
		Mouse.move_to(t.root, Vector2(960, 540) + Vector2(400, 0).rotated(TAU * i / 60.0))
		var direction := Mouse.ground_point(hero, t.root.get_mouse_position()) - hero.global_position
		await t.physics_frame
		worst = maxf(worst, _degrees_between(_forward(hero), direction))
		worst = maxf(worst, _degrees_between(hero.velocity, _forward(hero)))
	t.eq(worst < 1.0, true, "faces and walks towards it all the way round, %s degrees off" % worst)
	_close(room)

func test_keeps_his_heading_while_the_cursor_is_on_him(t) -> void:
	var room := await _room(t)
	var hero := _hero(room)
	await _settle_towards(t, hero, _heading(37.0))
	Mouse.point_at(hero, hero.global_position + _heading(37.0))
	await _wait(t, 1)
	var turned := 0.0
	for i in 60:
		Mouse.point_at(hero, hero.global_position + Vector3(0.3, 0, 0).rotated(Vector3.UP, i * 1.9))
		await t.physics_frame
		turned = maxf(turned, _degrees_between(_forward(hero), _heading(37.0)))
	t.eq(turned < 0.5, true, "never jitters, turned %s degrees" % turned)
	Mouse.point_at(hero, hero.global_position)
	await _wait(t, 60)
	var walked := await _walk(t, hero, [&"move_up"], 30)
	t.eq(walked.slide(_heading(37.0)).length() < 0.03 and walked.length() > 2.4, true, "walks on that way, %s" % walked)
	Mouse.point_at(hero, hero.global_position + _heading(-120.0) * 0.6)
	await _wait(t, 2)
	t.eq(_degrees_between(_forward(hero), _heading(-120.0)) < 20.0, true, "turns again a little farther out")
	_close(room)

func test_aiming_with_a_still_mouse_never_drifts(t) -> void:
	var room := await _room(t)
	var hero := _hero(room)
	for spot in [Vector2(300, 200), Vector2(1700, 900), Vector2(1100, 60), Vector2(700, 1040)]:
		Mouse.move_to(t.root, spot)
		room.restart()
		await _wait(t, 2)
		var heading := _forward(hero)
		var view := hero.camera.global_position
		Input.action_press(&"throw")
		await _wait(t, 1)
		Input.action_press(&"move_up")
		var turned := 0.0
		var moved := 0.0
		for i in AIM_FRAMES:
			await t.physics_frame
			turned = maxf(turned, _degrees_between(_forward(hero), heading))
			moved = maxf(moved, hero.camera.global_position.distance_to(view))
		t.eq(hero.landing_marker.visible, true, "%s: aiming" % spot)
		t.eq([turned < 0.01, moved < 0.001], [true, true], "%s: turned %s degrees, view moved %s m" % [spot, turned, moved])
		t.eq(_flat(hero.global_position).length() < 0.001, true, "%s: stands still" % spot)
		Input.action_release(&"throw")
		Input.action_release(&"move_up")
		await _wait(t, 2)
	_close(room)

func test_hits_a_small_target_seven_metres_away(t) -> void:
	var room := await _room(t)
	var hero := _hero(room)
	for degrees in [17.0, 73.0, 128.0, -41.0, -99.0, -152.0]:
		room.restart()
		await _wait(t, 2)
		var target := hero.global_position + _heading(degrees) * 7.0
		for i in 30:
			Mouse.point_at(hero, target)
			await t.physics_frame
		Input.action_press(&"throw")
		while _flat(hero.landing_marker.global_position).length() < 6.95 or not hero.landing_marker.visible:
			Mouse.point_at(hero, target)
			await t.physics_frame
		Input.action_release(&"throw")
		await _wait(t, 60)
		t.eq(hero.lantern.state, Lantern.State.LANDED, "%s degrees: landed" % degrees)
		t.eq(hero.lantern.global_position.distance_to(target) < SMALL_TARGET, true, "%s degrees: %s m off" % [degrees, hero.lantern.global_position.distance_to(target)])
	_close(room)

func test_left_mouse_button_throws_and_recalls(t) -> void:
	var room := await _room(t)
	var hero := _hero(room)
	var spot := Vector2(1300, 400)
	Mouse.move_to(t.root, spot)
	Mouse.press(t.root, spot, MOUSE_BUTTON_LEFT, true)
	await _wait(t, 30)
	t.eq([hero.lantern.state, hero.landing_marker.visible], [Lantern.State.CARRIED, true], "winds up while held")
	Mouse.press(t.root, spot, MOUSE_BUTTON_LEFT, false)
	await _wait(t, 60)
	t.eq(hero.lantern.state, Lantern.State.LANDED, "throws when released")
	t.eq(absf(hero.lantern.global_position.distance_to(hero.global_position) - Lantern.throw_distance(0.5)) < 0.3, true, "as far as it was held")
	Mouse.press(t.root, spot, MOUSE_BUTTON_LEFT, true)
	await _wait(t, 40)
	Mouse.press(t.root, spot, MOUSE_BUTTON_LEFT, false)
	await _wait(t, 10)
	t.eq([hero.lantern.state, hero.landing_marker.visible], [Lantern.State.CARRIED, false], "the next press recalls")
	_close(room)

func test_left_stick_moves_relative_to_his_facing(t) -> void:
	var room := await _room(t)
	var hero := _hero(room)
	hero.rotation.y = deg_to_rad(37.0)
	for push in [[Vector2(0, -1), 0.0, FULL_SPEED], [Vector2(1, 0), -90.0, FULL_SPEED], [Vector2(-1, 0), 90.0, FULL_SPEED], [Vector2(0, 1), 180.0, BACKWARD_SPEED], [Vector2(0, -0.6), 0.0, FULL_SPEED / 2.0]]:
		var from := hero.global_position
		_push_sticks(push[0])
		await _wait(t, 60)
		_push_sticks(Vector2.ZERO)
		await _wait(t, 1)
		var wanted: Vector3 = _heading(37.0 + push[1]) * push[2]
		t.eq(_flat(hero.global_position - from).distance_to(wanted) < 0.15, true, "%s: went %s, wanted %s" % [push[0], _flat(hero.global_position - from), wanted])
		hero.global_position = Vector3.ZERO
	_push_sticks(Vector2(0.8, -0.8))
	await _wait(t, 3)
	t.eq(_flat(hero.velocity).length() < FULL_SPEED + 0.01, true, "no faster diagonally, %s m/s" % _flat(hero.velocity).length())
	_close(room)

func _screen_direction(hero: Player) -> Vector2:
	var step := _forward(hero) * 0.1
	return (hero.camera.unproject_position(hero.global_position + step) - hero.camera.unproject_position(hero.global_position)).normalized()

func test_right_stick_points_him_across_the_screen(t) -> void:
	var room := await _room(t)
	var hero := _hero(room)
	for i in 8:
		var push := Vector2.RIGHT.rotated(TAU * i / 8.0)
		_push_sticks(Vector2.ZERO, push)
		await _wait(t, 2)
		var off := rad_to_deg(absf(_screen_direction(hero).angle_to(push)))
		t.eq(off < 6.0, true, "%s: %s degrees off on the screen" % [push, off])
		await _wait(t, 60)
		var seen: Vector2 = hero.camera.unproject_position(hero.global_position) - t.root.get_visible_rect().get_center()
		t.eq(seen.dot(push) < -150.0, true, "%s: the view leans that way, he is %s px from the centre" % [push, seen])
	var heading := _forward(hero)
	_push_sticks(Vector2.ZERO)
	await _wait(t, 60)
	t.eq(_degrees_between(_forward(hero), heading) < 0.01, true, "keeps his heading when it is let go")
	_close(room)

func test_last_used_device_decides_the_facing(t) -> void:
	var room := await _room(t)
	var hero := _hero(room)
	await _settle_towards(t, hero, _heading(37.0))
	_push_sticks(Vector2.ZERO, Vector2(1, 0))
	await _wait(t, 2)
	_push_sticks(Vector2(0, -1))
	await _wait(t, 20)
	t.eq(absf(_screen_direction(hero).angle_to(Vector2.RIGHT)) < 0.1, true, "the cursor that is still there does nothing")
	_push_sticks(Vector2.ZERO)
	Mouse.face(hero, _heading(-120.0))
	await _wait(t, 2)
	t.eq(_degrees_between(_forward(hero), _heading(-120.0)) < 5.0, true, "moving the mouse takes over")
	_close(room)

func test_a_small_stick_wobble_does_not_take_over(t) -> void:
	var room := await _room(t)
	var hero := _hero(room)
	await _settle_towards(t, hero, _heading(37.0))
	_push_sticks(Vector2(0.1, 0.05), Vector2(-0.1, 0.1))
	await _wait(t, 20)
	t.eq(_degrees_between(_forward(hero), _heading(37.0)) < 0.5, true, "still faces the cursor")
	Mouse.face(hero, _heading(-120.0))
	await _wait(t, 2)
	t.eq(_degrees_between(_forward(hero), _heading(-120.0)) < 5.0, true, "and follows it")
	_close(room)
