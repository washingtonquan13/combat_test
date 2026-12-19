shader_type spatial;
// Water bolt impact mist: fine, lit, low-opacity camera-facing puffs, depth-softened.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert, specular_disabled, shadows_disabled;

#include "res://scenes/vfx/water_orb/water_common.gdshaderinc"
#include "res://systems/surface_system/ground_outline.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 mist_col : source_color = vec3(0.72, 0.78, 0.84);
uniform float density = 0.06;

varying float seed_v;
varying vec3 gwp;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
			vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
			vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	seed_v = float(INSTANCE_ID) * 1.37;
	gwp = MODEL_MATRIX[3].xyz;
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	// fine grain: many small specks rather than one soft ball
	float n = wb_fbm(vec3(c * 4.0, seed_v + TIME * 0.6));
	float disc = smoothstep(1.0, 0.0, r) * smoothstep(0.35, 0.75, n);
	float scene = wb_scene_depth(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX);
	float soft = clamp((scene + VERTEX.z) / 0.3, 0.0, 1.0);
	ALBEDO = mist_col;
	ALPHA = disc * density * COLOR.a * soft * ground_outline(gwp.xz);
}
