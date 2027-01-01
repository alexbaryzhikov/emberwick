class_name Room
extends Node3D

var light := LightField.new()

func _ready() -> void:
	for node in find_children("*", "", true, false):
		if "light" in node:
			node.light = light

func restart() -> void:
	propagate_call(&"reset_to_start")
