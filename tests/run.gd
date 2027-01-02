extends SceneTree

class ErrorCounter extends Logger:
	var count := 0
	func _log_error(_function, _file, _line, _code, _rationale, _editor_notify, error_type, _backtraces) -> void:
		if error_type != ERROR_TYPE_WARNING:
			count += 1

const Mouse := preload("res://tests/mouse.gd")
const FRAME_LIMIT := 1200
const SCREEN := Vector2i(1920, 1080)
var failures := 0
var checks := 0
var finished := false
var errors := ErrorCounter.new()

func eq(actual, expected, label := "") -> void:
	checks += 1
	if actual != expected:
		failures += 1
		printerr("FAIL %s: got %s, expected %s" % [label, actual, expected])

func _run(suite: Object, method: String) -> void:
	finished = false
	Mouse.center(root)
	await suite.call(method, self)
	finished = true

func _initialize() -> void:
	OS.add_logger(errors)
	await process_frame
	root.size = SCREEN
	var count := 0
	for file in DirAccess.get_files_at("res://tests"):
		if not (file.begins_with("test_") and file.ends_with(".gd")):
			continue
		var script: GDScript = load("res://tests/" + file)
		if script == null or not script.can_instantiate():
			failures += 1
			printerr("FAIL %s: does not compile" % file)
			continue
		var suite = script.new()
		var frame_limit: int = script.get_script_constant_map().get("FRAME_LIMIT", FRAME_LIMIT)
		for m in suite.get_method_list():
			if not m.name.begins_with("test_"):
				continue
			count += 1
			var errors_before := errors.count
			var checks_before := checks
			var frames := 0
			_run(suite, m.name)
			while not finished and errors.count == errors_before and frames < frame_limit:
				await physics_frame
				frames += 1
			if errors.count > errors_before or not finished or checks == checks_before:
				failures += 1
				printerr("FAIL %s: crashed, timed out or checked nothing" % m.name)
	print("%d tests, %d failures" % [count, failures])
	quit(1 if failures or count == 0 else 0)
