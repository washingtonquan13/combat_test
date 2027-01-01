shader_type spatial;
render_mode cull_disabled;
// Woven and knitted cloth. Its light is not the engine's: threads scatter, so cloth has a soft pale glow toward its edges
// instead of a highlight. The glow is Estevez and Kulla's (2017) with Neubelt and Pettineo's (2013) shadowing, the pair that
// Google's Filament uses for cloth. Leather and satin do shine: leather.gdshader. The engine has already turned the normal
// round on the inside of the cloth.
#include "fabric.gdshaderinc"

uniform vec3 fuzz_colour : source_color = vec3(1.0);
uniform float fuzz : hint_range(0.0, 1.0) = 0.0; // how strong the glow is
uniform float fuzz_spread : hint_range(0.1, 1.0) = 0.5; // small: only at the very edge
uniform float softness : hint_range(0.0, 0.5) = 0.0; // how far light creeps round into the shade

#include "res://systems/unit_system/portrait.gdshaderinc"

void vertex() {
	POSITION = portrait_clip((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

void fragment() {
	vec4 near = texture(weave, UV * weave_repeats);
	ALBEDO = texture(colour, UV).rgb * (FRONT_FACING ? 1.0 : 0.5);
	if (weave_repeats > 0.0) {
		ALBEDO *= 1.0 + (near.a - 0.5) * thread_contrast;
	}
	float shade = fold_shade(COLOR.r);
	ALBEDO *= shade;
	AO = min(shade, 1.0);
	ROUGHNESS = 0.9;
	SPECULAR = 0.15;
	NORMAL = leaned(NORMAL, surface_lean(UV, near), VERTEX, UV);
	// The same glow under light from all round, which light() never sees.
	ALBEDO += fuzz_colour * fuzz * shade * 0.18 * pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
}

void light() {
	float facing = dot(NORMAL, LIGHT);
	float wrapped = clamp((facing + softness) / ((1.0 + softness) * (1.0 + softness)), 0.0, 1.0);
	DIFFUSE_LIGHT += wrapped * ATTENUATION * LIGHT_COLOR / PI;
	float n_l = clamp(facing, 0.0, 1.0);
	float n_v = clamp(dot(NORMAL, VIEW), 0.0001, 1.0);
	float n_h = clamp(dot(NORMAL, normalize(VIEW + LIGHT)), 0.0, 1.0);
	float a = 1.0 / (fuzz_spread * fuzz_spread);
	float spread = (2.0 + a) * pow(max(1.0 - n_h * n_h, 0.0078125), a * 0.5) / (2.0 * PI);
	float seen = 1.0 / (4.0 * (n_l + n_v - n_l * n_v) + 0.0001);
	SPECULAR_LIGHT += fuzz_colour * fuzz * spread * seen * n_l * ATTENUATION * LIGHT_COLOR;
}
