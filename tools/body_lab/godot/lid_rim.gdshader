shader_type spatial;
render_mode cull_disabled;
// Everything between the skin and the eyeball: the wet rim of the lids, the pad in the inner corner and the strip of eye
// white that closes the gap behind the rim. Vertex colour is the paint (heads/scripts/lidedge.py), mixed from flesh and eye
// white. The mix is taken apart here, so an eye with a coloured white can have a strip to match. All colours are linear.

uniform float roughness : hint_range(0.0, 1.0) = 0.09;	// wet: it catches the light as the eye does
uniform float shine : hint_range(0.0, 1.0) = 1.0;
uniform vec3 white = vec3(0.50, 0.47, 0.45);	// the strip of eye white; the default is the paint's own
uniform vec3 flesh = vec3(1.0);	// tints the rim and the inner corner

const vec3 PAINT_WHITE = vec3(0.50, 0.47, 0.45);
const vec3 PAINT_FLESH = vec3(0.33, 0.15, 0.11);

#include "res://systems/unit_system/portrait.gdshaderinc"

void vertex() {
	POSITION = portrait_clip((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

void fragment() {
	float share = (PAINT_FLESH.r * COLOR.g - PAINT_FLESH.g * COLOR.r)
			/ (PAINT_FLESH.r * PAINT_WHITE.g - PAINT_FLESH.g * PAINT_WHITE.r);
	share = clamp(share, 0.0, 1.0);
	ALBEDO = max((COLOR.rgb - share * PAINT_WHITE) * flesh + share * white, vec3(0.0));
	ROUGHNESS = roughness;
	SPECULAR = 0.4 * COLOR.a * shine;
	AO = COLOR.a;
	AO_LIGHT_AFFECT = 1.0;
	SSS_STRENGTH = 0.1;
}
