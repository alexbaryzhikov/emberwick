class_name Room
extends Node3D

@export var exit: Area3D
@export var result: Label

var light := LightField.new()
var elapsed := 0.0

var _finished := false

func _ready() -> void:
	for node in find_children("*", "", true, false):
		if "light" in node:
			node.light = light
	if exit:
		exit.body_entered.connect(_finish)

func _physics_process(delta: float) -> void:
	if not _finished:
		elapsed += delta

func restart() -> void:
	propagate_call(&"reset_to_start")
	elapsed = 0.0
	_finished = false
	if result:
		result.hide()

func _finish(_hero: Node3D) -> void:
	if _finished:
		return
	_finished = true
	var seconds := int(elapsed)
	result.text = "done\n%d:%02d" % [seconds / 60, seconds % 60]
	result.show()
