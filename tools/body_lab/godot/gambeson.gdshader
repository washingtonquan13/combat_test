shader_type spatial;
render_mode cull_disabled;
// Linen and leather on one sheet: cloth.gdshader's light on the linen, a leather's highlight on the edging. leather (red) says which is which.
#include "res://tools/body_lab/godot/fabric.gdshaderinc"

uniform sampler2D leather : filter_linear_mipmap_anisotropic;
uniform sampler2D grain : hint_default_white, filter_linear_mipmap_anisotropic; // the leather's own weave picture
uniform float grain_repeats = 20.0;
uniform float grain_depth = 0.8;
uniform vec3 hide_tint = vec3(1.0); // brings the leather to the belt's brown; the pale thread in it stays
uniform vec3 fuzz_colour : source_color = vec3(1.0);
uniform float fuzz : hint_range(0.0, 1.0) = 0.0;
uniform float fuzz_spread : hint_range(0.1, 1.0) = 0.5;
uniform float softness : hint_range(0.0, 0.5) = 0.0;
uniform float polish : hint_range(0.0, 1.0) = 0.5;
varying float hide;

#include "res://systems/unit_system/portrait.gdshaderinc"

void vertex() {
	POSITION = portrait_clip((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

void fragment() {
	hide = texture(leather, UV).r;
	vec4 cloth_near = texture(weave, UV * weave_repeats);
	vec4 hide_near = texture(grain, UV * grain_repeats);
	ALBEDO = texture(colour, UV).rgb * (FRONT_FACING ? 1.0 : 0.5);
	ALBEDO *= mix(vec3(1.0), hide_tint, hide * (1.0 - smoothstep(0.036, 0.056, ALBEDO.g)));
	ALBEDO *= 1.0 + mix((cloth_near.a - 0.5) * thread_contrast, (hide_near.a - 0.5) * 0.7, hide);
	float shade = fold_shade(COLOR.r);
	ALBEDO *= shade;
	AO = min(shade, 1.0);
	ROUGHNESS = mix(0.9, mix(0.95, 0.4, polish) + (0.5 - hide_near.b) * 0.25, hide);
	SPECULAR = mix(0.15, 0.5, hide);
	vec3 lean = texture(folds, UV).xyz * 2.0 - 1.0;
	lean.xy += mix((cloth_near.rg * 2.0 - 1.0) * weave_depth, (hide_near.rg * 2.0 - 1.0) * grain_depth, hide);
	vec2 ux = dFdx(UV);
	vec2 uy = dFdy(UV);
	if (abs(ux.x * uy.y - uy.x * ux.y) > 0.02 * dot(ux, ux) + 0.02 * dot(uy, uy) + 1e-12) { // the narrow rim strips have no width on the sheet, so no direction to lean in
		NORMAL = leaned(NORMAL, normalize(lean), VERTEX, UV);
	}
	ALBEDO += fuzz_colour * fuzz * (1.0 - hide) * shade * 0.18 * pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
}

void light() {
	float facing = dot(NORMAL, LIGHT);
	float soft = softness * (1.0 - hide);
	DIFFUSE_LIGHT += clamp((facing + soft) / ((1.0 + soft) * (1.0 + soft)), 0.0, 1.0) * ATTENUATION * LIGHT_COLOR / PI;
	float n_l = clamp(facing, 0.0, 1.0);
	float n_v = clamp(dot(NORMAL, VIEW), 0.0001, 1.0);
	vec3 half_way = normalize(VIEW + LIGHT);
	float n_h = clamp(dot(NORMAL, half_way), 0.0, 1.0);
	float a = 1.0 / (fuzz_spread * fuzz_spread);
	float spread = (2.0 + a) * pow(max(1.0 - n_h * n_h, 0.0078125), a * 0.5) / (2.0 * PI);
	float seen = 1.0 / (4.0 * (n_l + n_v - n_l * n_v) + 0.0001);
	vec3 pale = fuzz_colour * fuzz * spread * seen;
	// leather: the usual highlight (GGX), as the engine's own light would give it
	float r2 = ROUGHNESS * ROUGHNESS * ROUGHNESS * ROUGHNESS;
	float d = n_h * n_h * (r2 - 1.0) + 1.0;
	float k = ROUGHNESS * ROUGHNESS * 0.5;
	float shine = r2 / (PI * d * d) * 0.25 / ((n_l * (1.0 - k) + k) * (n_v * (1.0 - k) + k));
	float edge = 0.04 + 0.35 * pow(1.0 - clamp(dot(VIEW, half_way), 0.0, 1.0), 5.0);
	SPECULAR_LIGHT += mix(pale, vec3(shine * edge), hide) * n_l * ATTENUATION * LIGHT_COLOR;
}
