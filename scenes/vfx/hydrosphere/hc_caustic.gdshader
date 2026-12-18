shader_type spatial;
// Hydrosphere construct: caustic light thrown on the ground under the globe.
// Original procedural pattern: soft-edged animated cell lines (distance to
// the nearest voronoi cell border, F2 - F1), domain-warped so the cells
// wander and bend, a finer second layer crossing it, faded out radially.
// Additive light; capped so it never blows out the floor.
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled;

uniform float time = 0.0;
uniform float seed = 0.0;
uniform float strength = 1.0;      // 0..1 overall (globe presence)
uniform float radius = 2.5;        // metres to full fade
uniform float cell = 1.3;          // cells per metre
uniform float speed = 0.9;
uniform vec3 col : source_color = vec3(0.68, 0.92, 1.0);
uniform float peak = 0.42;

varying vec2 lp;

vec2 c_hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

// distance to the nearest cell border (0 on a line)
float c_edge(vec2 p, float t) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 o = vec2(float(x), float(y));
			vec2 h = c_hash2(i + o + seed);
			vec2 pt = o + 0.5 + 0.38 * sin(t + TAU * h);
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

void vertex() {
	lp = VERTEX.xz;
}

void fragment() {
	float t = time * speed;
	float r = length(lp);
	vec2 p = lp * cell;
	// warp so the borders curve and swim
	p += 0.28 * vec2(sin(p.y * 1.3 + t * 0.9 + seed), cos(p.x * 1.1 - t * 0.7));
	float e1 = c_edge(p, t);
	float e2 = c_edge(p * 1.8 + vec2(3.7, 1.9), t * 1.3 + 2.0);
	float a1 = e1 / 0.085;
	float b1 = e1 / 0.26;
	float a2 = e2 / 0.07;
	float l1 = exp(-a1 * a1) + 0.55 * exp(-b1 * b1);
	float l2 = exp(-a2 * a2);
	float c = l1 * 0.85 + l2 * 0.3 + l1 * l2 * 0.4;
	float ang = atan(lp.y, lp.x);
	float rr = r / radius * (1.0 + 0.12 * sin(ang * 3.0 + seed + t * 0.3) + 0.06 * sin(ang * 7.0 - t * 0.5));
	float fall = 1.0 - smoothstep(0.25, 1.0, rr);
	fall *= fall;
	float glow = (1.0 - smoothstep(0.0, 0.8, rr)) * 0.12;
	float v = (c * fall + glow) * strength * peak;
	ALBEDO = col * min(v, peak * 1.2);
	ALPHA = 1.0;
}
