extends RefCounted

const RoomPlay := preload("res://tests/room_play.gd")
const FightPlay := preload("res://tests/fight_play.gd")
const PUZZLE := "res://rooms/harbour_puzzle.tscn"
const FIGHT := "res://rooms/first_fight.tscn"
const PIER := "res://rooms/broken_pier.tscn"
const FOLDER := "user://playtest_recorder_test"
const EXTRA_ACTION := &"test_extra_action"
const FRAME_LIMIT := 2400

var t
var play
var recorder: PlaytestRecorder

func _open(runner, path: String, script: GDScript = RoomPlay) -> void:
	t = runner
	for i in 2:
		await t.physics_frame
	recorder = PlaytestRecorder.new()
	t.root.add_child(recorder)
	recorder.start(FOLDER)
	play = script.new(t, path)
	t.current_scene = play.room
	await play.wait(2)

func _close() -> Array:
	var path := recorder.path
	if is_instance_valid(play.room) and play.room.is_inside_tree():
		recorder.stop()
		play.close()
	elif t.current_scene:
		t.current_scene.free()
	recorder.free()
	var lines := _read(path)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(FOLDER)
	return lines

func _read(path: String) -> Array:
	return Array(FileAccess.get_file_as_string(path).strip_edges().split("\n")).map(func(line): return JSON.parse_string(line))

func _all(lines: Array, event: String) -> Array:
	return lines.filter(func(line): return line.e == event)

func _only(lines: Array, event: String) -> Dictionary:
	var found := _all(lines, event)
	t.eq(found.size(), 1, "lines about %s" % event)
	return found[0] if found else {}

func _ends(lines: Array) -> Array:
	return _all(lines, "attempt_end").map(func(line): return line.how)

func _column(lines: Array, name: String) -> Array:
	var index: int = lines[0].sample_columns.find(name)
	return _all(lines, "sample").map(func(line): return line.v[index])

func _written(spot: Vector3) -> Array:
	return JSON.parse_string(JSON.stringify(PlaytestFormat.point(spot), "", false))

func _tap(action: StringName) -> void:
	Input.action_press(action)
	await play.wait(2)
	Input.action_release(action)
	await play.wait(2)

func _note_frame(event: Signal) -> Array:
	var frames := []
	event.connect(func(): frames.append(float(Engine.get_physics_frames())))
	return frames

func test_records_only_a_normal_launch(runner) -> void:
	runner.eq(PlaytestRecorder.is_wanted(true, "macos", null), true, "normal launch")
	runner.eq(PlaytestRecorder.is_wanted(false, "windows", null), false, "exported game")
	runner.eq(PlaytestRecorder.is_wanted(true, "headless", null), false, "headless run")
	runner.eq(PlaytestRecorder.is_wanted(true, "macos", runner.get_script()), false, "scripted run")
	var own: PlaytestRecorder = runner.root.get_node("Playtest")
	runner.eq([own.path, own.is_physics_processing()], ["", false], "the game's own recorder during the tests")

func test_every_line_stands_on_its_own(runner) -> void:
	await _open(runner, PUZZLE)
	await play.push(Vector3.BACK, 20)
	var lines := _close()
	t.eq(lines.all(func(line): return line is Dictionary and line.has_all(["t", "f", "e"])), true, "all lines have time, frame and event")
	t.eq(lines.map(func(line): return line.e).slice(0, 4), ["session", "room", "attempt", "sample"], "first lines")
	t.eq(lines[-1].e, "session_end", "last line")
	t.eq(lines.all(func(line): return line.e in lines[0].legend), true, "every event is explained")
	var inside := lines.slice(2, -1)
	t.eq(inside.all(func(line): return line.a == 1.0), true, "lines name their attempt")
	t.eq([lines[0].format, lines[0].physics_ticks], [1.0, 60.0], "format and ticks")
	t.eq(lines[0].commit is String and lines[0].commit.length() >= 7, true, "commit %s" % lines[0].commit)
	for sample in _all(lines, "sample"):
		t.eq([sample.v.size(), sample.w.size()], [lines[0].sample_columns.size(), 0], "values per sample")
	t.eq(_all(lines, "sample").map(func(line): return line.f).all(func(frame): return int(frame - lines[2].f) % 6 == 0), true, "samples 10 times a second")

func test_the_header_holds_nothing_personal(runner) -> void:
	await _open(runner, PUZZLE)
	var text := JSON.stringify(_close())
	t.eq(text.contains(OS.get_environment("HOME")), false, "no home folder")
	t.eq(text.contains(OS.get_environment("USER")), false, "no user name")

func test_a_recording_is_readable_while_the_game_runs(runner) -> void:
	await _open(runner, PUZZLE)
	OS.delay_msec(PlaytestFile.FLUSH_MSEC)
	await play.wait(2)
	t.eq(_all(_read(recorder.path), "sample").size() > 0, true, "samples are on disk")
	_close()

func test_recordings_of_the_same_second_are_kept_apart(runner) -> void:
	await _open(runner, PUZZLE)
	var second := PlaytestFile.create(FOLDER)
	var third := PlaytestFile.create(FOLDER)
	t.eq([recorder.path, second.path, third.path].filter(func(path): return path.ends_with(".jsonl")).size(), 3, "files")
	t.eq(second.path != third.path and recorder.path != second.path, true, "different names")
	for file in [second, third]:
		file.close()
		DirAccess.remove_absolute(file.path)
	_close()

func test_restarting_by_button_begins_an_attempt(runner) -> void:
	await _open(runner, PUZZLE)
	await play.wait(20)
	var frames := _note_frame(play.room.restarted)
	await _tap(&"restart_room")
	var lines := _close()
	t.eq(_ends(lines), ["restarted", "quit"], "ends")
	t.eq(_all(lines, "attempt").map(func(line): return [line.a, line.try]), [[1.0, 1.0], [2.0, 2.0]], "attempts")
	t.eq(_all(lines, "room").size(), 1, "the layout is written once")
	var end: Dictionary = _all(lines, "attempt_end")[0]
	t.eq([end.f, _only(lines, "press").f, _all(lines, "attempt")[1].f], [frames[0], frames[0], frames[0]], "frames")
	t.eq(_only(lines, "press").a, 1.0, "the press belongs to the attempt it ended")
	t.eq(absf(end.seconds - (end.f - _all(lines, "attempt")[0].f) / 60.0) < 0.001, true, "%s s" % end.seconds)

func test_leaving_ends_the_attempt(runner) -> void:
	await _open(runner, PUZZLE)
	var frames := _note_frame(play.room.tree_exiting)
	await _tap(&"leave_room")
	var lines := _close()
	t.eq([_ends(lines), _only(lines, "attempt_end").f], [["left"], frames[0]], "end")
	t.eq(_only(lines, "scene").scene, RoomList.SCENE, "then the list")

func test_finishing_ends_the_attempt_once(runner) -> void:
	await _open(runner, PUZZLE)
	await play.wait(10)
	play.room._finish(null)
	await play.wait(120)
	var lines := _close()
	t.eq(_ends(lines), ["finished"], "ends")
	t.eq(_all(lines, "attempt").size(), 1, "attempts")
	t.eq(_only(lines, "scene").scene, RoomList.SCENE, "then the list")

func test_defeat_ends_the_attempt_and_names_the_walker(runner) -> void:
	await _open(runner, FIGHT, FightPlay)
	while play.hero.hearts == Player.MAX_HEARTS:
		await t.physics_frame
	var frame := Engine.get_physics_frames() - 1
	while play.hero.hearts < Player.MAX_HEARTS:
		await t.physics_frame
	await play.wait(3)
	var lines := _close()
	t.eq(_ends(lines), ["defeated", "quit"], "ends")
	var hurts := _all(lines, "hurt")
	t.eq(hurts.map(func(line): return line.hearts), [2.0, 1.0, 0.0], "hearts")
	t.eq(hurts.all(func(line): return line.by.size() == 1), true, "by one Walker: %s" % [hurts.map(func(line): return line.by)])
	t.eq(hurts[0].f, float(frame), "frame of the first hit")
	var hits := _all(lines, "walker").filter(func(line): return line.get("hit", false))
	t.eq(hits.map(func(line): return line.f), hurts.map(func(line): return line.f), "hits and hearts")
	t.eq(hits.all(func(line): return line.closest <= GreyWalker.TOUCH_DISTANCE), true, "touched")
	t.eq([_only(lines, "defeat").f, _all(lines, "attempt_end")[0].f], [hurts[2].f, hurts[2].f], "defeat and end")
	t.eq(_all(lines, "attempt")[1].f, hurts[2].f + 1, "the next attempt begins one frame later")

func test_a_throw_from_windup_to_catch(runner) -> void:
	await _open(runner, PIER, FightPlay)
	play.shut_out()
	var frames := {}
	var watch := func(): _note_lantern(frames)
	t.physics_frame.connect(watch)
	Input.action_press(&"throw")
	await play.wait(40)
	Input.action_release(&"throw")
	while play.hero.lantern.state != Lantern.State.LANDED:
		await t.physics_frame
	var landed: Vector3 = play.hero.lantern.global_position
	await play.wait(40)
	Input.action_press(&"throw")
	await play.wait(2)
	Input.action_release(&"throw")
	while play.hero.lantern.state != Lantern.State.CARRIED:
		await t.physics_frame
	await play.wait(3)
	t.physics_frame.disconnect(watch)
	var lines := _close()
	t.eq(_only(lines, "windup").throw, 1.0, "windup")
	t.eq(absf(_only(lines, "let_go").hold - 39.0 / 60.0) < 0.001, true, "held %s s" % _only(lines, "let_go").hold)
	t.eq(_only(lines, "throw").landing, _written(landed), "landing was foreseen")
	t.eq([_only(lines, "throw").ground, _only(lines, "throw").has("aimed")], [true, true], "ground and aim")
	t.eq(_only(lines, "land").at, _written(landed), "landed there")
	t.eq(_only(lines, "land").appeared.size() > 0, true, "lit %s" % [_only(lines, "land").appeared])
	t.eq(_only(lines, "recall").vanished, _only(lines, "land").appeared, "gone again")
	t.eq(absf(_only(lines, "recall").light_seconds - (_only(lines, "recall").f - _only(lines, "land").f) / 60.0) < 0.001, true, "light time")
	t.eq([_only(lines, "throw").f, _only(lines, "land").f, _only(lines, "recall").f, _only(lines, "catch").f], [Lantern.State.FLYING, Lantern.State.LANDED, Lantern.State.RETURNING, Lantern.State.CARRIED].map(func(state): return float(frames[state])), "frames")
	t.eq(_all(lines, "press").map(func(line): return line.actions), [["throw"], ["throw"]], "presses")

func _note_lantern(frames: Dictionary) -> void:
	var state: Lantern.State = play.hero.lantern.state
	if state != Lantern.State.CARRIED or not frames.is_empty():
		frames.get_or_add(state, Engine.get_physics_frames() - 1)

func test_a_throw_over_a_drop_turns_back(runner) -> void:
	await _open(runner, PIER)
	await play.face(Vector3.FORWARD)
	Input.action_press(&"throw")
	await play.wait(48)
	Input.action_release(&"throw")
	await play.wait(70)
	var lines := _close()
	t.eq(_only(lines, "throw").ground, false, "no ground")
	t.eq([_all(lines, "turn_back").size(), _all(lines, "land").size(), _all(lines, "catch").size()], [1, 0, 1], "turns back")

func test_a_fall_and_the_rescue(runner) -> void:
	await _open(runner, PIER)
	var safe: Vector3 = play.hero.global_position
	play.hero.global_position += Vector3(0, 0, -4)
	await play.wait(90)
	var lines := _close()
	t.eq(_only(lines, "rescued").to, _written(safe), "put back")
	t.eq(_only(lines, "fall").f < _only(lines, "rescued").f, true, "falls first")

func test_standing_still_writes_one_sample_a_second(runner) -> void:
	await _open(runner, PUZZLE)
	await play.wait(300)
	var lines := _close()
	t.eq(_all(lines, "sample").size() in [5, 6, 7], true, "%d samples in 5 s" % _all(lines, "sample").size())

func test_wakes_joins_and_the_exit(runner) -> void:
	await _open(runner, FIGHT, FightPlay)
	await play.wake_everyone()
	var lines := _close()
	t.eq(_all(lines, "woke").map(func(line): return line.left), [2.0, 1.0, 0.0], "left to wake")
	t.eq(_all(lines, "joined").size(), 2, "second wave")
	t.eq(_only(lines, "exit_open").f, _all(lines, "woke")[2].f, "the exit opens with the last")
	t.eq(_all(lines, "light_on").size() >= 3, true, "light that came without a landing")
	var first: Dictionary = _all(lines, "sample")[0]
	t.eq([first.w.size(), first.w[0].size()], [3, lines[0].walker_columns.size()], "a row per Walker")

func test_new_actions_and_states_need_no_change(runner) -> void:
	InputMap.add_action(EXTRA_ACTION)
	await _open(runner, PUZZLE)
	await _tap(EXTRA_ACTION)
	var later := PlaytestFormat.state_name({"CARRIED": 0, "HUNG": 7}, 7)
	t.eq([later, PlaytestFormat.state_name({"CARRIED": 0}, 9)], ["HUNG", "9"], "names come from the enum")
	recorder._lantern_states["state"] = Lantern.State.merged({"HUNG": 70})
	play.hero.lantern.state = 70
	await play.wait(8)
	play.hero.lantern.state = Lantern.State.CARRIED
	await play.wait(2)
	var lines := _close()
	InputMap.erase_action(EXTRA_ACTION)
	t.eq(EXTRA_ACTION in lines[0].actions, true, "listed in the header")
	t.eq(_only(lines, "press").actions, [String(EXTRA_ACTION)], "pressed")
	t.eq(_all(lines, "state").map(func(line): return [line.who, line.from, line.to]), [["lantern.state", "CARRIED", "HUNG"], ["lantern.state", "HUNG", "CARRIED"]], "changes by name")
	t.eq("HUNG" in _column(lines, "lantern.state"), true, "in the samples")

func test_the_layout_tells_solid_from_remembered(runner) -> void:
	await _open(runner, PIER)
	var room := _only(_close(), "room")
	var boxes := {}
	for box in room.boxes:
		boxes[box[0]] = box
	t.eq(boxes["Center"].slice(1), ["BOTH", 0.0, -4.0, 0.0, 5.5, 8.0, 5.5, 0.0], "an island")
	t.eq(boxes["NorthBridge1"].slice(1, 5), ["PAST_ONLY", -1.37, -0.15, -3.35], "a bridge")
	t.eq([room.title, room.gate != null, room.exit is Array], ["Broken pier", true, true], "title, gate and exit")

func test_focus(runner) -> void:
	await _open(runner, PUZZLE)
	recorder.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	recorder.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	t.eq(_all(_close(), "focus").map(func(line): return line.focused), [false, true], "focus")
