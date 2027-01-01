shader_type spatial;
// The soft shade under the eyebrow strands: fine down and the shadow the hairs throw on the skin. UV.x is how full the brow is.
render_mode blend_mix, cull_disabled, depth_draw_never;

uniform vec3 colour : source_color = vec3(0.10, 0.06, 0.04);
uniform vec3 light_colour : source_color = vec3(0.22, 0.14, 0.09);
uniform float strength : hint_range(0.0, 1.0) = 0.42;

#include "res://systems/unit_system/portrait.gdshaderinc"

void vertex() {
	vec3 p = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	POSITION = portrait_clip(p * (1.0 - 0.0006 / length(p)), PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);   // a hair's breadth nearer, so the skin never pokes through
}

void fragment() {
	ALBEDO = mix(colour, light_colour, 0.5);
	ALPHA = UV.x * strength;
	ROUGHNESS = 0.8;
	SPECULAR = 0.1;
}
