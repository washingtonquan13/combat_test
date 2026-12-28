shader_type spatial;
// The shaft: drawn after the hole is opened (its node's transparency puts it in the late pass) and still hiding what is behind it.
render_mode cull_disabled, depth_draw_always;
#include "pit_rock.gdshaderinc"
varying vec3 w;
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float hollow;
	rock_surface(w, UV.x, UV.y, VIEW_MATRIX, NORMAL, ALBEDO, ROUGHNESS, hollow);
	AO = hollow * (0.75 + 0.25 * (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y); // the light there is comes from above
}
