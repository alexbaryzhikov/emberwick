extends RefCounted

const RoomPlay := preload("res://tests/room_play.gd")
const Mouse := preload("res://tests/mouse.gd")
const PLAIN := "res://tests/plain_room.tscn"
const GOOD_DARK := "res://rooms/good_dark.tscn"
const FIGHT := "res://rooms/first_fight.tscn"
const LIFT_FRAMES := 12
const DARK_FLOOR := Vector3(0, 0, 3.3)
const OVER_HIS_HEAD := 1.25

func _state(play) -> Array:
	return [play.hero.lantern.state, play.room.light.radius]

func _in_hand(play) -> Vector3:
	return play.hero.to_local(play.hero.lantern.global_position)

func _hold(action: StringName, pressed: bool) -> void:
	if pressed:
		Input.action_press(action)
	else:
		Input.action_release(action)

func _is_free(play) -> Array:
	return [play.hero.lantern.state == Lantern.State.CARRIED, play.room.light.radius == 0.0, not play.hero.landing_marker.visible]

func test_lights_up_around_his_feet_once_it_is_up(t) -> void:
	var play := RoomPlay.new(t, PLAIN)
	await play.place(Vector3(2, 0, -3))
	_hold(&"raise_lantern", true)
	var frames := 0
	while play.room.light.radius == 0.0 and frames < 60:
		await t.physics_frame
		frames += 1
	t.eq(absi(frames - LIFT_FRAMES) <= 2, true, "light after %d frames" % frames)
	t.eq(_in_hand(play).y > OVER_HIS_HEAD, true, "the lantern is over his head, at %s" % _in_hand(play))
	t.eq(play.room.light.radius, Lantern.LIGHT_RADIUS, "as wide as a landed lantern's")
	t.eq(play.room.light.position.distance_to(play.hero.global_position) < 0.02, true, "centred at his feet, at %s" % play.room.light.position)
	await play.wait(20)
	t.eq(play.hero.lantern.shown_radius, Lantern.LIGHT_RADIUS, "the glow reaches as far")
	_hold(&"raise_lantern", false)
	await play.wait(1)
	await t.process_frame
	t.eq(_state(play), [Lantern.State.CARRIED, 0.0], "dark as soon as he lets go")
	await play.wait(30)
	t.eq(_in_hand(play).distance_to(Lantern.CARRY_OFFSET) < 0.02, true, "back at his side, at %s" % _in_hand(play))
	play.close()

func test_right_mouse_button_shift_and_left_trigger_raise(t) -> void:
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_RIGHT
	var shift := InputEventKey.new()
	shift.keycode = KEY_SHIFT
	shift.physical_keycode = KEY_SHIFT
	shift.location = KEY_LOCATION_LEFT
	var trigger := InputEventJoypadMotion.new()
	trigger.axis = JOY_AXIS_TRIGGER_LEFT
	for event: InputEvent in [button, shift, trigger]:
		var play := RoomPlay.new(t, PLAIN)
		await play.wait(3)
		for pressed in [true, false]:
			if event is InputEventJoypadMotion:
				event.axis_value = 1.0 if pressed else 0.0
			else:
				event.pressed = pressed
			Input.parse_input_event(event.duplicate())
			Input.flush_buffered_events()
			await play.wait(20)
			t.eq(_state(play), [Lantern.State.RAISED, Lantern.LIGHT_RADIUS] if pressed else [Lantern.State.CARRIED, 0.0], "%s, pressed %s" % [event.get_class(), pressed])
		play.close()

func test_light_is_light(t) -> void:
	var play := RoomPlay.new(t, GOOD_DARK)
	await play.place(Vector3(0, 0, 9))
	t.eq(play.solid(["RubbleA", "BridgeA1", "BridgeB1"]), [true, false, false], "in the dark")
	var lit := play.lit_from(play.hero.global_position)
	await play.raise_lantern()
	t.eq(play.solid(["RubbleA", "BridgeA1", "BridgeB1"]), ["RubbleA" not in lit, "BridgeA1" in lit, "BridgeB1" in lit], "in the light")
	t.eq(lit.size() > 1, true, "something changes, %s" % [lit])
	await play.lower_lantern()
	t.eq(play.solid(["RubbleA", "BridgeA1", "BridgeB1"]), [true, false, false], "dark again")
	play.close()

func test_walkers_react_as_to_a_landed_lantern(t) -> void:
	var play := RoomPlay.new(t, FIGHT)
	await play.wait(2)
	var walker: GreyWalker = play.room.get_node("Walker1")
	play.hero._set_grace(20.0)
	walker.global_position = play.hero.global_position + Vector3(0, 0, 3)
	await play.raise_lantern()
	t.eq(walker.state, GreyWalker.State.CALMED, "stands still in it")
	await play.wait(190)
	t.eq(walker.state, GreyWalker.State.AWAKE, "and wakes after 3 s")
	play.close()

func test_walkers_stay_out_of_it(t) -> void:
	var play := RoomPlay.new(t, FIGHT)
	await play.wait(2)
	var walker: GreyWalker = play.room.get_node("Walker1")
	play.hero._set_grace(20.0)
	await play.raise_lantern()
	walker.global_position = play.hero.global_position + Vector3(0, 0, 6)
	var closest := INF
	for i in 180:
		await t.physics_frame
		closest = minf(closest, walker.global_position.distance_to(play.hero.global_position))
	t.eq(closest > Lantern.LIGHT_RADIUS - 0.05, true, "never nearer than %s m" % closest)
	play.close()

func test_he_cannot_walk_but_can_turn(t) -> void:
	var play := RoomPlay.new(t, PLAIN)
	await play.wait(3)
	var spot := play.hero.global_position
	_hold(&"raise_lantern", true)
	await play.wait(1)
	for action in [&"move_up", &"move_left"]:
		_hold(action, true)
	var farthest := 0.0
	for i in 40:
		await t.physics_frame
		farthest = maxf(farthest, play.hero.global_position.distance_to(spot))
	t.eq(farthest < 0.01, true, "stays in place while raising and holding, moved %s m" % farthest)
	await play.face(Vector3(1, 0, 2))
	t.eq(_state(play), [Lantern.State.RAISED, Lantern.LIGHT_RADIUS], "turning keeps it up")
	_hold(&"raise_lantern", false)
	await play.wait(1)
	await t.process_frame
	t.eq((play.hero.velocity * Vector3(1, 0, 1)).length() > 4.9, true, "walks in the same frame he lets go")
	play.close()

func test_letting_go_during_the_lift_lights_nothing(t) -> void:
	var play := RoomPlay.new(t, PLAIN)
	await play.wait(3)
	_hold(&"raise_lantern", true)
	await play.wait(8)
	_hold(&"raise_lantern", false)
	for i in 30:
		await t.physics_frame
		t.eq(_state(play), [Lantern.State.CARRIED, 0.0], "dark, frame %d" % i)
	t.eq(_in_hand(play).distance_to(Lantern.CARRY_OFFSET) < 0.02, true, "back at his side")
	await play.raise_lantern()
	play.close()

func test_throwing_does_nothing_while_it_is_up(t) -> void:
	for frames_first in [0, 1, 5, 30]:
		var play := RoomPlay.new(t, PLAIN)
		await play.wait(3)
		_hold(&"raise_lantern", true)
		await play.wait(frames_first)
		_hold(&"throw", true)
		await play.wait(30)
		t.eq(_state(play) + [play.hero.landing_marker.visible], [Lantern.State.RAISED, Lantern.LIGHT_RADIUS, false], "pressed %d frames later" % frames_first)
		_hold(&"raise_lantern", false)
		await play.wait(20)
		t.eq(_is_free(play), [true, true, true], "a throw button that is still held does nothing")
		_hold(&"throw", false)
		await play.wait(5)
		t.eq(play.hero.lantern.state, Lantern.State.CARRIED, "nor does letting it go")
		await play.throw_at(Vector3(0, 0, 4))
		play.close()

func test_raising_does_nothing_while_he_throws(t) -> void:
	var play := RoomPlay.new(t, PLAIN)
	await play.wait(3)
	_hold(&"throw", true)
	await play.wait(10)
	_hold(&"raise_lantern", true)
	await play.wait(20)
	t.eq(_state(play) + [play.hero.landing_marker.visible], [Lantern.State.CARRIED, 0.0, true], "still aiming")
	_hold(&"throw", false)
	while play.hero.lantern.state != Lantern.State.LANDED:
		t.eq(play.room.light.radius, 0.0, "dark until it lands")
		await t.physics_frame
	await play.wait(10)
	t.eq(play.room.light.position.distance_to(play.hero.global_position) > 2.0, true, "the light is where it landed")
	_hold(&"raise_lantern", false)
	await play.recall()
	play.close()

func test_a_press_during_the_recall_raises_it_once_caught(t) -> void:
	var play := RoomPlay.new(t, PLAIN)
	await play.wait(3)
	await play.throw_at(Vector3(0, 0, -7))
	play.hero.lantern.recall()
	_hold(&"raise_lantern", true)
	while play.hero.lantern.state == Lantern.State.RETURNING:
		t.eq(play.room.light.radius, 0.0, "dark on its way")
		await t.physics_frame
	await play.wait(LIFT_FRAMES + 3)
	t.eq(_state(play), [Lantern.State.RAISED, Lantern.LIGHT_RADIUS], "raised after the catch")
	play.close()

func test_floor_that_needs_the_dark_drops_him(t) -> void:
	var play := RoomPlay.new(t, GOOD_DARK)
	await play.walk_to(DARK_FLOOR)
	var safe := play.hero.last_safe
	_hold(&"raise_lantern", true)
	var lowest := 0.0
	var lit_below := 0.0
	for i in 75:
		await t.physics_frame
		lowest = minf(lowest, play.hero.global_position.y)
		if play.room.light.radius > 0.0:
			lit_below = minf(lit_below, play.hero.global_position.y)
	t.eq(lowest < -3.0, true, "falls, to %s" % lowest)
	t.eq(lit_below > -0.8, true, "the light goes out as he drops, at %s" % lit_below)
	await play.wait(40)
	t.eq(play.hero.global_position.distance_to(safe) < 0.05 and play.hero.is_on_floor(), true, "back on the last safe spot, at %s" % play.hero.global_position)
	t.eq(play.hero.hearts, Player.MAX_HEARTS, "costs nothing")
	t.eq(play.solid(["DarkA3", "RubbleA"]), [true, true], "the floor is back")
	t.eq(_is_free(play), [true, true, true], "a button that is still held does not light it again")
	t.eq(_in_hand(play).distance_to(Lantern.CARRY_OFFSET) < 0.02, true, "lantern at his side")
	_hold(&"raise_lantern", false)
	await play.wait(2)
	await play.raise_lantern()
	play.close()

func test_letting_go_as_the_floor_vanishes_leaves_him_standing_or_falling(t) -> void:
	for frames_lit in [1, 4, 8, 12, 16]:
		var play := RoomPlay.new(t, GOOD_DARK)
		await play.walk_to(DARK_FLOOR)
		_hold(&"raise_lantern", true)
		while play.room.light.radius == 0.0:
			await t.physics_frame
		await play.wait(frames_lit)
		_hold(&"raise_lantern", false)
		await play.wait(120)
		t.eq(play.hero.is_on_floor() and absf(play.hero.global_position.y) < 0.02, true, "%d frames: on the ground, at %s" % [frames_lit, play.hero.global_position])
		t.eq(play.solid(["DarkA3"]), [true], "%d frames: the floor is back" % frames_lit)
		play.close()

func test_does_not_raise_in_the_air(t) -> void:
	var play := RoomPlay.new(t, PLAIN)
	await play.place(Vector3(0, 2, 0))
	_hold(&"raise_lantern", true)
	while play.hero.global_position.y > 0.1:
		await t.physics_frame
		t.eq(play.room.light.radius, 0.0, "dark in the air")
	await play.wait(LIFT_FRAMES + 5)
	t.eq(_state(play), [Lantern.State.RAISED, Lantern.LIGHT_RADIUS], "raised on the ground")
	play.close()

func test_restart_and_defeat_end_it(t) -> void:
	for frames_held in [6, 40]:
		for cause in ["restart", "defeat"]:
			var play := RoomPlay.new(t, PLAIN)
			await play.place(Vector3(3, 0, 3))
			_hold(&"raise_lantern", true)
			await play.wait(frames_held)
			if cause == "restart":
				play.room.restart()
			else:
				play.hero.hearts = 1
				play.hero.hurt()
				await play.wait(1)
			var label := "%s after %d frames" % [cause, frames_held]
			t.eq(_is_free(play) + [play.hero.lantern.shown_radius], [true, true, true, 0.0], "%s: dark" % label)
			t.eq(_in_hand(play).distance_to(Lantern.CARRY_OFFSET) < 0.001, true, "%s: at his side" % label)
			await play.wait(30)
			t.eq(_is_free(play), [true, true, true], "%s: a button that is still held does nothing" % label)
			_hold(&"raise_lantern", false)
			await play.wait(2)
			await play.raise_lantern()
			play.close()

func test_a_hit_does_not_interrupt_it(t) -> void:
	for frames_held in [6, 40]:
		var play := RoomPlay.new(t, PLAIN)
		await play.wait(3)
		_hold(&"raise_lantern", true)
		await play.wait(frames_held)
		play.hero.hurt()
		await play.wait(30)
		t.eq([play.hero.hearts] + _state(play), [2, Lantern.State.RAISED, Lantern.LIGHT_RADIUS], "hit after %d frames" % frames_held)
		play.close()

func test_leaving_the_room_leaves_no_light_behind(t) -> void:
	var room: Room = load(FIGHT).instantiate()
	t.root.add_child(room)
	t.current_scene = room
	_hold(&"raise_lantern", false)
	await t.physics_frame
	_hold(&"raise_lantern", true)
	for i in 20:
		await t.physics_frame
	t.eq(room.light.radius, Lantern.LIGHT_RADIUS, "raised")
	_hold(&"leave_room", true)
	while t.current_scene == null or t.current_scene.scene_file_path != RoomList.SCENE:
		await t.physics_frame
	_hold(&"leave_room", false)
	t.current_scene.free()
	var play := RoomPlay.new(t, PLAIN)
	await play.wait(30)
	t.eq(_is_free(play) + [play.hero.lantern.shown_radius], [true, true, true, 0.0], "dark in the next room, with the button still held")
	play.close()

func test_the_lift_reads_well(t) -> void:
	var play := RoomPlay.new(t, PLAIN)
	await play.wait(3)
	var body: Node3D = play.hero.find_child("Body", true, false)
	_hold(&"raise_lantern", true)
	var heights: Array[float] = []
	var leans: Array[float] = []
	for i in 60:
		await t.physics_frame
		heights.append(_in_hand(play).y)
		leans.append(rad_to_deg(atan2(body.global_basis.y.dot(play.hero.global_basis.z), body.global_basis.y.y)))
	t.eq(heights[4] - heights[0] < 0.35 * (heights[-1] - heights[0]), true, "starts heavily, %s" % [heights.slice(0, 5)])
	t.eq(heights.max() > heights[-1] + 0.03 and heights.max() < heights[-1] + 0.25, true, "swings up a little past its place, %s over %s" % [heights.max(), heights[-1]])
	t.eq(absf(heights[-1] - heights[-10]) < 0.005, true, "then holds still")
	t.eq(leans.min() < -2.0 and leans[-1] > 3.0, true, "bends into it, then stands proudly, %s to %s degrees" % [leans.min(), leans[-1]])
	_hold(&"raise_lantern", false)
	var settled := 0
	for i in 40:
		await t.physics_frame
		if _in_hand(play).distance_to(Lantern.CARRY_OFFSET) > 0.05:
			settled = i
	t.eq(settled < 24, true, "down again after %d frames" % settled)
	play.close()

func test_aiming_works_right_after_lowering(t) -> void:
	var play := RoomPlay.new(t, PLAIN)
	await play.wait(3)
	await play.raise_lantern()
	_hold(&"raise_lantern", false)
	await play.wait(1)
	_hold(&"throw", true)
	await play.wait(4)
	t.eq(play.hero.landing_marker.visible, true, "aims at once")
	_hold(&"throw", false)
	play.close()
