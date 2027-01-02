class_name TurnSpeedSlider
extends HSlider

static var chosen_degrees := 0.0

@export var hero: Player
@export var caption: Label

func _ready() -> void:
	if chosen_degrees > 0.0:
		hero.move_turn_rate = deg_to_rad(chosen_degrees)
	set_value_no_signal(rad_to_deg(hero.move_turn_rate))
	_show_value()
	value_changed.connect(_choose)

func _choose(degrees: float) -> void:
	chosen_degrees = degrees
	hero.move_turn_rate = deg_to_rad(degrees)
	_show_value()

func _show_value() -> void:
	caption.text = "Turn speed: %d" % roundi(value)
