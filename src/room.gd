class_name Room
extends Node3D

signal finished
signal restarted

const RESULT_SECONDS := 1.5

@export var exit: Area3D
@export var result: Label
@export var gate: StaticBody3D

var light := LightField.new()
var grids: Dictionary[int, WalkGrid]
var elapsed := 0.0

var _finished := false
var _finished_seconds := 0.0
var _walkers: Array[GreyWalker]

@onready var _gate_layer := gate.collision_layer if gate else 0

func _ready() -> void:
	Input.set_default_cursor_shape(Input.CURSOR_CROSS)
	for node in find_children("*", "", true, false):
		if node is Control and not node.is_in_group(&"clickable"):
			node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if "light" in node:
			node.light = light
		if "grids" in node:
			node.grids = grids
		if node is Player:
			node.defeated.connect(restart, CONNECT_DEFERRED)
		if node is GreyWalker:
			_walkers.append(node)
			node.woke.connect(_update_exit)
	if exit:
		exit.body_entered.connect(_finish)
	_update_exit()

func _physics_process(delta: float) -> void:
	if Input.is_action_just_pressed("restart_room"):
		restart()
	if _finished:
		_finished_seconds += delta
	else:
		elapsed += delta
	if Input.is_action_just_pressed("leave_room") or _finished_seconds >= RESULT_SECONDS:
		_return_to_list()

func restart() -> void:
	restarted.emit()
	propagate_call(&"reset_to_start")
	elapsed = 0.0
	_finished = false
	_finished_seconds = 0.0
	if result:
		result.hide()
	_update_exit()

func _update_exit() -> void:
	var is_open := _walkers.all(func(walker: GreyWalker) -> bool: return walker.state == GreyWalker.State.AWAKE)
	if exit:
		exit.visible = is_open
		exit.monitoring = is_open
	if gate:
		gate.visible = not is_open
		gate.collision_layer = 0 if is_open else _gate_layer

func _finish(_hero: Node3D) -> void:
	if _finished:
		return
	_finished = true
	RoomList.times[scene_file_path] = elapsed
	finished.emit()
	result.text = "done\n" + RoomList.format_time(elapsed)
	result.show()

func _return_to_list() -> void:
	if get_tree().current_scene != self:
		return
	RoomList.last_room = scene_file_path
	get_tree().change_scene_to_file(RoomList.SCENE)
