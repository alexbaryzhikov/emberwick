class_name PlaytestFormat
extends RefCounted

const VERSION := 1
const BUILT_IN_ACTIONS := "ui_"
const HERO_COLUMNS: Array[String] = ["x", "y", "z", "facing", "vx", "vy", "vz", "hearts"]
const LIGHT_COLUMNS: Array[String] = ["lantern_x", "lantern_y", "lantern_z", "light_x", "light_y", "light_z", "light_radius"]
const CURSOR_COLUMNS: Array[String] = ["cursor_x", "cursor_y", "cursor_ground_x", "cursor_ground_z"]
const WALKER_COLUMNS: Array[String] = ["x", "y", "z", "facing", "state", "dormant"]
const BOX_COLUMNS: Array[String] = ["name", "exists", "x", "y", "z", "size_x", "size_y", "size_z", "yaw"]
const LEGEND := {
	"t": "seconds since launch, by the clock",
	"f": "physics frame; divide differences by physics_ticks for game time",
	"a": "number of the attempt the line belongs to, counted over the whole recording",
	"e": "what the line is about, explained below",
	"units": "metres, seconds and degrees; y is up; facing 0 looks along -z, 90 along -x; points are [x, y, z]",
	"session": "first line: version, machine, input map, every state there is, and column names",
	"scene": "a scene that is no room opened, such as the room list",
	"room": "layout of a room, once per recording, before its first attempt; boxes follow box_columns; exists is BOTH for solid things, PAST_ONLY for things that are only there in the light, PRESENT_ONLY for things that are only there outside it",
	"attempt": "an attempt in a room began; try counts the attempts in that room; walkers gives the order of w in samples",
	"attempt_end": "how is finished, defeated, restarted, left or quit; seconds is game time",
	"sample": "v follows sample_columns, w holds one row per Walker and follows walker_columns; taken 10 times a second, left out while nothing changes, at least one a second",
	"press": "input actions that went down in this frame; one key can belong to several actions",
	"release": "input actions that went up in this frame",
	"state": "a state of the hero or the lantern changed, from and to by name",
	"windup": "the hero began to draw the lantern back; throw counts the throws of the attempt",
	"let_go": "the throw button was let go after hold seconds; the lantern leaves the hand a moment later",
	"windup_cancelled": "the windup ended without a throw",
	"throw": "the lantern left the hand; aimed is the marked spot before walls and resting spots, landing is where it will come down, ground is false over a drop",
	"land": "the lantern landed and its light came on; appeared and vanished name what switched, in_light the Walkers inside with their state",
	"turn_back": "the lantern turned around over a drop",
	"recall": "the lantern was called back after light_seconds of light",
	"catch": "the lantern is back in the hand",
	"light_on": "light came on without a landing",
	"light_off": "light went out without a recall",
	"switch": "things appeared or vanished in another frame than a landing or recall",
	"walker": "a Walker changed state; hero_distance is measured on the ground; after a lunge, closest is how near it came and hit tells whether it took a heart",
	"joined": "a dormant Walker joined the fight",
	"woke": "a Walker woke for good; left is how many are still to be woken",
	"hurt": "the hero lost a heart; by names the Walkers that touched him, empty if unknown",
	"defeat": "the last heart is gone",
	"fall": "the hero dropped below the ground; at is where he last stood",
	"rescued": "the hero was put back on safe ground at to",
	"exit_open": "the way out opened",
	"focus": "the window gained or lost focus; the game goes on without it",
	"session_end": "the game was closed normally; missing after a crash or a killed window",
}

static func describe_session() -> Dictionary:
	var window := DisplayServer.window_get_size()
	return {
		"format": VERSION,
		"date": Time.get_datetime_string_from_system(),
		"utc_offset_minutes": Time.get_time_zone_from_system().bias,
		"commit": _ask_git(["rev-parse", "--short", "HEAD"]),
		"uncommitted_changes": _has_uncommitted_changes(),
		"engine": Engine.get_version_info().string,
		"os": "%s %s" % [OS.get_name(), OS.get_version()],
		"window": [window.x, window.y],
		"refresh_rate": snappedf(DisplayServer.screen_get_refresh_rate(), 0.01),
		"vsync": DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED,
		"max_fps": Engine.max_fps,
		"physics_ticks": Engine.physics_ticks_per_second,
		"actions": _describe_actions(),
		"sample_columns": HERO_COLUMNS + state_columns("hero", Player) + state_columns("lantern", Lantern) + LIGHT_COLUMNS + CURSOR_COLUMNS,
		"walker_columns": WALKER_COLUMNS,
		"states": _describe_states("hero", Player).merged(_describe_states("lantern", Lantern)).merged(_describe_states("walker", GreyWalker)),
		"box_columns": BOX_COLUMNS,
		"light_radius": Lantern.LIGHT_RADIUS,
		"touch_distance": GreyWalker.TOUCH_DISTANCE,
		"legend": LEGEND,
	}

static func describe_room(room: Room) -> Dictionary:
	var boxes := []
	for shape: CollisionShape3D in room.find_children("*", "CollisionShape3D", true, false):
		if shape.get_parent() is StaticBody3D:
			boxes.append(_describe_box(room, shape))
	return {
		"room": room.scene_file_path,
		"title": title(room),
		"boxes": boxes,
		"rests": room.get_tree().get_nodes_in_group(&"lantern_rest").map(func(rest: Node3D) -> Array: return point(rest.global_position)),
		"exit": point(room.exit.global_position) if room.exit else null,
		"gate": String(room.get_path_to(room.gate)) if room.gate else null,
	}

static func title(room: Room) -> String:
	for list: Dictionary[String, String] in [RoomList.PUZZLES, RoomList.FIGHTS]:
		if room.scene_file_path in list.values():
			return list.find_key(room.scene_file_path)
	return room.name

static func own_actions() -> Array[StringName]:
	return InputMap.get_actions().filter(func(action: StringName) -> bool: return not action.begins_with(BUILT_IN_ACTIONS))

static func state_columns(owner: String, script: GDScript) -> Array[String]:
	var columns: Array[String] = []
	for property in state_properties(script):
		columns.append("%s.%s" % [owner, property.trim_prefix("_")])
	return columns

static func state_properties(script: GDScript) -> Dictionary[String, Dictionary]:
	var states: Dictionary[String, Dictionary] = {}
	for property in script.get_script_property_list():
		if property.usage & PROPERTY_USAGE_CLASS_IS_ENUM and not property.usage & PROPERTY_USAGE_EDITOR:
			states[property.name] = _enum_values(property.class_name)
	return states

static func state_name(values: Dictionary, value: Variant) -> String:
	var found: Variant = values.find_key(value)
	return str(value) if found == null else found

static func point(position: Vector3) -> Array:
	return [metres(position.x), metres(position.y), metres(position.z)]

static func metres(value: float) -> float:
	return snappedf(value, 0.01)

static func degrees(angle: float) -> float:
	return snappedf(rad_to_deg(wrapf(angle, -PI, PI)), 0.1)

static func _enum_values(full_name: String) -> Dictionary:
	var parts := full_name.rsplit(".", true, 1)
	for known in ProjectSettings.get_global_class_list():
		if known.class == parts[0]:
			return load(known.path).get_script_constant_map().get(parts[-1], {})
	return {}

static func _bounds(shape: Shape3D) -> AABB:
	if shape is BoxShape3D:
		return AABB(-shape.size / 2.0, shape.size)
	return shape.get_debug_mesh().get_aabb()

static func _describe_box(room: Room, shape: CollisionShape3D) -> Array:
	var body := shape.get_parent()
	var box := _bounds(shape.shape)
	var place := shape.global_transform
	var turn := place.basis.get_euler()
	if not is_zero_approx(turn.x) or not is_zero_approx(turn.z):
		box = place * box
		place = Transform3D.IDENTITY
		turn = Vector3.ZERO
	var mode: LightField.Mode = body.mode if body is Remembered else LightField.Mode.BOTH
	return [String(room.get_path_to(body)), LightField.Mode.find_key(mode)] + point(place * box.get_center()) + point(box.size * place.basis.get_scale()) + [degrees(turn.y)]

static func _describe_states(owner: String, script: GDScript) -> Dictionary:
	var states := state_properties(script)
	var names := {}
	for property in states:
		names["%s.%s" % [owner, property.trim_prefix("_")]] = states[property].keys()
	return names

static func _describe_actions() -> Dictionary:
	var actions := {}
	for action in own_actions():
		actions[action] = InputMap.action_get_events(action).map(func(event: InputEvent) -> String: return event.as_text())
	return actions

static func _has_uncommitted_changes() -> Variant:
	var changes: Variant = _ask_git(["status", "--porcelain"])
	return null if changes == null else changes != ""

static func _ask_git(question: PackedStringArray) -> Variant:
	var answer := []
	var folder := ProjectSettings.globalize_path("res://")
	if OS.execute("git", PackedStringArray(["-C", folder, "--no-optional-locks"]) + question, answer) != 0:
		return null
	return answer[0].strip_edges()
