shader_type spatial;
// Calm diorama water: deep blue far from shore, turquoise over sand,
// soft animated foam where the water meets the land. Works in the
// Compatibility renderer (no screen or depth textures needed).
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform vec2 world_size = vec2(24.0, 18.0);
uniform float water_y = -0.1;
uniform float h_min = -0.6;
uniform float h_range = 2.2;
uniform vec3 deep_colour : source_color = vec3(0.06, 0.27, 0.45);
uniform vec3 shallow_colour : source_color = vec3(0.22, 0.6, 0.66);
uniform vec3 foam_colour : source_color = vec3(0.97, 0.98, 0.95);

varying vec3 world_pos;

float wave(vec2 p, float t) {
	return sin(p.x * 3.1 + t * 1.3) * 0.5 + sin(p.y * 2.7 - t * 1.1) * 0.5
		+ sin((p.x + p.y) * 4.3 + t * 1.7) * 0.35;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = world_pos.xz / world_size;
	float ground = texture(height_tex, uv).r * h_range + h_min;
	float depth = water_y - ground;
	if (depth < -0.02) {
		discard;
	}
	float t = TIME;
	float shallow = smoothstep(0.32, 0.02, depth);
	vec3 col = mix(deep_colour, shallow_colour, shallow);

	// Foam line that breathes in and out along the shore.
	float ripple = wave(world_pos.xz * 1.6, t) * 0.012;
	float edge = smoothstep(0.07 + ripple, 0.0, depth);
	float lace = smoothstep(0.55, 0.95, sin(depth * 70.0 - t * 2.2) * 0.5 + 0.5)
		* smoothstep(0.1, 0.04, depth);
	float foam = clamp(edge + lace * 0.35, 0.0, 1.0);
	col = mix(col, foam_colour, foam);

	// Small moving ripples for sparkle.
	float e = 0.05;
	float h0 = wave(world_pos.xz * 2.2, t);
	float hx = wave(world_pos.xz * 2.2 + vec2(e, 0.0), t);
	float hz = wave(world_pos.xz * 2.2 + vec2(0.0, e), t);
	vec3 n = normalize(vec3((h0 - hx) * 0.25, 1.0, (h0 - hz) * 0.25));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	ALBEDO = col;
	ROUGHNESS = mix(0.12, 0.6, foam);
	SPECULAR = 0.5;
	ALPHA = mix(0.94, 0.7, shallow * (1.0 - foam));
}
