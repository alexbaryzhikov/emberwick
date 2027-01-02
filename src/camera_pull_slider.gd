class_name CameraPullSlider
extends HSlider

static var chosen_percent := -1.0

@export var hero: Player
@export var caption: Label

func _ready() -> void:
	if chosen_percent >= 0.0:
		hero.camera_lean = chosen_percent / 100.0
	set_value_no_signal(hero.camera_lean * 100.0)
	_show_value()
	value_changed.connect(_choose)

func _choose(percent: float) -> void:
	chosen_percent = percent
	hero.camera_lean = percent / 100.0
	_show_value()

func _show_value() -> void:
	caption.text = "Camera pull: %d%%" % roundi(value)
