shader_type spatial;
render_mode cull_disabled;
// Leather: the engine's own light, with a highlight that breaks up over the grain. Raised, worn spots are smoother than creases.
#include "fabric.gdshaderinc"

uniform float polish : hint_range(0.0, 1.0) = 0.45;

#include "res://systems/unit_system/portrait.gdshaderinc"

void vertex() {
	POSITION = portrait_clip((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

void fragment() {
	vec4 near = texture(weave, UV * weave_repeats);
	ALBEDO = texture(colour, UV).rgb * (FRONT_FACING ? 1.0 : 0.5) * (1.0 + (near.a - 0.5) * thread_contrast);
	float shade = fold_shade(COLOR.r);
	ALBEDO *= shade;
	AO = min(shade, 1.0);
	ROUGHNESS = mix(0.95, 0.4, polish) + (0.5 - near.b) * 0.25;
	SPECULAR = 0.5;
	NORMAL = leaned(NORMAL, surface_lean(UV, near), VERTEX, UV);
}
