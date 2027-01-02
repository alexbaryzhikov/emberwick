extends RefCounted

const Mouse := preload("res://tests/mouse.gd")
const PUZZLE := "res://rooms/harbour_puzzle.tscn"
const FIGHT := "res://rooms/first_fight.tscn"
const WINDOWS: Array[Vector2i] = [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(1024, 768), Vector2i(960, 540), Vector2i(2560, 1080)]
const SMALLEST_FONT := 24
const ACTIONS: Array[StringName] = [&"list_up", &"list_down", &"list_start", &"throw", &"leave_room", &"restart_room"]

func _open_list(t) -> RoomList:
	RoomList.times.clear()
	RoomList.last_room = ""
	return await _open(t, RoomList.SCENE)

func _open(t, path: String) -> Node:
	var scene: Node = load(path).instantiate()
	t.root.add_child(scene)
	t.current_scene = scene
	await _wait(t, 3)
	return scene

func _close(t) -> void:
	_press_space(false)
	for action in ACTIONS:
		Input.action_release(action)
	t.current_scene.free()

func _press_space(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_SPACE
	event.physical_keycode = KEY_SPACE
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _row_spot(list: RoomList, path: String) -> Vector2:
	var rows := list.puzzle_rows.get_children() + list.fight_rows.get_children()
	var index := (RoomList.PUZZLES.values() + RoomList.FIGHTS.values()).find(path)
	return rows[index].get_global_rect().get_center()

func _click(t, spot: Vector2, held_frames: int) -> void:
	Mouse.press(t.root, spot, MOUSE_BUTTON_LEFT, true)
	await _wait(t, held_frames)
	Mouse.press(t.root, spot, MOUSE_BUTTON_LEFT, false)

func _wait(t, frames: int) -> void:
	for i in frames:
		await t.physics_frame

func _tap(t, action: StringName) -> void:
	Input.action_press(action)
	await _wait(t, 2)
	Input.action_release(action)
	await _wait(t, 2)

func _path(t) -> String:
	return t.current_scene.scene_file_path if t.current_scene else ""

func _has_event(action: StringName, type: Variant) -> bool:
	return InputMap.action_get_events(action).any(func(event): return is_instance_of(event, type))

func test_the_game_opens_on_the_list(t) -> void:
	t.eq(ProjectSettings.get_setting("application/run/main_scene"), RoomList.SCENE, "main scene")
	var list := await _open_list(t)
	t.eq(list.selected_room(), PUZZLE, "starts on the first puzzle")
	_close(t)

func test_lists_every_room_once(t) -> void:
	t.eq(RoomList.PUZZLES.values()[0], PUZZLE, "first puzzle")
	t.eq(RoomList.FIGHTS.values()[0], FIGHT, "first fight")
	var listed := RoomList.PUZZLES.values() + RoomList.FIGHTS.values()
	var files := Array(DirAccess.get_files_at("res://rooms")).filter(func(file): return file.ends_with(".tscn") and file != "room_base.tscn")
	var paths := files.map(func(file): return "res://rooms/" + file)
	listed.sort()
	paths.sort()
	t.eq(listed, paths, "rooms on disk")
	for path in listed:
		var room := load(path).instantiate() as Room
		t.eq(room != null and room.exit != null and room.result != null, true, "%s is a room with an exit" % path)
		room.free()

func test_up_and_down_go_through_all_rooms(t) -> void:
	var list := await _open_list(t)
	var rooms := RoomList.PUZZLES.values() + RoomList.FIGHTS.values()
	for path in rooms:
		t.eq(list.selected_room(), path, "going down")
		await _tap(t, &"list_down")
	t.eq(list.selected_room(), rooms[0], "down from the last is the first")
	await _tap(t, &"list_up")
	t.eq(list.selected_room(), rooms[-1], "up from the first is the last")
	_close(t)

func test_every_control_works_on_keyboard_and_gamepad(t) -> void:
	for action in ACTIONS:
		t.eq(InputMap.has_action(action), true, "%s exists" % action)
		if InputMap.has_action(action):
			t.eq(_has_event(action, InputEventKey), true, "%s on the keyboard" % action)
			t.eq(_has_event(action, InputEventJoypadButton), true, "%s on a gamepad" % action)

func _resize(t, size: Vector2i) -> void:
	t.root.size = size
	await _wait(t, 3)

func _scale(size: Vector2i) -> float:
	return minf(size.x / 1920.0, size.y / 1080.0)

func _drawn(t, control: Control) -> Rect2:
	return t.root.get_final_transform() * control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)

func _check_fits(t, control: Control, size: Vector2i) -> void:
	var drawn := _drawn(t, control)
	t.eq(Rect2(Vector2.ZERO, size).encloses(drawn), true, "%s: %s is at %s" % [size, control.name, drawn])

func test_the_list_fits_in_every_window(t) -> void:
	t.eq(RoomList.PUZZLES.size() + RoomList.FIGHTS.size(), 12, "rooms")
	for size in WINDOWS:
		await _resize(t, size)
		var list := await _open_list(t)
		var labels := list.find_children("*", "Label", true, false)
		t.eq(labels.size() > 36, true, "%d texts" % labels.size())
		for label: Label in labels:
			_check_fits(t, label, size)
			var drawn_scale: float = t.root.get_final_transform().get_scale().y
			t.eq(label.get_theme_font_size(&"font_size") * drawn_scale >= SMALLEST_FONT * _scale(size) - 0.01, true, "%s: '%s' is large enough" % [size, label.text])
		_close(t)
	await _resize(t, WINDOWS[0])

func test_room_text_fits_in_every_window(t) -> void:
	for size in WINDOWS:
		await _resize(t, size)
		var room: Room = await _open(t, FIGHT)
		room.elapsed = 600.0
		room._finish(null)
		await _wait(t, 2)
		_check_fits(t, room.result, size)
		_check_fits(t, room.get_node("Overlay/HeartPanel"), size)
		var panel := _drawn(t, room.get_node("Overlay/HeartPanel"))
		t.eq(absf(panel.size.x - 216.0 * _scale(size)) < 1.0, true, "%s: hearts shrink with the window, to %s" % [size, panel.size])
		_close(t)
	await _resize(t, WINDOWS[0])

func test_throw_starts_the_chosen_room_and_throws_nothing(t) -> void:
	for held_frames in [0, 1, 40]:
		var list := await _open_list(t)
		while list.selected_room() != FIGHT:
			await _tap(t, &"list_down")
		_press_space(true)
		await _wait(t, held_frames)
		if held_frames == 0:
			_press_space(false)
		while _path(t) != FIGHT:
			await t.physics_frame
		var lantern: Lantern = t.current_scene.get_node("Lantern")
		var marker: Node3D = t.current_scene.get_node("Hero/LandingMarker")
		for i in 60:
			if i == 30:
				_press_space(false)
			await t.physics_frame
			t.eq([lantern.state, marker.visible], [Lantern.State.CARRIED, false], "held %d frames, frame %d in the room" % [held_frames, i])
		await _tap(t, &"throw")
		await _wait(t, 10)
		t.eq(lantern.state, Lantern.State.FLYING, "a new press throws")
		_close(t)

func test_hovering_a_room_chooses_it(t) -> void:
	var list := await _open_list(t)
	for path in RoomList.PUZZLES.values() + RoomList.FIGHTS.values():
		Mouse.move_to(t.root, _row_spot(list, path))
		await _wait(t, 1)
		t.eq(list.selected_room(), path, "under the cursor")
	Mouse.move_to(t.root, Vector2(20, 20))
	await _wait(t, 1)
	t.eq(list.selected_room(), RoomList.FIGHTS.values()[-1], "moving off the list keeps it")
	await _tap(t, &"list_up")
	t.eq(list.selected_room(), RoomList.FIGHTS.values()[-2], "the keys go on from there")
	_close(t)

func test_a_resting_cursor_does_not_choose(t) -> void:
	var list := await _open_list(t)
	Mouse.move_to(t.root, _row_spot(list, FIGHT))
	t.current_scene.free()
	RoomList.last_room = PUZZLE
	list = await _open(t, RoomList.SCENE)
	await _wait(t, 10)
	t.eq(list.selected_room(), PUZZLE, "the last room stays chosen")
	await _tap(t, &"list_down")
	await _wait(t, 10)
	t.eq(list.selected_room(), RoomList.PUZZLES.values()[1], "and the keys still choose")
	_close(t)

func test_clicking_a_room_starts_it_and_throws_nothing(t) -> void:
	for held_frames in [0, 1, 40]:
		for path in [PUZZLE, FIGHT]:
			var list := await _open_list(t)
			var spot := _row_spot(list, path)
			_click(t, spot, held_frames)
			while _path(t) != path:
				await t.physics_frame
			var lantern: Lantern = t.current_scene.get_node("Lantern")
			var marker: Node3D = t.current_scene.get_node("Hero/LandingMarker")
			for i in 60:
				await t.physics_frame
				t.eq([lantern.state, marker.visible], [Lantern.State.CARRIED, false], "held %d frames, frame %d in the room" % [held_frames, i])
			_click(t, spot, 2)
			await _wait(t, 12)
			t.eq(lantern.state, Lantern.State.FLYING, "a new click throws")
			_close(t)

func test_a_room_started_on_a_gamepad_ignores_the_cursor(t) -> void:
	for uses_gamepad in [true, false]:
		await _open_list(t)
		Mouse.move_to(t.root, Vector2(1700, 200))
		if uses_gamepad:
			for pressed in [true, false]:
				var event := InputEventJoypadButton.new()
				event.button_index = JOY_BUTTON_A
				event.pressed = pressed
				Input.parse_input_event(event)
				Input.flush_buffered_events()
				await _wait(t, 2)
		else:
			_press_space(true)
		while _path(t) != PUZZLE:
			await t.physics_frame
		await _wait(t, 5)
		var start: Transform3D = t.current_scene.get_node("Hero")._start
		var turned := rad_to_deg((-t.current_scene.get_node("Hero").global_basis.z).angle_to(-start.basis.z))
		t.eq(turned < 0.1, uses_gamepad, "gamepad %s: turned %s degrees to the cursor" % [uses_gamepad, turned])
		_close(t)

func test_clicking_beside_the_rooms_starts_nothing(t) -> void:
	var list := await _open_list(t)
	_click(t, Vector2(20, 20), 2)
	await _wait(t, 20)
	t.eq([_path(t), list.selected_room()], [RoomList.SCENE, PUZZLE], "still in the list")
	_close(t)

func test_leaving_a_room_starts_nothing(t) -> void:
	for held_first in [true, false]:
		await _open(t, FIGHT)
		if held_first:
			_press_space(true)
			await _wait(t, 10)
		Input.action_press(&"leave_room")
		_press_space(true)
		while _path(t) != RoomList.SCENE:
			await t.physics_frame
		for i in 40:
			if i == 20:
				_press_space(false)
				Input.action_release(&"leave_room")
			await t.physics_frame
			t.eq(_path(t), RoomList.SCENE, "stays in the list, frame %d" % i)
		t.eq(t.current_scene.selected_room(), FIGHT, "the room is still chosen")
		_close(t)

func test_finishing_returns_to_the_list_with_the_time(t) -> void:
	await _open_list(t)
	await _tap(t, &"list_down")
	t.current_scene.free()
	var room: Room = await _open(t, FIGHT)
	room.elapsed = 83.0
	room._finish(null)
	await _wait(t, 80)
	t.eq([_path(t), room.result.visible, room.result.text], [FIGHT, true, "done\n1:23"], "shows the result for a moment")
	await _wait(t, 20)
	t.eq(_path(t), RoomList.SCENE, "then the list")
	var list: RoomList = t.current_scene
	t.eq(list.selected_room(), FIGHT, "the room is still chosen")
	t.eq(list.shown_time(FIGHT), "1:23", "its time")
	t.eq(list.shown_time(PUZZLE), "", "no time for the other")
	_close(t)

func test_restart_button_restarts_the_room(t) -> void:
	var room: Room = await _open(t, PUZZLE)
	var hero: Player = room.get_node("Hero")
	var start := hero.global_position
	hero.global_position += Vector3(0, 0, 2)
	room.elapsed = 50.0
	await _tap(t, &"restart_room")
	t.eq(hero.global_position.distance_to(start) < 0.05, true, "hero is at the start")
	t.eq(room.elapsed < 0.2, true, "time starts over")
	t.eq(t.current_scene == room, true, "same room")
	_close(t)
