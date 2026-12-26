shader_type spatial;
// The shaft: drawn after the hole is opened (ALPHA puts it in the late pass) and still hiding what is behind it.
render_mode cull_disabled, depth_draw_always;
#include "pit_rock.gdshaderinc"
varying vec3 w;
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	rock_surface(w, VIEW_MATRIX, NORMAL, ALBEDO);
	ROUGHNESS = 0.95;
	ALPHA = 1.0;
}
