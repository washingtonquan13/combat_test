shader_type spatial;
// The broken ground round the mouth: an ordinary solid thing.
render_mode cull_disabled;
#include "pit_rock.gdshaderinc"
varying vec3 w;
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	rock_surface(w, UV.x, UV.y, VIEW_MATRIX, NORMAL, ALBEDO, ROUGHNESS, AO);
}
