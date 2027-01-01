shader_type spatial;
render_mode cull_disabled;

global uniform vec3 light_pos;

uniform vec3 past_color : source_color = vec3(0.62, 0.45, 0.27);
uniform vec3 present_color : source_color = vec3(0.45, 0.55, 0.54);
uniform vec3 rim_color : source_color = vec3(1.0, 0.72, 0.3);
uniform float rim_energy = 3.0;
uniform float rim_width = 0.15;
uniform float edge_noise = 0.15;

instance uniform float reach = 0.0;
instance uniform bool past_only = false;

varying vec3 world_position;

float noise(vec3 point) {
	return dot(sin(point * 5.3), cos(point.yzx * 7.1)) / 3.0;
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float ragged = (0.5 + 0.5 * noise(world_position)) * edge_noise;
	float inside = reach - distance(world_position, light_pos) + ragged;
	bool lit = reach > 0.0 && inside >= 0.0;
	if (lit != past_only) {
		discard;
	}
	float rim = reach > 0.0 ? 1.0 - smoothstep(0.0, rim_width, abs(inside)) : 0.0;
	ALBEDO = past_only ? past_color : present_color;
	ROUGHNESS = 0.9;
	EMISSION = rim_color * rim * rim_energy;
}
