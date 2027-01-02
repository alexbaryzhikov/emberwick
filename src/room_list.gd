class_name RoomList
extends Control

const SCENE := "res://src/room_list.tscn"
const PUZZLES: Dictionary[String, String] = {
	"Harbour gate": "res://rooms/harbour_puzzle.tscn",
	"Airlock": "res://rooms/airlock.tscn",
	"Islands": "res://rooms/islands.tscn",
	"Good dark": "res://rooms/good_dark.tscn",
	"Through the gap": "res://rooms/through_the_gap.tscn",
	"Narrow reach": "res://rooms/narrow_reach.tscn",
}
const FIGHTS: Dictionary[String, String] = {
	"First fight": "res://rooms/first_fight.tscn",
	"Ring": "res://rooms/ring.tscn",
	"Vanishing cover": "res://rooms/vanishing_cover.tscn",
	"Alley": "res://rooms/alley.tscn",
	"Broken pier": "res://rooms/broken_pier.tscn",
	"Great square": "res://rooms/great_square.tscn",
}
const ROW_SIZE := Vector2(760, 44)
const FONT_SIZE := 30
const CHOSEN := Color("dfe8e4")
const OTHER := Color("7f918d")

static var last_room := ""
static var times: Dictionary[String, float] = {}

@export var puzzle_rows: Container
@export var fight_rows: Container

var _paths: Array[String] = []
var _rows: Array[Control] = []
var _selected := 0
var _is_row_clicked := false

static func format_time(seconds: float) -> String:
	return "%d:%02d" % [int(seconds) / 60, int(seconds) % 60]

func _ready() -> void:
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	_add_rows(PUZZLES, puzzle_rows)
	_add_rows(FIGHTS, fight_rows)
	_select(maxi(_paths.find(last_room), 0))

func _input(event: InputEvent) -> void:
	Player.notice_device(event)

func _physics_process(_delta: float) -> void:
	if Input.is_action_just_pressed("list_up"):
		_select(_selected - 1)
	if Input.is_action_just_pressed("list_down"):
		_select(_selected + 1)
	if Input.is_action_just_pressed("list_start") or (_is_row_clicked and Input.is_action_just_pressed("throw")):
		get_tree().change_scene_to_file(selected_room())

func selected_room() -> String:
	return _paths[_selected]

func shown_time(path: String) -> String:
	return format_time(times[path]) if path in times else ""

func _select(index: int) -> void:
	_selected = posmod(index, _paths.size())
	for i in _rows.size():
		_rows[i].modulate = CHOSEN if i == _selected else OTHER
		_rows[i].get_node("Cursor").text = ">" if i == _selected else ""

func _point_at_row(event: InputEvent, index: int) -> void:
	if event is InputEventMouse:
		_select(index)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_is_row_clicked = true

func _add_rows(rooms: Dictionary[String, String], parent: Container) -> void:
	for title in rooms:
		var row := HBoxContainer.new()
		row.custom_minimum_size = ROW_SIZE
		row.add_child(_create_label("Cursor", "", 40))
		row.add_child(_create_label("Title", title, 560))
		row.add_child(_create_label("Time", shown_time(rooms[title]), 120))
		row.gui_input.connect(_point_at_row.bind(_rows.size()))
		parent.add_child(row)
		_paths.append(rooms[title])
		_rows.append(row)

func _create_label(label_name: String, text: String, width: float) -> Label:
	var label := Label.new()
	label.name = label_name
	label.text = text
	label.custom_minimum_size.x = width
	label.add_theme_font_size_override(&"font_size", FONT_SIZE)
	return label
