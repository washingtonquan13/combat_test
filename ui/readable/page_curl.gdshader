// One book page turning over its spine (rework 2026-12-10, second pass).
// The page is a subdivided quad: x runs from the spine (0) to the outer
// edge (page_size.x), z runs along the spine (+z is the bottom of the
// page as the reader sees it). The spine stays pinned. The leaf swings
// over the spine (progress 0 lies on the right, 1 on the left) and bends
// as it goes: one arc of constant curvature that trails against the turn,
// strongest mid-turn and gone at both ends. The bend line is tilted early
// in the turn, so the bottom outer corner leads, and squares up. The
// paper is wrinkled, most where it lies and not at all upright, and a
// lying page darkens near the spine while a turning leaf stands over it.
// The model is LeafThrough's open-spread sheet (github.com/dmtrbrl/leafthrough,
// MIT), rewritten here. `backward` is the turn from left to right: the
// bend trails the other way.
//
// The static left and right pages run this same shader at progress 1 and
// 0, so a turning leaf at either end is the very surface of the static
// page it replaces: same position, normal, wrinkle and shading.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D front_tex : source_color, filter_linear_mipmap;
uniform sampler2D back_tex : source_color, filter_linear_mipmap;
uniform vec2 page_size = vec2(0.2, 0.28);
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform bool backward = false;
uniform float curl = 0.88;         // how far the leaf bends mid-turn (0 = a stiff board)
uniform float max_bend = 2.3;      // radians the outer edge may bend at most
uniform float tilt = 0.35;         // radians the bend line starts tilted (the corner leads)
uniform float rest_lift = 0.0015;  // keeps the flat page off the one below
// Clearance a turning leaf gets mid-turn, none at either end, so it lifts
// off and lands on the static pages without a step.
uniform float turn_lift = 0.0;
// The page block under a lying page dips into the gutter (make_book.py
// builds the same curve): full height past gutter_width, 0 at the spine.
// gutter_height is the block on the right, gutter_height_end on the left.
uniform float gutter_height = 0.012;
uniform float gutter_height_end = 0.012;
uniform float gutter_width = 0.045;
uniform float crease_dark = 0.55;  // how dark the paper gets right at the spine
// Wrinkle height in page widths: a lying page rises by up to this much,
// never sinks. The noise is fixed to the paper, so a leaf keeps its own
// wrinkles; seed picks the leaf's pattern.
uniform float wrinkle = 0.016;
uniform float wrinkle_scale = 1.2;  // noise cells across a page width
uniform float seed = 0.0;
// The leaf turning over a static page (set on the static pages only): its
// progress, its seed, and whether a turn is running. A static page darkens
// near the spine where the leaf's root stands close over it. While the
// leaf lies on or near it, the static page takes the leaf's wrinkles, so
// two stacked sheets never cut through each other; it eases to its own
// as the leaf rises.
uniform bool turning = false;
uniform float turn_progress = 0.0;
uniform float leaf_seed = 0.0;
uniform float contact_reach = 0.04;  // page widths from the leaf's plane
uniform float contact_dark = 0.3;    // how dark the contact shadow gets

varying float v_s;
varying float v_lying;

// How far the turning leaf has risen off this static page: 0 lying on
// it, 0.5 upright, 1 lying on the other page.
float leaf_off() {
	return progress > 0.5 ? 1.0 - turn_progress : turn_progress;
}

// Where page point (s, z) is at turn p, before the gutter: x, height, z.
// nrm is the paper's front normal there. Worked in page widths.
vec3 turned(float s, float z, float p, out vec3 nrm) {
	float w = page_size.x;
	float aspect = page_size.y / w;
	float sn = s / w;
	float yn = z / w;
	float dir = backward ? -1.0 : 1.0;
	float gone = backward ? 1.0 - p : p;
	float th = p * PI;
	float phi = tilt * (1.0 - gone);
	float c = cos(phi);
	float si = sin(phi);
	// Along and across the bend line, which passes through a spine corner
	// so the spine itself never bends.
	float u = sn * c + yn * si;
	float v = -sn * si + yn * c;
	float start = 0.5 * aspect * abs(si);
	float len = 1.0 - start;
	float beyond = max(0.0, u - start);
	float reach = c / len;
	float arc = min(curl, max_bend / (PI * reach));
	float bend = sin(th) * PI * arc;
	float a = beyond / len * bend;
	float k_sin = a < 1e-4 ? 1.0 : sin(a) / a;
	float k_cos = a < 1e-4 ? a * 0.5 : (1.0 - cos(a)) / a;
	float bu = u - beyond + beyond * k_sin;
	float bz = -dir * beyond * k_cos;
	float px = bu * c - v * si;
	float pz = bu * si + v * c;
	// The leaf turns a little further to make up for its trailing edge.
	float ta = reach * bend;
	float tip = c * (ta < 1e-4 ? ta * 0.5 : (1.0 - cos(ta)) / ta);
	float r = th + 0.5 * dir * tip;
	float cr = cos(r);
	float sr = sin(r);
	// The arc's normal leans with it: along the bend line by dir * sin(a).
	float nu = dir * sin(a);
	float nb = cos(a);
	nrm = vec3(nu * c * cr - nb * sr, nu * c * sr + nb * cr, nu * si);
	return vec3(px * cr - bz * sr, max(px * sr + bz * cr, 0.0), pz) * w;
}

// Value noise on a hashed lattice, smooth between cells.
float paper_hash(vec2 q) {
	vec3 h = fract(vec3(q.xyx) * 0.1031);
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}

float value_noise(vec2 q) {
	vec2 i = floor(q);
	vec2 f = fract(q);
	vec2 m = f * f * (3.0 - 2.0 * f);
	float a = paper_hash(i);
	float b = paper_hash(i + vec2(1.0, 0.0));
	float c = paper_hash(i + vec2(0.0, 1.0));
	float d = paper_hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, m.x), mix(c, d, m.x), m.y);
}

// Three octaves, 0..1.
float fbm(vec2 q) {
	float n = 0.5 * value_noise(q);
	n += 0.25 * value_noise(q * 2.03 + vec2(17.3, 5.1));
	n += 0.125 * value_noise(q * 4.01 + vec2(3.7, 29.9));
	return n / 0.875;
}

vec3 page_point(float s, float z) {
	vec3 nrm;
	vec3 r = turned(s, z, progress, nrm);
	float w = page_size.x;
	// Wrinkles (LeafThrough's): fullest where the leaf lies, gone upright,
	// none at the spine. Along the paper's normal, so the sheet keeps one
	// shape from right to left; the half-height offset, signed to face up
	// on either side, keeps a lying page on or above its rest height.
	float lying = cos(progress * PI) * (1.0 - 2.0 * progress);
	vec2 q = vec2(s, z) / w * wrinkle_scale;
	float n = fbm(q + vec2(seed * 7.0, seed * 3.0));
	if (turning) {
		float under = 1.0 - smoothstep(0.0, 0.5, leaf_off());
		n = mix(n, fbm(q + vec2(leaf_seed * 7.0, leaf_seed * 3.0)), under);
	}
	float amp = wrinkle * w * lying * smoothstep(0.0, 0.35, s / w);
	vec3 wr = amp * (0.5 - n + 0.5 * cos(progress * PI)) * nrm;
	// Page rises steeply out of the binding and rolls over flat (cubic):
	// the same curve make_book.py gives the page blocks.
	float gh = mix(gutter_height, gutter_height_end, progress);
	float u = 1.0 - min(s / gutter_width, 1.0);
	float lift = rest_lift + turn_lift * 4.0 * progress * (1.0 - progress);
	return r + wr + vec3(0.0, gh * (1.0 - u * u * u) + lift, 0.0);
}

void vertex() {
	float s = VERTEX.x;
	float z = VERTEX.z;
	vec3 p0 = page_point(s, z);
	float e = 0.0005;
	vec3 ps = page_point(s + e, z);
	vec3 pz = page_point(s, z + e);
	VERTEX = p0;
	NORMAL = normalize(cross(pz - p0, ps - p0));
	vec3 nrm;
	vec3 r = turned(s, z, progress, nrm);
	v_s = s;
	v_lying = 1.0 - smoothstep(0.0, 0.01, r.y);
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
	// The binding swallows light: paper darkens into the crease.
	float crease = mix(crease_dark, 1.0, smoothstep(0.0, gutter_width * 0.7, v_s));
	c *= mix(1.0, crease, v_lying);
	// Contact shadow under a turning leaf. alpha is the angle the leaf
	// stands at over this page (0 lying on it, PI/2 upright, past that it
	// leans over the other page). Paper within contact_reach of the leaf's
	// plane darkens; none while the leaf lies on this page or has gone
	// well over the spine, so the shadow is nil at both ends of the turn.
	if (turning) {
		float alpha = leaf_off() * PI;
		float gap = v_s * sin(min(alpha, 0.5 * PI));
		float band = 1.0 - smoothstep(0.0, contact_reach * page_size.x, gap);
		float env = smoothstep(0.0, 0.12, alpha) * (1.0 - smoothstep(0.5 * PI, 0.5 * PI + 0.6, alpha));
		c *= 1.0 - contact_dark * band * env;
	}
	ALBEDO = c;
	ROUGHNESS = 0.9;
}
