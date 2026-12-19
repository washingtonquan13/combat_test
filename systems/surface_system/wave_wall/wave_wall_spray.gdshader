shader_type spatial;
// Wall of Water particles (wave_wall.gd): camera-facing sprites, never
// shiny spheres.
//   kind 0 SPRAY  a small clump of white water, ragged edge, lit
//   kind 1 MIST   a soft wisp of spray mist, depth-softened
// COLOR.a is the particle fade; per-instance variety from INSTANCE_ID.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert, specular_disabled, shadows_disabled;

#include "res://scenes/vfx/hydrosphere/hc_common.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform int kind = 0;
uniform vec3 col : source_color = vec3(0.9, 0.96, 1.0);
uniform vec3 tint : source_color = vec3(0.45, 0.85, 0.9);
uniform float density = 0.9;
uniform float soft_dist = 0.25;

varying float seed_v;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
			vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
			vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	seed_v = float(INSTANCE_ID) * 1.37;
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	float scene = wb_scene_depth(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX);
	float soft = clamp((scene + VERTEX.z) / soft_dist, 0.0, 1.0);
	if (kind == 0) {
		// a clump: a few blobs, ragged, brighter in the middle
		float n = wb_fbm(vec3(c * 2.2 + seed_v, seed_v * 0.7 + TIME * 0.8));
		float m = smoothstep(0.85, 0.35, r + (n - 0.5) * 0.9);
		float core = smoothstep(0.6, 0.0, r);
		ALBEDO = mix(tint, col, 0.6 + 0.4 * core);
		EMISSION = mix(tint, col, core) * 0.35;
		ALPHA = clamp(m * density * COLOR.a * soft, 0.0, 1.0);
	} else {
		float n = wb_fbm(vec3(c * 1.5 + seed_v, seed_v + TIME * 0.35));
		float n2 = wb_noise(vec3(c * 4.0, seed_v * 2.0 + TIME * 0.6));
		float disc = smoothstep(0.95, 0.0, r + (n - 0.5) * 0.8);
		float m = disc * disc * smoothstep(0.3, 0.85, n * 0.7 + n2 * 0.45);
		ALBEDO = col;
		EMISSION = tint * 0.12 * m;
		ALPHA = clamp(m * density * COLOR.a * soft, 0.0, 1.0);
	}
}
