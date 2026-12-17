// LAB ONLY. Shared node maths for the PoE2 Twilight Order female caster's holy
// projectile materials (holy_proj.ao, holy_lightning_proj_trail.trl,
// light_proj_impact.pet). Written from the decoded .mat fxgraph stacks and the
// PoE node code (texturing.ffx, utilitynodes.ffx, effects.ffx). Notes:
// D:\poe2_study\notes\holy_proj_materials.md.
// Tags:  PoE: (source code / mat value)  INFERRED: (derived)  NOT IN SOURCE: (stand-in)
// Units: PoE cm, -Z up. Godot m, +Y up. Godot point g = PoE (g.x, g.z, -g.y) * 100.
#ifndef HOLY_COMMON_INC
#define HOLY_COMMON_INC

// INFERRED: PoE Time = seconds. time_override >= 0 freezes it for stills.
uniform float time_override = -1.0;
#define HOLY_T (time_override >= 0.0 ? time_override : TIME)
// NOT IN SOURCE: SyncedRandomSeed (per effect instance). Lab value.
uniform float synced_seed = 0.0;

const float HOLY_PI = 3.14159265;

// ---------------------------------------------------------------- frames
vec3 holy_g2p(vec3 g) { return vec3(g.x, g.z, -g.y) * 100.0; }      // Godot m -> PoE cm
vec3 holy_p2g(vec3 p) { return vec3(p.x, -p.z, p.y) * 0.01; }       // PoE cm -> Godot m
vec3 holy_g2p_dir(vec3 g) { return vec3(g.x, g.z, -g.y); }
vec3 holy_p2g_dir(vec3 p) { return vec3(p.x, -p.z, p.y); }

// ---------------------------------------------------------------- hashes
// PoE Hash33Stable: PCG3 (Jarzynski & Olano) on asuint(p), HashUToF = (x >> 9) / 2^23.
uvec3 holy_pcg3(uvec3 v) {
	v = v * uvec3(1664525u) + uvec3(1013904223u);
	v.x += v.y * v.z;
	v.y += v.z * v.x;
	v.z += v.x * v.y;
	v ^= v >> uvec3(16u);
	v.x += v.y * v.z;
	v.y += v.z * v.x;
	v.z += v.x * v.y;
	return v;
}
vec3 holy_hash3u(uvec3 v) { return vec3(holy_pcg3(v) >> uvec3(9u)) / 8388608.0; }
vec3 holy_hs(vec3 p) { return holy_hash3u(floatBitsToUint(p)); }
vec3 holy_hash3i(ivec3 c) { return holy_hash3u(uvec3(c)); }
// PoE Noise33 / hash33 (Hoskins): p = fract(p * (.1031,.1030,.0973));
// p += dot(p, p.yxz + 19.19); fract((p.xxy + p.yxx) * p.zyx).
vec3 holy_hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 19.19);
	return fract((p.xxy + p.yxx) * p.zyx);
}
// NOT IN SOURCE: NodeIDHash / GraphIDHash / HashUInt11(pass id) are engine
// constants per node; we use fixed literals. holy_nid(k) gives one.
float holy_nid(float k) { return fract(k * 0.6180339887 + 0.137); }

// PoE vnoise31: value noise on the stable hash, smoothstep fade, .x channel.
float holy_vn(vec3 x) {
	vec3 fl = floor(x);
	ivec3 p = ivec3(fl);
	vec3 f = x - fl;
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(holy_hash3i(p).x, holy_hash3i(p + ivec3(1, 0, 0)).x, f.x),
			mix(holy_hash3i(p + ivec3(0, 1, 0)).x, holy_hash3i(p + ivec3(1, 1, 0)).x, f.x), f.y);
	float b = mix(mix(holy_hash3i(p + ivec3(0, 0, 1)).x, holy_hash3i(p + ivec3(1, 0, 1)).x, f.x),
			mix(holy_hash3i(p + ivec3(0, 1, 1)).x, holy_hash3i(p + ivec3(1, 1, 1)).x, f.x), f.y);
	return mix(a, b, f.z);
}

// ---------------------------------------------------------------- curves
// PoE spline keys. Encoding (materials.gd _c()): 10 vec4 =
//   [0..1] t (8 keys), [2..3] v, [4..5] type, [6..7] left dt, [8..9] right dt.
// type: 0 Linear, 1 Flat (slope 0), 2 Smooth (middle (vn-vp)/(tn-tp), end 0),
//       3 Custom / CustomSmooth (fixed slope dv/dt: ldt in, rdt out), -1 padding.
// INFERRED: dt = slope dv/dt of a Hermite segment; a segment with one
// constrained end is quadratic, two constrained ends cubic, none linear.
float holy_kslope(float tp, float vp, float tn, float vn, float kk, float dt, bool has_p, bool has_n, out bool fixed_slope) {
	fixed_slope = kk > 0.5;
	if (kk > 2.5) return dt;
	if (kk > 1.5 && has_p && has_n) return (vn - vp) / max(tn - tp, 1e-5);
	return 0.0;
}
float holy_curve8(vec4 t0, vec4 t1, vec4 v0, vec4 v1, vec4 k0, vec4 k1, vec4 l0, vec4 l1, vec4 r0, vec4 r1, float x) {
	float tt[8] = float[8](t0.x, t0.y, t0.z, t0.w, t1.x, t1.y, t1.z, t1.w);
	float vv[8] = float[8](v0.x, v0.y, v0.z, v0.w, v1.x, v1.y, v1.z, v1.w);
	float kt[8] = float[8](k0.x, k0.y, k0.z, k0.w, k1.x, k1.y, k1.z, k1.w);
	float ld[8] = float[8](l0.x, l0.y, l0.z, l0.w, l1.x, l1.y, l1.z, l1.w);
	float rd[8] = float[8](r0.x, r0.y, r0.z, r0.w, r1.x, r1.y, r1.z, r1.w);
	int n = 8;
	for (int i = 1; i < 8; i++) {
		if (kt[i] < -0.5) { n = i; break; }
	}
	if (x <= tt[0] || n == 1) return vv[0];
	if (x >= tt[n - 1]) return vv[n - 1];
	int i = 0;
	for (int j = 0; j < n - 1; j++) {
		if (x >= tt[j]) i = j;
	}
	float h = max(tt[i + 1] - tt[i], 1e-5);
	float u = clamp((x - tt[i]) / h, 0.0, 1.0);
	float p0 = vv[i];
	float p1 = vv[i + 1];
	bool c0;
	bool c1;
	float s0 = holy_kslope(i > 0 ? tt[i - 1] : 0.0, i > 0 ? vv[i - 1] : 0.0, tt[i + 1], vv[i + 1], kt[i], rd[i], i > 0, true, c0);
	float s1 = holy_kslope(tt[i], vv[i], i + 2 < n ? tt[i + 2] : 0.0, i + 2 < n ? vv[i + 2] : 0.0, kt[i + 1], ld[i + 1], true, i + 2 < n, c1);
	float d0 = s0 * h;
	float d1 = s1 * h;
	if (!c0 && !c1) return mix(p0, p1, u);
	if (c0 && !c1) return p0 + d0 * u + (p1 - p0 - d0) * u * u;
	if (!c0 && c1) return p0 + (2.0 * (p1 - p0) - d1) * u + (d1 - (p1 - p0)) * u * u;
	float u2 = u * u;
	float u3 = u2 * u;
	return (2.0 * u3 - 3.0 * u2 + 1.0) * p0 + (u3 - 2.0 * u2 + u) * d0
			+ (-2.0 * u3 + 3.0 * u2) * p1 + (u3 - u2) * d1;
}
#define HCURVE(c, x) holy_curve8(c[0], c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8], c[9], x)
#define HCURVE_U(name) uniform vec4 name[10]
// PoE Channel_LookUpColor: lut = (R(x), G(x), B(x), A(x));
//   out = min(lut.rgb * max(lut.a, 0) * mult, limiter).
#define HLOOKUP(cr, cg, cb, ca, x, mult, lim) min(vec3(HCURVE(cr, x), HCURVE(cg, x), HCURVE(cb, x)) * max(HCURVE(ca, x), 0.0) * (mult), vec3(lim))

// ---------------------------------------------------------------- node maths
float holy_sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 holy_sat3(vec3 x) { return clamp(x, vec3(0.0), vec3(1.0)); }

// PoE SmoothStep(centre c, steepness s):
//   p = clamp(2 / max(1e-3, 1 - s) - 1, -1e5, 1e5)
//   out = 1 - c + (-pow(sat((1 - max(c, x)) / (1 - c)), p) * (1 - c) + pow(sat(min(c, x) / c), p) * c)
// The 0/0 cases at c = 0 and c = 1 give 0 for that term (HLSL NaN -> sat 0).
float holy_ss(float c, float s, float x) {
	float p = clamp(2.0 / max(1e-3, 1.0 - s) - 1.0, -1e5, 1e5);
	float hi_d = 1.0 - c;
	float hi = abs(hi_d) > 1e-6 ? clamp((1.0 - max(c, x)) / hi_d, 0.0, 1.0) : 0.0;
	float lo = abs(c) > 1e-6 ? clamp(min(c, x) / c, 0.0, 1.0) : 0.0;
	return 1.0 - c + (-pow(hi, p) * hi_d + pow(lo, p) * c);
}
// PoE erosion pattern used by every *_Mask graph: lerp(a * m, a - (1 - m), er).
// (Each graph adds its own saturates; see the call sites.)
float holy_erode(float a, float m, float er) { return mix(a * m, a - (1.0 - m), er); }
// PoE Luminance: (.299, .587, .114).
float holy_luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }
// PoE Vibrance(val, color) = pow(sat(3v^2 - 2v^3), 1 / (color + 1e-6)).
vec3 holy_vibrance(float v, vec3 color) {
	float s = holy_sat(3.0 * v * v - 2.0 * v * v * v);
	return pow(vec3(s), 1.0 / (color + 1e-6));
}
// PoE RemapHue(hue deg, sat, bright, c): Rodrigues about the grey axis, PoE pi 3.1425.
//   b = rot(c) + (2 bright - 1); out = lerp(lum(b), b, 2 sat).
vec3 holy_remap_hue(vec3 c, float hue, float sat, float bright) {
	float ang = hue / 180.0 * 3.1425;
	vec3 k = vec3(0.57735);
	float ca = cos(ang);
	vec3 h = c * ca + cross(k, c) * sin(ang) + k * dot(k, c) * (1.0 - ca);
	vec3 b = h + (2.0 * bright - 1.0);
	return mix(vec3(holy_luma(b)), b, 2.0 * sat);
}
// PoE Rotate(a, uv) = (cos x + sin y, -sin x + cos y).
vec2 holy_rot2(float a, vec2 p) {
	float c = cos(a);
	float s = sin(a);
	return vec2(c * p.x + s * p.y, -s * p.x + c * p.y);
}
// PoE Rotate3(angle vector, pos): axis z = angle / |angle| (default (1,0,0)),
// y = normalize(cross(z, pos)), x = normalize(cross(y, z)), r = dot(x, pos),
// out = x cos r + y sin r + z dot(pos, z) with angle |angle|.
vec3 holy_rot3(vec3 ang, vec3 pos) {
	float a = length(ang);
	vec3 z = a > 1e-6 ? ang / a : vec3(1.0, 0.0, 0.0);
	vec3 yv = cross(z, pos);
	if (length(yv) < 1e-7) return pos;
	vec3 y = normalize(yv);
	vec3 x = normalize(cross(y, z));
	float r = dot(x, pos);
	return x * cos(a) * r + y * sin(a) * r + z * dot(pos, z);
}
// PoE ScaleUVMaya: pivot (0, 1): (uv - rp) * scale + rp.
vec2 holy_scale_uv_maya(vec2 uv, vec2 scale) {
	vec2 rp = vec2(0.0, 1.0);
	return (uv - rp) * scale + rp;
}
// PoE "srgb true" texture slots: decode in the shader (textures are imported linear).
vec3 holy_srgb(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
// PoE Project: clip -> ndc * 0.5 + 0.5.
vec2 holy_project(mat4 proj, vec3 view_pos) {
	vec4 c = proj * vec4(view_pos, 1.0);
	return c.xy / c.w * 0.5 + 0.5;
}
// PoE DepthDistance (cm): length(scene - cam) - length(wp - cam), view space here.
float holy_depth_distance_cm(sampler2D depth_tex, vec2 screen_uv, mat4 inv_proj, vec3 view_pos) {
	float d = texture(depth_tex, screen_uv).r;
	vec4 p = inv_proj * vec4(screen_uv * 2.0 - 1.0, d, 1.0);
	return (length(p.xyz / p.w) - length(view_pos)) * 100.0;
}

// PoE MASK_TextureStatic UV block (non-atlas and atlas share it):
//   base = (UV - 0.5) * pow(len(UV - 0.5), collapse)     [type 2: WorldPos_cm.xy * 0.0024 instead of UV - 0.5]
//   tile = (lerp(T.x, T.y, h.y), lerp(T.z, T.w, h.z)) * lerp(mult, h.z)
//   scroll = (lerp(S.x, S.y, h.x), lerp(S.z, S.w, h.y)) * Time
//   offset = (lerp(O.x, O.y, h.x), lerp(O.z, O.w, h.y))
//   uv = Rotate(lerp(R, h.z), base * tile + scroll) + 0.5 + offset
// Collapse is 0 in every mat here; pow(x, 0) = 1 (also at x = 0) so the factor is dropped.
vec2 holy_mask_uv(vec2 base, vec3 h, vec4 tiling, vec2 mult, vec4 scroll, vec4 offset, vec2 rot, float t) {
	vec2 tile = vec2(mix(tiling.x, tiling.y, h.y), mix(tiling.z, tiling.w, h.z)) * mix(mult.x, mult.y, h.z);
	vec2 scr = vec2(mix(scroll.x, scroll.y, h.x), mix(scroll.z, scroll.w, h.y)) * t;
	vec2 off = vec2(mix(offset.x, offset.y, h.x), mix(offset.z, offset.w, h.y));
	return holy_rot2(mix(rot.x, rot.y, h.z), base * tile + scr) + 0.5 + off;
}

// Quaternions (x, y, z, w), Hamilton product.
vec4 holy_qmul(vec4 a, vec4 b) {
	return vec4(a.w * b.xyz + b.w * a.xyz + cross(a.xyz, b.xyz), a.w * b.w - dot(a.xyz, b.xyz));
}
vec3 holy_qrot(vec4 q, vec3 v) {
	vec3 t = 2.0 * cross(q.xyz, v);
	return v + q.w * t + cross(q.xyz, t);
}

#endif
