shader_type spatial;
render_mode unshaded, shadows_disabled;

uniform vec3 full_color : source_color = vec3(1.0, 0.72, 0.3);
uniform vec3 empty_color : source_color = vec3(0.09, 0.13, 0.12);
uniform float inner = 0.66;

instance uniform float filled = 0.0;

void fragment() {
	vec2 offset = UV * 2.0 - 1.0;
	float distance_out = length(offset);
	if (distance_out > 1.0 || distance_out < inner) {
		discard;
	}
	float turn = fract(atan(offset.x, -offset.y) / TAU);
	ALBEDO = turn < filled ? full_color : empty_color;
}
