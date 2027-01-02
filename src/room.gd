class_name Room
extends Node3D

const RESULT_SECONDS := 1.5

@export var exit: Area3D
@export var result: Label
@export var gate: StaticBody3D
@export_file("*.tscn") var next_room: String

var light := LightField.new()
var grids: Dictionary[int, WalkGrid]
var elapsed := 0.0

var _finished := false
var _finished_seconds := 0.0
var _walkers: Array[GreyWalker]

@onready var _gate_layer := gate.collision_layer if gate else 0

func _ready() -> void:
	for node in find_children("*", "", true, false):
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
	if not _finished:
		elapsed += delta
		return
	_finished_seconds += delta
	if next_room and _finished_seconds >= RESULT_SECONDS and get_tree().current_scene == self:
		get_tree().change_scene_to_file(next_room)

func restart() -> void:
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
	var seconds := int(elapsed)
	result.text = "done\n%d:%02d" % [seconds / 60, seconds % 60]
	result.show()
