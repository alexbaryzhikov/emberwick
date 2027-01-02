extends RefCounted

const ROOM := "res://rooms/first_fight.tscn"
const OTHER_ROOM := "res://rooms/airlock.tscn"
const WINDOWS: Array[Vector2i] = [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(1024, 768), Vector2i(960, 540), Vector2i(2560, 1080)]

func _open(t, path: String) -> Room:
	var room: Room = load(path).instantiate()
	t.root.add_child(room)
	await _wait(t, 3)
	return room

func _wait(t, frames: int) -> void:
	for i in frames:
		await t.physics_frame

func _slider(room: Room) -> TurnSpeedSlider:
	return room.get_node("Settings/TurnSpeed/Slider")

func _hero(room: Room) -> Player:
	return room.get_node("Hero")

func _click(t, slider: TurnSpeedSlider, along: float) -> void:
	var place: Vector2 = t.root.get_final_transform() * slider.get_global_transform_with_canvas() * Vector2(clampf(slider.size.x * along, 1.0, slider.size.x - 1.0), slider.size.y / 2.0)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = place
		event.global_position = place
		t.root.push_input(event)
	await _wait(t, 1)

func _press_key(t, key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = pressed
		t.root.push_input(event)
	await _wait(t, 1)

func _degrees_in_ten_frames(t, hero: Player) -> float:
	var before := hero.rotation.y
	Input.action_press(&"move_left")
	await _wait(t, 10)
	Input.action_release(&"move_left")
	await _wait(t, 1)
	return rad_to_deg(angle_difference(before, hero.rotation.y))

func test_starts_at_the_built_in_speed(t) -> void:
	TurnSpeedSlider.chosen_degrees = 0.0
	var built_in := Player.new()
	var room := await _open(t, ROOM)
	t.eq(_hero(room).move_turn_rate, built_in.move_turn_rate, "the hero's own speed is untouched")
	t.eq(roundi(_slider(room).value), roundi(rad_to_deg(built_in.move_turn_rate)), "the slider shows it")
	t.eq(_slider(room).caption.text, "Turn speed: %d" % roundi(rad_to_deg(built_in.move_turn_rate)), "so does the text")
	room.free()
	built_in.free()

func test_every_room_has_the_slider(t) -> void:
	for path in RoomList.PUZZLES.values() + RoomList.FIGHTS.values():
		var room: Room = load(path).instantiate()
		t.eq(room.has_node("Settings/TurnSpeed/Slider"), true, path)
		room.free()

func test_clicking_it_changes_how_fast_he_turns(t) -> void:
	TurnSpeedSlider.chosen_degrees = 0.0
	var room := await _open(t, ROOM)
	var slider := _slider(room)
	for end in [[0.0, slider.min_value], [1.0, slider.max_value]]:
		await _click(t, slider, end[0])
		t.eq(slider.value, end[1], "value")
		t.eq(slider.caption.text, "Turn speed: %d" % end[1], "text")
		var turned := await _degrees_in_ten_frames(t, _hero(room))
		t.eq(absf(turned - end[1] / 6.0) < 0.1, true, "turned %s degrees at %s" % [turned, end[1]])
	TurnSpeedSlider.chosen_degrees = 0.0
	room.free()

func test_the_choice_stays_through_restarts_and_other_rooms(t) -> void:
	TurnSpeedSlider.chosen_degrees = 0.0
	var room := await _open(t, ROOM)
	_slider(room).value = 420
	room.restart()
	t.eq(roundi(rad_to_deg(_hero(room).move_turn_rate)), 420, "after a restart")
	room.free()
	var other := await _open(t, OTHER_ROOM)
	t.eq(roundi(rad_to_deg(_hero(other).move_turn_rate)), 420, "in another room")
	t.eq(_slider(other).value, 420.0, "shown in another room")
	TurnSpeedSlider.chosen_degrees = 0.0
	other.free()

func test_playing_never_moves_it(t) -> void:
	TurnSpeedSlider.chosen_degrees = 0.0
	var room := await _open(t, ROOM)
	var slider := _slider(room)
	await _click(t, slider, 0.5)
	var before := slider.value
	for key in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_TAB, KEY_LEFT, KEY_RIGHT, KEY_SPACE]:
		await _press_key(t, key)
	t.eq(slider.value, before, "after the game's keys")
	TurnSpeedSlider.chosen_degrees = 0.0
	room.free()

func test_it_fits_in_every_window(t) -> void:
	for size in WINDOWS:
		t.root.size = size
		await _wait(t, 3)
		var room := await _open(t, ROOM)
		var panel: Control = room.get_node("Settings/TurnSpeed")
		var drawn: Rect2 = t.root.get_final_transform() * panel.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, panel.size)
		t.eq(Rect2(Vector2.ZERO, size).encloses(drawn), true, "%s: at %s" % [size, drawn])
		t.eq(drawn.intersects(t.root.get_final_transform() * room.get_node("Overlay/HeartPanel").get_global_rect()), false, "%s: clear of the hearts" % size)
		room.free()
	t.root.size = WINDOWS[0]
	await _wait(t, 3)
