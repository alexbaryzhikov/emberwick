extends RefCounted

const POINTER_DISTANCE := 4.0

static func move_to(viewport: Viewport, spot: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	_send(viewport, event, spot)

static func press(viewport: Viewport, spot: Vector2, button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	_send(viewport, event, spot)

static func center(viewport: Viewport) -> void:
	move_to(viewport, viewport.get_visible_rect().get_center())

static func point_at(hero: Player, point: Vector3) -> void:
	move_to(hero.get_viewport(), hero.camera.unproject_position(point))

static func face(hero: Player, direction: Vector3) -> void:
	point_at(hero, hero.global_position + (direction * Vector3(1, 0, 1)).normalized() * POINTER_DISTANCE)

static func ground_point(hero: Player, spot: Vector2) -> Vector3:
	var ground := Plane(Vector3.UP, hero.global_position.y)
	return ground.intersects_ray(hero.camera.project_ray_origin(spot), hero.camera.project_ray_normal(spot))

static func _send(viewport: Viewport, event: InputEventMouse, spot: Vector2) -> void:
	event.position = viewport.get_final_transform() * spot
	event.global_position = event.position
	if viewport is Window:
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	else:
		viewport.push_input(event)
