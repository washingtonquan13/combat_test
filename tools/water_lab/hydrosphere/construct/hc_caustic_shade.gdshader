shader_type spatial;
// Hydrosphere construct: the dim, blue-tinted footprint of the globe on the
// ground (light inside it was bent into the focus). Multiplies the floor.
render_mode blend_mul, unshaded, depth_draw_never, cull_disabled, shadows_disabled;
#include "res://tools/water_lab/hydrosphere/construct/hc_caustic.gdshaderinc"

uniform vec3 tint : source_color = vec3(0.50, 0.64, 0.76);
uniform float depth = 0.55;

void fragment() {
	vec2 q = c_frame();
	float rho = c_rho(q, time * 0.9, 0.10);
	float inside = 1.0 - smoothstep(0.82, 1.08, rho);
	// the focus itself is not dimmed (the caustic pass sits on top)
	inside *= smoothstep(focus * 0.75, focus * 1.25, rho) * 0.75 + 0.25;
	ALBEDO = mix(vec3(1.0), tint, inside * depth * strength);
	ALPHA = 1.0;
}
