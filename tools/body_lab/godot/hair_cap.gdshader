shader_type spatial;
render_mode blend_mix, depth_draw_never, diffuse_lambert, specular_disabled;
// The hair lying flat on the scalp under the cards: a copy of the scalp skin, lifted a hair's breadth, with the model's
// own colour on it. Alpha is how much hair covers the skin, so partings and the hairline fade out by themselves.

uniform sampler2D colour_picture : source_color, filter_linear_mipmap_anisotropic;
uniform float lift = 0.0003; // metres

#include "res://systems/unit_system/portrait.gdshaderinc"

void vertex() {
	VERTEX += NORMAL * lift;
	POSITION = portrait_clip((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

void fragment() {
	vec4 baked = texture(colour_picture, UV);
	ALBEDO = baked.rgb;
	ALPHA = baked.a * COLOR.a;
	ROUGHNESS = 1.0;
}
