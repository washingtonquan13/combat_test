shader_type spatial;
// Hydrosphere construct: the bright focused light under the globe (additive).
// See hc_caustic.gdshaderinc for the model; hc_caustic_shade darkens around it.
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled;
#include "res://tools/water_lab/hydrosphere/construct/hc_caustic.gdshaderinc"

uniform vec3 col : source_color = vec3(0.70, 0.93, 1.0);
uniform float peak = 0.7;

float c_edge(vec2 p, float t) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 o = vec2(float(x), float(y));
			vec2 h = c_hash2(i + o + seed);
			vec2 pt = o + 0.5 + 0.4 * sin(t + TAU * h);
			float d = length(pt - f);
			if (d < d1) {
				d2 = d1;
				d1 = d;
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	return d2 - d1;
}

void fragment() {
	float t = time;
	vec2 q = c_frame();
	float rho = c_rho(q, t * 0.9, 0.28);
	float k = focus;
	// focus disc with a hot, slightly ragged rim
	float rim_w = 0.045 + 0.03 * fbm(q * 4.0 + t * 0.6);
	float rd = (rho - k) / rim_w;
	float rim = exp(-rd * rd);
	float disc = 1.0 - smoothstep(k * 0.85, k * 1.02, rho);
	// fine ripple net inside the focus (surface wobble), lines bunched toward the rim
	vec2 p = q / k * 2.3;
	p += (vec2(fbm(p * 0.8 + t * 0.4), fbm(p * 0.8 - t * 0.35 + 4.0)) - 0.5) * 0.9;
	float e = min(c_edge(p, t * 1.6), c_edge(p * 1.4 + 2.3, t * 1.9 + 1.0) * 1.1);
	float en = e / 0.07;
	float net = exp(-en * en);
	float inner = disc * (0.35 + 0.9 * net);
	// hot point near the centre
	float hq = length(q) / (k * 0.35);
	float hot = exp(-hq * hq) * 0.6;
	// faint streaks from the focus to the footprint edge
	float ang = atan(q.y, q.x);
	float rays = smoothstep(0.55, 0.85, fbm(vec2(ang * 3.2, rho * 1.5 - t * 0.5) + seed));
	float band = smoothstep(k, k * 1.3, rho) * (1.0 - smoothstep(0.7, 1.0, rho));
	float v = rim * 1.1 + inner + hot + rays * band * 0.25;
	vec3 c = col * v;
	c.r *= 1.0 - 0.15 * rim;   // slight colour fringe on the rim
	ALBEDO = min(c * strength * peak, vec3(1.6));
	ALPHA = 1.0;
}
