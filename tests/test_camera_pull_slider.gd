extends RefCounted

const Mouse := preload("res://tests/mouse.gd")
const ROOM := "res://rooms/first_fight.tscn"
const OTHER_ROOM := "res://rooms/airlock.tscn"
const WINDOWS: Array[Vector2i] = [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(1024, 768), Vector2i(960, 540), Vector2i(2560, 1080)]
const ASIDE := Vector2(1500, 300)

func _open(t, path: String) -> Room:
	var room: Room = load(path).instantiate()
	t.root.add_child(room)
	await _wait(t, 3)
	return room

func _close(t, room: Room) -> void:
	CameraPullSlider.chosen_percent = -1.0
	room.free()
	await _wait(t, 1)

func _wait(t, frames: int) -> void:
	for i in frames:
		await t.physics_frame

func _panel(room: Room) -> Control:
	return room.get_node("Settings/CameraPull")

func _slider(room: Room) -> CameraPullSlider:
	return room.get_node("Settings/CameraPull/Slider")

func _hero(room: Room) -> Player:
	return room.get_node("Hero")

func _spot_on(slider: CameraPullSlider, along: float) -> Vector2:
	return slider.global_position + Vector2(clampf(slider.size.x * along, 1.0, slider.size.x - 1.0), slider.size.y / 2.0)

func _press(t, spot: Vector2, button: MouseButton, frames: int) -> void:
	Mouse.move_to(t.root, spot)
	await _wait(t, 1)
	Mouse.press(t.root, spot, button, true)
	await _wait(t, frames)
	Mouse.press(t.root, spot, button, false)
	await _wait(t, 1)

func _lean(hero: Player) -> Vector3:
	return hero.camera.global_position - hero.camera.global_basis.z * Player.CAMERA_DISTANCE - hero.global_position

func test_starts_at_the_built_in_pull(t) -> void:
	CameraPullSlider.chosen_percent = -1.0
	var built_in := Player.new()
	var room := await _open(t, ROOM)
	t.eq(_hero(room).camera_lean, built_in.camera_lean, "the hero's own value is untouched")
	t.eq(roundi(_slider(room).value), roundi(built_in.camera_lean * 100.0), "the slider shows it")
	t.eq(_slider(room).caption.text, "Camera pull: %d%%" % roundi(built_in.camera_lean * 100.0), "so does the text")
	built_in.free()
	await _close(t, room)

func test_every_room_has_the_slider(t) -> void:
	for path in RoomList.PUZZLES.values() + RoomList.FIGHTS.values():
		var room: Room = load(path).instantiate()
		t.eq(room.has_node("Settings/CameraPull/Slider"), true, path)
		room.free()

func test_clicking_it_changes_how_far_the_view_leans(t) -> void:
	var room := await _open(t, ROOM)
	var slider := _slider(room)
	var hero := _hero(room)
	Mouse.move_to(t.root, ASIDE)
	await _wait(t, 120)
	var full := _lean(hero).length()
	for share in [0.0, 1.0]:
		await _press(t, _spot_on(slider, share), MOUSE_BUTTON_LEFT, 2)
		t.eq(slider.value, slider.max_value * share, "value")
		t.eq(slider.caption.text, "Camera pull: %d%%" % roundi(slider.max_value * share), "text")
		Mouse.move_to(t.root, ASIDE)
		await _wait(t, 120)
		t.eq(absf(_lean(hero).length() - full * share) < 0.01, true, "leans %s of %s m at %s" % [_lean(hero).length(), full, slider.value])
	await _close(t, room)

func test_clicking_the_panel_never_throws_or_lifts(t) -> void:
	var room := await _open(t, ROOM)
	var hero := _hero(room)
	for spot in [_spot_on(_slider(room), 0.5), _panel(room).global_position + Vector2(6, 6), _panel(room).get_node("Caption").get_global_rect().get_center()]:
		for button in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			await _press(t, spot, button, 20)
			await _wait(t, 10)
			t.eq([hero.lantern.state, hero.landing_marker.visible, room.light.radius], [Lantern.State.CARRIED, false, 0.0], "button %d at %s" % [button, spot])
	await _press(t, ASIDE, MOUSE_BUTTON_LEFT, 5)
	await _wait(t, 8)
	t.eq(hero.lantern.state, Lantern.State.FLYING, "a click beside it throws")
	await _close(t, room)

func test_other_buttons_still_throw_while_the_cursor_rests_on_it(t) -> void:
	var room := await _open(t, ROOM)
	Mouse.move_to(t.root, _spot_on(_slider(room), 0.5))
	await _wait(t, 2)
	Input.action_press(&"throw")
	await _wait(t, 5)
	Input.action_release(&"throw")
	await _wait(t, 8)
	t.eq(_hero(room).lantern.state, Lantern.State.FLYING, "thrown")
	await _close(t, room)

func test_the_choice_stays_through_restarts_and_other_rooms(t) -> void:
	var room := await _open(t, ROOM)
	_slider(room).value = 15
	room.restart()
	t.eq(_hero(room).camera_lean, 0.15, "after a restart")
	room.free()
	Mouse.move_to(t.root, ASIDE)
	var other := await _open(t, OTHER_ROOM)
	t.eq(_hero(other).camera_lean, 0.15, "in another room")
	t.eq(_slider(other).value, 15.0, "shown in another room")
	var at_start := _lean(_hero(other))
	await _wait(t, 60)
	t.eq(at_start.distance_to(_lean(_hero(other))) < 0.001, true, "the view opens with it, without gliding")
	await _close(t, other)

func test_playing_never_moves_it(t) -> void:
	var room := await _open(t, ROOM)
	var slider := _slider(room)
	await _press(t, _spot_on(slider, 0.5), MOUSE_BUTTON_LEFT, 2)
	var before := slider.value
	for key in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_TAB, KEY_A, KEY_D, KEY_SPACE]:
		for pressed in [true, false]:
			var event := InputEventKey.new()
			event.keycode = key
			event.physical_keycode = key
			event.pressed = pressed
			t.root.push_input(event)
		await _wait(t, 1)
	t.eq(slider.value, before, "after the game's keys")
	await _close(t, room)

func test_it_fits_in_every_window(t) -> void:
	for size in WINDOWS:
		t.root.size = size
		await _wait(t, 3)
		var room := await _open(t, ROOM)
		room._finish(null)
		await _wait(t, 1)
		var panel := _panel(room).get_global_rect()
		var drawn: Rect2 = t.root.get_final_transform() * panel
		t.eq(Rect2(Vector2.ZERO, size).encloses(drawn), true, "%s: at %s" % [size, drawn])
		t.eq(panel.intersects(room.get_node("Overlay/HeartPanel").get_global_rect()), false, "%s: clear of the hearts" % size)
		await _close(t, room)
	t.root.size = WINDOWS[0]
	await _wait(t, 3)
