extends RefCounted

const MOVES: Array[StringName] = [&"move_left", &"move_right", &"move_up", &"move_down"]
const TAP_FRAMES := 4
const DODGE_FRAMES := 36
const THROW_FRAMES := 60
const ODD_ANGLES := [0.0, 23.0, 37.0, 101.0, -58.0, -163.0]

func _world(t) -> Node3D:
	var shape := BoxShape3D.new()
	shape.size = Vector3(60, 1, 60)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	var ground := StaticBody3D.new()
	ground.add_child(collision)
	ground.position.y = -0.5
	var world := Node3D.new()
	world.add_child(ground)
	t.root.add_child(world)
	return world

func _hero(t, world: Node3D, degrees := 0.0) -> Player:
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.2
	var collision := CollisionShape3D.new()
	collision.shape = capsule
	collision.position.y = 0.6
	var hero := Player.new()
	hero.collision_layer = 2
	hero.add_child(collision)
	hero.rotation.y = deg_to_rad(degrees)
	world.add_child(hero)
	await _wait(t, 5)
	return hero

func _give_lantern(world: Node3D, hero: Player) -> void:
	var lantern := Lantern.new()
	lantern.light = LightField.new()
	lantern.holder = hero
	hero.lantern = lantern
	world.add_child(lantern)

func _wait(t, frames: int) -> void:
	for i in frames:
		await t.physics_frame

func _hold(t, actions: Array, frames: int) -> void:
	for action in actions:
		Input.action_press(action)
	await _wait(t, frames)
	for action in actions:
		Input.action_release(action)
	await _wait(t, 1)

func _push_stick(x: float, y: float) -> void:
	for motion in [[JOY_AXIS_LEFT_X, x], [JOY_AXIS_LEFT_Y, y]]:
		var event := InputEventJoypadMotion.new()
		event.axis = motion[0]
		event.axis_value = motion[1]
		Input.parse_input_event(event)
	Input.flush_buffered_events()

func _hold_stick(t, x: float, y: float, frames: int) -> void:
	_push_stick(x, y)
	await _wait(t, frames)
	_push_stick(0, 0)
	await _wait(t, 1)

func _heading(degrees: float) -> Vector3:
	return Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(degrees))

func _turned(hero: Player, from_degrees := 0.0) -> float:
	return rad_to_deg(angle_difference(deg_to_rad(from_degrees), hero.rotation.y))

func _flat(point: Vector3) -> Vector3:
	return point * Vector3(1, 0, 1)

func test_up_walks_a_straight_line_at_any_angle(t) -> void:
	var world := _world(t)
	for degrees in ODD_ANGLES:
		var hero := await _hero(t, world, degrees)
		var widest := 0.0
		Input.action_press(&"move_up")
		for i in 60:
			await t.physics_frame
			widest = maxf(widest, _flat(hero.global_position).slide(_heading(degrees)).length())
		Input.action_release(&"move_up")
		var along := hero.global_position.dot(_heading(degrees))
		t.eq(absf(along - 5.0) < 0.1, true, "%s degrees: 5 m ahead in a second, went %s m" % [degrees, along])
		t.eq(widest < 0.001, true, "%s degrees: never leaves the line, strayed %s m" % [degrees, widest])
		t.eq(absf(_turned(hero, degrees)) < 0.001, true, "%s degrees: does not turn" % degrees)
		hero.free()
	world.free()

func test_down_backs_up_without_turning(t) -> void:
	var world := _world(t)
	for degrees in ODD_ANGLES:
		var hero := await _hero(t, world, degrees)
		await _hold(t, [&"move_down"], 60)
		var back := -hero.global_position.dot(_heading(degrees))
		t.eq(back > 1.5 and back < 4.0, true, "%s degrees: backs up slower than he walks, went %s m" % [degrees, back])
		t.eq(_flat(hero.global_position).slide(_heading(degrees)).length() < 0.001, true, "%s degrees: straight back" % degrees)
		t.eq(absf(_turned(hero, degrees)) < 0.001, true, "%s degrees: does not turn" % degrees)
		hero.free()
	world.free()

func test_left_and_right_turn_on_the_spot(t) -> void:
	var world := _world(t)
	for side in [[&"move_left", 1.0], [&"move_right", -1.0]]:
		var hero := await _hero(t, world, 37.0)
		await _hold(t, [side[0]], 20)
		var turned: float = _turned(hero, 37.0) * side[1]
		t.eq(turned > 45.0 and turned < 180.0, true, "%s: turns that way, by %s" % [side[0], turned])
		t.eq(_flat(hero.global_position).length() < 0.001, true, "%s: stays in place" % side[0])
		hero.free()
	world.free()

func test_a_short_tap_turns_a_few_degrees(t) -> void:
	var world := _world(t)
	for action in [&"move_left", &"move_right"]:
		var hero := await _hero(t, world)
		await _hold(t, [action], TAP_FRAMES)
		var tapped := absf(_turned(hero))
		t.eq(tapped > 1.0 and tapped < 6.0, true, "%s: turned %s degrees" % [action, tapped])
		await _wait(t, 20)
		t.eq(absf(absf(_turned(hero)) - tapped) < 0.001, true, "%s: stops when released" % action)
		hero.free()
	world.free()

func test_turns_around_within_a_windup(t) -> void:
	var world := _world(t)
	var hero := await _hero(t, world)
	var turned := 0.0
	var before := hero.rotation.y
	Input.action_press(&"move_left")
	for i in DODGE_FRAMES:
		await t.physics_frame
		turned += rad_to_deg(angle_difference(before, hero.rotation.y))
		before = hero.rotation.y
	Input.action_release(&"move_left")
	t.eq(turned >= 180.0, true, "turned %s degrees in 0.6 s" % turned)
	world.free()

func test_changing_direction_turns_back_at_once(t) -> void:
	var world := _world(t)
	var hero := await _hero(t, world)
	Input.action_press(&"move_left")
	await _wait(t, 20)
	Input.action_release(&"move_left")
	Input.action_press(&"move_right")
	var before := hero.rotation.y
	await _wait(t, TAP_FRAMES + 1)
	Input.action_release(&"move_right")
	var back := rad_to_deg(angle_difference(hero.rotation.y, before))
	t.eq(back > 1.0 and back < 8.0, true, "starts gently the other way, by %s" % back)
	world.free()

func test_turning_and_walking_do_not_slow_each_other(t) -> void:
	var world := _world(t)
	var standing := await _hero(t, world)
	await _hold(t, [&"move_left"], 30)
	var expected := _turned(standing)
	standing.free()
	for walking in [&"move_up", &"move_down"]:
		var hero := await _hero(t, world)
		var way := 1.0 if walking == &"move_up" else -1.0
		var slowest := INF
		var worst_heading := 1.0
		Input.action_press(walking)
		await _wait(t, 2)
		var straight_speed := _flat(hero.velocity).length()
		Input.action_press(&"move_left")
		for i in 30:
			await t.physics_frame
			slowest = minf(slowest, _flat(hero.velocity).length())
			worst_heading = minf(worst_heading, _flat(hero.velocity).normalized().dot(-hero.global_basis.z * way))
		Input.action_release(&"move_left")
		Input.action_release(walking)
		await _wait(t, 1)
		t.eq(straight_speed > 1.0 and absf(slowest - straight_speed) < 0.001, true, "%s: keeps %s m/s, slowest %s" % [walking, straight_speed, slowest])
		t.eq(worst_heading > 0.9999, true, "%s: always moves along his own forward line" % walking)
		t.eq(absf(_turned(hero) - expected) < 0.01, true, "%s: turned %s, standing %s" % [walking, _turned(hero), expected])
		hero.free()
	world.free()

func test_aiming_turns_slowly_and_stands_still(t) -> void:
	var world := _world(t)
	for walking in [&"move_up", &"move_down"]:
		var hero := await _hero(t, world)
		_give_lantern(world, hero)
		await _wait(t, 2)
		Input.action_press(&"throw")
		await _wait(t, 2)
		await _hold(t, [walking], 20)
		t.eq(_flat(hero.global_position).length() < 0.001, true, "%s: stands still" % walking)
		t.eq(absf(_turned(hero)) < 0.001, true, "%s: does not turn" % walking)
		await _hold(t, [walking, &"move_right"], 30)
		var turned := -_turned(hero)
		t.eq(turned > 70.0 and turned <= 90.0, true, "%s and right: at most 180 degrees per second, turned %s in 0.5 s" % [walking, turned])
		t.eq(_flat(hero.global_position).length() < 0.001, true, "%s and right: still stands still" % walking)
		var heading := -hero.global_basis.z
		Input.action_release(&"throw")
		await _wait(t, THROW_FRAMES)
		t.eq(hero.lantern.state, Lantern.State.LANDED, "%s: thrown" % walking)
		t.eq(_flat(hero.lantern.global_position).normalized().dot(heading) > 0.9999, true, "%s: lands where he faces" % walking)
		hero.lantern.free()
		hero.free()
	world.free()

func test_stick_matches_the_keyboard(t) -> void:
	var world := _world(t)
	for pair in [
		[[&"move_up", &"move_left"], Vector2(-0.7071, -0.7071)],
		[[&"move_down", &"move_right"], Vector2(0.7071, 0.7071)],
		[[&"move_up"], Vector2(0.0, -1.0)],
		[[&"move_up"], Vector2(0.15, -0.98)],
		[[&"move_right"], Vector2(0.98, -0.15)],
	]:
		var keyboard := await _hero(t, world)
		await _hold(t, pair[0], 30)
		var point := keyboard.global_position
		var angle := _turned(keyboard)
		keyboard.free()
		var stick := await _hero(t, world)
		await _hold_stick(t, pair[1].x, pair[1].y, 30)
		t.eq(point.distance_to(stick.global_position) < 0.1, true, "%s: ends at %s, keys at %s" % [pair[1], stick.global_position, point])
		t.eq(absf(_turned(stick) - angle) < 4.0, true, "%s: turned %s, keys %s" % [pair[1], _turned(stick), angle])
		stick.free()
	world.free()

func test_half_a_stick_is_slower(t) -> void:
	var world := _world(t)
	var hero := await _hero(t, world)
	await _hold_stick(t, 0.0, -0.6, 60)
	var walked := -hero.global_position.z
	t.eq(walked > 2.0 and walked < 3.0, true, "walks at half speed, %s m" % walked)
	await _hold_stick(t, -0.6, 0.0, 30)
	var turned := _turned(hero)
	t.eq(turned > 60.0 and turned < 130.0, true, "turns at about half speed, %s" % turned)
	world.free()

func test_teleports_stop_the_turn(t) -> void:
	var world := _world(t)
	var hero := await _hero(t, world)
	for teleport in ["restart", "fall"]:
		Input.action_press(&"move_left")
		await _wait(t, 30)
		if teleport == "restart":
			hero.reset_to_start()
		else:
			hero.global_position = Vector3(0, -4.5, 50)
			await _wait(t, 1)
			while hero.global_position.y < -1.0:
				await t.physics_frame
		var before := hero.rotation.y
		await _wait(t, TAP_FRAMES)
		Input.action_release(&"move_left")
		var turned := rad_to_deg(angle_difference(before, hero.rotation.y))
		t.eq(turned > 0.0 and turned < 6.0, true, "%s: turns gently again, by %s" % [teleport, turned])
		await _wait(t, 5)
	world.free()
