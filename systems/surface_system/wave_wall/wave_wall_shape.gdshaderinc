// Wall of Water (wave_wall.gd): the wave's cross-section, shared by the
// body and the base splash sheets. Mirrored in wave_wall.gd (_wave_point)
// for emitters and arcs: keep the two in step.
//
// Built like a 9-slice: the line is cut into equal TILES (tile_len metres,
// anchored at the cast line's start, tile0) and every feature that varies
// along the line is either
//   - periodic in the tile (whole harmonics of tile_len): the authored
//     module, identical at every seam, so tiles join without a crack, or
//   - a per-tile variant (hashed from the tile index and the wall's seed)
//     multiplied by a window, sin^2(pi s), that is 0 (and flat) at both
//     seams: each tile differs inside, and never at its edges.
// The END CAPS are the 9-slice corners: per sample, cap_h / cap_w (levels
// row 1) shrink height and width to 0 over the last metre or so of a run
// (a short slice where a neighbouring form took the cubes).
//
// Profile (before lean; a = across toward the curl, y = up from the foot):
// a concave flared foot, a tapering body bending forward a little, then a
// hooked curl of radius curl_r through curl_a radians, thinning to a lip.
// Big low-frequency folds roll up the faces (bend: both faces shift;
// bulge: the body swells).

uniform sampler2D levels : filter_linear, repeat_disable;
uniform int samples = 2;
uniform float length_m = 4.0;
uniform float along0 = 0.0;      // the line's world coordinate at local x 0
uniform float lean = 1.0;        // +1 curl toward local +Z, -1 toward -Z
uniform float tile0 = 0.0;       // world along-coordinate of the first tile seam
uniform float tile_len = 2.0;
uniform float seed = 0.0;
uniform float curl_r = 0.62;
uniform float curl_a = 2.6;
uniform float body_half = 0.26;
uniform float crest_half = 0.1;
uniform float flare_front = 0.55;
uniform float flare_back = 0.42;
uniform float fold_amp = 0.16;
uniform float body_lean = 0.16;

// row 0: r level, g foot y, b top y, a falling
// ux 0..1 over the samples: texel centres, linearly blended between them
float ww_tc(float ux) {
	float n = float(max(samples, 1));
	return (ux * (n - 1.0) + 0.5) / n;
}

vec4 ww_lv(float ux) {
	return textureLod(levels, vec2(ww_tc(ux), 0.25), 0.0);
}

// row 1: r cap (height) 0..1, g cap (width) 0..1
vec4 ww_cap(float ux) {
	return textureLod(levels, vec2(ww_tc(ux), 0.75), 0.0);
}

float ww_hash(float k, float salt) {
	return fract(sin(k * 127.1 + seed * 31.7 + salt * 57.31) * 43758.5453);
}

// s: 0..1 inside the tile, k: tile index, win: 0 at seams, 1 mid-tile
void ww_tile(float xw, out float s, out float k, out float win) {
	float f = (xw - tile0) / tile_len;
	k = floor(f);
	s = f - k;
	float w = sin(PI * s);
	win = w * w;
}

// Crest height factor at xw (1 = wall_height): authored scallops + a
// per-tile +-20 % variant + a slow breath.
float ww_crest(float s, float k, float win, float t) {
	float h1 = ww_hash(k, 1.0);
	float h2 = ww_hash(k, 2.0);
	return 1.0 + 0.05 * cos(TAU * s)
			+ win * (0.2 * (2.0 * h1 - 1.0) + 0.04 * sin(2.0 * TAU * s + TAU * h2))
			+ 0.025 * sin(t * 1.1 + TAU * s);
}

// The fold field (-1.5..1.5): diagonal ridges climbing the face.
float ww_fold(float s, float k, float win, float d, float t) {
	float h3 = ww_hash(k, 3.0);
	float rp = d - t * 0.75;
	return 0.6 * sin(TAU * s + 3.2 * rp + 0.4)
			+ 0.3 * sin(2.0 * TAU * s + 2.4 * rp + 2.1)
			+ win * 0.22 * sin(3.0 * TAU * s + 3.6 * rp + TAU * h3);
}

// The profile point (x across before lean, y up from the foot) at world
// along-coordinate xw, spine share u (0 foot .. 1 lip tip), side sgn (-1
// back, +1 front, the face under the curl), time t.
// Outs: half thickness, metres up the spine, lip share (0 below the curl
// .. 1 at the tip), fold value, spine length.
vec2 ww_point(float xw, vec4 L, vec4 C, float u, float sgn, float t,
		out float th, out float d, out float lip, out float fold, out float ls) {
	float s;
	float k;
	float win;
	ww_tile(xw, s, k, win);
	float h2 = ww_hash(k, 2.0);
	float h3 = ww_hash(k, 3.0);
	float h4 = ww_hash(k, 4.0);
	float lev = L.r;
	float H = max(L.b - L.g, 0.05);
	float ch = ww_crest(s, k, win, t);
	float hs = H * lev * ch * C.r;
	float anim = 0.12 * sin(t * 1.3 - TAU * s) + 0.06 * sin(t * 2.1 + 2.0 * TAU * s);
	float A = curl_a * (1.0 + 0.12 * cos(TAU * s + 0.8) + win * 0.22 * (2.0 * h2 - 1.0)) + anim;
	A = clamp(A * smoothstep(0.45, 1.0, lev) * mix(0.2, 1.0, C.r), 0.0, 3.0);
	float R = min(curl_r * (0.85 + 0.3 * h3 * win + 0.1 * ch), hs * 0.28 + 0.005);
	float a0 = atan(2.0 * body_lean);
	float L1 = max(hs - R * (sin(min(a0 + A, PI * 0.5)) - sin(a0)), 0.0);
	ls = L1 + R * A;
	d = u * ls;
	vec2 P;
	vec2 T;
	lip = 0.0;
	float iL = 1.0 / max(L1, 0.01);
	if (d <= L1 || A < 0.001) {
		float dd = min(d, L1);
		P = vec2(body_lean * dd * dd * iL, dd);
		T = normalize(vec2(2.0 * body_lean * dd * iL, 1.0));
	} else {
		float ph = (d - L1) / R;
		float a = a0 + ph;
		P = vec2(body_lean * L1, L1) + R * vec2(cos(a0) - cos(a), sin(a) - sin(a0));
		T = vec2(sin(a), cos(a));
		lip = ph / A;
	}
	vec2 N = vec2(T.y, -T.x);
	float hn = d / max(hs, 0.05);
	float tb = mix(body_half, crest_half, smoothstep(0.0, 0.85, hn));
	// the roll at the crest swells, then thins to the lip
	tb *= 1.0 + 0.45 * sin(PI * clamp(lip * 1.4, 0.0, 1.0));
	tb *= sqrt(max(1.0 - smoothstep(0.84, 1.0, u), 0.0));
	float churn = 0.2 * sin(2.0 * TAU * s + t * 2.4) + 0.12 * sin(5.0 * TAU * s - t * 3.3)
			+ win * 0.15 * sin(3.0 * TAU * s + t * 1.7 + TAU * h4);
	float flare = (sgn > 0.0 ? flare_front : flare_back) * exp(-d / 0.5) * (1.0 + churn) * smoothstep(0.0, 0.25, lev);
	float F = ww_fold(s, k, win, d, t);
	fold = F;
	float fmask = smoothstep(0.15, 0.8, d) * (1.0 - smoothstep(0.62, 0.95, u)) * lev;
	float bend = fold_amp * F * fmask;
	float bulge = fold_amp * 0.5 * (0.5 + 0.5 * sin(2.0 * TAU * s + 1.7 * (d - t * 0.75) + 1.0 + TAU * h4 * win)) * fmask;
	th = (tb + bulge + flare) * C.g * smoothstep(0.0, 0.3, lev);
	vec2 S = P + N * (th * sgn + bend);
	// a falling stretch topples forward as it sinks; bend, so the foot stays put
	float fall = L.a * (1.0 - lev);
	float ang = fall * 0.9 * smoothstep(0.0, 1.8, d);
	float c = cos(ang);
	float sn = sin(ang);
	return vec2(S.x * c + S.y * sn, -S.x * sn + S.y * c);
}
