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


float n_val(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = c_hash2(i).x;
	float b = c_hash2(i + vec2(1.0, 0.0)).x;
	float c = c_hash2(i + vec2(0.0, 1.0)).x;
	float d = c_hash2(i + vec2(1.0, 1.0)).x;
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int k = 0; k < 4; k++) {
		s += a * n_val(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	lp = VERTEX.xz;
}

void fragment() {
	float t = time * speed;
	float r = length(lp);
	vec2 p = lp * cell;
	// "muddle": fbm domain warp so the cells wobble instead of reading as polygons
	vec2 w = vec2(fbm(p * 0.9 + vec2(t * 0.15, seed)), fbm(p * 0.9 + vec2(5.2 - t * 0.12, seed + 3.1)));
	p += (w - 0.5) * 1.1;
	// two networks at different scales drifting in opposite directions; min of the
	// border distances makes lines merge, pinch and split like real caustics
	float e1 = c_edge(p + vec2(t * 0.10, t * 0.06), t * 0.8);
	float e2 = c_edge(p * 1.37 + vec2(3.7 - t * 0.09, 1.9 - t * 0.11), t * 0.9 + 2.0);
	float e = min(e1, e2 * 1.15);
	// soft lines; widths differ slightly per channel = small colour fringe
	vec3 wdt = vec3(0.075, 0.085, 0.098);
	vec3 a = vec3(e) / wdt;
	vec3 lines = exp(-a * a);
	float bloom = exp(-pow(e / 0.22, 2.0)) * 0.25;
	// patchy brightness: a few hot lines, most faint
	float patchy = smoothstep(0.30, 0.75, fbm(lp * 0.8 + vec2(-t * 0.07, t * 0.05) + seed));
	float hot = 0.25 + 1.15 * patchy;
	// ragged radial fade
	float rn = fbm(lp * 1.6 + seed * 1.3 + t * 0.05);
	float rr = r / radius * (0.82 + 0.4 * rn);
	float fall = 1.0 - smoothstep(0.2, 1.0, rr);
	fall *= fall;
	float glow = (1.0 - smoothstep(0.0, 0.8, rr)) * 0.08;
	vec3 v = ((lines + bloom) * hot * fall + glow) * strength * peak;
	ALBEDO = col * min(v, vec3(peak * 1.25));
	ALPHA = 1.0;
}
