// Shared node maths for the four holy_ribbons_r* passes (PoE holy_firebeam mat/holy_ribbons_r*.mat).
// Include after sb_common.gdshaderinc.
#ifndef SB_RIBBON_INC
#define SB_RIBBON_INC

varying vec3 v_rt;   // world ribbon tangent (PoE "Tangent"), for blur_ribbonparticles

// PoE gpuparticles/render/groups/chaintotrail (@LocalTransform_Final / @WorldTransform):
//   uv = sat(VertexUV); id = group member index; n = group size
//   gpos = (id + uv.y) / max(1, n - 1)
//   W = lerp(Trail Width.x, .y, Hash33Stable(emitter seed, NodeIDHash, group index).y)
//   width = scale.x (W Shape(gpos)) SOL(phase)
//   Pivot = Hermite(p[-1], p, p[+1], p[+2])(uv.y); pos = Pivot - Binormal width (uv.x 2 - 1)
//   VertexUV out = (gpos, uv.x)
// NOT IN SOURCE (contract): neighbours from sb_chain (line stand-in); neighbour scale = own;
// emitter seed / group index -> group_seed (INFERRED stand-in). id from INSTANCE_CUSTOM.w.
#define SB_RIBBON_VERTEX(WX, WY, SHAPE, SOL, FACE_CAM) \
	v_vc = COLOR; v_cus = INSTANCE_CUSTOM; \
	vec2 suv = poe_sat2(UV); \
	float gi = round(INSTANCE_CUSTOM.w * (group_n - 1.0)); \
	float gpos = (gi + suv.y) / max(1.0, group_n - 1.0); \
	float sc = length(MODEL_MATRIX[0].xyz); \
	float W = mix(WX, WY, poe_hs(vec3(group_seed, node_hash, group_seed)).y); \
	float wcm = sc * ((W * PCURVE(SHAPE, gpos)) * PCURVE(SOL, INSTANCE_CUSTOM.y)); \
	vec3 own = MODEL_MATRIX[3].xyz; \
	vec3 pivot; vec3 der; \
	sb_chain(own, gi, suv.y, pivot, der); \
	vec3 wn; \
	vec3 wp = sb_ribbon_pos(MODEL_MATRIX, CAMERA_POSITION_WORLD, pivot, der, FACE_CAM, wcm, suv.x, wn); \
	if (sc < 1e-8) wp = own; \
	v_rt = poe_safe_norm(der); \
	v_vuv = vec2(gpos, suv.x); v_ppos = own; v_wp = wp; v_wn = wn; \
	VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz; NORMAL = normalize(mat3(VIEW_MATRIX) * wn);

// PoE holy_firebeam/graphs/custom_muddletexture (@PixelInit) -> PixelTmp5.xy.
//   h = Hash33Stable(nid, seed, nid); base = (uv - .5) pow(|uv - .5|, collapse 0) = uv - .5
//   m = MuddleOverUV(base.x + .5) + 0
//   muv = Rotate(0, base (1, .1) + T (-1.6, 0)) + .5 + (h.z, Hash33Stable(seed, nid, nid).y)
//   r = m FitRange(curve[0:1 1:8.345e-7](tex(muv, lod 0).x); 0, 1 -> -1, 1)
//   Tmp5.xy = r + (r, .5)
// INFERRED: Scrolling Stagger default 0 (time = Time()); the curve [0:1 1:8.345e-7] is linear.
// m_over_uv = MuddleOverUV(uv.x) from the caller (curve uniforms are not passed as arrays).
vec2 sb_custom_muddle(sampler2D tex, float m_over_uv, vec2 uv, float seed, float nid, float t) {
	vec3 h = poe_hs(vec3(nid, seed, nid));
	vec2 base = uv - 0.5;
	float m = m_over_uv + 0.0;
	vec2 tile = vec2(mix(1.0, 1.0, h.x), mix(0.10000000149011612, 0.10000000149011612, h.z));
	vec2 scr = vec2(mix(-1.600000023841858, -1.600000023841858, h.y), mix(0.0, 0.0, h.x));
	vec2 muv = poe_rot2(0.0, base * tile + t * scr) + 0.5 + vec2(h.z, poe_hs(vec3(seed, nid, nid)).y);
	float s = textureLod(tex, muv, 0.0).x;
	float c = mix(1.0, 8.345e-07, s);
	float r = m * poe_fit(c, 0.0, 1.0, -1.0, 1.0);
	return vec2(r) + vec2(r, 0.5);
}

// PoE general/masks/mask_uvs_static (op 2, ramp 1, normals terms 0, offset / scale adjust 0 / 1).
//   type 0: x = sat((VertexUV + md MI).x); type 1: .y; type 2: sat(length((VertexUV - .5) 2) + luma(md MI))
//   md = Muddle Data ? (Tmp5.xy - .5) 2 : (0 - .5) 2;  m = sat(Shape(x) - 0); a = sat(a m)
// sb_mask_uvs_x gives pow(sat(x), ramp 1); SB_MASK_UVS applies the shape.
float sb_mask_uvs_x(vec2 vuv, int type, vec2 md, float mi) {
	vec2 mm = md * mi;
	float x;
	if (type == 2) x = length((vuv - 0.5) * 2.0) + poe_luma(vec3(mm, 0.0));
	else x = type == 1 ? (vuv + mm).y : (vuv + mm).x;
	return pow(poe_sat(x), 1.0);
}
#define SB_MASK_UVS(shape, x) poe_sat(PCURVE(shape, x) - poe_sat(-0.0))

// PoE general/masks/mask_animated_particle, type 0 (x = VertexUV.x), ramp 1:
//   m = sat(Shape(x + (Anim(phase) - .5) 2) - 0); a-path: lerp(a m, sat(a - (1 - m)), sat(scalar)).
#define SB_MASK_ANIM_X(anim, shape, vux, phase) \
	poe_sat(PCURVE(shape, pow(vux, 1.0) + (PCURVE(anim, phase) - 0.5) * 2.0) - poe_sat(-0.0))

// PoE general/masks/mask_texturestatic, Texture Channel 1 (remap path), op 2, lod None (0),
// rotation / collapse 0, tiling multiplier 1:
//   h = Hash33Stable(GraphIDHash + SyncedRandomSeed, RandomSeed, pass id)
//   uv' = Rotate(0, (uv - .5) tile + T scroll) + .5 + offset + md MI
//   m = max(Remap(tex(uv').r) - 0, 0)
// INFERRED: channel 1 = R; GraphIDHash / pass id stand-ins (poe_nid constants).
// sb_masktex_s gives the sampled channel; SB_MASKTEX applies the remap.
float sb_masktex_s(sampler2D tex, vec2 uv, float seed, vec4 tiling, vec4 scroll,
		vec4 offset, vec2 md, float mi, float t) {
	vec3 h = poe_hs(vec3(poe_nid(11.0) + synced_seed, seed, poe_nid(12.0)));
	vec2 muv = poe_mask_uv(uv - 0.5, h, tiling, vec2(1.0), scroll, offset, vec2(0.0), t) + md * mi;
	return textureLod(tex, muv, 0.0).r;
}
#define SB_MASKTEX(remap, s) max(PCURVE(remap, s) - poe_sat(-0.0), 0.0)
#endif
