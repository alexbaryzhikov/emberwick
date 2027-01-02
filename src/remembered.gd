class_name Remembered
extends StaticBody3D

const SWEEP_SECONDS := 0.25
const RIM_WIDTH := 0.15
const STEP_UP := 0.12
const HERO_LAYER := 2
const PLACE_LAYER := 8

static var _shared_material := _create_material()

@export var mode: LightField.Mode

var light: LightField
var solid: bool:
	get:
		return _solid
var reach: float:
	get:
		return _reach

var _solid: bool
var _reach: float
var _sweep: float
var _meshes: Array[MeshInstance3D]
@onready var _solid_layer := collision_layer

static func _create_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = preload("res://src/remembered.gdshader")
	material.set_shader_parameter(&"rim_width", RIM_WIDTH)
	return material

func _ready() -> void:
	process_physics_priority = 1
	_meshes.assign(find_children("*", "MeshInstance3D", true, false))
	for mesh in _meshes:
		mesh.material_override = _shared_material
		mesh.set_instance_shader_parameter(&"past_only", mode == LightField.Mode.PAST_ONLY)
	reset_to_start()

func reset_to_start() -> void:
	_set_solid(mode != LightField.Mode.PAST_ONLY)
	_sweep = 0.0
	_set_reach(0.0)

func _physics_process(delta: float) -> void:
	var exists := light.exists(mode, global_position)
	if exists != _solid and not (exists and _is_hero_inside()):
		_set_solid(exists)
	_sweep = move_toward(_sweep, 1.0 if _is_swept_by_light() else 0.0, delta / SWEEP_SECONDS)
	_set_reach(_sweep * (_farthest_corner() + RIM_WIDTH))

func _is_swept_by_light() -> bool:
	return _solid == (mode == LightField.Mode.PAST_ONLY)

func _set_solid(value: bool) -> void:
	_solid = value
	collision_layer = PLACE_LAYER | (_solid_layer if value else 0)

func _set_reach(value: float) -> void:
	_reach = value
	for mesh in _meshes:
		mesh.set_instance_shader_parameter(&"reach", value)

func _farthest_corner() -> float:
	var farthest := 0.0
	for mesh in _meshes:
		var box := mesh.get_aabb()
		for i in 8:
			farthest = maxf(farthest, light.position.distance_to(mesh.global_transform * box.get_endpoint(i)))
	return farthest

func _is_hero_inside() -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = HERO_LAYER
	for collision: CollisionShape3D in find_children("*", "CollisionShape3D", false, false):
		query.shape = collision.shape
		query.transform = collision.global_transform.translated(Vector3.DOWN * STEP_UP)
		if not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			return true
	return false
