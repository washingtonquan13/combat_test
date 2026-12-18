// PoE graph port: texturing_07 (14 graphs: grd_zone channel writers, 3D lightbolt, cloud shadows, animated and static
// masks, volcano shape, siren water core/surface, lightning spear trail data, spell surge texture/vibrance, legacy
// fade by scene colliders). PoE space (cm, Z up). Callers convert. Every graph unverified.
// Spline5 / SplineGrayscale tracks are curve params (sampler2D read with poe_curvetex). Spline values above 1 are
// stored normalised in the default curve and multiplied back with a `// PoE:` constant.
// Engine-only data (particle buffers, terrain height, scene colliders) is a stand-in @engine input; those graphs
// are unverified-partial.
#ifndef POEG_TEXTURING_07_INC
#define POEG_TEXTURING_07_INC

#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ------------------------------------------------------------------ helper nodes

// PoE Hash33Stable: PCG3 on asuint(val), scaled by 1 / 0xFFFFFFFF (poe_hs uses >>9 / 2^23 instead).
#ifndef POE_NODE_HASH33STABLE
#define POE_NODE_HASH33STABLE
vec3 poe_hash33stable(vec3 val) {
	return vec3(poe_pcg3(floatBitsToUint(val))) * (1.0 / 4294967295.0);
}
#endif

// PoE SmoothStep(center c, steepness s, x). Same curve as poe_ss, but NaN (c = 0 or 1) gives c, as the node does.
#ifndef POE_NODE_SMOOTHSTEP
#define POE_NODE_SMOOTHSTEP
float poe_smoothstep(float c, float s, float x) {
	float p = clamp(2.0 / max(1e-3, 1.0 - s) - 1.0, -1e5, 1e5);
	float hi_d = 1.0 - c;
	float hi = clamp((1.0 - max(c, x)) / hi_d, 0.0, 1.0);
	float lo = clamp(min(c, x) / c, 0.0, 1.0);
	float r = 1.0 - c + (-pow(hi, p) * hi_d + pow(lo, p) * c);
	return (isnan(r) || isinf(r)) ? c : r;
}
#endif

// Normals Erosion term shared by the mask graphs:
//   sat(-((Luminance(tbn.xy, 0) - 0.5) * 2 * lerp(ne.x, ne.y, h)))
#ifndef POE_NODE_MASKEROSION
#define POE_NODE_MASKEROSION
float poe_maskerosion(vec3 tbn_normal, vec2 normals_erosion, float h) {
	float l = poe_luma(vec3(tbn_normal.xy, 0.0));
	return poe_sat(-((l - 0.5) * 2.0 * mix(normals_erosion.x, normals_erosion.y, h)));
}
#endif

// Channel to Affect -> the 3-vector the operation works on (0 albedo xyz, 1 alpha broadcast, 2 emissive, 3 subsurface, 4 specular).
#ifndef POE_NODE_MASKSELECTCHANNEL
#define POE_NODE_MASKSELECTCHANNEL
vec3 poe_maskselectchannel(int ch, vec4 albedo, vec3 emissive, vec3 subsurface, vec3 specular_color) {
	vec3 r = vec3(0.0);
	if (ch == 0) { r = albedo.xyz; }
	if (ch == 1) { r = vec3(albedo.w); }
	if (ch == 2) { r = emissive; }
	if (ch == 3) { r = subsurface; }
	if (ch == 4) { r = specular_color; }
	return r;
}
#endif

// "Operation on Channel" + write-back. m is the mask value (broadcast to 3 in the scalar graphs).
// ops: 0 Add, 1 Subtract, 2 Multiply, 3 Override, 4 Max, 5 Min, 6 Erosion, 7 Threshold, 8 Color Saturation, 9 Color Hue.
// alpha_luma: the dispersed graph writes alpha as sat(luma(result)); the scalar mask graphs write sat(result.x).
#ifndef POE_NODE_MASKCHANNELOPERATION
#define POE_NODE_MASKCHANNELOPERATION
void poe_maskchanneloperation(int ch, int op, float scalar, vec3 m, bool alpha_luma, inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color) {
	vec3 sel = poe_maskselectchannel(ch, albedo, emissive, subsurface, specular_color);
	vec3 r = vec3(0.0);
	if (op == 0) { r = sel + m; }
	if (op == 1) { r = poe_sat3(sel - m); }
	if (op == 2) { r = sel * m; }
	if (op == 3) { r = m; }
	if (op == 4) { r = max(sel, m); }
	if (op == 5) { r = min(sel, m); }
	if (op == 6) { r = mix(sel * m, poe_sat3(sel - (vec3(1.0) - m)), poe_sat(scalar)); }
	if (op == 7) {
		float st = poe_sat(scalar);
		r = vec3(poe_smoothstep(m.x, st, sel.x), poe_smoothstep(m.y, st, sel.y), poe_smoothstep(m.z, st, sel.z));
	}
	if (op == 8) { r = mix(sel, poe_remap_hue(sel, 0.0, scalar, 0.5), poe_luma(m)); }
	if (op == 9) { r = mix(sel, poe_remap_hue(sel, scalar * 360.0, 0.5, 0.5), poe_luma(m)); }
	float a = albedo.w;
	if (ch == 1) { a = alpha_luma ? poe_luma(r) : r.x; }
	albedo = vec4(ch == 0 ? r : albedo.xyz, poe_sat(a));
	if (ch == 2) { emissive = r; }
	if (ch == 3) { subsurface = r; }
	if (ch == 4) { specular_color = r; }
}
#endif

#ifndef POE_NODE_DEPTHPROJECTION
#define POE_NODE_DEPTHPROJECTION
// PoE DepthProjection: project world_pos to the screen and return the world point of the scene depth there.
vec3 poe_depthprojection(sampler2D dtex, mat4 view, mat4 proj, mat4 inv_proj, vec3 world_pos) {
	vec2 s = poe_project(proj, (view * vec4(world_pos, 1.0)).xyz);
	float d = texture(dtex, s).r;
	vec4 p = inv_proj * vec4(s * 2.0 - 1.0, d, 1.0);
	return (inverse(view) * vec4(p.xyz / p.w, 1.0)).xyz;
}
#endif

#ifndef POE_NODE_QUATSLERP
#define POE_NODE_QUATSLERP
// PoE QuatSLerp node (alpha saturated) with the include's drift fix.
vec4 poe_quatslerp(vec4 a, vec4 b, float alpha) {
	float t = clamp(alpha, 0.0, 1.0);
	if (t < 1e-7 || t > 1.0 - 1e-7) {
		return normalize(mix(a, b, t));
	}
	float c = dot(a, b);
	vec4 q = c < 0.0 ? -b : b;
	c = min(abs(c), 1.0);
	float theta = acos(c);
	float r_sin = theta > 1e-7 ? 1.0 / sqrt(1.0 - c * c) : 0.0;
	vec4 r = theta > 1e-7 ? sin((1.0 - t) * theta) * r_sin * a + sin(t * theta) * r_sin * q : b;
	float l = length(r);
	return l < 1e-7 ? a : r / l;
}
#endif

#ifndef POE_NODE_SAMPLESPLINE5
#define POE_NODE_SAMPLESPLINE5
// PoE SampleSpline5 (time saturated): curve(t) + (seed - 0.5) * 2 * variance. A Spline5 track's
// variance is a separate float param next to its curve. SampleSpline5NoVariance = poe_curvetex.
float poe_samplespline5(sampler2D track, float variance, float time, float random_seed) {
	return poe_curvetex(track, clamp(time, 0.0, 1.0)) + (random_seed - 0.5) * 2.0 * variance;
}
#endif

// Shared body of the grd_zone *_tochannel graphs: to_channel selects the channel (0..6), the mask is
// max(curve(sat(tval)), 0) splat, the operation 0..9 is applied and written back (alpha saturated).
#ifndef POE_NODE_GRDZONETOCHANNEL
#define POE_NODE_GRDZONETOCHANNEL
void poe_grdzonetochannel(int to_channel, int op, float tval, sampler2D remap, float scalar, inout vec4 albedo,
		inout float glossiness, inout vec3 specular_color, inout vec3 emissive, inout float ambient_occlusion,
		inout vec3 subsurface) {
	vec3 cur = vec3(0.0);
	if (to_channel == 0) { cur = albedo.xyz; }
	else if (to_channel == 1) { cur = vec3(albedo.w); }
	else if (to_channel == 2) { cur = emissive; }
	else if (to_channel == 3) { cur = subsurface; }
	else if (to_channel == 4) { cur = specular_color; }
	else if (to_channel == 5) { cur = vec3(ambient_occlusion); }
	else { cur = vec3(glossiness); }
	float mk = max(poe_curvetex(remap, clamp(tval, 0.0, 1.0)), 0.0);
	vec3 m = vec3(mk);
	float sc = clamp(scalar, 0.0, 1.0);
	vec3 r = vec3(0.0);
	if (op == 0) { r = cur + m; }
	else if (op == 1) { r = clamp(cur - m, 0.0, 1.0); }
	else if (op == 2) { r = cur * m; }
	else if (op == 3) { r = m; }
	else if (op == 4) { r = max(cur, m); }
	else if (op == 5) { r = min(cur, m); }
	else if (op == 6) { r = mix(cur * m, clamp(cur - (1.0 - m), 0.0, 1.0), sc); }
	else if (op == 7) { r = vec3(poe_ss(m.x, sc, cur.x), poe_ss(m.y, sc, cur.y), poe_ss(m.z, sc, cur.z)); }
	else if (op == 8) { r = mix(cur, poe_remap_hue(cur, 0.0, scalar, 0.5), mk); }
	else { r = mix(cur, poe_remap_hue(cur, clamp(scalar, -1.0, 1.0) * 360.0, 0.5, 0.5), mk); }
	if (to_channel == 0) { albedo.xyz = r; }
	else if (to_channel == 1) { albedo.w = clamp(r.x, 0.0, 1.0); }
	else if (to_channel == 2) { emissive = r; }
	else if (to_channel == 3) { subsurface = r; }
	else if (to_channel == 4) { specular_color = r; }
	else if (to_channel == 5) { ambient_occlusion = r.x; }
	else { glossiness = r.x; }
	albedo.w = clamp(albedo.w, 0.0, 1.0);
}
#endif

// PoE SampleFlowTexture2 = SampleFlowingTex2(uv, phase, seed 0, flow_vec, phase_offset 0, uv_randomization 1, tex).
// Two interpolation nodes with hashed uv offsets, variance-preserving blend toward the mip 10 average.
#ifndef POE_NODE_SAMPLEFLOWTEXTURE2
#define POE_NODE_SAMPLEFLOWTEXTURE2
vec4 poe_sampleflowtexture2(sampler2D tex, vec2 uv, vec2 flow_vec, float phase) {
	vec2 gp = vec2(0.5, 0.0) + phase * 0.5;
	vec2 phases = fract(gp);
	vec2 seeds = floor(gp) * 2.0 + vec2(0.0, 1.0);
	vec2 weights = min(phases, 1.0 - phases) * 2.0;
	vec4 interp = vec4(0.0);
	float moment2 = 0.0;
	for (int i = 0; i < 2; i++) {
		vec3 h = poe_hash33(vec3(seeds[i], 0.0, 0.0)); // PoE: seed = 0
		vec2 node_uv = h.xy * 1.0 + uv - flow_vec * (phases[i] * 2.0 - 1.0 + 0.0); // PoE: randomization 1, phase offset 0
		interp += texture(tex, node_uv) * weights[i];
		moment2 += weights[i] * weights[i];
	}
	vec4 avg = textureLod(tex, vec2(0.5), 10.0);
	return (interp - avg) / sqrt(moment2) + avg;
}
#endif

// PoE SubsurfaceUV: in_uv + (view_dir . tbn rows).xy * (dist / max(1e-7, -dot(normal, view_dir))).
// tbn_basis is the GLSL mat3 with columns tangent, bitangent, normal (PoE rows [0], [1], [2]); FixNormalTBN flips y.
#ifndef POE_NODE_SUBSURFACEUV
#define POE_NODE_SUBSURFACEUV
vec2 poe_subsurfaceuv(vec2 in_uv, mat3 tbn_basis, vec3 view_dir, float dist) {
	mat3 fb = tbn_basis;
	fb[1] = -fb[1];
	float ray_scale = dist / max(1e-7, -dot(fb[2], view_dir));
	return in_uv + vec2(dot(view_dir, fb[0]), dot(view_dir, fb[1])) * ray_scale;
}
#endif

// PoE field helpers (value, d/du, d/dv).
#ifndef POE_NODE_FIELDONEMINUS
#define POE_NODE_FIELDONEMINUS
vec3 poe_fieldoneminus(vec3 v) { return vec3(1.0 - v.x, -v.yz); }
#endif
#ifndef POE_NODE_FIELDSATURATE
#define POE_NODE_FIELDSATURATE
vec3 poe_fieldsaturate(vec3 v) { return v.x < 0.0 ? vec3(0.0) : (v.x > 1.0 ? vec3(1.0, 0.0, 0.0) : v); }
#endif
#ifndef POE_NODE_FIELDCOMBINENORMALIZED
#define POE_NODE_FIELDCOMBINENORMALIZED
vec3 poe_fieldcombinenormalized(vec3 value, vec3 offset) {
	return value + poe_fieldmul(offset - vec3(0.5, 0.0, 0.0), poe_fieldmul(value, poe_fieldoneminus(value)) * 2.0);
}
#endif
#ifndef POE_NODE_FIELDLERPNORM
#define POE_NODE_FIELDLERPNORM
vec3 poe_fieldlerpnorm(vec3 a, vec3 b, vec3 ratio) {
	return poe_fieldmul(a, poe_fieldoneminus(ratio)) + poe_fieldmul(b, ratio);
}
#endif
// PoE FieldSampleSpline5 (variance 0). TODO(port): the derivative is a central difference of the CurveTexture.
#ifndef POE_NODE_FIELDSAMPLESPLINE5
#define POE_NODE_FIELDSAMPLESPLINE5
vec3 poe_fieldsamplespline5(sampler2D track, vec3 in_field, float random_seed) {
	float t = clamp(in_field.x, 0.0, 1.0);
	float val = poe_curvetex(track, t) + (random_seed - 0.5) * 2.0 * 0.0; // PoE: variance 0
	float e = 1.0 / 256.0;
	float deriv = (poe_curvetex(track, clamp(t + e, 0.0, 1.0)) - poe_curvetex(track, clamp(t - e, 0.0, 1.0)))
			/ max(1e-6, clamp(t + e, 0.0, 1.0) - clamp(t - e, 0.0, 1.0));
	return (in_field.x < 1.0 && in_field.x > 0.0) ? vec3(val, deriv * in_field.yz) : in_field;
}
#endif

// PoE TerrainHeightMap(mip 0, world_pos).projected_world_pos. TODO(port): terrain data is engine-only; stand-in:
// the point dropped onto the terrain height supplied by the caller.
#ifndef POE_NODE_TERRAINHEIGHTMAP
#define POE_NODE_TERRAINHEIGHTMAP
vec3 poe_terrainheightmap(vec3 world_pos, float terrain_height) { return vec3(world_pos.xy, terrain_height); }
#endif

// PoE Quantize(alpha, num_values) -> (output, fraction).
#ifndef POE_NODE_QUANTIZE
#define POE_NODE_QUANTIZE
vec2 poe_quantize(float alpha, float num_values) {
	float q = num_values;
	float p = floor(q + 1.0 - 1e-5);
	float d = alpha * q;
	float o = q < 0.0 ? alpha : (p < 1.5 ? 0.0 : (floor(d) / (p - 1.0)));
	float f = q < 0.0 ? 0.0 : (p < 1.5 ? alpha : (d - floor(d)));
	return vec2(o, f);
}
#endif

// PoE GetOrthonormalBasis(dir): returns mat3(normal, tangent, binormal) as columns.
#ifndef POE_NODE_GETORTHONORMALBASIS
#define POE_NODE_GETORTHONORMALBASIS
mat3 poe_getorthonormalbasis(vec3 dir) {
	vec3 v = dir / max(length(dir), 1e-7);
	float s = v.z < 0.0 ? -1.0 : 1.0;
	float a = -1.0 / (s + v.z);
	float b = v.x * v.y * a;
	vec3 tangent = vec3(1.0 + s * v.x * v.x * a, s * b, -s * v.x);
	vec3 binormal = vec3(b, s + v.y * v.y * a, -v.y);
	return mat3(v, tangent, binormal);
}
#endif

#ifndef POE_NODE_GETHALFQUAT
#define POE_NODE_GETHALFQUAT
vec4 poe_gethalfquat(vec4 q) {
	q.w += length(q);
	float l = length(q);
	return l > 1e-7 ? q / l : vec4(1.0, 0.0, 0.0, 0.0);
}
#endif
#ifndef POE_NODE_GETQUATFROMTWOVECS
#define POE_NODE_GETQUATFROMTWOVECS
vec4 poe_getquatfromtwovecs(vec3 f, vec3 t) { return poe_gethalfquat(vec4(cross(f, t), dot(f, t))); }
#endif

// PoE ParticleLightningGenerator. TODO(port): particle buffers are engine data. Stand-ins: particles_data_tex holds
// one particle per texel column (row 0 xyz = position, row 1 x = seed), indexed by ParticleIDInGroup; subscene_transform
// is applied as `v * M` like PoE mul(v, M). branching_shape / up_velocity / spread_distance are curves; the
// up_velocity / spread_distance values are passed already multiplied by their PoE maximum through *_scale.
#ifndef POE_NODE_PARTICLELIGHTNINGGENERATOR
#define POE_NODE_PARTICLELIGHTNINGGENERATOR
void poe_particlelightninggenerator(uint split_count_in, vec2 vertex_uvs, vec3 start_pos, float particle_age,
		float granularity_spread_distance, float time_sensitivity, float pos_sensitivity,
		sampler2D branching_shape, float branching_shape_factor, sampler2D up_velocity, float up_velocity_scale,
		float up_velocity_factor, sampler2D spread_distance, float spread_distance_scale, float spread_distance_factor,
		sampler2D particles_data_tex, uint group_size, uvec2 group_id, uint particles_start, uint unique_node_id,
		mat4 subscene_transform, out vec3 final_pos, out vec4 final_rot, out bool visible_segment,
		out uint overlapping_segments) {
	uint split_count = max(1u, split_count_in);
	vec2 quant = poe_quantize(clamp(vertex_uvs.y, 0.0, 1.0) * (1.0 - 1e-5), float(split_count + 1u));
	uint loop_count = min(split_count, uint(floor(quant.x * float(split_count)) + 0.5));
	float norm_s = 0.0;
	for (uint a = 0u; a < split_count; a++) {
		norm_s += max(0.0, poe_curvetex(branching_shape, float(a + 1u) / float(split_count + 1u)) * branching_shape_factor);
	}
	float norm_o = 0.0;
	if (norm_s < 1e-5) {
		norm_o = 1.0;
		norm_s += norm_o * float(split_count);
	}
	uint index = group_id.x;
	vec3 up_dir = (vec4(0.0, 0.0, -1.0, 0.0) * subscene_transform).xyz;
	uint cur_branch = 0u;
	uint available = group_size;
	vec3 pppos = start_pos;
	vec3 ppos = start_pos;
	vec3 pos = start_pos;
	float time_seed = poe_quantize(particle_age, time_sensitivity).x;
	vec3 sp = start_pos * 0.001;
	float pos_seed = poe_hash33stable(vec3(poe_quantize(sp.x, pos_sensitivity).x, poe_quantize(sp.y, pos_sensitivity).x, poe_quantize(sp.z, pos_sensitivity).x)).x;
	visible_segment = false;
	overlapping_segments = 0u;
	for (uint a = 0u; a <= loop_count; a++) {
		if (a == loop_count) {
			visible_segment = (index == 0u);
			overlapping_segments = available;
		}
		float sample_pos = float(a + 1u) / float(split_count + 1u);
		uint read_id = group_id.y * group_size + (min(cur_branch, group_size - 1u) % group_size) + particles_start; // PoE ParticleIDInGroup
		float branch_sample = max(0.0, poe_curvetex(branching_shape, sample_pos) * branching_shape_factor + norm_o);
		float branch_p = norm_s < 1e-5 ? 1.0 : branch_sample / norm_s;
		norm_s -= branch_sample;
		uint branching = clamp(a == split_count ? available : uint(pow(float(available), branch_p) + 0.5), 1u, available);
		uint stp = available / branching;
		uint regular = stp * branching;
		uint rem = available - regular;
		uint new_branch = 0u;
		if (index < regular) {
			new_branch = index / stp;
			index = index % stp;
		} else {
			new_branch = index - regular;
			index = stp;
		}
		available = stp + (new_branch < rem ? 1u : 0u);
		cur_branch += (new_branch * stp) + min(new_branch, rem);
		vec3 target = (vec4(texelFetch(particles_data_tex, ivec2(int(read_id), 0), 0).xyz, 1.0) * subscene_transform).xyz;
		float seed = texelFetch(particles_data_tex, ivec2(int(read_id), 1), 0).x; // PoE: UnpackHalf4(angular_velocity).w
		// PoE hash3u3fStable(uvec3(asuint(seed), a, UNIQUE_NODE_ID))
		vec3 rs0 = vec3(poe_hash3u(uvec3(floatBitsToUint(seed), a, unique_node_id)));
		vec3 rs1 = poe_hash33stable(vec3(rs0.z, time_seed, pos_seed));
		float branch_frac = float(cur_branch) / float(group_size - 1u);
		vec3 tp = target * 0.001 + branch_frac / max(1.0, pos_sensitivity);
		time_seed = poe_quantize(particle_age + branch_frac / max(1.0, time_sensitivity), time_sensitivity).x;
		pos_seed = poe_hash33stable(vec3(poe_quantize(tp.x, pos_sensitivity).x, poe_quantize(tp.y, pos_sensitivity).x, poe_quantize(tp.z, pos_sensitivity).x)).x;
		pppos = ppos;
		ppos = pos;
		vec3 dir = target - pos;
		mat3 nb = poe_getorthonormalbasis(dir);
		vec3 normal = nb[0];
		vec3 tangent = nb[1];
		vec3 binormal = nb[2];
		float dist = length(dir);
		pos += normal * dist / float(split_count + 1u - a);
		pos += a == split_count ? vec3(0.0) : (poe_curvetex(up_velocity, sample_pos) * up_velocity_scale * up_velocity_factor * particle_age * up_dir);
		if (a < split_count) {
			float pri_offset_dir = 6.28318530718 * rs0.x;
			float sec_offset_dir = 6.28318530718 * rs1.x;
			float spread = max(0.0, poe_curvetex(spread_distance, sample_pos) * spread_distance_scale * spread_distance_factor);
			vec2 pri_offset = vec2(sin(pri_offset_dir), cos(pri_offset_dir)) * spread * rs0.y;
			vec2 sec_offset = vec2(sin(sec_offset_dir), cos(sec_offset_dir)) * granularity_spread_distance * rs1.y;
			pos += tangent * (pri_offset.x + sec_offset.x);
			pos += binormal * (pri_offset.y + sec_offset.y);
			pos += normal * min(spread, dist * 0.5) * (rs0.z - 0.5);
		}
	}
	vec3 basis_dir = vec3(0.0, 1.0, 0.0);
	final_pos = mix(ppos, pos, quant.y);
	final_rot = normalize(poe_quatslerp(poe_getquatfromtwovecs(basis_dir, ppos - pppos), poe_getquatfromtwovecs(basis_dir, pos - ppos), quant.y));
}
#endif

// ------------------------------------------------------------------ graphs

// @graph   spells/grd_zones/graphs/utility/grdzone_conversionvalue_tochannel.fxgraph
// @stage   Texturing
// @slot    inout albedo AlbedoColor
// @slot    inout glossiness Glossiness
// @slot    inout specular_color SpecularColor
// @slot    inout emissive EmissiveColor
// @slot    inout ambient_occlusion Indirect.w
// @slot    inout subsurface SubsurfaceColor
// @engine  effect_values EffectValues
// @param   to_channel int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient_Occlusion,Glossiness} Albedo "To Channel"
// @param   conversion_mask_remap curve 0,0,smooth,smooth;1,1,smooth,smooth "Conversion Mask Remap"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color_Saturation,Color_Hue} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @status  unverified
// Mask time = sat((w - 0.5) * 2) + sat(1 - sat(w * 2)) with w = effect_values.w.
void poeg_grdzone_conversionvalue_tochannel(inout vec4 albedo, inout float glossiness, inout vec3 specular_color,
		inout vec3 emissive, inout float ambient_occlusion, inout vec3 subsurface, vec4 effect_values,
		int to_channel, sampler2D conversion_mask_remap, int operation_on_channel, float operations_scalar) {
	float w = effect_values.w;
	float t = poe_sat((w - 0.5) * 2.0) + poe_sat(1.0 - poe_sat(w * 2.0));
	poe_grdzonetochannel(to_channel, operation_on_channel, t, conversion_mask_remap, operations_scalar, albedo,
			glossiness, specular_color, emissive, ambient_occlusion, subsurface);
}

// @graph   spells/grd_zones/graphs/utility/grdzonectrls_tochannel.fxgraph
// @stage   PixelInit Texturing
// @slot    in pixel_tmp4 PixelTmp4
// @slot    inout albedo AlbedoColor
// @slot    inout glossiness Glossiness
// @slot    inout specular_color SpecularColor
// @slot    inout emissive EmissiveColor
// @slot    inout ambient_occlusion Indirect.w
// @slot    inout subsurface SubsurfaceColor
// @param   to_channel int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient_Occlusion,Glossiness} Albedo "To Channel"
// @param   ground_zone_mask_remap curve 0,0,smooth,smooth;1,1,smooth,smooth "Ground Zone Mask Remap"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color_Saturation,Color_Hue} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @status  unverified
// The PixelTmp4 root is a passthrough; the mask time is pixel_tmp4.x.
void poeg_grdzonectrls_tochannel(vec4 pixel_tmp4, inout vec4 albedo, inout float glossiness, inout vec3 specular_color,
		inout vec3 emissive, inout float ambient_occlusion, inout vec3 subsurface,
		int to_channel, sampler2D ground_zone_mask_remap, int operation_on_channel, float operations_scalar) {
	poe_grdzonetochannel(to_channel, operation_on_channel, pixel_tmp4.x, ground_zone_mask_remap, operations_scalar,
			albedo, glossiness, specular_color, emissive, ambient_occlusion, subsurface);
}

// @graph   spells/grd_zones/graphs/utility/grdzonefade_tochannel.fxgraph
// @stage   Texturing
// @slot    inout albedo AlbedoColor
// @slot    inout glossiness Glossiness
// @slot    inout specular_color SpecularColor
// @slot    inout emissive EmissiveColor
// @slot    inout ambient_occlusion Indirect.w
// @slot    inout subsurface SubsurfaceColor
// @engine  timeline_float TimelineFloat
// @param   to_channel int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient_Occlusion,Glossiness} Albedo "To Channel"
// @param   ground_fade_timeline_remap curve 0,1,smooth,smooth;1,0,smooth,smooth "Ground Fade Timeline Remap"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color_Saturation,Color_Hue} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @status  unverified
// Mask time = 1 - timeline_float (the curve clamps its input).
void poeg_grdzonefade_tochannel(inout vec4 albedo, inout float glossiness, inout vec3 specular_color,
		inout vec3 emissive, inout float ambient_occlusion, inout vec3 subsurface, float timeline_float,
		int to_channel, sampler2D ground_fade_timeline_remap, int operation_on_channel, float operations_scalar) {
	poe_grdzonetochannel(to_channel, operation_on_channel, 1.0 - timeline_float, ground_fade_timeline_remap,
			operations_scalar, albedo, glossiness, specular_color, emissive, ambient_occlusion, subsurface);
}

// @graph   spells/lightning_balllightning/graphs/custom_3dlightbolt.fxgraph
// @stage   VertexInit UVSetup LocalTransform Texturing_Init
// @slot    in particle_custom VertexCustomData
// @slot    in vtx_uv VertexUV
// @slot    in particle_phase VertexParticlePhase
// @slot    in particle_duration VertexParticleDuration
// @slot    in uv UV
// @slot    inout particle_scale VertexParticleScale
// @slot    out particle_pos VertexParticlePosition
// @slot    out particle_rot VertexParticleRotation
// @slot    inout albedo AlbedoColor
// @engine  emitter_translation EmitterTranslation
// @engine  emitter_last_translation EmitterLastTranslation
// @engine  emitter_scale EmitterScale
// @engine  emitter_seed ReadParticleEmitterData
// @engine  node_id_hash_0 NodeIDHash
// @engine  node_id_hash_1 NodeIDHash
// @engine  particles_data_tex ParticlesData
// @engine  group_size ParticleGroupSize
// @engine  group_id ParticleGroupID
// @engine  particles_start ParticlesStart
// @engine  unique_node_id UniqueNodeID
// @engine  subscene_transform SubsceneTransform
// @param   branching_shape curve 0,1,linear,linear;0.248,0,linear,linear;1,0,linear,linear "Branching Shape"
// @param   up_velocity_curve curve 0,0,smooth,smooth;1,1,smooth,smooth "Up Velocity"
// @param   spread_distance_curve curve 0,0,smooth,smooth;0.436209,1,smooth,linear;1,0,linear,linear "Spread Distance"
// @param   position_phase_curve curve 0,1,linear,linear;1,0,smooth,smooth "Position Phase"
// @param   scale_curve curve 0,1,linear,linear;0.125,1,linear,smooth;1,0,smooth,smooth "Scale Curve"
// @param   alpha_curve curve 0,0,linear,linear;0.5,1,linear,linear;1,0,linear,linear "Alpha Curve"
// @status  unverified-partial
// TODO(port): the particle buffers (particles_data_tex, group data, subscene transform) are engine data, supplied as
// stand-in @engine inputs (see poe_particlelightninggenerator). The up_velocity track is stored normalised and
// multiplied by 100, spread_distance by 20.60735 (PoE: 100 / 20.60735). VertexCustomData, VertexUV, phase, duration,
// UV and the albedo xyz are passthroughs. The spline of the scale uses particle_custom.x.
void poeg_custom_3dlightbolt(vec4 particle_custom, vec2 vtx_uv, float particle_phase, float particle_duration,
		vec2 uv, inout vec3 particle_scale, out vec3 particle_pos, out vec4 particle_rot, inout vec4 albedo,
		vec3 emitter_translation, vec3 emitter_last_translation, vec3 emitter_scale, float emitter_seed,
		float node_id_hash_0, float node_id_hash_1, sampler2D particles_data_tex, uint group_size, uvec2 group_id,
		uint particles_start, uint unique_node_id, mat4 subscene_transform, sampler2D branching_shape,
		sampler2D up_velocity_curve, sampler2D spread_distance_curve, sampler2D position_phase_curve,
		sampler2D scale_curve, sampler2D alpha_curve) {
	vec3 abs_scale = abs(emitter_scale);
	vec3 hash0 = poe_hash33stable(vec3(float(group_id.x), node_id_hash_0, emitter_seed));
	vec3 hash1 = poe_hash33stable(vec3(float(group_id.x), emitter_seed, node_id_hash_1));
	// PoE: Dummy3 of the emitter scale.
	float vol = emitter_scale.x * emitter_scale.y * emitter_scale.z;
	float dead_power = pow(vol, 1.0 / 3.0); // unused root (kept as in the graph)
	// Scale
	float sp3 = poe_curvetex(scale_curve, clamp(particle_custom.x, 0.0, 1.0));
	vec2 sc = particle_scale.xz * mix(0.0, mix(0.05, 0.1, hash0.y), sp3);
	// Generator
	float particle_age = particle_phase * particle_duration;
	vec3 start_pos = mix(emitter_translation, emitter_last_translation, 0.0); // PoE: Lerp3 alpha unlinked
	vec3 gpos;
	vec4 grot;
	bool visible_segment;
	uint overlapping_segments;
	poe_particlelightninggenerator(16u, vtx_uv, start_pos, particle_age, 12.0 * abs_scale.y, 1.0, 4.0,
			branching_shape, hash1.y > 0.5 ? 1.0 : 0.0, up_velocity_curve, 100.0, 1.0 * min(abs_scale.y, 1.0),
			spread_distance_curve, 20.60735, 1.0 * abs_scale.y, particles_data_tex, group_size, group_id,
			particles_start, unique_node_id, subscene_transform, gpos, grot, visible_segment, overlapping_segments);
	// Position noise
	vec3 base = 0.012 * gpos + hash1 + vec3(poe_curvetex(position_phase_curve, clamp(particle_phase, 0.0, 1.0)));
	vec3 c0 = base + vec3(-9.854375839233398, 2.5246999263763428, -8.99899959564209);
	vec3 c1 = base + vec3(-4.739999771118164, 9.989999771118164, 0.9574000239372253);
	vec3 c2 = base + vec3(7.324999809265137, -0.3476000130176544, 1.899999976158142);
	vec3 n = vec3(poe_evolvingnoise21(c0.xy, c0.z), poe_evolvingnoise21(c1.xy, c1.z), poe_evolvingnoise21(c2.xy, c2.z));
	float arch = 4.0 * (uv.y - 0.5) * (uv.y - 0.5) - 1.0;
	vec3 offs = ((n - 0.5) * 2.0 * 22.0) * abs_scale.y * arch; // PoE: 22
	particle_pos = gpos + offs;
	particle_rot = grot;
	// Albedo alpha
	albedo.w = poe_curvetex(alpha_curve, clamp(uv.x, 0.0, 1.0));
	// the scale root
	particle_scale = vec3(sc, 0.0);
}

// @graph   spells/lightning_storm_call/graphs/cloudshadows.fxgraph
// @stage   UVSetup Texturing_Init
// @slot    in world_pos WorldPos
// @slot    in particle_phase VertexParticlePhase
// @slot    inout albedo AlbedoColor
// @engine  time Time
// @engine  depth_texture SceneDepth
// @engine  view View
// @engine  proj Projection
// @engine  inv_proj InvProjection
// @engine  emitter_translation EmitterTranslation
// @engine  emitter_scale EmitterScale
// @engine  clouds_velocity CloudWindDirection
// @texture noise_tex filter_linear_mipmap,repeat_enable "Noise_001_BC7.dds"
// @param   phase_curve_a curve 0,1,linear,linear;0.22,0.35,smooth,smooth;0.485,0,linear,linear;0.52,0,flat,flat;1,1,linear,linear "Phase Curve A"
// @param   noise_curve curve 0,0,linear,linear;1,0.9,smooth,smooth "Noise Curve"
// @param   shape_curve curve 0,0,linear,linear;0.86,0,linear,linear;1,1,smooth,smooth "Shape Curve"
// @param   phase_curve_b curve 0,0,smooth,smooth;0.3,0,flat,flat;1,1,linear,linear "Phase Curve B"
// @status  unverified-partial
// TODO(port): CloudWindDirection is an engine value (stand-in clouds_velocity, .xy used); the depth projection,
// view/proj matrices and emitter transform are engine inputs. WorldPos and ParticlePhase roots are passthroughs.
void poeg_cloudshadows(vec3 world_pos, float particle_phase, inout vec4 albedo, float time, sampler2D depth_texture,
		mat4 view, mat4 proj, mat4 inv_proj, vec3 emitter_translation, vec3 emitter_scale, vec4 clouds_velocity,
		sampler2D noise_tex, sampler2D phase_curve_a, sampler2D noise_curve, sampler2D shape_curve,
		sampler2D phase_curve_b) {
	vec3 pp = poe_depthprojection(depth_texture, view, proj, inv_proj, world_pos);
	vec2 d01 = clamp((pp - emitter_translation).xy / (490.0 * abs(emitter_scale).x) + 0.5, 0.0, 1.0) - 0.5; // PoE: 490
	float a = poe_sat(1.0 - length(d01) * 2.0);
	vec3 p3 = pp * 0.005;
	float perlin = poe_perlinnoise31(vec3(p3.xy, p3.z + 0.15 * time));
	vec2 uvA = pp.xy * 0.0016 + 0.1 * ((perlin - 0.5) * 2.0);
	float n = poe_sampleflowtexture2(noise_tex, uvA, -clouds_velocity.xy, time * 0.00025).x;
	float t = n + poe_curvetex(phase_curve_a, poe_sat(particle_phase));
	float s1 = poe_curvetex(noise_curve, poe_sat(t));
	float l0 = mix(1.0, s1, a);
	float s0 = poe_curvetex(shape_curve, poe_sat(l0));
	float om = 1.0 - poe_sat(s0);
	float lerp1 = mix(0.45, 0.0, poe_sat(poe_curvetex(phase_curve_b, poe_sat(particle_phase))));
	float res = poe_sat(om * lerp1);
	albedo = vec4(vec3(0.0), res);
}

// @graph   spells/monsters_effects/act1_four/baron/graphs/mask_animated_tlp.fxgraph
// @stage   UVSetup VertexOutput Texturing
// @slot    in vertex_uv VertexUV
// @slot    in world_pos WorldPos
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @slot    in tbn_normal TbnNormal
// @engine  random_seed RandomSeed
// @engine  synced_random_seed SyncedRandomSeed
// @engine  node_id_hash_0 NodeIDHash
// @engine  node_id_hash_1 NodeIDHash
// @engine  timeline_float TimelineFloat
// @engine  tile_ground_tiling TileGroundTiling
// @engine  ground_scalemove_uv GroundScaleMoveUV
// @engine  tile_ground_normal_swizzle TileGroundNormalSwizzle
// @engine  ground_tile_normal_texture GroundTileNormalTexture
// @param   channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param   mask_shape curve 0,1,smooth,smooth;1,0,smooth,smooth "Mask Shape"
// @param   ground_normals_influence vec2 0.0,0.0 "Ground Normals Influence"
// @param   randomness_type bool false "Randomness Type"
// @param   material_normals_influence vec2 0.0,0.0 "Material Normals Influence"
// @param   mask_type int{U_Coordinate,V_Coordinate,Radial} U_Coordinate "Mask Type"
// @param   offset_adjustment vec2 0.0,0.0 "Offset Adjustment"
// @param   scale_adjustment vec2 1.0,1.0 "Scale Adjustment"
// @param   mask_ramp float 1.0 "Mask Ramp"
// @param   animation_control curve 0,1,smooth,smooth;1,0,smooth,smooth "Animation Control"
// @param   normals_erosion vec2 0.0,0.0 "Normals Erosion"
// @param   mask_values bool false "Mask Values"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color_Saturation,Color_Hue} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @status  unverified
// Mask Values: false = Saturated, true = Unbound. Radial mask: length((2 * (vertex_uv - 0.5) + ground + material + offset) * scale).
// VertexUV, WorldPos and TbnNormal roots are passthroughs.
void poeg_mask_animated_tlp(vec2 vertex_uv, vec3 world_pos, inout vec4 albedo, inout vec3 emissive,
		inout vec3 subsurface, inout vec3 specular_color, vec3 tbn_normal, float random_seed, float synced_random_seed,
		float node_id_hash_0, float node_id_hash_1, float timeline_float, vec2 tile_ground_tiling,
		vec4 ground_scalemove_uv, int tile_ground_normal_swizzle, sampler2D ground_tile_normal_texture,
		int channel_to_affect, sampler2D mask_shape, vec2 ground_normals_influence, bool randomness_type,
		vec2 material_normals_influence, int mask_type, vec2 offset_adjustment, vec2 scale_adjustment, float mask_ramp,
		sampler2D animation_control, vec2 normals_erosion, bool mask_values, int operation_on_channel,
		float operations_scalar) {
	float seed = randomness_type ? synced_random_seed : random_seed;
	vec3 h = poe_hash33stable(vec3(seed, node_id_hash_1, node_id_hash_0));
	vec2 guv = poe_tilegrounduvs(world_pos, false, tile_ground_tiling, ground_scalemove_uv);
	vec2 g = poe_materialoverridenormal(ground_tile_normal_texture, guv, tile_ground_normal_swizzle).xy;
	vec2 ground = (g - 0.5) * 2.0 * mix(ground_normals_influence.x, ground_normals_influence.y, h.x);
	vec2 mat = tbn_normal.xy * mix(material_normals_influence.x, material_normals_influence.y, h.y);
	vec2 p = vertex_uv + ground + mat;
	float coord = mask_type == 1 ? p.y : p.x;
	if (mask_type == 2) {
		coord = length((2.0 * (vertex_uv - 0.5) + ground + mat + offset_adjustment) * scale_adjustment);
	}
	float time = poe_power(coord, mask_ramp) + (poe_curvetex(animation_control, timeline_float) - 0.5) * 2.0;
	float t = poe_curvetex(mask_shape, poe_sat(time));
	float er = poe_maskerosion(tbn_normal, normals_erosion, h.z);
	float m = mask_values ? max(t - er, 0.0) : poe_sat(t - er);
	poe_maskchanneloperation(channel_to_affect, operation_on_channel, operations_scalar, vec3(m), false, albedo,
			emissive, subsurface, specular_color);
}

// @graph   spells/monsters_effects/act4_four/greatwhiteone/graphs/volcanoshape.fxgraph
// @stage   VertexInit UVSetup WorldTransform Texturing_Init LocalTransform
// @slot    in vertex_uv VertexUV
// @slot    in vertex_tmp1 VertexTmp1
// @slot    inout vertex_position VertexPosition
// @slot    in particle_phase VertexParticlePhase
// @slot    in uv UV
// @slot    inout vertex_tmp2 VertexTmp2
// @slot    inout tbn_normal TbnNormal
// @engine  synced_random_seed SyncedRandomSeed
// @engine  node_id_hash_0 NodeIDHash
// @engine  node_id_hash_1 NodeIDHash
// @engine  node_id_hash_2 NodeIDHash
// @engine  node_id_hash_3 NodeIDHash
// @engine  terrain_height TerrainHeight
// @param   size_variance vec2 1.0,1.1 "Size Variance"
// @param   height_curve curve 0,0,smooth,smooth;0.7860438227653503,1,smooth,smooth;1,0,smooth,smooth "Height Curve"
// @param   valueoverduration curve 0,1,linear,linear;1,1,linear,linear "ValueOverDuration"
// @param   height_min_max vec2 0.7,1.0 "Height Min Max"
// @param   height_noisetexuv vec4 1.0,1.5,1.0,1.5 "Height NoiseTexUV"
// @param   spline9 curve 0,0,smooth,smooth;1,1,smooth,smooth "Spline5 #9"
// @param   spline8 curve 0,0,smooth,smooth;0.7776504158973694,1,smooth,smooth;1,0,smooth,smooth "Spline5 #8"
// @param   spline12 curve 0,0,smooth,smooth;0.20945505797863007,0.7939480543136597,smooth,smooth;0.5456668734550476,0.13240516185760498,smooth,smooth;0.780027449131012,0.4929640591144562,smooth,smooth;1,0,smooth,smooth "Spline5 #12"
// @param   ssg0 curve 0,0,linear,linear;1,1,smooth,smooth "SSG #0"
// @param   ssg1 curve 0,0,smooth,smooth;1,1,flat,flat "SSG #1"
// @param   ssg2 curve 0,0,smooth,smooth;0.7265437245368958,0.49866560101509094,smooth,smooth;1,1,linear,linear "SSG #2"
// @texture lut_tex filter_linear_mipmap,repeat_disable "radialDisplace_LUT_R16.dds"
// @texture noise_tex filter_linear_mipmap,repeat_enable "Noise_001.dds"
// @status  unverified-partial
// TODO(port): TerrainHeightMap is engine data (stand-in terrain_height); FieldSampleSpline5 derivatives are a finite
// difference of the CurveTexture. VertexTmp2 root: Dummy4 with x = LUT sample; the other components are kept from the input.
// VertexUV, VertexTmp1, ParticlePhase and UV roots are passthroughs. Dummy3#3 (vertex_position size scale) is an unused root.
void poeg_volcanoshape(vec2 vertex_uv, vec4 vertex_tmp1, inout vec4 vertex_position, float particle_phase, vec2 uv,
		inout vec4 vertex_tmp2, inout vec3 tbn_normal, float synced_random_seed, float node_id_hash_0,
		float node_id_hash_1, float node_id_hash_2, float node_id_hash_3, float terrain_height, vec2 size_variance,
		sampler2D height_curve, sampler2D valueoverduration, vec2 height_min_max, vec4 height_noisetexuv,
		sampler2D spline9, sampler2D spline8, sampler2D spline12, sampler2D ssg0, sampler2D ssg1, sampler2D ssg2,
		sampler2D lut_tex, sampler2D noise_tex) {
	float a = vertex_tmp1.x;
	float b = vertex_tmp1.y;
	vec3 h0 = poe_hash33stable(vec3(node_id_hash_0, node_id_hash_1, synced_random_seed));
	vec3 h1 = poe_hash33stable(vec3(synced_random_seed, node_id_hash_2, node_id_hash_3));
	float size = mix(size_variance.x, size_variance.y, h1.x);
	float lut = texture(lut_tex, uv).x;
	vertex_tmp2 = vec4(lut, vertex_tmp2.yzw);
	vec3 dead_dummy3 = vec3(size * vertex_position.xy * mix(1.3, 1.3, b), vertex_position.z); // unused root
	vec2 nuv = vec2(mix(height_noisetexuv.x, height_noisetexuv.y, h0.y), mix(height_noisetexuv.z, height_noisetexuv.w, h0.y));
	float noise = texture(noise_tex, vertex_uv * nuv).x;
	float ssg0a = poe_curvetex(ssg0, poe_sat(a));
	float ssg1a = poe_curvetex(ssg1, poe_sat(a));
	float fit = poe_fit(ssg0a, 0.0, 1.0, 0.0, 2.0);
	float m2 = lut * fit;
	float ss0 = poe_smoothstep(0.7, 0.9, ssg1a);
	float ss1 = poe_smoothstep(0.0, 0.5, lut);
	float l2 = mix(poe_samplespline5(height_curve, 0.0, m2, h0.y), poe_samplespline5(spline8, 0.0, m2, h0.y), b);
	float l0 = mix(poe_samplespline5(spline9, 0.0, m2, h0.y), l2, ss0);
	float vod = poe_curvetex(valueoverduration, poe_sat(particle_phase));
	float m9 = (mix(0.5, 0.95, b) * (1.0 - vod)) * mix(height_min_max.x, height_min_max.y, h1.z);
	float value = (l0 * ssg1a) * m9;
	float m10 = mix(0.35, 0.85, b) * poe_curvetex(ssg2, poe_sat(a)) * ss1;
	float offset = poe_samplespline5(spline12, 0.0, 1.0 - noise, node_id_hash_0) * m10;
	float cn = value + (offset - 0.5) * value * (1.0 - value) * 2.0;
	float mv = 60.0 * size * sin(90.0) * cn; // PoE: sin(90.0) in radians
	vec3 tm = poe_terrainheightmap(vertex_position.xyz, terrain_height);
	float z = min(tm.z, tm.z - mv);
	vertex_position = vec4(tm.xy, z, vertex_position.w);

	// Texturing_Init: normal from the height field.
	vec3 u3 = vec3(uv.x, 1.0, 0.0);
	vec3 v3 = vec3(uv.y, 0.0, 1.0);
	vec3 fs0 = poe_fieldsample(lut_tex, u3, v3, 0);
	vec3 su = u3 * nuv.x + vec3(h0.x, 0.0, 0.0);
	vec3 sv = v3 * nuv.y + vec3(h0.z, 0.0, 0.0);
	vec3 fs1 = poe_fieldsample(noise_tex, su, sv, 0);
	vec3 fss12 = poe_fieldsamplespline5(spline12, poe_fieldoneminus(fs1), 0.5);
	vec3 foff = poe_fieldsaturate(m10 * fss12);
	vec3 fsat2 = poe_fieldsaturate(fs0 * fit);
	vec3 lerp1f = poe_fieldlerpnorm(poe_fieldsamplespline5(height_curve, fsat2, h0.y), poe_fieldsamplespline5(spline8, fsat2, h0.y), vec3(b, 0.0, 0.0));
	vec3 lerp0f = poe_fieldlerpnorm(poe_fieldsamplespline5(spline9, fs0, h0.y), lerp1f, vec3(ss0, 0.0, 0.0));
	vec3 fval = poe_fieldsaturate(m9 * (ssg1a * lerp0f));
	vec3 cnf = poe_fieldcombinenormalized(fval, foff);
	float fheight;
	tbn_normal = poe_fieldtotbnnormalyfix(cnf, 1.0, fheight);
}

// @graph   spells/monsters_effects/act4_four/siren/graphs/water_dump_01/core_init.fxgraph
// @stage   UVSetup WorldTransform_Final LocalTransform Texturing_Init
// @slot    in vertex_normal VertexNormal
// @slot    inout vertex_position VertexPosition
// @slot    in world_pos WorldPos
// @slot    in uv UV
// @slot    in tbn_basis TbnBasis
// @slot    inout albedo AlbedoColor
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @slot    out subsurface SubsurfaceColor
// @slot    inout subsurface_translucency SubsurfaceTranslucency3
// @slot    out subsurface_front_scattering SubsurfaceFrontScattering
// @slot    inout pixel_tmp1 PixelTmp1
// @engine  camera_pos CameraPosition
// @engine  time Time
// @param   core_expand float 1.0 "Core Expand"
// @param   hide_geometry bool false "Hide Geometry"
// @texture core_texture filter_linear_mipmap,repeat_enable "Core Texture"
// @param   surface_distance float 0.25 "Surface Distance"
// @param   uv_type bool false "UV Type"
// @param   texture_scrolling vec2 0.0,0.0 "Texture Scrolling"
// @param   core_texture_uv_dispersion vec2 0.0,0.0 "Core Texture UV Dispersion"
// @param   texture_smoothstep vec2 0.0,0.0 "Texture Smoothstep"
// @param   texture_channel int{Color_XYZ,Red,Green,Blue,Alpha} Color_XYZ "Texture Channel"
// @param   subsurface_translucency_amount float 0.0 "Subsurface Translucency"
// @status  unverified
// VertexNormal, WorldPos, UV and TbnBasis roots are passthroughs. The expansion Add3 is overridden by the later hide
// SelectFloat3 input (xyz = hide ? 0 : vertex_position.xyz), so it is kept as an unused local. UV Type: false =
// SubsurfaceUV, true = plain UV. SubsurfaceFrontScattering = 1, Glossiness = SpecularColor = 0.
void poeg_core_init(vec3 vertex_normal, inout vec4 vertex_position, vec3 world_pos, vec2 uv, mat3 tbn_basis,
		inout vec4 albedo, out float glossiness, out vec3 specular_color, out vec3 subsurface,
		inout vec3 subsurface_translucency, out float subsurface_front_scattering, inout vec4 pixel_tmp1,
		vec3 camera_pos, float time, float core_expand, bool hide_geometry, sampler2D core_texture,
		float surface_distance, bool uv_type, vec2 texture_scrolling, vec2 core_texture_uv_dispersion,
		vec2 texture_smoothstep, int texture_channel, float subsurface_translucency_amount) {
	vec3 dead_expand = vertex_position.xyz + core_expand * vertex_normal; // unused (overridden by the hide select)
	vertex_position = vec4(hide_geometry ? vec3(0.0) : vertex_position.xyz, vertex_position.w);
	vec3 view_dir = -normalize(camera_pos - world_pos);
	vec2 suv = poe_subsurfaceuv(uv, tbn_basis, view_dir, surface_distance);
	vec2 uv2 = (uv_type ? uv : suv) * 1.0 + texture_scrolling * time;
	vec4 dc = poe_dispersed(core_texture, uv2, core_texture_uv_dispersion, 0.0);
	float ss = poe_smoothstep(texture_smoothstep.x, texture_smoothstep.y,
			poe_selectchannel(dc, uint(max(texture_channel - 1, 0))));
	vec3 d5 = (texture_channel > 0 ? vec3(ss) : dc.xyz) * 1.0;
	albedo = vec4(d5, albedo.w);
	glossiness = 0.0;
	specular_color = vec3(0.0);
	subsurface = d5;
	subsurface_translucency = subsurface_translucency * subsurface_translucency_amount;
	subsurface_front_scattering = 1.0;
	pixel_tmp1 = vec4(pixel_tmp1.xyz, dc.w);
}

// @graph   spells/monsters_effects/act4_four/siren/graphs/water_dump_01/surface_init.fxgraph
// @stage   PixelInit WorldTransform_Final LocalTransform Texturing_Init
// @slot    in vertex_normal VertexNormal
// @slot    inout vertex_position VertexPosition
// @slot    in uv UV
// @slot    inout pixel_tmp1 PixelTmp1
// @slot    inout albedo AlbedoColor
// @slot    out tbn_normal TbnNormal
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @slot    inout ambient_occlusion Indirect.w
// @slot    out subsurface_front_scattering SubsurfaceFrontScattering
// @engine  random_seed RandomSeed
// @engine  time Time
// @param   surface_expansion float 0.0 "Surface Expansion"
// @param   surface_size_adjustment float 1.0 "Surface Size Adjustment"
// @param   hide_geometry bool false "Hide Geometry"
// @param   surface_opacity_smoothstep vec2 0.0,1.0 "Surface Opacity Smoothstep"
// @texture colour_map filter_linear_mipmap,repeat_enable "Colour Map"
// @param   flip_surface_texture bool false "Flip Surface Texture"
// @texture normal_map filter_linear_mipmap,repeat_enable "Normal Map"
// @param   specular_intensity float 0.04 "Specular Intensity"
// @texture muddle_tex filter_linear_mipmap,repeat_enable "turbulent_flow_BC7.dds"
// @status  unverified
// VertexNormal and UV roots are passthroughs. The scaled (expansion) Multiply3 is overridden by the hide SelectFloat3
// (xyz = hide ? 0 : vertex_position.xyz): kept as an unused local. MuddleTex: scroll (-0.1, 0.15), intensity 0.1,
// variance = random_seed, frequency 1 (node default).
void poeg_surface_init_water_dump_01(vec3 vertex_normal, inout vec4 vertex_position, vec2 uv, inout vec4 pixel_tmp1,
		inout vec4 albedo, out vec3 tbn_normal, out float glossiness, out vec3 specular_color,
		inout float ambient_occlusion, out float subsurface_front_scattering, float random_seed, float time,
		float surface_expansion, float surface_size_adjustment, bool hide_geometry, vec2 surface_opacity_smoothstep,
		sampler2D colour_map, bool flip_surface_texture, sampler2D normal_map, float specular_intensity,
		sampler2D muddle_tex) {
	vec3 dead_size = (vertex_position.xyz + surface_expansion * vertex_normal) * surface_size_adjustment; // unused
	vertex_position = vec4(hide_geometry ? vec3(0.0) : vertex_position.xyz, vertex_position.w);
	vec2 muv = poe_muddletex(muddle_tex, false, uv, 1.0, vec2(-0.1, 0.15), 0.1, random_seed, time);
	float cm = texture(colour_map, muv).w;
	float ss = poe_smoothstep(surface_opacity_smoothstep.x, surface_opacity_smoothstep.y, flip_surface_texture ? 1.0 - cm : cm);
	pixel_tmp1 = vec4(ss, pixel_tmp1.yzw);
	albedo = vec4(vec3(0.65 * ss), ss); // PoE: 0.65
	vec4 n = texture(normal_map, muv);
	tbn_normal = poe_normaltextotbn(n.x, n.y, 1.0);
	glossiness = poe_sat(mix(n.w, 0.0, ss));
	specular_color = vec3(specular_intensity);
	ambient_occlusion = n.z;
	subsurface_front_scattering = 1.0;
}

// @graph   spells/spear_lightningspear/graphs/custom_traillifetimedatatochannel.fxgraph
// @stage   PixelInit Texturing
// @slot    in trail_phase TrailPhase
// @slot    in trail_gradient TrailGradient
// @slot    in trail_start_time TrailStartTime
// @slot    inout albedo AlbedoColor
// @slot    inout glossiness Glossiness
// @slot    inout specular_color SpecularColor
// @slot    inout emissive EmissiveColor
// @slot    inout ambient_occlusion Indirect.w
// @slot    inout subsurface SubsurfaceColor
// @param   to_channel int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient_Occlusion,Glossiness} Albedo "To Channel"
// @param   control_curve curve 0,0,smooth,smooth;1,1,smooth,smooth "Control Curve"
// @param   lifetime_data int{Trail_Phase,Trail_Gradient,Trail_Start_Time} Trail_Phase "Lifetime Data"
// @param   operation int{Add,Subtract,Multiply,Override,Max,Min} Override "Operation"
// @status  unverified
// Add is not clamped; Subtract is saturated. The mask is max(curve(time), 0) splat.
void poeg_custom_traillifetimedatatochannel(float trail_phase, float trail_gradient, float trail_start_time,
		inout vec4 albedo, inout float glossiness, inout vec3 specular_color, inout vec3 emissive,
		inout float ambient_occlusion, inout vec3 subsurface, int to_channel, sampler2D control_curve,
		int lifetime_data, int operation) {
	float time = poe_selectchannel(vec4(trail_phase, trail_gradient, trail_start_time, 0.0), uint(max(lifetime_data, 0)));
	vec3 m = vec3(max(poe_curvetex(control_curve, time), 0.0));
	vec3 cur = vec3(0.0);
	if (to_channel == 0) { cur = albedo.xyz; }
	else if (to_channel == 1) { cur = vec3(albedo.w); }
	else if (to_channel == 2) { cur = emissive; }
	else if (to_channel == 3) { cur = subsurface; }
	else if (to_channel == 4) { cur = specular_color; }
	else if (to_channel == 5) { cur = vec3(ambient_occlusion); }
	else { cur = vec3(glossiness); }
	vec3 r = cur;
	if (operation == 0) { r = cur + m; }
	else if (operation == 1) { r = clamp(cur - m, 0.0, 1.0); }
	else if (operation == 2) { r = cur * m; }
	else if (operation == 3) { r = m; }
	else if (operation == 4) { r = max(cur, m); }
	else if (operation == 5) { r = min(cur, m); }
	if (to_channel == 0) { albedo.xyz = r; }
	else if (to_channel == 1) { albedo.w = clamp(r.x, 0.0, 1.0); }
	else if (to_channel == 2) { emissive = r; }
	else if (to_channel == 3) { subsurface = r; }
	else if (to_channel == 4) { specular_color = r; }
	else if (to_channel == 5) { ambient_occlusion = r.x; }
	else { glossiness = r.x; }
	albedo.w = clamp(albedo.w, 0.0, 1.0);
}

// @graph   spells/spell_surges/graphs/surge_texture.fxgraph
// @stage   VertexInit Texturing_Init
// @slot    in vertex_position VertexPosition
// @slot    inout albedo AlbedoColor
// @engine  synced_random_seed SyncedRandomSeed
// @engine  node_id_hash_0 NodeIDHash
// @engine  node_id_hash_1 NodeIDHash
// @engine  time Time
// @engine  start_time StartTime
// @engine  surge_time_l SurgeTimeL
// @engine  surge_time_r SurgeTimeR
// @engine  release_time_r ReleaseTimeR
// @engine  release_time_l ReleaseTimeL
// @engine  animation_percent AnimationPercent
// @param   alpha_layer_smoothstep vec2 0.0,0.0 "Alpha Layer Smoothstep"
// @texture texture_grayscale filter_linear_mipmap,repeat_enable "noise_caustic_05_Uncompressed.dds"
// @param   texture_rotate vec2 0.0,0.0 "Texture Rotate"
// @param   arm_choice int{Left,Right} Left "Arm Choice"
// @param   texture_tile vec2 2.0,2.0 "Texture Tile"
// @param   texture_scrolling vec2 0.0,0.0 "Texture Scrolling"
// @param   animation_time_curve curve 0,0,smooth,smooth;1,0,smooth,smooth "Animation Time Curve"
// @param   time_speed float 1.0 "Time Speed"
// @param   time_function int{Time,Time_Looping,Surge_Time_Right,Surge_Time_Left,Release_Time_Right,Release_Time_Left,Parent_Animation_Time} Time "Time Function"
// @param   layer_choice int{Color_Layer,Alpha_Layer,Color_And_Alpha_Layer} Color_Layer "Layer Choice"
// @param   color_layer_smoothstep vec2 0.0,0.0 "Color Layer Smoothstep"
// @status  unverified
// The VertexPosition root is a passthrough. Time Function indexes SelectChannel inputs per the option order
// (group = value / 4, index = value % 4); the link dump listed the surge timelines out of option order, the option
// labels were followed. Index 3 of the release group is clamped to Parent Animation Time.
void poeg_surge_texture(vec4 vertex_position, inout vec4 albedo, float synced_random_seed, float node_id_hash_0,
		float node_id_hash_1, float time, float start_time, float surge_time_l, float surge_time_r,
		float release_time_r, float release_time_l, float animation_percent, vec2 alpha_layer_smoothstep,
		sampler2D texture_grayscale, vec2 texture_rotate, int arm_choice, vec2 texture_tile, vec2 texture_scrolling,
		sampler2D animation_time_curve, float time_speed, int time_function, int layer_choice,
		vec2 color_layer_smoothstep) {
	vec4 d4 = vertex_position - vec4(0.0, 10.38, -165.57, 0.0);
	vec3 ang = vec3(0.0, 0.22, 0.03) * 3.14159265359; // PoE: pi
	vec3 r0 = poe_rot3(ang, d4.xyz) + vec3(0.0, 0.0, -8.08);
	vec3 r1 = vec3(0.0, 0.0, -8.08) + poe_rot3(-ang, d4.xyz);
	bool not_left = !(arm_choice == 0);
	vec3 sf3 = not_left ? r1 : r0;
	vec2 n2 = normalize(sf3.yz);
	float angle = atan(n2.y, n2.x) / 6.28318530718 + 0.5;
	float sf10 = not_left ? -sf3.x : sf3.x;
	float div1 = (sf10 - 26.85) / (94.0 - 26.85); // PoE: 26.85, 94
	float sat0 = poe_sat(div1 - sf3.z);
	float sat1 = poe_sat(div1 * sat0);
	vec2 grad_uv = vec2(angle, sat1);
	vec3 h = poe_hash33stable(vec3(node_id_hash_0, node_id_hash_1, synced_random_seed));
	float rot = mix(texture_rotate.x, texture_rotate.y, h.y);
	vec2 uvg = fract(poe_rot2(rot, grad_uv) * texture_tile + poe_rot2(rot, texture_scrolling * time));
	float samp;
#ifndef POE_PARTICLES
	samp = textureGrad(texture_grayscale, uvg, dFdx(grad_uv), dFdy(grad_uv)).x;
#else
	samp = textureLod(texture_grayscale, uvg, 0.0).x;
#endif
	int grp = time_function / 4;
	int idx = time_function - grp * 4;
	float anim_t;
	if (grp == 0) {
		anim_t = idx == 0 ? poe_sat((time - start_time) * time_speed)
				: (idx == 1 ? poe_sat(fract(time * time_speed)) : (idx == 2 ? surge_time_r : surge_time_l));
	} else {
		anim_t = idx == 0 ? release_time_r : (idx == 1 ? release_time_l : animation_percent);
	}
	float b = poe_curvetex(animation_time_curve, poe_sat(anim_t));
	float v = samp + b;
	float alpha_ss = poe_smoothstep(alpha_layer_smoothstep.x, alpha_layer_smoothstep.y, v);
	float color_ss = poe_smoothstep(color_layer_smoothstep.x, color_layer_smoothstep.y, v);
	float sf8 = arm_choice == 0 ? vertex_position.x * 1.0 : 0.0;
	float sf9 = arm_choice == 1 ? vertex_position.x * -1.0 : sf8;
	bool cond_bool = sf9 < 0.0;
	float aw = albedo.w;
	float aw_mod = (layer_choice == 1 || layer_choice == 2) ? aw * alpha_ss : aw;
	vec3 ax = albedo.xyz;
	vec3 ax_mod = (layer_choice == 0 || layer_choice == 2) ? ax * color_ss : ax;
	albedo = vec4(cond_bool ? ax : ax_mod, cond_bool ? aw : aw_mod);
}

// @graph   spells/spell_surges/graphs/surge_vibrance.fxgraph
// @stage   VertexInit Texturing_Final
// @slot    in vertex_position VertexPosition
// @slot    inout albedo AlbedoColor
// @param   range float 1.0 "Range"
// @param   vibrance_color vec3 3.0,0.8,0.4 "Vibrance Color"
// @param   intensity float 3.0 "Intensity"
// @param   arm_choice int{Both_Arms,Left_Arm,Right_Arm} Both_Arms "Arm Choice"
// @status  unverified
// Arm Choice selects {0 (unset MultiplyConst), x, -x} of vertex_position.x; Step(0, that) gates the effect.
void poeg_surge_vibrance(vec4 vertex_position, inout vec4 albedo, float range, vec3 vibrance_color, float intensity,
		int arm_choice) {
	float x = vertex_position.x;
	float thr = poe_selectchannel(vec4(0.0, x * 1.0, x * -1.0, 0.0), uint(max(arm_choice, 0)));
	float cond = step(0.0, thr);
	vec3 vib = intensity * poe_vibrance(poe_sat(poe_luma(albedo.xyz) * range), vibrance_color);
	albedo = vec4(cond > 0.5 ? vib : albedo.xyz, albedo.w);
}

// @graph   legacy/graphs/01.01.2024/mask_static.fxgraph
// @stage   VertexInit UVSetup VertexOutput Texturing
// @slot    in vertex_uv VertexUV
// @slot    in world_pos WorldPos
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @slot    in tbn_normal TbnNormal
// @engine  random_seed RandomSeed
// @engine  synced_random_seed SyncedRandomSeed
// @engine  node_id_hash_0 NodeIDHash
// @engine  node_id_hash_1 NodeIDHash
// @engine  tile_ground_tiling TileGroundTiling
// @engine  ground_scalemove_uv GroundScaleMoveUV
// @engine  tile_ground_normal_swizzle TileGroundNormalSwizzle
// @engine  ground_tile_normal_texture GroundTileNormalTexture
// @param   channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param   mask_shape curve 0,1,smooth,smooth;1,0,smooth,smooth "Mask Shape"
// @param   ground_normals_influence vec2 0.0,0.0 "Ground Normals Influence"
// @param   randomness_type bool false "Randomness Type"
// @param   material_normals_influence vec2 0.0,0.0 "Material Normals Influence"
// @param   mask_type int{U_Coordinate,V_Coordinate,Radial} U_Coordinate "Mask Type"
// @param   offset_adjustment vec2 0.0,0.0 "Offset Adjustment"
// @param   scale_adjustment vec2 1.0,1.0 "Scale Adjustment"
// @param   mask_ramp float 1.0 "Mask Ramp"
// @param   normals_erosion vec2 0.0,0.0 "Normals Erosion"
// @param   mask_values bool false "Mask Values"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color_Saturation,Color_Hue} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @status  unverified
// Same as mask_animated_tlp without the animation curve; hashes: ground = h.x, erosion = h.y, material = h.z.
void poeg_mask_static(vec2 vertex_uv, vec3 world_pos, inout vec4 albedo, inout vec3 emissive,
		inout vec3 subsurface, inout vec3 specular_color, vec3 tbn_normal, float random_seed, float synced_random_seed,
		float node_id_hash_0, float node_id_hash_1, vec2 tile_ground_tiling, vec4 ground_scalemove_uv,
		int tile_ground_normal_swizzle, sampler2D ground_tile_normal_texture, int channel_to_affect,
		sampler2D mask_shape, vec2 ground_normals_influence, bool randomness_type, vec2 material_normals_influence,
		int mask_type, vec2 offset_adjustment, vec2 scale_adjustment, float mask_ramp, vec2 normals_erosion,
		bool mask_values, int operation_on_channel, float operations_scalar) {
	float seed = randomness_type ? synced_random_seed : random_seed;
	vec3 h = poe_hash33stable(vec3(seed, node_id_hash_1, node_id_hash_0));
	vec2 guv = poe_tilegrounduvs(world_pos, false, tile_ground_tiling, ground_scalemove_uv);
	vec2 g = poe_materialoverridenormal(ground_tile_normal_texture, guv, tile_ground_normal_swizzle).xy;
	vec2 ground = (g - 0.5) * 2.0 * mix(ground_normals_influence.x, ground_normals_influence.y, h.x);
	vec2 mat = tbn_normal.xy * mix(material_normals_influence.x, material_normals_influence.y, h.z);
	vec2 p = vertex_uv + ground + mat;
	float coord = mask_type == 1 ? p.y : p.x;
	if (mask_type == 2) {
		coord = length((2.0 * (vertex_uv - 0.5) + ground + mat + offset_adjustment) * scale_adjustment);
	}
	float time = poe_power(coord, mask_ramp);
	float t = poe_curvetex(mask_shape, poe_sat(time));
	float er = poe_maskerosion(tbn_normal, normals_erosion, h.y);
	float m = mask_values ? max(t - er, 0.0) : poe_sat(t - er);
	poe_maskchanneloperation(channel_to_affect, operation_on_channel, operations_scalar, vec3(m), false, albedo,
			emissive, subsurface, specular_color);
}

// @graph   legacy/graphs/13_08_2024/alpha_fadebyscenecolliders.fxgraph
// @stage   Texturing
// @slot    in world_pos WorldPos
// @slot    inout albedo AlbedoColor
// @engine  scene_colliders SceneColliders
// @param   fade_curve curve 0,0,smooth,smooth;1,1,smooth,smooth "Fade Curve"
// @param   min_max_walkability vec2 0.0,1.0 "Min Max Walkability"
// @param   min_max_projectile_collision vec2 0.0,1.0 "Min Max Projectile Collision"
// @status  unverified-partial
// TODO(port): GetStaticCollidersSample is engine data. Stand-in scene_colliders = (walkability, projectile) distances
// (PoE: clamp(sample, 0, STATIC_COLLIDERS_MAX_DIST)). Each is divided by 10.87 (PoE) and fitted without clamping
// (FitRangeFromInput) to 0..1. WorldPos root is a passthrough.
void poeg_alpha_fadebyscenecolliders_legacy_13_08_2024(vec3 world_pos, inout vec4 albedo, vec2 scene_colliders,
		sampler2D fade_curve, vec2 min_max_walkability, vec2 min_max_projectile_collision) {
	float dw = min_max_walkability.y - min_max_walkability.x;
	float dp = min_max_projectile_collision.y - min_max_projectile_collision.x;
	float fw = (scene_colliders.x / 10.87 - min_max_walkability.x) / (abs(dw) > 0.0 ? dw : 1.0);
	float fp = (scene_colliders.y / 10.87 - min_max_projectile_collision.x) / (abs(dp) > 0.0 ? dp : 1.0);
	float time = min(fw, fp);
	albedo.w = albedo.w * poe_curvetex(fade_curve, time);
}

#endif // POEG_TEXTURING_07_INC
