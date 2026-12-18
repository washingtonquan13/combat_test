shader_type spatial;
// Hydrosphere construct: the lightning wave's spherical shell pulse.
// Additive electric rim, torn into streaks, fading with `strength`.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

#include "res://tools/water_lab/hydrosphere/construct/hc_common.gdshaderinc"

uniform float strength = 1.0;
uniform float time = 0.0;
uniform float seed = 0.0;
uniform vec3 glow_col : source_color = vec3(0.45, 0.6, 1.0);
uniform vec3 core_col : source_color = vec3(0.85, 0.92, 1.0);

varying vec3 obj_n;

void vertex() {
	obj_n = normalize(VERTEX);
}

void fragment() {
	float ndv = abs(dot(NORMAL, VIEW));
	float rim = pow(1.0 - ndv, 3.0);
	float n = wb_fbm(obj_n * 4.0 + vec3(seed, time * 6.0, -time * 4.0));
	float streak = pow(1.0 - clamp(abs(n - 0.5) * 6.0, 0.0, 1.0), 4.0);
	float body = rim * (0.4 + 0.6 * smoothstep(0.3, 0.7, n)) + streak * 0.6 * (0.3 + rim);
	ALBEDO = (glow_col * body + core_col * streak * rim * 1.5) * strength * 1.6;
}
