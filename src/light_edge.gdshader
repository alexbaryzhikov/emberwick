shader_type spatial;

global uniform vec3 light_pos;
global uniform float light_radius;

uniform vec3 warm_color : source_color = vec3(0.78, 0.6, 0.38);
uniform vec3 cool_color : source_color = vec3(0.5, 0.6, 0.59);
uniform vec3 rim_color : source_color = vec3(1.0, 0.72, 0.3);
uniform float rim_energy = 3.0;
uniform float rim_width = 0.15;
uniform float edge_noise = 0.1;

varying vec3 world_position;

float noise(vec3 point) {
	return dot(sin(point * 5.3), cos(point.yzx * 7.1)) / 3.0;
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float inside = light_radius - distance(world_position, light_pos) + noise(world_position) * edge_noise;
	float softness = max(fwidth(inside), 0.001);
	float lit = light_radius > 0.0 ? smoothstep(-softness, softness, inside) : 0.0;
	float rim = lit * (1.0 - smoothstep(0.0, rim_width, inside));
	ALBEDO = mix(cool_color, warm_color, lit);
	ROUGHNESS = 0.9;
	EMISSION = rim_color * rim * rim_energy;
}
