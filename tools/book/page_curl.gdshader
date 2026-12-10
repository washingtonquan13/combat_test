// One book page turning over its spine (proof of concept, 2026-12-09).
// The page is a subdivided quad: x runs from the spine (0) to the outer
// edge (page_size.x), z runs along the spine. The spine stays pinned; the
// page bends with a constant curvature that peaks mid-turn, so the outer
// edge trails the spine like paper does. bend_skew makes one corner lead,
// so the curl runs diagonally. Front shows front_tex, back shows back_tex.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D front_tex : source_color, filter_linear_mipmap;
uniform sampler2D back_tex : source_color, filter_linear_mipmap;
uniform vec2 page_size = vec2(0.2, 0.28);
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float bend = 1.6;          // radians the edge trails at mid-turn
uniform float bend_skew = 0.35;    // extra trail on the far corner
uniform float rest_lift = 0.0015;  // keeps the flat page off the one below
// The page block under a lying page dips into the gutter (make_book.py
// builds the same curve): full height past gutter_width, 0 at the spine.
uniform float gutter_height = 0.012;      // block under the page at progress 0
uniform float gutter_height_end = 0.012;  // ...and at progress 1
uniform float gutter_width = 0.03;

varying float v_shade;

void vertex() {
	float s = clamp(VERTEX.x, 0.0, page_size.x);
	float zf = clamp(VERTEX.z / page_size.y + 0.5, 0.0, 1.0);
	float turn = PI * progress;
	// The edge trails most early in the turn and has let go by the end,
	// so the page falls over flat instead of rolling into a tube.
	float lag = bend * sin(PI * sqrt(progress)) * (1.0 + bend_skew * (zf - 0.5));
	float k = -lag / page_size.x;            // curvature along the page
	float a = turn + k * s;                   // angle of the page at s
	vec2 p;
	if (abs(k) < 1e-4) {
		p = s * vec2(cos(turn), sin(turn));
	} else {
		// integral of (cos a, sin a) ds from 0 to s
		p = vec2(sin(a) - sin(turn), cos(turn) - cos(a)) / k;
	}
	VERTEX.x = p.x;
	float t = min(s / gutter_width, 1.0);
	float lying = 1.0 - sin(turn);  // 1 flat on either side, 0 upright
	float gh = mix(gutter_height, gutter_height_end, progress);
	VERTEX.y = p.y + (gh * (1.0 - (1.0 - t) * (1.0 - t)) + rest_lift) * lying;
	NORMAL = vec3(-sin(a), cos(a), 0.0);
	v_shade = 1.0 - 0.25 * sin(turn);
}

void fragment() {
	vec2 uv = UV;
	vec3 c;
	if (FRONT_FACING) {
		c = texture(front_tex, uv).rgb;
	} else {
		c = texture(back_tex, vec2(1.0 - uv.x, uv.y)).rgb;
		uv.x = 1.0 - uv.x;
	}
	// Aged paper: fibre noise and a faint yellowing toward the edges.
	float fib = fract(sin(dot(floor(uv * vec2(400.0, 560.0)), vec2(12.9898, 78.233))) * 43758.5453);
	vec2 e = min(uv, 1.0 - uv);
	float age = 1.0 - smoothstep(0.0, 0.12, min(e.x * 1.4, e.y));
	c *= 0.97 + 0.04 * fib;
	c = mix(c, c * vec3(0.92, 0.82, 0.62), age * 0.6);
	ALBEDO = c * v_shade;
	ROUGHNESS = 0.9;
}
