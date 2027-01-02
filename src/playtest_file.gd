class_name PlaytestFile
extends RefCounted

const FLUSH_MSEC := 500

var path: String

var _file: FileAccess
var _flushed_msec := 0

static func create(folder: String) -> PlaytestFile:
	DirAccess.make_dir_recursive_absolute(folder)
	var base := folder.path_join(Time.get_datetime_string_from_system().replace("T", "_").replace(":", "-"))
	var created := PlaytestFile.new()
	created.path = base + ".jsonl"
	var copies := 1
	while FileAccess.file_exists(created.path):
		copies += 1
		created.path = "%s_%d.jsonl" % [base, copies]
	created._file = FileAccess.open(created.path, FileAccess.WRITE)
	return created if created._file else null

func write(line: Dictionary) -> void:
	_file.store_line(JSON.stringify(line, "", false))

func flush_when_due() -> void:
	if Time.get_ticks_msec() - _flushed_msec >= FLUSH_MSEC:
		flush()

func flush() -> void:
	_file.flush()
	_flushed_msec = Time.get_ticks_msec()

func close() -> void:
	_file.close()
