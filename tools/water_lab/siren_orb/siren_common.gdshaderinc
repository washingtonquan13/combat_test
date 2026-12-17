// Shared helpers for the Siren water orb lab (PoE2 water_dump_01 method,
// written from scratch from the decoded maths). Notes:
// D:\poe2_study\notes\siren_exact_shaders.md (rows + Round 2).
// PoE units are cm; these take metres and convert where a node works in cm.
#ifndef SIREN_COMMON_INC
#define SIREN_COMMON_INC

// Cheap float hash, 0..1. Not a PoE hash: kept for particle seeds/rnd
// (siren_process uses it for per-particle random numbers).
float siren_hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

// --- PoE stable hash: 3D PCG (Jarzynski & Olano) + top-23-bit to float.
uvec3 siren_pcg3(uvec3 v) {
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
// sRGB slot decode (PoE "srgb true" texture slots read through a linear sampler).
vec3 siren_srgb_to_lin(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
// HashUToF: the top 23 bits as a mantissa, i.e. (x >> 9) / 2^23, in [0,1).
vec3 siren_hash3u(uvec3 v) {
	uvec3 h = siren_pcg3(v) >> uvec3(9u);
	return vec3(h) / 8388608.0;
}
// hash33Stable: the float bit pattern hashed (asuint).
vec3 siren_hash33_stable(vec3 p) {
	return siren_hash3u(floatBitsToUint(p));
}
vec3 siren_hash3i(ivec3 c) {
	return siren_hash3u(uvec3(c));
}

// GetPerlinNoise3(.x) = PerlinNoise31: gradient noise, gradients
// normalize(hash - 0.5) per cell corner, smoothstep weights, output
// res / (sqrt(3)/2) * 0.5 + 0.5.
float siren_perlin3(vec3 pos) {
	vec3 fl = floor(pos);
	ivec3 base = ivec3(fl);
	vec3 r = pos - fl;
	r = r * r * (3.0 - 2.0 * r);
	float res = 0.0;
	for (int k = 0; k < 8; k++) {
		ivec3 o = ivec3(k & 1, (k >> 1) & 1, (k >> 2) & 1);
		ivec3 cell = base + o;
		vec3 g = normalize(siren_hash3i(cell) - 0.5);
		float val = dot(pos - vec3(cell), g);
		vec3 w = mix(vec3(1.0) - r, r, vec3(o));
		res += val * w.x * w.y * w.z;
	}
	return res / 0.8660254 * 0.5 + 0.5;
}

// vnoise31: value noise on the stable hash, smoothstep weights, .x channel.
float siren_vnoise3(vec3 x) {
	vec3 fl = floor(x);
	ivec3 p = ivec3(fl);
	vec3 f = x - fl;
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(siren_hash3i(p).x, siren_hash3i(p + ivec3(1, 0, 0)).x, f.x),
			mix(siren_hash3i(p + ivec3(0, 1, 0)).x, siren_hash3i(p + ivec3(1, 1, 0)).x, f.x), f.y);
	float b = mix(mix(siren_hash3i(p + ivec3(0, 0, 1)).x, siren_hash3i(p + ivec3(1, 0, 1)).x, f.x),
			mix(siren_hash3i(p + ivec3(0, 1, 1)).x, siren_hash3i(p + ivec3(1, 1, 1)).x, f.x), f.y);
	return mix(a, b, f.z);
}

// Smooth 3D value noise, 0..1. Now PoE's vnoise31 (the stable-hash value
// noise used by FadeAlphaFromVertAlpha and the curl helpers).
float siren_noise3(vec3 p) {
	return siren_vnoise3(p);
}

// PoE Displacement_* node, Perlin per axis:
//   q = pos * freq + scroll * t (+ 100 * (hash - 0.5) * 2 for the Random
//   offset method), axis constants (3.215,-7.91,4.36) (-1.2,10,7) (-5.2,3,1),
//   off = (n - 0.5) * 2 * amp_cm, cm -> m.
// use_offset false = the "No Offset" method (TLF, OverLife).
vec3 siren_displace_off(vec3 pos_m, float freq, vec3 scroll, float t, float amp_cm, float seed, bool use_offset, float eseed) {
	vec3 q = pos_m * freq + scroll * t;
	if (use_offset) {
		// Offset method 4 (per Particle): Hash33Stable(0.883, particle seed, emitter seed).
		// Component order of the hash input is read from the graph; not cross-checked.
		q += 100.0 * ((siren_hash33_stable(vec3(0.883, seed, eseed)) - 0.5) * 2.0);
	}
	vec3 n = vec3(siren_perlin3(q + vec3(3.215, -7.91, 4.36)),
			siren_perlin3(q + vec3(-1.2, 10.0, 7.0)),
			siren_perlin3(q + vec3(-5.2, 3.0, 1.0)));
	return (n - 0.5) * 2.0 * amp_cm * 0.01;
}
// Old signature: Random-offset method.
vec3 siren_displace(vec3 pos_m, float freq, vec3 scroll, float t, float amp_cm, float seed, float eseed) {
	return siren_displace_off(pos_m, freq, scroll, t, amp_cm, seed, true, eseed);
}

// PoE spline with key types (baked StealthSpline, postprocessuber.hlsl):
// k per key: 0 Linear, 1 Flat, 2 Smooth, -1 unused (padding after the last key).
// Flat: slope 0. Smooth: middle key (v_next - v_prev) / (t_next - t_prev), end key 0.
// Linear: no constraint. A segment with no constrained end is a line, one
// constrained end a quadratic, both a cubic Hermite.
float siren_key_slope(float tp, float vp, float tn, float vn, float kk, bool has_p, bool has_n, out bool fixed_slope) {
	fixed_slope = kk > 0.5;
	if (kk > 1.5 && has_p && has_n) return (vn - vp) / max(tn - tp, 1e-5);
	return 0.0;
}
float siren_curve4k(vec4 t, vec4 v, vec4 k, float x) {
	float tt[4] = float[4](t.x, t.y, t.z, t.w);
	float vv[4] = float[4](v.x, v.y, v.z, v.w);
	float kt[4] = float[4](k.x, k.y, k.z, k.w);
	int n = 4;
	for (int i = 1; i < 4; i++) {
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
	float s0 = siren_key_slope(i > 0 ? tt[i - 1] : 0.0, i > 0 ? vv[i - 1] : 0.0, tt[i + 1], vv[i + 1], kt[i], i > 0, true, c0);
	float s1 = siren_key_slope(tt[i], vv[i], i + 2 < n ? tt[i + 2] : 0.0, i + 2 < n ? vv[i + 2] : 0.0, kt[i + 1], true, i + 2 < n, c1);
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
// All-Linear keys over four knots (t ascending).
float siren_curve4(vec4 t, vec4 v, float x) {
	return siren_curve4k(t, v, vec4(0.0), x);
}

// PoE SmoothStep(centre c, steepness s), exact form:
//   p = clamp(2 / max(1e-3, 1 - s) - 1, -1e5, 1e5)
//   out = 1 - c + (-pow(sat((1 - max(c, x)) / (1 - c)), p) * (1 - c)
//                  + pow(sat(min(c, x) / c), p) * c)
// The 0/0 cases at c = 0 and c = 1 saturate to 0 here.
float siren_smoothstep(float c, float s, float x) {
	float p = clamp(2.0 / max(1e-3, 1.0 - s) - 1.0, -1e5, 1e5);
	float hi_d = 1.0 - c;
	float hi = abs(hi_d) > 1e-6 ? clamp((1.0 - max(c, x)) / hi_d, 0.0, 1.0) : 0.0;
	float lo = abs(c) > 1e-6 ? clamp(min(c, x) / c, 0.0, 1.0) : 0.0;
	return 1.0 - c + (-pow(hi, p) * hi_d + pow(lo, p) * c);
}

// PoE Erosion op: lerp(a * b, saturate(a - (1 - b)), k).
float siren_erosion(float a, float b, float k) {
	return mix(a * b, clamp(a - (1.0 - b), 0.0, 1.0), k);
}

// Linear view depth of the opaque scene behind a pixel, metres.
float siren_scene_depth(sampler2D depth_tex, vec2 screen_uv, mat4 inv_proj) {
	float d = texture(depth_tex, screen_uv).r;
	vec4 p = inv_proj * vec4(screen_uv * 2.0 - 1.0, d, 1.0);
	return -p.z / p.w;
}

// --- PoE "field" ops (FieldSplash), written from the decoded graph. A field
// is (value, d/du, d/dv) carried through each op by the chain rule.
vec3 siren_f_mul(vec3 a, vec3 b) { return vec3(a.x * b.x, a.x * b.yz + b.x * a.yz); }
vec3 siren_f_min(vec3 a, vec3 b) { return a.x < b.x ? a : b; }
vec3 siren_f_max(vec3 a, vec3 b) { return a.x > b.x ? a : b; }
vec3 siren_f_inv(vec3 v) { float i = 1.0 / v.x; return vec3(i, -i * i * v.yz); }
// FieldDissolve(value, alpha): the value raised toward 1 where alpha is low.
vec3 siren_f_dissolve(vec3 value, vec3 alpha) {
	float eps = 1e-2;
	vec3 steep = alpha.x > eps ? siren_f_inv(alpha) : vec3(1.0 / eps, 0.0, 0.0);
	vec3 res = siren_f_mul(siren_f_min(vec3(0.0), value - vec3(1.0, 0.0, 0.0)), steep) + vec3(1.0, 0.0, 0.0);
	res -= siren_f_max(vec3(0.0), vec3(eps, 0.0, 0.0) - alpha) / eps * 2.0;
	return res.x < 0.0 ? vec3(-1e-5, 0.0, 0.0) : res;
}
vec3 siren_f_sqrt(vec3 v) { float s = sqrt(max(v.x, 0.0)); return vec3(s, v.yz / (2.0 * s + 1e-5)); }
// LinearToSpherical: unit-slope ramp -> hemisphere profile.
vec3 siren_f_lin2sph(vec3 f) {
	f.yz /= length(f.yz) + 1e-5;
	vec3 c = vec3(1.0, 0.0, 0.0) - f;
	return siren_f_sqrt(vec3(1.0, 0.0, 0.0) - siren_f_mul(c, c));
}
// FieldSample: mip 0, central differences, derivatives per unit of the
// parent uv (deriv_scale = the uv scale applied before sampling).
vec3 siren_f_sample(sampler2D tex, vec2 uv, vec2 tex_size, vec2 deriv_scale) {
	vec2 e = 1.0 / tex_size;
	float c = textureLod(tex, uv, 0.0).r;
	float du = (textureLod(tex, uv + vec2(e.x, 0.0), 0.0).r - textureLod(tex, uv - vec2(e.x, 0.0), 0.0).r) * 0.5 * tex_size.x;
	float dv = (textureLod(tex, uv + vec2(0.0, e.y), 0.0).r - textureLod(tex, uv - vec2(0.0, e.y), 0.0).r) * 0.5 * tex_size.y;
	return vec3(c, du * deriv_scale.x, dv * deriv_scale.y);
}
// FieldSplash sphere field: LinearToSpherical(FieldDissolve(field(uv x scale +
// move t), FieldDissolve(const alpha_multi, mask(uv)))). x = height, yz = slope.
vec3 siren_field_splash(sampler2D field, vec2 field_size, sampler2D mask, vec2 mask_size,
		vec2 uv, vec2 scale, vec2 move, float t, float alpha_multi) {
	vec3 m = siren_f_sample(mask, uv, mask_size, vec2(1.0));
	vec3 al = siren_f_dissolve(vec3(alpha_multi, 0.0, 0.0), m);
	vec3 v = siren_f_sample(field, uv * scale + move * t, field_size, scale);
	return siren_f_lin2sph(siren_f_dissolve(v, al));
}
// GradToNormalYFix: normalize(-g, 1) with y flipped (normals baked with a
// bottom-left origin), i.e. a Godot (OpenGL-style) tangent-space normal.
vec3 siren_grad_to_normal(vec2 g) { return normalize(vec3(-g.x, g.y, 1.0)); }

// Schlick reflectance with F0 from the index of refraction (floor 0.04).
float siren_fresnel(float ndv, float ior) {
	float f0 = max(pow((ior - 1.0) / (ior + 1.0), 2.0), 0.04);
	return f0 + (1.0 - f0) * pow(1.0 - clamp(ndv, 0.0, 1.0), 5.0);
}

// PoE Fresnel(VdotH) as used by its GGX: exp2((-5.55473 v - 6.98316) v).
float siren_fresnel_factor(float v) {
	return exp2((-5.55473 * v - 6.98316) * v);
}

// HUEtoRGB: hue 0..1 -> saturated rgb.
vec3 siren_hue(float h) {
	return clamp(abs(h * 6.0 - vec3(3.0, 2.0, 4.0)) * vec3(1.0, -1.0, -1.0) + vec3(-1.0, 2.0, 2.0), 0.0, 1.0);
}

// GetRefractedDir: refract() that returns the incoming ray on total internal reflection.
vec3 siren_refract_tir(vec3 ray, vec3 n, float eta) {
	vec3 r = refract(ray, n, eta);
	return dot(r, r) < 1e-8 ? ray : r;
}

// FresnelFade law (R2.9):
//   a = sat(a * (1 - pow(clamp(pow(sat(1 - N.V), 5), 1e-5, 1 - 1e-5), fade) * intensity))
float siren_fresnel_fade(float a, float ndv, float fade, float intensity) {
	float f = clamp(pow(clamp(1.0 - ndv, 0.0, 1.0), 5.0), 1e-5, 1.0 - 1e-5);
	return clamp(a * (1.0 - pow(f, fade) * intensity), 0.0, 1.0);
}

// PoE normal-variance gloss (Tokuyoshi-Kaplanyan): alpha' = alpha + var,
// gloss' = sat(1 - sqrt(alpha')). nds = dot(ddx n) + dot(ddy n) * amount.
float siren_gloss_from_nds(float gloss, float nds) {
	float r = 1.0 - gloss;
	return clamp(1.0 - sqrt(r * r + nds), 0.0, 1.0);
}

#endif
