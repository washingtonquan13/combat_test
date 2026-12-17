// LAB ONLY. Shared node maths for the PoE2 Twilight Order Sorcerer (Act 4) holy
// fire beam materials (metadata/effects/spells/monsters_effects/act4_four/
// twilightordersorceror/holy_firebeam/mat/*.mat and the art/ render mats).
// Helpers are sb_ copies of caster_proj/shaders/holy_common.gdshaderinc (not included
// from there). Notes: D:\poe2_study\notes\holy_beam_materials.md.
// Tags:  PoE: (source code / mat value)  INFERRED: (derived)  NOT IN SOURCE: (stand-in)
// Units: PoE cm, -Z up. Godot m, +Y up. Godot point g = PoE (g.x, g.z, -g.y) * 100.
#ifndef SB_COMMON_INC
#define SB_COMMON_INC

// INFERRED: PoE Time = seconds. time_override >= 0 freezes it for stills.
uniform float time_override = -1.0;
#define SB_T (time_override >= 0.0 ? time_override : TIME)
// NOT IN SOURCE: SyncedRandomSeed (per effect instance). Lab value.
uniform float synced_seed = 0.0;

const float SB_PI = 3.14159265;

// ---------------------------------------------------------------- frames
vec3 sb_g2p(vec3 g) { return vec3(g.x, g.z, -g.y) * 100.0; }      // Godot m -> PoE cm
vec3 sb_p2g(vec3 p) { return vec3(p.x, -p.z, p.y) * 0.01; }       // PoE cm -> Godot m
vec3 sb_g2p_dir(vec3 g) { return vec3(g.x, g.z, -g.y); }
vec3 sb_p2g_dir(vec3 p) { return vec3(p.x, -p.z, p.y); }

// ---------------------------------------------------------------- hashes
// PoE Hash33Stable: PCG3 (Jarzynski & Olano) on asuint(p), HashUToF = (x >> 9) / 2^23.
uvec3 sb_pcg3(uvec3 v) {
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
vec3 sb_hash3u(uvec3 v) { return vec3(sb_pcg3(v) >> uvec3(9u)) / 8388608.0; }
vec3 sb_hs(vec3 p) { return sb_hash3u(floatBitsToUint(p)); }
vec3 sb_hash3i(ivec3 c) { return sb_hash3u(uvec3(c)); }
// PoE Noise33 / hash33 (Hoskins): p = fract(p * (.1031,.1030,.0973));
// p += dot(p, p.yxz + 19.19); fract((p.xxy + p.yxx) * p.zyx).
vec3 sb_hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 19.19);
	return fract((p.xxy + p.yxx) * p.zyx);
}
// NOT IN SOURCE: NodeIDHash / GraphIDHash / HashUInt11(pass id) are engine
// constants per node; we use fixed literals. sb_nid(k) gives one.
float sb_nid(float k) { return fract(k * 0.6180339887 + 0.137); }

// PoE vnoise31: value noise on the stable hash, smoothstep fade, .x channel.
float sb_vn(vec3 x) {
	vec3 fl = floor(x);
	ivec3 p = ivec3(fl);
	vec3 f = x - fl;
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(sb_hash3i(p).x, sb_hash3i(p + ivec3(1, 0, 0)).x, f.x),
			mix(sb_hash3i(p + ivec3(0, 1, 0)).x, sb_hash3i(p + ivec3(1, 1, 0)).x, f.x), f.y);
	float b = mix(mix(sb_hash3i(p + ivec3(0, 0, 1)).x, sb_hash3i(p + ivec3(1, 0, 1)).x, f.x),
			mix(sb_hash3i(p + ivec3(0, 1, 1)).x, sb_hash3i(p + ivec3(1, 1, 1)).x, f.x), f.y);
	return mix(a, b, f.z);
}

// ---------------------------------------------------------------- curves
// PoE spline keys. Encoding (materials.gd _c()): 10 vec4 =
//   [0..1] t (8 keys), [2..3] v, [4..5] type, [6..7] left dt, [8..9] right dt.
// type: 0 Linear, 1 Flat (slope 0), 2 Smooth (middle (vn-vp)/(tn-tp), end 0),
//       3 Custom / CustomSmooth (fixed slope dv/dt: ldt in, rdt out), -1 padding.
// INFERRED: dt = slope dv/dt of a Hermite segment; a segment with one
// constrained end is quadratic, two constrained ends cubic, none linear.
float sb_kslope(float tp, float vp, float tn, float vn, float kk, float dt, bool has_p, bool has_n, out bool fixed_slope) {
	fixed_slope = kk > 0.5;
	if (kk > 2.5) return dt;
	if (kk > 1.5 && has_p && has_n) return (vn - vp) / max(tn - tp, 1e-5);
	return 0.0;
}
float sb_curve8(vec4 t0, vec4 t1, vec4 v0, vec4 v1, vec4 k0, vec4 k1, vec4 l0, vec4 l1, vec4 r0, vec4 r1, float x) {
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
	float s0 = sb_kslope(i > 0 ? tt[i - 1] : 0.0, i > 0 ? vv[i - 1] : 0.0, tt[i + 1], vv[i + 1], kt[i], rd[i], i > 0, true, c0);
	float s1 = sb_kslope(tt[i], vv[i], i + 2 < n ? tt[i + 2] : 0.0, i + 2 < n ? vv[i + 2] : 0.0, kt[i + 1], ld[i + 1], true, i + 2 < n, c1);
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
#define SCURVE(c, x) sb_curve8(c[0], c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8], c[9], x)
#define SCURVE_U(name) uniform vec4 name[10]
// PoE Channel_LookUpColor: lut = (R(x), G(x), B(x), A(x));
//   out = min(lut.rgb * max(lut.a, 0) * mult, limiter).
#define SLOOKUP(cr, cg, cb, ca, x, mult, lim) min(vec3(SCURVE(cr, x), SCURVE(cg, x), SCURVE(cb, x)) * max(SCURVE(ca, x), 0.0) * (mult), vec3(lim))

// ---------------------------------------------------------------- node maths
float sb_sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sb_sat3(vec3 x) { return clamp(x, vec3(0.0), vec3(1.0)); }

// PoE SmoothStep(centre c, steepness s):
//   p = clamp(2 / max(1e-3, 1 - s) - 1, -1e5, 1e5)
//   out = 1 - c + (-pow(sat((1 - max(c, x)) / (1 - c)), p) * (1 - c) + pow(sat(min(c, x) / c), p) * c)
// The 0/0 cases at c = 0 and c = 1 give 0 for that term (HLSL NaN -> sat 0).
float sb_ss(float c, float s, float x) {
	float p = clamp(2.0 / max(1e-3, 1.0 - s) - 1.0, -1e5, 1e5);
	float hi_d = 1.0 - c;
	float hi = abs(hi_d) > 1e-6 ? clamp((1.0 - max(c, x)) / hi_d, 0.0, 1.0) : 0.0;
	float lo = abs(c) > 1e-6 ? clamp(min(c, x) / c, 0.0, 1.0) : 0.0;
	return 1.0 - c + (-pow(hi, p) * hi_d + pow(lo, p) * c);
}
// PoE erosion pattern used by every *_Mask graph: lerp(a * m, a - (1 - m), er).
// (Each graph adds its own saturates; see the call sites.)
float sb_erode(float a, float m, float er) { return mix(a * m, a - (1.0 - m), er); }
// PoE Luminance: (.299, .587, .114).
float sb_luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }
// PoE Vibrance(val, color) = pow(sat(3v^2 - 2v^3), 1 / (color + 1e-6)).
vec3 sb_vibrance(float v, vec3 color) {
	float s = sb_sat(3.0 * v * v - 2.0 * v * v * v);
	return pow(vec3(s), 1.0 / (color + 1e-6));
}
// PoE RemapHue(hue deg, sat, bright, c): Rodrigues about the grey axis, PoE pi 3.1425.
//   b = rot(c) + (2 bright - 1); out = lerp(lum(b), b, 2 sat).
vec3 sb_remap_hue(vec3 c, float hue, float sat, float bright) {
	float ang = hue / 180.0 * 3.1425;
	vec3 k = vec3(0.57735);
	float ca = cos(ang);
	vec3 h = c * ca + cross(k, c) * sin(ang) + k * dot(k, c) * (1.0 - ca);
	vec3 b = h + (2.0 * bright - 1.0);
	return mix(vec3(sb_luma(b)), b, 2.0 * sat);
}
// PoE Rotate(a, uv) = (cos x + sin y, -sin x + cos y).
vec2 sb_rot2(float a, vec2 p) {
	float c = cos(a);
	float s = sin(a);
	return vec2(c * p.x + s * p.y, -s * p.x + c * p.y);
}
// PoE Rotate3(angle vector, pos): axis z = angle / |angle| (default (1,0,0)),
// y = normalize(cross(z, pos)), x = normalize(cross(y, z)), r = dot(x, pos),
// out = x cos r + y sin r + z dot(pos, z) with angle |angle|.
vec3 sb_rot3(vec3 ang, vec3 pos) {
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
vec2 sb_scale_uv_maya(vec2 uv, vec2 scale) {
	vec2 rp = vec2(0.0, 1.0);
	return (uv - rp) * scale + rp;
}
// PoE "srgb true" texture slots: decode in the shader (textures are imported linear).
vec3 sb_srgb(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
// PoE Project: clip -> ndc * 0.5 + 0.5.
vec2 sb_project(mat4 proj, vec3 view_pos) {
	vec4 c = proj * vec4(view_pos, 1.0);
	return c.xy / c.w * 0.5 + 0.5;
}
// PoE DepthDistance (cm): length(scene - cam) - length(wp - cam), view space here.
float sb_depth_distance_cm(sampler2D depth_tex, vec2 screen_uv, mat4 inv_proj, vec3 view_pos) {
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
vec2 sb_mask_uv(vec2 base, vec3 h, vec4 tiling, vec2 mult, vec4 scroll, vec4 offset, vec2 rot, float t) {
	vec2 tile = vec2(mix(tiling.x, tiling.y, h.y), mix(tiling.z, tiling.w, h.z)) * mix(mult.x, mult.y, h.z);
	vec2 scr = vec2(mix(scroll.x, scroll.y, h.x), mix(scroll.z, scroll.w, h.y)) * t;
	vec2 off = vec2(mix(offset.x, offset.y, h.x), mix(offset.z, offset.w, h.y));
	return sb_rot2(mix(rot.x, rot.y, h.z), base * tile + scr) + 0.5 + off;
}

// Quaternions (x, y, z, w), Hamilton product.
vec4 sb_qmul(vec4 a, vec4 b) {
	return vec4(a.w * b.xyz + b.w * a.xyz + cross(a.xyz, b.xyz), a.w * b.w - dot(a.xyz, b.xyz));
}
vec3 sb_qrot(vec4 q, vec3 v) {
	vec3 t = 2.0 * cross(q.xyz, v);
	return v + q.w * t + cross(q.xyz, t);
}


// ================================================================ sorcerer beam additions
// ---------------------------------------------------------------- more node maths
// PoE FitRange(value; in_min; in_max; out_min; out_max), None = 0:
//   (v - in_min) * (out_max - out_min) / (d != 0 ? d : 1) + out_min, d = in_max - in_min.
float sb_fit(float v, float imin, float imax, float omin, float omax) {
	float d = imax - imin;
	return (v - imin) * (omax - omin) / (d != 0.0 ? d : 1.0) + omin;
}
vec2 sb_sat2(vec2 x) { return clamp(x, vec2(0.0), vec2(1.0)); }
// PoE Muddle(uv, freq, uv speed, intensity):
//   uv + (sin(uv.x freq + speed.x T), cos(uv.y freq + speed.y T)) * (I / max(1e-7, freq)).
vec2 sb_muddle(vec2 uv, float freq, vec2 speed, float inten, float t) {
	return uv + vec2(sin(uv.x * freq + speed.x * t), cos(uv.y * freq + speed.y * t)) * (inten / max(1e-7, freq));
}
// PoE MuddleTex(TEX; sampler; freq [1]; scroll [0]; I [0]) with variance:
//   muv = uv * freq + T * scroll + variance; uv + (tex(muv).rg - 0.5) * I.
vec2 sb_muddletex(sampler2D tex, bool srgb, vec2 uv, float freq, vec2 scroll, float inten, float variance, float t) {
	vec2 muv = uv * freq + t * scroll + variance;
	vec3 c = texture(tex, muv).rgb;
	if (srgb) c = sb_srgb(c);
	return uv + (c.rg - 0.5) * inten;
}
// PoE RotateUV: rotate about the centre 0.5.
vec2 sb_rotate_uv(vec2 uv, float a) { return sb_rot2(a, uv - 0.5) + 0.5; }
// PoE RadiusToPolarNorm(r): (length(r), atan2(r.y, r.x) / 3.1415 * 0.5 + 0.5).
vec2 sb_polar(vec2 r) { return vec2(length(r), atan(r.y, r.x) / 3.1415 * 0.5 + 0.5); }
// PoE SampleDispersedTexture(lod, d):
//   lod(uv) (1,0,0,1/3) + lod(uv + d/2) (0,1,0,1/3) + lod(uv + d) (0,0,1,1/3).
vec4 sb_dispersed(sampler2D tex, vec2 uv, vec2 d, float lod) {
	return textureLod(tex, uv, lod) * vec4(1.0, 0.0, 0.0, 1.0 / 3.0)
			+ textureLod(tex, uv + d * 0.5, lod) * vec4(0.0, 1.0, 0.0, 1.0 / 3.0)
			+ textureLod(tex, uv + d, lod) * vec4(0.0, 0.0, 1.0, 1.0 / 3.0);
}
// PoE Flipbook: fc = size.x size.y; f0 = clamp(frame (fc - 1), 0, fc - 1);
// f1 = clamp(f0 + 1, 0, fc - 1); blend = frac(f0);
// frame uv(i) = frac(uv) / size + (frac((i + .5) / size.x) - .5 / size.x, floor((i + .5) / size.x) / size.y).
vec2 sb_fb_uv(vec2 uv, float i, vec2 size) {
	return fract(uv) / size + vec2(fract((i + 0.5) / size.x) - 0.5 / size.x, floor((i + 0.5) / size.x) / size.y);
}
vec4 sb_flipbook(sampler2D tex, vec2 uv, float frame, vec2 size) {
	float fc = size.x * size.y;
	float f0 = clamp(frame * (fc - 1.0), 0.0, fc - 1.0);
	float f1 = clamp(f0 + 1.0, 0.0, fc - 1.0);
	float b = fract(f0);
	// NOT IN SOURCE: explicit gradients so frac() does not break the mip choice.
	vec2 gx = dFdx(uv) / size;
	vec2 gy = dFdy(uv) / size;
	vec4 a0 = textureGrad(tex, sb_fb_uv(uv, floor(f0), size), gx, gy);
	vec4 a1 = textureGrad(tex, sb_fb_uv(uv, floor(f1), size), gx, gy);
	return mix(a0, a1, b);
}
// PoE FresnelFactor: clamp(pow(sat(1 - dot(normalize(cam - wp), N)), 5), 1e-5, 1 - 1e-5).
float sb_fresnel(vec3 cam, vec3 wp, vec3 n) {
	return clamp(pow(sb_sat(1.0 - dot(normalize(cam - wp), n)), 5.0), 1e-5, 1.0 - 1e-5);
}
// PoE MakeQuat(angle, axis): (axis sin(a/2), cos(a/2)).
vec4 sb_quat(float a, vec3 axis) { return vec4(axis * sin(a * 0.5), cos(a * 0.5)); }

// ---------------------------------------------------------------- vertex nodes (PoE local cm)
// PoE OffsetLocal (legacy 28_09_2024 graph, @LocalTransform_Calc):
//   h = Hash33Stable(seed, 2, frac(seed 2)); off = lerp(Offset.xy, h)
//   h4 = Hash33Stable(1, seed, 2); q = (Q(rotY h4.y, Y) Q(rotX h4.x, X)) Q(rotZ h4.z, -Z)
//   pos = R pos + (rotate ? q off : off); normal = R n (rotation: inverse transpose = R).
void sb_offsetlocal(inout vec3 p, inout vec3 n, float seed, vec2 ox, vec2 oy, vec2 oz, bool rot_off,
		vec2 rx, vec2 ry, vec2 rz) {
	vec3 h = sb_hs(vec3(seed, 2.0, fract(seed * 2.0)));
	vec3 off = vec3(mix(ox.x, ox.y, h.x), mix(oy.x, oy.y, h.y), mix(oz.x, oz.y, h.z));
	vec3 h4 = sb_hs(vec3(1.0, seed, 2.0));
	vec4 q = sb_qmul(sb_qmul(sb_quat(mix(ry.x, ry.y, h4.y), vec3(0.0, 1.0, 0.0)),
			sb_quat(mix(rx.x, rx.y, h4.x), vec3(1.0, 0.0, 0.0))),
			sb_quat(mix(rz.x, rz.y, h4.z), vec3(0.0, 0.0, -1.0)));
	p = sb_qrot(q, p) + (rot_off ? sb_qrot(q, off) : off);
	n = sb_qrot(q, n);
}
// PoE VTX_PosRotOffset (@LocalTransform): h = Hash33Stable(SyncedRandomSeed, NodeIDHash, seed);
//   r = (lerp(RX, h.x), lerp(RY, h.y), lerp(RZ, h.z)); t = (lerp(TX, h.z), lerp(TY, h.x), lerp(TZ, h.y))
//   pos = Rot3(x, Rot3(y, Rot3(z, pos + t))); n = Rot3(x, Rot3(y, Rot3(z, n))).
void sb_posrotoffset(inout vec3 p, inout vec3 n, float seed, float nid, vec2 rx, vec2 ry, vec2 rz,
		vec2 tx, vec2 ty, vec2 tz) {
	vec3 h = sb_hs(vec3(synced_seed, nid, seed));
	vec3 r = vec3(mix(rx.x, rx.y, h.x), mix(ry.x, ry.y, h.y), mix(rz.x, rz.y, h.z));
	vec3 t = vec3(mix(tx.x, tx.y, h.z), mix(ty.x, ty.y, h.x), mix(tz.x, tz.y, h.y));
	p = sb_rot3(vec3(r.x, 0.0, 0.0), sb_rot3(vec3(0.0, r.y, 0.0), sb_rot3(vec3(0.0, 0.0, r.z), p + t)));
	n = sb_rot3(vec3(r.x, 0.0, 0.0), sb_rot3(vec3(0.0, r.y, 0.0), sb_rot3(vec3(0.0, 0.0, r.z), n)));
}
// PoE fx_cylinder (pinch cones, @LocalTransform):
//   z0 = |z|; s2 = (z0 / 100, 1 - z0 / 100) sat2(TBI); s3 = s2 + TBM; r = RH.x + 1
//   p7 = xy (IM + 1); p8 = p7 BM; xy = lerp(xy, r lerp(p7, p8, s2.y), sat(s3.x + s3.y)); z *= RH.y + 1.
void sb_fx_cyl(inout vec3 p, vec2 rh, vec2 tbi, vec2 tbm, vec2 im, vec2 bm) {
	float z0 = abs(p.z);
	vec2 s2 = vec2(z0 / 100.0, 1.0 - z0 / 100.0) * sb_sat2(tbi);
	vec2 s3 = s2 + tbm;
	float r = rh.x + 1.0;
	vec2 p7 = p.xy * (im + 1.0);
	vec2 p8 = p7 * bm;
	p.xy = mix(p.xy, r * mix(p7, p8, s2.y), sb_sat(s3.x + s3.y));
	p.z = p.z * (rh.y + 1.0);
}
// PoE fx_ring (shimmerwave, @LocalTransform):
//   L = len(xy) 0.01; m3 = SS(0, .8)(1 - sat(L)); e = pow(sat(VC.w), .4)
//   f7 = fit(sat(fit(e, 0..1 -> 0..1)), 0..1 -> .8..-1); pos = lerp(pos, pos (f7, f7, 1), sat(m3)).
void sb_fx_ring(inout vec3 p, float vcw) {
	float l = length(p.xy) * 0.01;
	float m3 = sb_ss(0.0, 0.8, 1.0 - sb_sat(l));
	float e = pow(sb_sat(vcw), 0.4);
	float f7 = sb_fit(sb_sat(sb_fit(e, 0.0, 1.0, 0.0, 1.0)), 0.0, 1.0, 0.8, -1.0);
	p = mix(p, p * vec3(f7, f7, 1.0), sb_sat(m3));
}

// ---------------------------------------------------------------- placement
// Contract with beam_process.gdshader (other agent; read-only for us):
//   TRANSFORM basis = R * diag(scale_poe) * FROM_POE^T (columns: PoE X, -Z, Y), 1 m mesh/quad
//   (= 100 cm x PoE scale); dead particles have a zero basis.
//   face_vel emitters: columns (x sc.x, up sc.z, y sc.y), y = velocity dir.
//   COLOR = (rgb curve or 1, alpha curve); INSTANCE_CUSTOM = (roll, phase, seed, member / (group - 1)).
// bb_mode (materials.gd sets it per PoE render-pass face lock):
//   0 mesh, world basis (PoE lock None / Along)      1 camera sprite (quads)
//   2 axial sprite around col2 (velocity)           3 ribbon (chaintotrail, own vertex code)
//   4 camera-locked mesh (PoE lock Camera on a mesh)
uniform int bb_mode = 0;
// INFERRED: material-side Scale_XYZ (PoE axes), applied after the local vertex nodes.
uniform vec3 p_scale = vec3(1.0);

varying vec4 v_vc;    // PoE VertexColor @VertexInit
varying vec4 v_cus;   // INSTANCE_CUSTOM (roll, ParticlePhase, RandomSeed, group pos)
varying vec3 v_wp;    // world position, Godot m
varying vec3 v_wn;    // world normal
varying vec2 v_vuv;   // PoE VertexUV (original mesh UV, or the ribbon's chain UV)
varying vec3 v_ppos;  // ParticlesRender::ParticlePosition (world, Godot m)

const mat3 SB_FROM_POE = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 0.0, 1.0), vec3(0.0, -1.0, 0.0));

// p, n: PoE local (cm), after the material's local vertex nodes.
vec3 sb_place(int mode, mat4 M, mat4 iv, vec3 cam, float roll, vec3 p, vec3 n, out vec3 n_out) {
	vec3 o = M[3].xyz;
	if (mode == 1) {
		// INFERRED: PoE sprite = camera-facing quad, size (scale.x, scale.y) = (|col0|, |col2|),
		// roll = CUSTOM.x (sign INFERRED). Sprite local frame: x right, y up, z to camera.
		vec2 sz = vec2(length(M[0].xyz), length(M[2].xyz));
		vec3 lp = vec3(sb_rot2(roll, p.xy * sz), p.z * sz.x);
		vec3 ln = vec3(sb_rot2(roll, n.xy), n.z);
		vec3 rx = normalize(iv[0].xyz);
		vec3 uy = normalize(iv[1].xyz);
		vec3 fz = normalize(iv[2].xyz);
		n_out = normalize(rx * ln.x + uy * ln.y + fz * ln.z);
		return o + (rx * lp.x + uy * lp.y + fz * lp.z) * 0.01;
	} else if (mode == 2) {
		// INFERRED: Camera_Velocity style quad: y along col2 (velocity), x = y cross to-camera.
		float ly = length(M[2].xyz);
		vec3 y = ly > 1e-8 ? M[2].xyz / ly : vec3(0.0, 1.0, 0.0);
		vec3 x = cross(y, normalize(cam - o));
		x = length(x) > 1e-6 ? normalize(x) : normalize(cross(y, abs(y.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
		vec3 z = cross(x, y);
		n_out = normalize(x * n.x + y * n.y + z * n.z);
		return o + (x * (p.x * length(M[0].xyz)) + y * (p.y * ly) + z * p.z) * 0.01;
	} else if (mode == 4) {
		// INFERRED: PoE Camera lock on a mesh: the particle's PoE-local frame is camera
		// space (x right, y down, z forward), emitter basis taken as identity.
		mat3 b = mat3(M);
		vec3 sc = vec3(length(b[0]), length(b[2]), length(b[1]));
		if (sc.x < 1e-8 || sc.y < 1e-8 || sc.z < 1e-8) { n_out = vec3(0.0, 0.0, 1.0); return o; }
		mat3 rg = mat3(b[0] / sc.x, b[1] / sc.z, b[2] / sc.y);
		mat3 rp = transpose(SB_FROM_POE) * rg * SB_FROM_POE;
		vec3 lp = rp * (p * sc);
		vec3 ln = rp * n;
		mat3 ivb = mat3(iv);
		n_out = normalize(ivb * vec3(ln.x, -ln.y, -ln.z));
		return o + ivb * vec3(lp.x, -lp.y, -lp.z) * 0.01;
	}
	// mode 0: the particle's own world basis (mesh path).
	mat3 b = mat3(M);
	mat3 cof = mat3(cross(b[1], b[2]), cross(b[2], b[0]), cross(b[0], b[1]));
	vec3 nn = cof * sb_p2g_dir(n) * sign(dot(b[0], cross(b[1], b[2])));
	n_out = length(nn) > 1e-12 ? normalize(nn) : vec3(0.0, 1.0, 0.0);
	return (M * vec4(sb_p2g(p), 1.0)).xyz;
}

// Vertex stage frame: SB_BEGIN gives p, n (PoE local cm); the shader runs its local
// vertex nodes on them; SB_END scales, places and writes VERTEX / NORMAL (view space).
#define SB_BEGIN v_vc = COLOR; v_cus = INSTANCE_CUSTOM; v_vuv = UV; vec3 p; vec3 n; \
	if (bb_mode == 1 || bb_mode == 2) { p = vec3(VERTEX.xy, 0.0) * 100.0; n = vec3(0.0, 0.0, 1.0); } \
	else { p = sb_g2p(VERTEX); n = sb_g2p_dir(NORMAL); }
#define SB_END p *= p_scale; vec3 wn; vec3 wp = sb_place(bb_mode, MODEL_MATRIX, INV_VIEW_MATRIX, CAMERA_POSITION_WORLD, INSTANCE_CUSTOM.x, p, n, wn); \
	v_ppos = MODEL_MATRIX[3].xyz; v_wp = wp; v_wn = wn; \
	VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz; NORMAL = normalize(mat3(VIEW_MATRIX) * wn);

// ---------------------------------------------------------------- ribbons (chaintotrail)
// NOT IN SOURCE (contract): the render pass cannot read neighbour particles. INFERRED stand-in:
// group members sit on the line chain_start -> chain_end (beam_process places member i at
// mix(origin, bone1, i / (n - 1))), so neighbour k = own position + k * step. Neighbour
// scale / rotation / custom = own. Lab defaults = sorcerer_beam_lab HAND / TARGET.
uniform vec3 chain_start = vec3(0.0, 1.3, 0.0);
uniform vec3 chain_end = vec3(0.0, 1.3, -10.0);
uniform float group_n = 32.0;          // PoE: Loop_Ribbons group 32
// NOT IN SOURCE: ReadParticleGroupAtIndex(0).seed (group member 0's seed) is not readable
// here; one constant per pass stands in (all members share it, as in PoE).
uniform float group_seed = 0.5;

// PoE MakeHermiteSpline3D(p0..p3, t0..t3, strength 1), precision 5e-2.
void sb_hermite(vec3 p0, vec3 p1, vec3 p2, vec3 p3, float dt0, float dt1, float dt2, float t,
		out vec3 pos, out vec3 der) {
	const float PREC = 5e-2;
	vec3 dp0 = p1 - p0;
	vec3 dp1 = p2 - p1;
	vec3 dp2 = p3 - p2;
	vec3 m1 = (dt0 < PREC || dt1 < PREC) ? vec3(0.0) : mix(dp0 * dt1 / dt0, dp1, dt0 / (dt0 + dt1));
	vec3 m2 = (dt1 < PREC || dt2 < PREC) ? vec3(0.0) : mix(dp1, dp2 * dt1 / dt2, dt1 / (dt1 + dt2));
	vec4 c1; vec4 c2; vec4 c3; vec4 c4;
	if (dt1 < PREC) {
		c1 = vec4(0.0, 0.0, 0.0, 1.0); c2 = vec4(0.0); c3 = vec4(0.0); c4 = vec4(0.0);
	} else if (dt0 < PREC && dt2 < PREC) {
		c1 = vec4(0.0, 0.0, -1.0, 1.0); c2 = vec4(0.0, 0.0, 1.0, 0.0); c3 = vec4(0.0); c4 = vec4(0.0);
	} else if (dt0 < PREC) {
		c1 = vec4(0.0, 1.0, -2.0, 1.0); c2 = vec4(0.0, -1.0, 2.0, 0.0); c3 = vec4(0.0); c4 = vec4(0.0, 1.0, -1.0, 0.0);
	} else if (dt2 < PREC) {
		c1 = vec4(0.0, -1.0, 0.0, 1.0); c2 = vec4(0.0, 1.0, 0.0, 0.0); c3 = vec4(0.0, -1.0, 1.0, 0.0); c4 = vec4(0.0);
	} else {
		c1 = vec4(2.0, -3.0, 0.0, 1.0); c2 = vec4(-2.0, 3.0, 0.0, 0.0); c3 = vec4(1.0, -2.0, 1.0, 0.0); c4 = vec4(1.0, -1.0, 0.0, 0.0);
	}
	vec4 tv = vec4(t * t * t, t * t, t, 1.0);
	vec4 dv = vec4(3.0 * t * t, 2.0 * t, 1.0, 0.0);
	pos = dot(c1, tv) * p1 + dot(c2, tv) * p2 + dot(c3, tv) * m1 + dot(c4, tv) * m2;
	der = dot(c1, dv) * p1 + dot(c2, dv) * p2 + dot(c3, dv) * m1 + dot(c4, dv) * m2;
}
// Neighbours p0 = index - 1, p1 = self, p2 = + 1, p3 = + 2 (clamped to the group); t_i = indices.
void sb_chain(vec3 own, float gi, float t, out vec3 pivot, out vec3 der) {
	float n = max(group_n, 1.0);
	vec3 st = (chain_end - chain_start) / max(n - 1.0, 1.0);
	float t0 = clamp(gi - 1.0, 0.0, n - 1.0);
	float t2 = clamp(gi + 1.0, 0.0, n - 1.0);
	float t3 = clamp(gi + 2.0, 0.0, n - 1.0);
	sb_hermite(own + (t0 - gi) * st, own, own + (t2 - gi) * st, own + (t3 - gi) * st,
			gi - t0, t2 - gi, t3 - t2, t, pivot, der);
}
vec3 sb_safe_norm(vec3 v) { float l = length(v); return l > 1e-12 ? v / l : vec3(0.0); }

// PoE chaintotrail body. width_cm = scale.x W Shape SOL (the shader computes it).
// face_cam: Binormal = cross(normalize(cam - Pivot), normalize(der)) (not renormalised).
// else:     f = rot(q, (0,0,-1)), xr = rot(q, (1,0,0)) (Godot: col1, col0 directions);
//           Binormal = cross(|dot(f, tn)| < .99 ? f : cross(tn, xr), tn).
// pos = Pivot - Binormal width (sat(uv).x 2 - 1); Normal = normalize(cross(T, B)), flipped
// to face the camera.
vec3 sb_ribbon_pos(mat4 M, vec3 cam, vec3 pivot, vec3 der, bool face_cam, float width_cm, float u,
		out vec3 n_out) {
	vec3 tn = sb_safe_norm(der);
	vec3 b;
	if (face_cam) {
		b = cross(normalize(cam - pivot), tn);
	} else {
		vec3 f = sb_safe_norm(M[1].xyz);
		vec3 xr = sb_safe_norm(M[0].xyz);
		b = cross(abs(dot(f, tn)) < 0.99 ? f : cross(tn, xr), tn);
	}
	vec3 pos = pivot - b * (width_cm * 0.01) * (sb_sat(u) * 2.0 - 1.0);
	vec3 nn = sb_safe_norm(cross(tn, b));
	if (dot(cam - pos, nn) < 0.0) nn = -nn;
	n_out = nn;
	return pos;
}

// ---------------------------------------------------------------- pixel helpers
// PoE ZBias (@UVSetup): pos += DepthChange * 100 cm * normalize(cam - pos); custom depth.
// View space (camera at 0); step capped short of the camera (NOT IN SOURCE, caster precedent).
vec3 sb_zbias_pos(vec3 vtx, float zbias) {
	float vlen = length(vtx);
	return vtx - vtx / max(vlen, 1e-6) * min(zbias, max(vlen - 0.01, 0.0));
}
float sb_depth(mat4 proj, vec3 zp) {
	vec4 zc = proj * vec4(zp, 1.0);
	return clamp(zc.z / zc.w, 0.0, 1.0);
}
// PoE SoftAlphaParticle factor: sat(SS(0, 0)(DepthDistance / Distance)).
float sb_soft(sampler2D depth_tex, vec2 suv, mat4 inv_proj, vec3 view_pos, float dist_cm) {
	float dd = sb_depth_distance_cm(depth_tex, suv, inv_proj, view_pos);
	return sb_sat(sb_ss(0.0, 0.0, dd / dist_cm));
}
// PoE Project for a world position (screen 0..1).
vec2 sb_project_world(mat4 proj, mat4 view, vec3 wp) {
	return sb_project(proj, (view * vec4(wp, 1.0)).xyz);
}

// ---------------------------------------------------------------- shared fragment nodes
// PoE general/luminancealpha: a = sat(SS(c, s)(a luma(rgb))) (FitToAlphaTestRange 0).
void sb_lumalpha(inout vec4 alb, float c, float s) {
	alb.a = sb_sat(sb_ss(c, s, alb.a * sb_luma(alb.rgb)));
}
// PoE general/addgrittyness_albedo_tex:
//   uv = UV tile + T scroll + (seed - .5) 2 [SI]; s = SS(ss)(luma(tex));
//   a *= sat(pow(s, apow)) (Affect Albedo Alpha); rgb *= sat(pow(s, rgbpow)); rgb *= Final.
// NOT IN SOURCE: max(s, 0) before pow (GLSL pow of a negative is undefined).
void sb_gritty(inout vec4 alb, sampler2D tex, bool srgb, vec2 uv, vec2 tile, vec2 scroll, float si,
		float seed, vec2 ss, bool aff_a, float apow, bool aff_rgb, float rgbpow, float fin, float t) {
	vec3 c = texture(tex, uv * tile + t * scroll + (seed - 0.5) * 2.0 * si).rgb;
	if (srgb) c = sb_srgb(c);
	float s = max(sb_ss(ss.x, ss.y, sb_luma(c)), 0.0);
	if (aff_a) alb.a = alb.a * sb_sat(pow(s, apow));
	if (aff_rgb) alb.rgb = alb.rgb * sb_sat(pow(s, rgbpow));
	alb.rgb *= fin;
}
// PoE colorcorrection/albedohueshift_fromalpha_prelight:
//   rgb = lerp(rgb, RemapHue(hue 360, sat, .5)(rgb), SS(m.x, m.y)(1 - a)).
void sb_hueshift_fromalpha(inout vec4 alb, float hue, float sat, vec2 m) {
	alb.rgb = mix(alb.rgb, sb_remap_hue(alb.rgb, hue * 360.0, sat, 0.5), sb_ss(m.x, m.y, 1.0 - alb.a));
}
// PoE rgbmult_albedo_hdr: rgb = RemapHue(1 deg, .5, .5)(C rgb I).
void sb_rgbmult_hdr(inout vec4 alb, vec3 col, float inten) {
	alb.rgb = sb_remap_hue(col * alb.rgb * inten, 1.0, 0.5, 0.5);
}
// PoE fresnelfade: a = sat(a (1 - pow(f, F) I)), f = FresnelFactor.
void sb_fresnelfade(inout vec4 alb, vec3 cam, vec3 wp, vec3 n, float fp, float inten) {
	alb.a = sb_sat(alb.a * (1.0 - pow(sb_fresnel(cam, wp, n), fp) * inten));
}
// PoE MuddleTex_ByAlpha: uv = lerp(muddled, uv, lerp(pow(VC.w, FIC), 1 - pow(VC.w, FIC), Reverse)).
vec2 sb_muddle_byalpha(vec2 uv, vec2 muddled, float vcw, float fic, float rev) {
	float e = pow(max(vcw, 0.0), fic);
	return mix(muddled, uv, mix(e, 1.0 - e, rev));
}
// PoE v_scale_byalpha (Move True): f1 = fit(VC.w, AR.y..AR.x -> 0..1);
//   uv.y = uv.y - clamp(0, -1, 1) + fit(sat(f1), 0..1 -> V.y..V.x).
vec2 sb_v_scale_byalpha(vec2 uv, float vcw, vec2 v, vec2 ar) {
	float f1 = sb_fit(vcw, ar.y, ar.x, 0.0, 1.0);
	float f2 = sb_fit(sb_sat(f1), 0.0, 1.0, v.y, v.x);
	return vec2(uv.x, uv.y - 0.0 + f2);
}
// PoE alpha_lifetime_mask: a = sat(lerp(a max(c, 0), a - (1 - max(c, 0)), er)).
float sb_alpha_lifetime(float a, float c, float er) {
	float m = max(c, 0.0);
	return sb_sat(mix(a * m, a - (1.0 - m), er));
}

// NOT IN SOURCE: PoE NodeIDHash (per graph node instance) is not available; one constant per
// material stands in.
uniform float node_hash = 0.37;
// PoE general/luminancealphasmoothstep2 (@Texturing_Init):
//   t = lod(uv); l = luma(t); c = sat(1 - l l FC); alb = (t.rgb VC.rgb, l) SS(c, FS)(VC.w).
vec4 sb_lumss2(sampler2D tex, vec2 uv, float lod, float fc, float fs, vec4 vc) {
	vec4 t = textureLod(tex, uv, lod);
	float l = sb_luma(t.rgb);
	float c = sb_sat(1.0 - l * l * fc);
	return vec4(t.rgb * vc.rgb, l) * sb_ss(c, fs, vc.w);
}
// PoE perparticle_umove / vmove (Variance Steepness None, Min & Max [1, 2], Force Integers 0):
//   umove: h = Hash33Stable(seed, nid, nid).x; vmove: h = Hash33Stable(nid, seed, nid).y;
//   uv += fit(SS(0, 0)(h), 0..1 -> 1..2) on u / v.
vec2 sb_uvmove(vec2 uv, float seed, float nid) {
	float hu = sb_hs(vec3(seed, nid, nid)).x;
	uv.x = sb_fit(sb_ss(0.0, 0.0, hu), 0.0, 1.0, 1.0, 2.0) + uv.x;
	float hv = sb_hs(vec3(nid, seed, nid)).y;
	uv.y = uv.y + sb_fit(sb_ss(0.0, 0.0, hv), 0.0, 1.0, 1.0, 2.0);
	return uv;
}
// PoE general/uvs/uv_ctrls: uv = ScaleUVMaya(uv, (fit(S.x), fit(S.y))) + S.zw, fit = v -> v + 1.
vec2 sb_uv_ctrls(vec2 uv, vec4 sm) {
	return sb_scale_uv_maya(uv, sm.xy + 1.0) + sm.zw;
}
// PoE color_lifetime_emissivemulti_prelighting (Erosion None): EM = EM max(c, 0).
// INFERRED: EM is 0 in these unlit mats (no node writes it before), so this is a no-op kept for order.
vec3 sb_em_lifetime(vec3 em, float c) { return em * max(c, 0.0); }

// PoE ScaleUVMaya with a "- Pivot Fix" value p: real pivot (p.x, 1 - p.y) (hydro parity notes).
vec2 sb_scale_uv_maya_p(vec2 uv, vec2 scale, vec2 pf) {
	vec2 rp = vec2(pf.x, 1.0 - pf.y);
	return (uv - rp) * scale + rp;
}
#endif
