// PoE2 helper nodes shared by every graph batch (tools/poe_lib/graphs/*.gdshaderinc).
// Lab/reference only, nothing ships. Include after poe_nodes.gdshaderinc.
//
// ONE definition per function. Each function sits in its own guard
// `#ifndef POE_NODE_<FUNCNAME_UPPER>` (function name without the `poe_` prefix), so a batch
// file that still carries an old copy under the same guard is skipped, never redefined.
// Never redefine a function from this file in a batch file; add new nodes to your batch file
// under a guard that matches the function name. `python -I guard_diff.py` checks this.
// Every body here was compared against the PoE .ffx node HLSL (nodes/utilitynodes.ffx,
// nodes/effects.ffx, nodes/legacy.ffx); differences between old batch copies are logged in
// graphs/SHARED_NODES_LOG.md.
#ifndef POE_NODES_SHARED_INC
#define POE_NODES_SHARED_INC

// ================================================================ arithmetic
// PoE Power: pow(max(abs(base), 1e-7), exp).
#ifndef POE_NODE_POWER
#define POE_NODE_POWER
float poe_power(float b, float e) { return pow(max(abs(b), 1e-7), e); }
#endif

// PoE Divide: b == 0 -> 0.
#ifndef POE_NODE_DIVIDE
#define POE_NODE_DIVIDE
float poe_divide(float a, float b) { return abs(b) > 0.0 ? a / b : 0.0; }
#endif

// PoE SelectChannel (`in uint index`): 0..3 -> x,y,z,w, anything else 0.
// uint as in PoE (and particles_01); int callers pass uint(i).
#ifndef POE_NODE_SELECTCHANNEL
#define POE_NODE_SELECTCHANNEL
float poe_selectchannel(vec4 v, uint i) {
	return i == 0u ? v.x : (i == 1u ? v.y : (i == 2u ? v.z : (i == 3u ? v.w : 0.0)));
}
#endif

// PoE math_utils RampNorm(value, center): mirror when center < 0.5.
#ifndef POE_NODE_RAMPNORM
#define POE_NODE_RAMPNORM
float poe_rampnorm(float value, float center) {
	float eps = 1e-3;
	center = clamp(center, eps, 1.0 - eps);
	bool mirror = center < 0.5;
	float mv = mirror ? value : 1.0 - value;
	float mc = mirror ? center : 1.0 - center;
	float ramp = mv / max(1e-5, (2.0 * mc) * (2.0 * mc) * (1.0 - mv) + mv); // RampNormHalf
	return mirror ? ramp : 1.0 - ramp;
}
#endif

// ================================================================ colour
// PoE hsv_color_space RGBtoHSV (RGBtoHCV + s = c / (v + eps)), chilliant.
#ifndef POE_NODE_RGBTOHSV
#define POE_NODE_RGBTOHSV
vec3 poe_rgbtohsv(vec3 rgb) {
	float eps = 1e-7;
	vec4 p = (rgb.g < rgb.b) ? vec4(rgb.b, rgb.g, -1.0, 2.0 / 3.0) : vec4(rgb.g, rgb.b, 0.0, -1.0 / 3.0);
	vec4 q = (rgb.r < p.x) ? vec4(p.x, p.y, p.w, rgb.r) : vec4(rgb.r, p.y, p.z, p.x);
	float c = q.x - min(q.w, q.y);
	float h = abs((q.w - q.y) / (6.0 * c + eps) + q.z);
	return vec3(h, c / (q.x + eps), q.x);
}
#endif

// PoE hsv_color_space HSVtoRGB (HUEtoRGB).
#ifndef POE_NODE_HSVTORGB
#define POE_NODE_HSVTORGB
vec3 poe_hsvtorgb(vec3 hsv) {
	vec3 rgb = clamp(abs(hsv.x * 6.0 - vec3(3.0, 2.0, 4.0)) * vec3(1.0, -1.0, -1.0) + vec3(-1.0, 2.0, 2.0), 0.0, 1.0);
	return ((rgb - 1.0) * hsv.y + 1.0) * hsv.z;
}
#endif

// PoE GrayScale (legacy.ffx): dot((.222, .707, .071), c).
#ifndef POE_NODE_GRAYSCALE
#define POE_NODE_GRAYSCALE
float poe_grayscale(vec3 c) { return dot(vec3(0.222, 0.707, 0.071), c); }
#endif

// ================================================================ normals (normal2 declarations)
// PoE NormalToGrad.
#ifndef POE_NODE_NORMALTOGRAD
#define POE_NODE_NORMALTOGRAD
vec2 poe_normaltograd(vec3 n) { return -n.xy / (abs(n.z) > 1e-7 ? n.z : 1e-7); }
#endif

// PoE GradToNormal.
#ifndef POE_NODE_GRADTONORMAL
#define POE_NODE_GRADTONORMAL
vec3 poe_gradtonormal(vec2 g) { return normalize(vec3(-g, 1.0)); }
#endif

// PoE GradToNormalYFix: GradToNormal(grad) * (1, -1, 1).
#ifndef POE_NODE_GRADTONORMALYFIX
#define POE_NODE_GRADTONORMALYFIX
vec3 poe_gradtonormalyfix(vec2 g) { return poe_gradtonormal(g) * vec3(1.0, -1.0, 1.0); }
#endif

// PoE NormalTexToTbn. `scale` is the node's own uniform "Scale" (PoE default 1): pass the
// graph's value, 1.0 when the graph leaves it at default.
#ifndef POE_NODE_NORMALTEXTOTBN
#define POE_NODE_NORMALTEXTOTBN
vec3 poe_normaltextotbn(float x, float y, float scale) {
	vec2 xy = (2.0 * vec2(x, y) - 1.0) * scale;
	return vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0)));
}
#endif

// PoE CombineTbnNormals(scale1, scale2 node uniforms, default 1).
#ifndef POE_NODE_COMBINETBNNORMALS
#define POE_NODE_COMBINETBNNORMALS
vec3 poe_combinetbnnormals(vec3 n1, vec3 n2, float s1, float s2) {
	vec2 xy = n1.xy * s1 + n2.xy * s2;
	return vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0)));
}
#endif

// PoE CombineWorldNormals. basis = GLSL mat3(row0,row1,row2) of the PoE float3x3
// (HLSL mul(v,M) == B*v).
#ifndef POE_NODE_COMBINEWORLDNORMALS
#define POE_NODE_COMBINEWORLDNORMALS
vec3 poe_combineworldnormals(vec3 wn0, vec3 wn1, float w0, float w1, mat3 basis) {
	vec3 t0 = wn0 * basis; // mul(wn, transpose(M))
	vec3 t1 = wn1 * basis;
	vec2 g = poe_normaltograd(t0) * w0 + poe_normaltograd(t1) * w1;
	return basis * poe_gradtonormal(g);
}
#endif

// PoE GetGroundTBN: rows (1,0,0) (0,-1,0) (0,0,-1) (diagonal, so row/column order is moot).
#ifndef POE_NODE_GETGROUNDTBN
#define POE_NODE_GETGROUNDTBN
mat3 poe_getgroundtbn() { return mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, -1.0, 0.0), vec3(0.0, 0.0, -1.0)); }
#endif

// ================================================================ ground / material override
// PoE TileGroundUVs. tiling = engine `tile_ground_tiling` (float2 in PoE, object uniform),
// scalemove = engine `ground_scalemove_uv` (float4, pass uniform).
#ifndef POE_NODE_TILEGROUNDUVS
#define POE_NODE_TILEGROUNDUVS
vec2 poe_tilegrounduvs(vec3 world_pos, bool scroll, vec2 tiling, vec4 scalemove) {
	vec2 pos = world_pos.xy;
	if (scroll) { pos += scalemove.zw; }
	return tiling * pos * scalemove.xy;
}
#endif

// PoE MaterialOverrideHelper MaterialOverrideNormal: samples tex at uv, returns
// (normal.xy, ao, gloss) by normal_mode (engine uint).
#ifndef POE_NODE_MATERIALOVERRIDENORMAL
#define POE_NODE_MATERIALOVERRIDENORMAL
vec4 poe_materialoverridenormal(sampler2D tex, vec2 uv, int mode) {
	vec4 s = texture(tex, uv);
	vec2 n = mode == 1 ? s.wy : s.xy;
	float g = mode == 1 ? 0.0 : s.w;
	float ao = mode == 0 ? s.z : 1.0;
	return vec4(n, ao, g);
}
#endif

// PoE SampleMaterialOverrideAlbedoSpecular (modes are engine uints).
#ifndef POE_NODE_SAMPLE_MATOVERRIDE
#define POE_NODE_SAMPLE_MATOVERRIDE
void poe_sample_matoverride(sampler2D tex_a, sampler2D tex_s, vec2 uv, int opaque_mode, out vec4 sa, out vec4 ss) {
	if (opaque_mode == 3) {
		uv.x = (uv.x + 1.0) - trunc(uv.x + 1.0); // PoE fmod(uv.x + 1, 1)
		vec2 uv1 = uv * vec2(0.5, 1.0);
		vec2 uv2 = uv * vec2(0.5, 1.0) + vec2(0.5, 0.0);
		sa = texture(tex_a, uv1);
		ss = texture(tex_a, uv2);
	} else {
		sa = texture(tex_a, uv);
		ss = texture(tex_s, uv);
	}
}
#endif

// PoE MaterialOverrideAlbedoSpecular.
#ifndef POE_NODE_MATOVERRIDE_ALBEDOSPEC
#define POE_NODE_MATOVERRIDE_ALBEDOSPEC
void poe_matoverride_albedospec(vec4 sa, vec4 ss, int opaque_mode, int metal_mode, out vec4 albedo, out vec3 spec, out float metallic) {
	metallic = 0.0;
	albedo = sa;
	spec = vec3(0.04);
	if (opaque_mode == 1) { albedo.w = 1.0; }
	else if (opaque_mode == 2) { metallic = sa.w; albedo.w = 1.0; }
	else if (opaque_mode == 3) { spec = ss.xyz; metallic = 0.0; }
	if (metal_mode == 1) { spec = ss.xyz; }
	else if (metal_mode == 2) { metallic = ss.x; }
	albedo.xyz *= (1.0 - metallic);
	spec = mix(spec, sa.xyz, metallic);
}
#endif

// PoE SampleInputTriplanar (weights from the squared, normalised world normal).
#ifndef POE_NODE_SAMPLEINPUTTRIPLANAR
#define POE_NODE_SAMPLEINPUTTRIPLANAR
vec4 poe_sampleinputtriplanar(sampler2D tex, vec3 uv, vec3 world_normal) {
	world_normal /= max(1e-5, length(world_normal));
	vec3 w = world_normal * world_normal;
	w /= max(1e-5, w.x + w.y + w.z);
	return texture(tex, uv.yz) * w.x + texture(tex, uv.xz) * w.y + texture(tex, uv.xy) * w.z;
}
#endif

// ================================================================ noises
// PoE Noise31 (effects.ffx) = vnoise31 = poe_vn in poe_nodes (int-cell stable hash).
#ifndef POE_NODE_NOISE31
#define POE_NODE_NOISE31
float poe_noise31(vec3 x) { return poe_vn(x); }
#endif

// PoE PerlinNoise31 = GetPerlinNoise3(pos).x: gradient = normalize(hash3u3fStable(uint3(cell)) - 0.5),
// trilinear 3r^2 - 2r^3 blend, / (sqrt(3)/2) * 0.5 + 0.5.
#ifndef POE_NODE_PERLINNOISE31
#define POE_NODE_PERLINNOISE31
float poe_perlinnoise31(vec3 pos) {
	vec3 b = floor(pos);
	ivec3 bi = ivec3(b);
	vec3 r = pos - b;
	vec3 w = r * r * (3.0 - 2.0 * r);
	float sum = 0.0;
	for (int k = 0; k < 8; k++) {
		ivec3 o = ivec3(k & 1, (k >> 1) & 1, (k >> 2) & 1);
		ivec3 cell = bi + o;
		vec3 g = normalize(poe_hash3i(cell) - 0.5);
		vec3 wt3 = mix(vec3(1.0) - w, w, vec3(o));
		sum += dot(pos - vec3(cell), g) * wt3.x * wt3.y * wt3.z;
	}
	return sum / (sqrt(3.0) * 0.5) * 0.5 + 0.5;
}
#endif

// PoE WorleyNoise31 (GetWorleyNoise): s = 0.01, 27 cells, min squared distance (init 1).
#ifndef POE_NODE_WORLEYNOISE31
#define POE_NODE_WORLEYNOISE31
float poe_worleynoise31(vec3 pos) {
	vec3 sp = pos * 0.01;
	ivec3 id = ivec3(floor(sp));
	vec3 fd = fract(sp);
	float m = 1.0;
	for (int z = -1; z <= 1; z++) {
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec3 c = vec3(float(x), float(y), float(z));
				vec3 r = c + poe_hash3i(id + ivec3(x, y, z)) - fd;
				m = min(m, dot(r, r));
			}
		}
	}
	return m;
}
#endif

// PoE hex_grid_interp GetHexGridInterpNodes(pos, grid_step 1, soft weights): node i (0..2).
// soft = saturate(1 - HexInnerInscribedDist); callers normalise (Radial) or smoothstep first (Smooth).
// TriToHex uses HLSL round() = round-half-to-even -> roundEven.
#ifndef POE_NODE_HX_NODE
#define POE_NODE_HX_NODE
void poe_hx_node(vec2 pos, int i, out vec2 hpos, out ivec2 hidx, out float soft) {
	float hs = sqrt(3.0); // hex_size = grid_step * sqrt(3)
	float s = sqrt(3.0) * 0.5;
	vec2 g = pos / hs;
	float fi = float(i) / 3.0;
	vec2 sk = vec2(g.x - 0.5 * g.y / s, g.y / s) + fi; // GridToSkewed
	vec3 cube = vec3(sk, -sk.x - sk.y);
	vec3 tri = floor(cube - cube.zxy);
	vec3 hexv = roundEven((tri - tri.yzx) / 3.0);
	vec2 hxy = hexv.xy - fi;
	hpos = vec2(hxy.x + 0.5 * hxy.y, hxy.y * s) * hs; // SkewedToGrid
	hidx = ivec2(hexv.xy) * ivec2(3, 1) + ivec2(i, 0);
	soft = clamp(1.0 - length(cube - hexv) / (sqrt(2.0) * 0.5), 0.0, 1.0);
}
#endif

// PoE linear_interp GetLinearInterpNodes(p, grid_step 1): node j (0..1).
#ifndef POE_NODE_LIN_NODE
#define POE_NODE_LIN_NODE
void poe_lin_node(float p, int j, out float lpos, out int lidx, out float lw) {
	float g = j == 0 ? floor(p * 0.5 + 0.5) : floor(p * 0.5);
	lpos = g * 2.0 + (j == 0 ? 0.0 : 1.0);
	lidx = int(g) * 2 + j;
	lw = 1.0 - abs(p - lpos);
}
#endif

// PoE EvolvingNoise23 = GetEvolvingNoise23: radial hex weights x GetSmoothNoise13.
#ifndef POE_NODE_EVOLVINGNOISE23
#define POE_NODE_EVOLVINGNOISE23
vec3 poe_evolvingnoise23(vec2 uv, float t) {
	vec2 hp[3];
	ivec2 hi[3];
	float sf[3];
	float sum = 0.0;
	for (int i = 0; i < 3; i++) {
		poe_hx_node(uv, i, hp[i], hi[i], sf[i]);
		sum += sf[i];
	}
	vec3 res = vec3(0.0);
	for (int i = 0; i < 3; i++) {
		float w = sf[i] / max(1e-5, sum);
		float ph = t + poe_hash3i(ivec3(hi[i], 0)).x;
		vec3 acc = vec3(0.0);
		for (int j = 0; j < 2; j++) {
			float lp;
			int li;
			float lw;
			poe_lin_node(ph, j, lp, li, lw);
			acc += poe_hash3i(ivec3(hi[i], li)) * lw;
		}
		res += acc * w;
	}
	return res;
}
#endif

// PoE EvolvingNoise21 = GetEvolvingGradNoise21(uv, time).x: smoothstepped hex weights.
#ifndef POE_NODE_EVOLVINGNOISE21
#define POE_NODE_EVOLVINGNOISE21
float poe_evolvingnoise21(vec2 uv, float t) {
	vec2 hp[3];
	ivec2 hi[3];
	float sf[3];
	float sum = 0.0;
	for (int i = 0; i < 3; i++) {
		poe_hx_node(uv, i, hp[i], hi[i], sf[i]);
		sf[i] = smoothstep(0.0, 1.0, sf[i]);
		sum += sf[i];
	}
	float res = 0.0;
	for (int i = 0; i < 3; i++) {
		float wh = sf[i] / max(1e-5, sum);
		float ph = t + poe_hash3i(ivec3(hi[i], 0)).x;
		for (int j = 0; j < 2; j++) {
			float lp;
			int li;
			float lw;
			poe_lin_node(ph, j, lp, li, lw);
			vec3 grad = poe_hash3i(ivec3(hi[i], li)) - 0.5;
			grad = grad / (length(grad) + 1e-5);
			vec3 delta = vec3(uv, ph) - vec3(hp[i], lp);
			res += dot(grad, delta) * wh * lw;
		}
	}
	return res / sqrt(1.0 / 3.0 + 1.0 / 4.0) * 0.5 + 0.5;
}
#endif

// ================================================================ field_ops (normField = vec3(value, d/du, d/dv))
#ifndef POE_NODE_FIELDMUL
#define POE_NODE_FIELDMUL
vec3 poe_fieldmul(vec3 a, vec3 b) { return vec3(a.x * b.x, a.x * b.yz + b.x * a.yz); }
#endif
#ifndef POE_NODE_FIELDMAX
#define POE_NODE_FIELDMAX
vec3 poe_fieldmax(vec3 a, vec3 b) { return a.x > b.x ? a : b; }
#endif
#ifndef POE_NODE_FIELDMIN
#define POE_NODE_FIELDMIN
vec3 poe_fieldmin(vec3 a, vec3 b) { return a.x < b.x ? a : b; }
#endif
#ifndef POE_NODE_FIELDINVERSE
#define POE_NODE_FIELDINVERSE
vec3 poe_fieldinverse(vec3 v) {
	float inv = 1.0 / v.x;
	return vec3(inv, -inv * inv * v.yz);
}
#endif
#ifndef POE_NODE_FIELDSQRT
#define POE_NODE_FIELDSQRT
vec3 poe_fieldsqrt(vec3 v) {
	float s = sqrt(max(v.x, 0.0));
	return vec3(s, v.yz / (2.0 * s + 1e-5));
}
#endif
// PoE FieldDissolve(value, alpha).
#ifndef POE_NODE_FIELDDISSOLVE
#define POE_NODE_FIELDDISSOLVE
vec3 poe_fielddissolve(vec3 value, vec3 alpha) {
	float eps = 1e-2;
	vec3 steepness = alpha.x > eps ? poe_fieldinverse(alpha) : vec3(1.0 / eps, 0.0, 0.0);
	vec3 res = poe_fieldmul(poe_fieldmin(vec3(0.0), value - vec3(1.0, 0.0, 0.0)), steepness) + vec3(1.0, 0.0, 0.0);
	res -= poe_fieldmax(vec3(0.0), vec3(eps, 0.0, 0.0) - alpha) / eps * 2.0;
	return res.x < 0.0 ? vec3(-1e-5, 0.0, 0.0) : res;
}
#endif
// PoE FieldLinearToSpherical.
#ifndef POE_NODE_FIELDLINEARTOSPHERICAL
#define POE_NODE_FIELDLINEARTOSPHERICAL
vec3 poe_fieldlineartospherical(vec3 lf) {
	lf.yz /= length(lf.yz) + 1e-5;
	vec3 cd = vec3(1.0, 0.0, 0.0) - lf;
	vec3 sq = vec3(1.0, 0.0, 0.0) - poe_fieldmul(cd, cd);
	return poe_fieldsqrt(sq);
}
#endif
// PoE FieldToTbnNormalYFix: returns tbn_normal, height in `height`.
#ifndef POE_NODE_FIELDTOTBNNORMALYFIX
#define POE_NODE_FIELDTOTBNNORMALYFIX
vec3 poe_fieldtotbnnormalyfix(vec3 value, float height_mult, out float height) {
	height = value.x;
	return poe_gradtonormalyfix(value.yz * height_mult);
}
#endif
// PoE FieldSample (field_textures SampleTextureField), one channel `ch` (0..3).
// uv_u / uv_v = rows of the uvField: (value, d/du, d/dv). Central differences one texel apart,
// texel size from mip 0; samples use the normal (mipped) sampler as in PoE.
#ifndef POE_NODE_FIELDSAMPLE
#define POE_NODE_FIELDSAMPLE
vec3 poe_fieldsample(sampler2D tex, vec3 uv_u, vec3 uv_v, int ch) {
	vec2 uv = vec2(uv_u.x, uv_v.x);
	vec2 px = 1.0 / (vec2(textureSize(tex, 0)) + 1e-5);
	vec2 inv2h = 0.5 / max(vec2(1e-5), px);
	vec4 c = texture(tex, uv);
	vec4 xp = texture(tex, uv + vec2(px.x, 0.0));
	vec4 yp = texture(tex, uv + vec2(0.0, px.y));
	vec4 xn = texture(tex, uv - vec2(px.x, 0.0));
	vec4 yn = texture(tex, uv - vec2(0.0, px.y));
	vec4 d = (xp - xn) * inv2h.x;
	vec4 e = (yp - yn) * inv2h.y;
	float dx = ch == 0 ? d.x : (ch == 1 ? d.y : (ch == 2 ? d.z : d.w));
	float dy = ch == 0 ? e.x : (ch == 1 ? e.y : (ch == 2 ? e.z : e.w));
	float v = ch == 0 ? c.x : (ch == 1 ? c.y : (ch == 2 ? c.z : c.w));
	return vec3(v, dx * uv_u.yz + dy * uv_v.yz);
}
#endif

#endif
