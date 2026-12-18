// PoE particle graph port, batch particles_02 (GPU particle draw graphs: lifetime colour, channel
// operations, ground texture, render pass duration, scale to ground, LOS fade, vertex displacement).
// One function per .fxgraph. PoE space (cm, Z up), no conversion inside. See tools/poe_lib/REGISTRY.md.
// Requires poe_nodes.gdshaderinc, poe_nodes_shared.gdshaderinc AND graphs/particles_01.gdshaderinc
// to be included first: this batch calls particles_01's nodes (poe_divide3, poe_normalize3,
// poe_hashuint11, poe_inversequat, poe_rotatevecbyquat, poe_transformfromdecomposed,
// poe_samplespline5) and its Lifetime helpers (poep01_lifetime, poep01_lt) without redefining them.
// Draw graphs with vertex and pixel stages are split into _vs / _ps.
#ifndef POEG_PARTICLES_02_INC
#define POEG_PARTICLES_02_INC

#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ================================================================ new nodes (shared, guarded)

#ifndef POE_NODE_SELECTCHANNEL3
#define POE_NODE_SELECTCHANNEL3
// PoE SelectChannel3(a, b, c, d, index): 0 -> a, 1 -> b, 2 -> c, 3 -> d, anything else -> 0.
vec3 poe_selectchannel3(vec3 a, vec3 b, vec3 c, vec3 d, uint index) {
	return index == 0u ? a : (index == 1u ? b : (index == 2u ? c : (index == 3u ? d : vec3(0.0))));
}
#endif

#ifndef POE_NODE_NORMALIZE4
#define POE_NODE_NORMALIZE4
// PoE Normalize4: v / (length(v) + 1e-7).
vec4 poe_normalize4(vec4 v) { return v / (length(v) + 1e-7); }
#endif

#ifndef POE_NODE_COMPOSE3X3
#define POE_NODE_COMPOSE3X3
// PoE Compose3x3(rotation_quat; scale) = mul(diag(scale), R) with R the row-vector rotation matrix.
// Stored so that G[i] = HLSL row i, which makes G[i][j] == HLSL m[i][j] and HLSL mul(v, M) == G * v.
mat3 poe_compose3x3(vec4 r, vec3 s) {
	float xx = r.x * r.x;
	float yy = r.y * r.y;
	float zz = r.z * r.z;
	float xy = r.x * r.y;
	float xz = r.x * r.z;
	float xw = r.x * r.w;
	float yz = r.y * r.z;
	float yw = r.y * r.w;
	float zw = r.z * r.w;
	vec3 r0 = vec3(1.0 - 2.0 * (yy + zz), 2.0 * (xy + zw), 2.0 * (xz - yw));
	vec3 r1 = vec3(2.0 * (xy - zw), 1.0 - 2.0 * (xx + zz), 2.0 * (yz + xw));
	vec3 r2 = vec3(2.0 * (xz + yw), 2.0 * (yz - xw), 1.0 - 2.0 * (xx + yy));
	return mat3(r0 * s.x, r1 * s.y, r2 * s.z);
}
#endif

// ================================================================ batch-local helpers

// The PoE "Lifetime" group, 6-option Lifetime Type (see poep01_lifetime / poep01_lt). CustomData is
// divided by max(CustomData Multiplier, Epsilon); emitter time / duration is saturated.
float poep02_life(int lifetime_type, float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float customdata_multiplier) {
	return poep01_lifetime(poep01_lt(lifetime_type),
		vec4(particle_phase, em_phase, render_emitter_phase, poe_divide(particle_phase * particle_duration, emitter_particle_duration)),
		vec4(poe_divide(particle_custom, max(customdata_multiplier, 1e-4)), clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0),
		vec4(0.0));
}

// Same group with the 12-option Lifetime Type (Timeline Float 01..06 = PoE values 6..11).
float poep02_life12(int lifetime_type, float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float customdata_multiplier, float timeline_01, float timeline_02, float timeline_03, float timeline_04, float timeline_05, float timeline_06) {
	return poep01_lifetime(poep01_lt(lifetime_type),
		vec4(particle_phase, em_phase, render_emitter_phase, poe_divide(particle_phase * particle_duration, emitter_particle_duration)),
		vec4(poe_divide(particle_custom, max(customdata_multiplier, 1e-4)), clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), timeline_01, timeline_02),
		vec4(timeline_03, timeline_04, timeline_05, timeline_06));
}

// Channel source select (the SelectFloat3 chain of the channel graphs), 7-option index:
// Albedo 0, Alpha 1, Emissive 2, Subsurface 3, Specular 4, Glossiness 5, Ambient Occlusion 6,
// anything else -> 0. Scalars are broadcast to vec3 as PoE does.
vec3 poep02_channel_get(uint sel, vec4 albedo, vec3 emissive, vec3 subsurface, vec3 specular_color, float glossiness, float ambient_occlusion) {
	vec3 s = vec3(0.0);
	s = sel == 0u ? albedo.xyz : s;
	s = sel == 1u ? vec3(albedo.w) : s;
	s = sel == 2u ? emissive : s;
	s = sel == 3u ? subsurface : s;
	s = sel == 4u ? specular_color : s;
	s = sel == 5u ? vec3(glossiness) : s;
	s = sel == 6u ? vec3(ambient_occlusion) : s;
	return s;
}

// Channel write-back, 7-option index as above. Alpha is always saturated (PoE wraps the AlbedoColor.w
// output in Saturate whatever the selection).
void poep02_channel_set(uint sel, vec3 r, inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color, inout float glossiness, inout float ambient_occlusion) {
	albedo.w = clamp(sel == 1u ? r.x : albedo.w, 0.0, 1.0);
	albedo.xyz = sel == 0u ? r : albedo.xyz;
	emissive = sel == 2u ? r : emissive;
	subsurface = sel == 3u ? r : subsurface;
	specular_color = sel == 4u ? r : specular_color;
	glossiness = sel == 5u ? r.x : glossiness;
	ambient_occlusion = sel == 6u ? r.x : ambient_occlusion;
}

// 6-option "Channel Selection" (no Glossiness) -> 7-option index above.
uint poep02_sel6(int i) { return i == 5 ? 6u : uint(max(i, 0)); }

// "Operation on Channel" chain: Add 0, Subtract 1, Multiply 2, Override 3, Max 4, Min 5, Erosion 6,
// Threshold 7, Color Saturation 8, Color Hue 9, anything else -> 0.
vec3 poep02_channel_op(uint op, vec3 s, float v, float scalar) {
	vec3 vv = vec3(v);
	vec3 r = vec3(0.0);
	r = op == 0u ? s + vv : r;
	r = op == 1u ? poe_sat3(s - vv) : r;
	r = op == 2u ? s * vv : r;
	r = op == 3u ? vv : r;
	r = op == 4u ? max(s, vv) : r;
	r = op == 5u ? min(s, vv) : r;
	r = op == 6u ? mix(s * vv, poe_sat3(s - (1.0 - vv)), poe_sat(scalar)) : r;
	r = op == 7u ? vec3(poe_ss(v, poe_sat(scalar), s.x), poe_ss(v, poe_sat(scalar), s.y), poe_ss(v, poe_sat(scalar), s.z)) : r;
	r = op == 8u ? mix(s, poe_remap_hue(s, 0.0, scalar, 0.5), vv) : r;
	r = op == 9u ? mix(s, poe_remap_hue(s, clamp(scalar, -1.0, 1.0) * 360.0, 0.5, 0.5), vv) : r;
	return r;
}

// "Noise Offset Method" dropdown index -> PoE value (No Offset = 100).
uint poep02_noiseoffset(int i) { return i == 5 ? 100u : uint(max(i, 0)); }

// Per-randomness-type hash position (SelectChannel3 + SelectFloat3 "per Particle" override) shared by
// the vtx displacement and renderpassduration graphs: a = Random, b = per Emitter, c = per Object,
// d = per Group, index 4 (per Particle) = (k, RandomSeed, emitter seed). k is the graph's constant.
vec3 poep02_hashpos(uint index, float k, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index) {
	vec3 a = vec3(graph_id_hash + synced_rand, random_seed, poe_hashuint11(pass_id));
	vec3 b = vec3(em_seed, graph_id_hash, k);
	vec3 c = vec3(synced_rand, graph_id_hash, 0.5);
	vec3 d = vec3(graph_id_hash + synced_rand, 2.0, float(group_index));
	return index == 4u ? vec3(k, random_seed, em_seed) : poe_selectchannel3(a, b, c, d, index);
}

// Body of the VertexDeform loop for the displacement graphs: deforms one position.
// lock_space / model only in displacement_world (local passes false / identity).
vec3 poep02_displace_body(vec3 p, vec3 hash01, vec3 hash02, float uv_mask, float scroll_time, float object_scale, vec2 amp, vec2 freq, vec3 scrolling, vec3 amp_xyz, vec3 freq_xyz, bool lock, bool lock_space, mat4 model) {
	vec3 np = p * 0.01 * mix(freq.x, freq.y, hash01.y) * freq_xyz + scrolling * scroll_time + (hash02 - 0.5) * 2.0 * 100.0;
	vec3 n = vec3(poe_perlinnoise31(np + vec3(3.215, -7.91, 4.36)), poe_perlinnoise31(np + vec3(-1.2, 10.0, 7.0)), poe_perlinnoise31(np + vec3(-5.2, 3.0, 1.0)));
	vec3 d = (n - 0.5) * 2.0 * (mix(amp.x, amp.y, hash01.x) * amp_xyz) * uv_mask;
	d = lock ? object_scale * d : d;
	// TODO(port): ObjectTransform is not in the .ffx node files; taken as the object's world matrix.
	d = lock_space ? (model * vec4(d, 0.0)).xyz : d;
	return p + d;
}

// PoE VertexDeform group: deforms the position and its three offsets (in_eps unlinked, group default
// 0.1), builds the deformation gradient GD (rows = finite differences along x, y, z) and transforms
// the model TBN basis rows (tangent, cross(normal, tangent) * w, normal): tangent and binormal by GD,
// normal by transpose(inverse(GD)), each normalised.
void poep02_vertexdeform(vec3 pos, vec3 nrm, vec4 tan, vec3 hash01, vec3 hash02, float uv_mask, float scroll_time, float object_scale, vec2 amp, vec2 freq, vec3 scrolling, vec3 amp_xyz, vec3 freq_xyz, bool lock, bool lock_space, mat4 model, out vec3 deformed, out vec3 n_out, out vec3 t_out, out vec3 b_out) {
	float eps = 0.1; // PoE: VertexDeform in_eps default 0.1
	vec3 r0 = poep02_displace_body(pos, hash01, hash02, uv_mask, scroll_time, object_scale, amp, freq, scrolling, amp_xyz, freq_xyz, lock, lock_space, model);
	vec3 r1 = poep02_displace_body(pos + vec3(eps, 0.0, 0.0), hash01, hash02, uv_mask, scroll_time, object_scale, amp, freq, scrolling, amp_xyz, freq_xyz, lock, lock_space, model);
	vec3 r2 = poep02_displace_body(pos + vec3(0.0, eps, 0.0), hash01, hash02, uv_mask, scroll_time, object_scale, amp, freq, scrolling, amp_xyz, freq_xyz, lock, lock_space, model);
	vec3 r3 = poep02_displace_body(pos + vec3(0.0, 0.0, eps), hash01, hash02, uv_mask, scroll_time, object_scale, amp, freq, scrolling, amp_xyz, freq_xyz, lock, lock_space, model);
	mat3 gd = mat3((r1 - r0) / eps, (r2 - r0) / eps, (r3 - r0) / eps);
	vec3 t = tan.xyz;
	vec3 b = cross(nrm, t) * tan.w;
	deformed = r0;
	t_out = normalize(gd * t);
	b_out = normalize(gd * b);
	n_out = normalize(transpose(inverse(gd)) * nrm);
}

// ================================================================ graphs

// ---------------------------------------------------------------- color_lifetime_albedomulti_texturing
// @graph gpuparticles/render/lifetime/color_lifetime_albedomulti_texturing.fxgraph
// @stage PixelInit Texturing
// @slot in particle_phase ParticlePhase
// @slot in particle_custom CustomData
// @slot in render_emitter_phase EmitterPhase
// @slot in particle_duration ParticleDuration
// @slot inout albedo AlbedoColor
// @engine random_seed RandomSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param albedo_multiplier_curve curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Albedo Multiplier Curve"
// @param albedo_multiplier_curve_variance float 0.0 "Albedo Multiplier Curve (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param erosion_intensity float 0.0 "Erosion Intensity"
// Second "Lifetime Type" constant in the .fxgraph, connected to nothing:
// @param lifetime_type_2 int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified
void poeg_color_lifetime_albedomulti_texturing(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec4 albedo, float random_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D albedo_multiplier_curve, float albedo_multiplier_curve_variance, int lifetime_type, float erosion_intensity, int lifetime_type_2, float customdata_multiplier) {
	float life = poep02_life(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier);
	float m = max(poe_samplespline5(albedo_multiplier_curve, albedo_multiplier_curve_variance, life, random_seed), 0.0);
	albedo.xyz = mix(albedo.xyz * m, clamp(albedo.xyz - vec3(1.0 - m), vec3(0.0), vec3(1.0)), erosion_intensity);
}

// ---------------------------------------------------------------- color_lifetime_emissivehue
// @graph gpuparticles/render/lifetime/color_lifetime_emissivehue.fxgraph
// @stage PixelInit Texturing_Init
// @slot in particle_phase ParticlePhase
// @slot in particle_custom CustomData
// @slot in render_emitter_phase EmitterPhase
// @slot in particle_duration ParticleDuration
// @slot inout emissive EmissiveColor
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param hue_curve curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Hue Curve"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// Second "Lifetime Type" constant in the .fxgraph, connected to nothing:
// @param lifetime_type_2 int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified
void poeg_color_lifetime_emissivehue(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec3 emissive, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D hue_curve, int lifetime_type, int lifetime_type_2, float customdata_multiplier) {
	float life = poep02_life(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier);
	// RemapHue: hue = curve * 360 degrees, saturation 0.5, brightness 0.5 (PoE constants).
	emissive = poe_remap_hue(emissive, poe_curvetex(hue_curve, life) * 360.0, 0.5, 0.5);
}

// ---------------------------------------------------------------- color_lifetime_emissivemulti
// @graph gpuparticles/render/lifetime/color_lifetime_emissivemulti.fxgraph
// @stage PixelInit Texturing_Init
// @slot in particle_phase ParticlePhase
// @slot in particle_custom CustomData
// @slot in render_emitter_phase EmitterPhase
// @slot in particle_duration ParticleDuration
// @slot inout emissive EmissiveColor
// @engine random_seed RandomSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param emissive_multiplier_curve curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Emissive Multiplier Curve"
// @param emissive_multiplier_curve_variance float 0.0 "Emissive Multiplier Curve (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param erosion_intensity float 0.0 "Erosion Intensity"
// Second "Lifetime Type" constant in the .fxgraph, connected to nothing:
// @param lifetime_type_2 int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified
void poeg_color_lifetime_emissivemulti(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec3 emissive, float random_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D emissive_multiplier_curve, float emissive_multiplier_curve_variance, int lifetime_type, float erosion_intensity, int lifetime_type_2, float customdata_multiplier) {
	float life = poep02_life(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier);
	float m = max(poe_samplespline5(emissive_multiplier_curve, emissive_multiplier_curve_variance, life, random_seed), 0.0);
	emissive = mix(emissive * m, poe_sat3(emissive - vec3(1.0 - m)), erosion_intensity);
}

// ---------------------------------------------------------------- color_lifetime_emissivemulti_prelighting
// @graph gpuparticles/render/lifetime/color_lifetime_emissivemulti_prelighting.fxgraph
// @stage PixelInit PreLighting
// @slot in particle_phase ParticlePhase
// @slot in particle_custom CustomData
// @slot in render_emitter_phase EmitterPhase
// @slot in particle_duration ParticleDuration
// @slot inout emissive EmissiveColor
// @engine random_seed RandomSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param emissive_multiplier_curve curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Emissive Multiplier Curve"
// @param emissive_multiplier_curve_variance float 0.0 "Emissive Multiplier Curve (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param erosion_intensity float 0.0 "Erosion Intensity"
// Second "Lifetime Type" constant in the .fxgraph, connected to nothing:
// @param lifetime_type_2 int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified
void poeg_color_lifetime_emissivemulti_prelighting(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec3 emissive, float random_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D emissive_multiplier_curve, float emissive_multiplier_curve_variance, int lifetime_type, float erosion_intensity, int lifetime_type_2, float customdata_multiplier) {
	float life = poep02_life(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier);
	float m = max(poe_samplespline5(emissive_multiplier_curve, emissive_multiplier_curve_variance, life, random_seed), 0.0);
	emissive = mix(emissive * m, poe_sat3(emissive - vec3(1.0 - m)), erosion_intensity);
}

// ---------------------------------------------------------------- color_lifetime_emissivemulti_texturing
// @graph gpuparticles/render/lifetime/color_lifetime_emissivemulti_texturing.fxgraph
// @stage PixelInit Texturing
// @slot in particle_phase ParticlePhase
// @slot in particle_custom CustomData
// @slot in render_emitter_phase EmitterPhase
// @slot in particle_duration ParticleDuration
// @slot inout emissive EmissiveColor
// @engine random_seed RandomSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param emissive_multiplier_curve curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Emissive Multiplier Curve"
// @param emissive_multiplier_curve_variance float 0.0 "Emissive Multiplier Curve (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param erosion_intensity float 0.0 "Erosion Intensity"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified
void poeg_color_lifetime_emissivemulti_texturing(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec3 emissive, float random_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D emissive_multiplier_curve, float emissive_multiplier_curve_variance, int lifetime_type, float erosion_intensity, float customdata_multiplier) {
	float life = poep02_life(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier);
	float m = max(poe_samplespline5(emissive_multiplier_curve, emissive_multiplier_curve_variance, life, random_seed), 0.0);
	emissive = mix(emissive * m, poe_sat3(emissive - vec3(1.0 - m)), erosion_intensity);
}

// ---------------------------------------------------------------- color_lifetime_emissivesaturation
// @graph gpuparticles/render/lifetime/color_lifetime_emissivesaturation.fxgraph
// @stage PixelInit Texturing_Init
// @slot in particle_phase ParticlePhase
// @slot in particle_custom CustomData
// @slot in render_emitter_phase EmitterPhase
// @slot in particle_duration ParticleDuration
// @slot inout emissive EmissiveColor
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param saturation_curve curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Saturation Curve"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// Second "Lifetime Type" constant in the .fxgraph, connected to nothing:
// @param lifetime_type_2 int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified
void poeg_color_lifetime_emissivesaturation(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec3 emissive, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D saturation_curve, int lifetime_type, int lifetime_type_2, float customdata_multiplier) {
	float life = poep02_life(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier);
	// RemapHue: hue 0, saturation = curve, brightness 0.5 (PoE constants).
	emissive = poe_remap_hue(emissive, 0.0, poe_curvetex(saturation_curve, life), 0.5);
}

// ---------------------------------------------------------------- color_lifetime_subsurfacemulti_texturing
// @graph gpuparticles/render/lifetime/color_lifetime_subsurfacemulti_texturing.fxgraph
// @stage PixelInit Texturing
// @slot in particle_phase ParticlePhase
// @slot in particle_custom CustomData
// @slot in render_emitter_phase EmitterPhase
// @slot in particle_duration ParticleDuration
// @slot inout subsurface SubsurfaceColor
// @engine random_seed RandomSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param subsurface_multiplier_curve curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Subsurface Multiplier Curve"
// @param subsurface_multiplier_curve_variance float 0.0 "Subsurface Multiplier Curve (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// Second "Lifetime Type" constant in the .fxgraph, connected to nothing:
// @param lifetime_type_2 int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified
void poeg_color_lifetime_subsurfacemulti_texturing(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec3 subsurface, float random_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D subsurface_multiplier_curve, float subsurface_multiplier_curve_variance, int lifetime_type, int lifetime_type_2, float customdata_multiplier) {
	float life = poep02_life(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier);
	subsurface *= max(poe_samplespline5(subsurface_multiplier_curve, subsurface_multiplier_curve_variance, life, random_seed), 0.0);
}

// ---------------------------------------------------------------- vtx_lifetime_cameradepthbias
// @graph gpuparticles/render/lifetime/vtx_lifetime_cameradepthbias.fxgraph
// @stage VertexInit WorldTransform_Final
// @slot in particle_phase VertexParticlePhase
// @slot in particle_custom VertexCustomData
// @slot in render_emitter_phase VertexEmitterPhase
// @slot in particle_duration VertexParticleDuration
// @slot inout vtx_pos VertexPosition
// @engine camera_pos CameraPosition
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param camera_distance_bias float 100.0 "Camera Distance Bias"
// @param lifetime_curve_ctrl curve 0.0,0.0,0.0,0.0;1.0,1.0,0.0,0.0 "Lifetime Curve CTRL"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @status unverified
void poeg_vtx_lifetime_cameradepthbias(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec3 vtx_pos, vec3 camera_pos, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float camera_distance_bias, sampler2D lifetime_curve_ctrl, int lifetime_type) {
	// The group's CustomData Multiplier is not exposed here. PoE: 1.0
	float life = poep02_life(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, 1.0);
	vec3 biased = vtx_pos + poe_normalize3(camera_pos - vtx_pos) * camera_distance_bias;
	vtx_pos = mix(vtx_pos, biased, poe_curvetex(lifetime_curve_ctrl, life));
}

// ---------------------------------------------------------------- channel_hueshift
// @graph gpuparticles/render/pxl/channel_hueshift.fxgraph
// @stage PixelInit Texturing
// @slot in particle_phase ParticlePhase
// @slot in particle_custom CustomData
// @slot in render_emitter_phase EmitterPhase
// @slot in particle_duration ParticleDuration
// @slot inout albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @slot inout subsurface SubsurfaceColor
// @slot inout specular_color SpecularColor
// @slot inout ambient_occlusion IndirectColor
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine node_id_hash NodeIDHash
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param channel_selection int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient_Occlusion} Albedo "Channel Selection"
// x/y = hue range (degrees), z/w = saturation range (halved before RemapHue):
// @param hue_saturation vec4 0.0,0.0,1.0,1.0 "Hue & Saturation"
// @param influence_overtime curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Influence Overtime"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified
void poeg_channel_hueshift(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color, inout float ambient_occlusion, float random_seed, float em_seed, float node_id_hash, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, int channel_selection, vec4 hue_saturation, sampler2D influence_overtime, int lifetime_type, float customdata_multiplier) {
	float life = poep02_life(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier);
	uint sel = poep02_sel6(channel_selection);
	float gloss = 0.0; // this graph has no Glossiness channel
	vec3 s = poep02_channel_get(sel, albedo, emissive, subsurface, specular_color, gloss, ambient_occlusion);
	vec3 h = poe_hs(vec3(node_id_hash, random_seed, em_seed));
	float hue = mix(hue_saturation.x, hue_saturation.y, h.z);
	float satv = mix(hue_saturation.z, hue_saturation.w, h.y) * 0.5;
	vec3 r = mix(s, poe_remap_hue(s, hue, satv, 0.5), poe_curvetex(influence_overtime, life));
	poep02_channel_set(sel, r, albedo, emissive, subsurface, specular_color, gloss, ambient_occlusion);
}

// ---------------------------------------------------------------- channel_lookupcolor (pxl)
// @graph gpuparticles/render/pxl/channel_lookupcolor.fxgraph
// @stage PixelInit Texturing
// @slot in particle_phase ParticlePhase
// @slot in particle_custom CustomData
// @slot in render_emitter_phase EmitterPhase
// @slot in particle_duration ParticleDuration
// @slot inout albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @slot inout subsurface SubsurfaceColor
// @slot inout specular_color SpecularColor
// @slot inout ambient_occlusion IndirectColor
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param channel_selection int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient_Occlusion} Albedo "Channel Selection"
// "Color Look Up RGB" (one SplineColour, four curves R, G, B, A), read at the channel's x:
// @param color_look_up_rgb_r curve 0.0,0.0,0.0,0.0;1.0,1.0,0.0,0.0 "Color Look Up RGB"
// @param color_look_up_rgb_g curve 0.0,0.0,0.0,0.0;1.0,1.0,0.0,0.0 "Color Look Up RGB (G)"
// @param color_look_up_rgb_b curve 0.0,0.0,0.0,0.0;1.0,1.0,0.0,0.0 "Color Look Up RGB (B)"
// @param color_look_up_rgb_a curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Color Look Up RGB (A)"
// @param final_color_multiplier float 1.0 "Final Color Multiplier"
// @param hdr_limiter float 10.0 "HDR Limiter"
// @param influence_overtime curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Influence Overtime"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified
void poeg_channel_lookupcolor_pxl(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color, inout float ambient_occlusion, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, int channel_selection, sampler2D color_look_up_rgb_r, sampler2D color_look_up_rgb_g, sampler2D color_look_up_rgb_b, sampler2D color_look_up_rgb_a, float final_color_multiplier, float hdr_limiter, sampler2D influence_overtime, int lifetime_type, float customdata_multiplier) {
	float life = poep02_life(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier);
	uint sel = poep02_sel6(channel_selection);
	float gloss = 0.0; // this graph has no Glossiness channel
	vec3 s = poep02_channel_get(sel, albedo, emissive, subsurface, specular_color, gloss, ambient_occlusion);
	vec3 lookup = PLOOKUP_T(color_look_up_rgb_r, color_look_up_rgb_g, color_look_up_rgb_b, color_look_up_rgb_a, s.x, final_color_multiplier, hdr_limiter);
	vec3 r = mix(s, lookup, poe_sat(poe_curvetex(influence_overtime, life)));
	poep02_channel_set(sel, r, albedo, emissive, subsurface, specular_color, gloss, ambient_occlusion);
}

// ---------------------------------------------------------------- channel_randomness
// @graph gpuparticles/render/pxl/channel_randomness.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @slot inout subsurface SubsurfaceColor
// @slot inout specular_color SpecularColor
// @slot inout glossiness Glossiness
// @slot inout ambient_occlusion IndirectColor
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// Seed of the group's first particle (ReadParticleGroupAtIndex(0).seed):
// @engine group_leader_seed ParticleGroupLeaderSeed
// @engine group_index GroupIndex
// @param channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular,Glossiness,Ambient_Occlusion} Albedo "Channel to Affect"
// @param randomness_value vec2 0.0,1.0 "Randomness Value"
// x = SmoothStep center, y = steepness:
// @param randomness_balance vec2 0.0,0.0 "Randomness Balance"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color_Saturation,Color_Hue} Override "Operation on Channel"
// @param operations_scalar float 0.0 "Operations Scalar"
// @status unverified-partial
void poeg_channel_randomness(inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color, inout float glossiness, inout float ambient_occlusion, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, float group_leader_seed, uint group_index, int channel_to_affect, vec2 randomness_value, vec2 randomness_balance, int randomness_type, int operation_on_channel, float operations_scalar) {
	// TODO(port): reading the group leader particle has no Godot source; its seed arrives as a param.
	uint sel = uint(max(channel_to_affect, 0));
	vec3 s = poep02_channel_get(sel, albedo, emissive, subsurface, specular_color, glossiness, ambient_occlusion);
	uint rt = uint(max(randomness_type, 0));
	vec3 a = vec3(random_seed, graph_id_hash + synced_rand, uintBitsToFloat(pass_id));
	vec3 b = vec3(em_seed, 1.067, graph_id_hash);
	vec3 c = vec3(synced_rand, graph_id_hash, 0.5);
	vec3 d = vec3(group_leader_seed, graph_id_hash + synced_rand, float(group_index));
	vec3 pos = rt == 4u ? vec3(1.067, random_seed, em_seed) : poe_selectchannel3(a, b, c, d, rt);
	float v = mix(randomness_value.x, randomness_value.y, poe_ss(randomness_balance.x, randomness_balance.y, poe_hs(pos).z));
	vec3 r = poep02_channel_op(uint(max(operation_on_channel, 0)), s, v, operations_scalar);
	poep02_channel_set(sel, r, albedo, emissive, subsurface, specular_color, glossiness, ambient_occlusion);
}

// ---------------------------------------------------------------- groundtexture_onmeshparticles
// @graph gpuparticles/render/pxl/groundtexture_onmeshparticles.fxgraph
// @stage VertexInit WorldTransform Animation
// Vertex stages only pass these through (VertexInit: VertexUV, VertexColor; Animation:
// VertexPosition, VertexParticleScale; WorldTransform: VertexParticleRotation); the pixel stages read
// the Animation-stage values through varyings.
// @slot inout vtx_uv VertexUV
// @slot inout vtx_color VertexColor
// @slot inout vtx_pos VertexPosition
// @slot inout particle_scale VertexParticleScale
// @slot inout particle_rot VertexParticleRotation
// @status unverified
void poeg_groundtexture_onmeshparticles_vs(inout vec2 vtx_uv, inout vec4 vtx_color, inout vec3 vtx_pos, inout vec3 particle_scale, inout vec4 particle_rot) {
	// Passthrough: no vertex-stage node changes a value.
}

// @graph gpuparticles/render/pxl/groundtexture_onmeshparticles.fxgraph
// @stage UVSetup Texturing_Init Texturing PreLighting
// Vertex values (interpolated): VertexUV, the Animation-stage VertexPosition (mesh space), VertexColor
// (holds the mesh's rotation quaternion), particle scale and rotation.
// @slot in uv UV
// @slot in emitter_uv EmitterUVs
// @slot in vtx_uv VertexUV
// @slot in vtx_pos VertexPosition
// @slot in vtx_color VertexColor
// @slot in particle_scale VertexParticleScale
// @slot in particle_rot VertexParticleRotation
// @slot inout albedo AlbedoColor
// @slot inout specular_color SpecularColor
// @slot inout glossiness Glossiness
// @slot inout ambient_occlusion IndirectColor
// @slot inout tbn_normal Normal
// @slot inout emissive EmissiveColor
// @slot inout world_normal WorldNormal
// @slot in tbn_basis TbnBasis
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine node_id_hash NodeIDHash
// Tile ground material (SampleTileGroundTexture / SampleTileGroundNormalTexture / TileGroundUVs):
// @engine tile_ground_texture TileGroundTexture
// @engine tile_ground_specular_tex TileGroundSpecularTexture
// @engine tile_ground_normal_texture TileGroundNormalTexture
// @engine tile_ground_albedo_opaque TileGroundAlbedoOpaqueMode
// @engine tile_ground_specular_metal TileGroundSpecularMetalMode
// @engine tile_ground_normal_swizzle TileGroundNormalSwizzleMode
// @engine tile_ground_tiling TileGroundTiling
// @engine ground_scalemove_uv GroundScaleMoveUV
// @engine dust_color DustColor
// @texture dirt_colour_tex source_color,filter_linear_mipmap,repeat_enable "BLF_DirtMuddySlope01_colour_BC1.dds"
// @param dust_color_influence float 1.0 "Dust Color Influence"
// @texture dirt_normal_tex filter_linear_mipmap,repeat_enable "BLF_DirtMuddySlope01_normal_BC7.dds"
// @texture cracks_normal_tex filter_linear_mipmap,repeat_enable "Dry_grdcrks_NormalSpec.dds"
// @param glow bool false "Glow"
// @status unverified
void poeg_groundtexture_onmeshparticles_ps(vec2 uv, vec2 emitter_uv, vec2 vtx_uv, vec3 vtx_pos, vec4 vtx_color, vec3 particle_scale, vec4 particle_rot, inout vec4 albedo, inout vec3 specular_color, inout float glossiness, inout float ambient_occlusion, inout vec3 tbn_normal, inout vec3 emissive, inout vec3 world_normal, mat3 tbn_basis, float random_seed, float em_seed, float node_id_hash, sampler2D tile_ground_texture, sampler2D tile_ground_specular_tex, sampler2D tile_ground_normal_texture, int tile_ground_albedo_opaque, int tile_ground_specular_metal, int tile_ground_normal_swizzle, vec2 tile_ground_tiling, vec4 ground_scalemove_uv, vec4 dust_color, sampler2D dirt_colour_tex, float dust_color_influence, sampler2D dirt_normal_tex, sampler2D cracks_normal_tex, bool glow) {
	// ---- UVSetup (UV and EmitterUVs pass through)
	// Ground UV of the mesh vertex: mesh position rotated by its normalised vertex-colour quaternion
	// and particle scale, relative to the tile-ground UV of the origin, offset by the emitter UVs.
	vec4 mesh_q = poe_normalize4(vtx_color);
	vec3 local = poe_transformfromdecomposed(vtx_pos, vec3(0.0), mesh_q, particle_scale);
	vec2 guv = poe_tilegrounduvs(local, false, tile_ground_tiling, ground_scalemove_uv) - poe_tilegrounduvs(vec3(0.0), false, tile_ground_tiling, ground_scalemove_uv) + emitter_uv;
	vec4 sa;
	vec4 ss;
	poe_sample_matoverride(tile_ground_texture, tile_ground_specular_tex, guv, tile_ground_albedo_opaque, sa, ss);
	vec4 rgba;
	vec3 spec;
	float metallic;
	poe_matoverride_albedospec(sa, ss, tile_ground_albedo_opaque, tile_ground_specular_metal, rgba, spec, metallic);
	vec4 gn = poe_materialoverridenormal(tile_ground_normal_texture, guv, tile_ground_normal_swizzle);
	// ---- Texturing_Init (the graph lerps the sampled albedo to 0 by metallic itself)
	albedo.xyz = mix(rgba.xyz, vec3(0.0), metallic);
	glossiness = gn.w;
	specular_color = mix(vec3(0.04), spec, metallic);
	ambient_occlusion = gn.z;
	// ---- Texturing: dirt where VertexUV.y <= 0, tile ground kept where VertexUV.y > 0.
	vec3 h = poe_hs(vec3(random_seed, em_seed, node_id_hash));
	vec2 tuv = uv * 0.75 + h.x;
	vec3 c1 = texture(dirt_colour_tex, tuv).xyz * 1.25;
	vec3 dirt = mix(poe_remap_hue(c1, 0.0, 0.8, 0.49), c1 * dust_color.xyz, dust_color_influence);
	bool cond = vtx_uv.y > 0.0;
	albedo.xyz = cond ? albedo.xyz : dirt;
	vec4 t0 = texture(dirt_normal_tex, tuv);
	glossiness = cond ? glossiness : t0.w * 0.75;
	ambient_occlusion = cond ? ambient_occlusion : t0.z;
	float edge = poe_ss(1.0, 0.5, length(vtx_uv - 0.5) * 2.0);
	vec4 t2 = texture(cracks_normal_tex, uv * mix(0.25, 0.75, h.z) + h.y);
	vec3 n1 = cond ? tbn_normal : poe_normaltextotbn(t0.x, t0.y, 4.0);
	tbn_normal = poe_combinetbnnormals(n1, poe_normaltextotbn(t2.x, t2.y, 1.25), 1.0, (cond ? 1.0 : 0.0) * mix(2.0, 4.0, h.x) * edge);
	emissive += glow ? vec3(clamp(vtx_pos.z / 58.0, 0.0, 1.0)) : vec3(0.0);
	// ---- PreLighting: blend toward the tile ground normal, rotated into the mesh's frame.
	vec4 q = poe_qmul(particle_rot, poe_inversequat(mesh_q));
	mat3 gb = poe_compose3x3(q, vec3(1.0)) * poe_getgroundtbn(); // mul(GetGroundTBN, Compose3x3)
	vec3 wn1 = cond ? gb * poe_normaltextotbn(gn.x, gn.y, 1.5) : world_normal;
	world_normal = poe_combineworldnormals(world_normal, wn1, 1.0 - edge, edge, tbn_basis);
}

// ---------------------------------------------------------------- lifetimedata_tochannel
// @graph gpuparticles/render/pxl/lifetime/lifetimedata_tochannel.fxgraph
// @stage PixelInit Texturing
// @slot in particle_phase ParticlePhase
// @slot in particle_custom CustomData
// @slot in render_emitter_phase EmitterPhase
// @slot in particle_duration ParticleDuration
// @slot inout albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @slot inout subsurface SubsurfaceColor
// @slot inout specular_color SpecularColor
// @slot inout glossiness Glossiness
// @slot inout ambient_occlusion IndirectColor
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular,Glossiness,Ambient_Occlusion} Albedo "Channel to Affect"
// @param lifetime_control_curve curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Lifetime Control Curve"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data,Timeline_Float_01,Timeline_Float_02,Timeline_Float_03,Timeline_Float_04,Timeline_Float_05,Timeline_Float_06} Particle_Duration "Lifetime Type"
// @param operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color_Saturation,Color_Hue} Override "Operation on Channel"
// @param operations_scalar float 0.0 "Operations Scalar"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// TimelineFloat nodes (set by the effect timeline):
// @param timeline_01 float 0.0 "Timeline Float 01"
// @param timeline_02 float 0.0 "Timeline Float 02"
// @param timeline_03 float 0.0 "Timeline Float 03"
// @param timeline_04 float 0.0 "Timeline Float 04"
// @param timeline_05 float 0.0 "Timeline Float 05"
// @param timeline_06 float 0.0 "Timeline Float 06"
// @status unverified
void poeg_lifetimedata_tochannel(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color, inout float glossiness, inout float ambient_occlusion, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, int channel_to_affect, sampler2D lifetime_control_curve, int lifetime_type, int operation_on_channel, float operations_scalar, float customdata_multiplier, float timeline_01, float timeline_02, float timeline_03, float timeline_04, float timeline_05, float timeline_06) {
	float life = poep02_life12(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier, timeline_01, timeline_02, timeline_03, timeline_04, timeline_05, timeline_06);
	uint sel = uint(max(channel_to_affect, 0));
	vec3 s = poep02_channel_get(sel, albedo, emissive, subsurface, specular_color, glossiness, ambient_occlusion);
	float v = max(poe_curvetex(lifetime_control_curve, life), 0.0);
	vec3 r = poep02_channel_op(uint(max(operation_on_channel, 0)), s, v, operations_scalar);
	poep02_channel_set(sel, r, albedo, emissive, subsurface, specular_color, glossiness, ambient_occlusion);
}

// ---------------------------------------------------------------- renderpassduration
// @graph gpuparticles/render/renderpassduration.fxgraph
// @stage VertexInit
// @slot inout particle_phase VertexParticlePhase
// @slot inout particle_duration VertexParticleDuration
// @slot inout particle_hidden VertexParticleHidden
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// @param render_pass_duration vec2 1.0,1.0 "Render Pass Duration"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @status unverified
void poeg_renderpassduration(inout float particle_phase, inout float particle_duration, inout bool particle_hidden, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, vec2 render_pass_duration, int randomness_type) {
	uint rt = uint(max(randomness_type, 0));
	// per Particle position here is (emitter seed, -1.104, RandomSeed), not the shared (k, seed, em) order.
	vec3 pos = rt == 4u ? vec3(em_seed, -1.104, random_seed) : poep02_hashpos(rt, -1.104, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index);
	float dur = clamp(mix(render_pass_duration.x, render_pass_duration.y, poe_hs(pos).y), 1e-4, particle_duration);
	float new_phase = poe_divide(particle_phase * particle_duration, dur);
	particle_hidden = particle_hidden || new_phase > 1.0;
	particle_phase = new_phase;
	particle_duration = dur;
}

// ---------------------------------------------------------------- scaletoground
// @graph gpuparticles/render/scaletoground.fxgraph
// @stage WorldTransform
// @slot in particle_phase VertexParticlePhase
// @slot in particle_custom VertexCustomData
// @slot in render_emitter_phase VertexEmitterPhase
// @slot in particle_duration VertexParticleDuration
// @slot in particle_pos VertexParticlePosition
// @slot inout vtx_pos VertexPosition
// @engine em_seed EmitterSeed
// @engine random_seed RandomSeed
// @engine node_id_hash NodeIDHash
// TerrainHeightMap(VertexParticlePosition, mip 0).projected_world_pos (particle projected to terrain):
// @engine terrain_pos TerrainPosition
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param scale curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Scale"
// @param scale_variance float 0.0 "Scale (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// Second "Lifetime Type" constant in the .fxgraph, connected to nothing:
// @param lifetime_type_2 int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified
void poeg_scaletoground(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, vec3 particle_pos, inout vec3 vtx_pos, float em_seed, float random_seed, float node_id_hash, vec3 terrain_pos, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D scale, float scale_variance, int lifetime_type, int lifetime_type_2, float customdata_multiplier) {
	// TODO(port): TerrainHeightMap has no Godot source here; the projected point of particle_pos
	// arrives as the terrain_pos engine input.
	float life = poep02_life(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier);
	float k = poe_samplespline5(scale, scale_variance, life, poe_hs(vec3(em_seed, random_seed, node_id_hash)).y);
	vtx_pos = (vtx_pos - terrain_pos) * k + terrain_pos;
}

// ---------------------------------------------------------------- scenecolliderslos_fade
// @graph gpuparticles/render/scenecolliderslos_fade.fxgraph
// @stage WorldTransform
// The WorldTransform stage only passes the world vertex position on to the pixel stage.
// @slot inout vtx_pos VertexPosition
// @status unverified
void poeg_scenecolliderslos_fade_vs(inout vec3 vtx_pos) {
	// Passthrough.
}

// @graph gpuparticles/render/scenecolliderslos_fade.fxgraph
// @stage PreLighting_Final
// @slot in vtx_pos VertexPosition
// @slot inout albedo AlbedoColor
// Emitter transform (ModelTransformDecompose of the GPU particle draw = emitter transform):
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// Result of PoE's scene-collider line-of-sight test from the eye point to vtx_pos (see TODO):
// @engine scene_los SceneCollidersLineOfSight
// @engine blend_premultiplied IsBlendModePremultipliedAlphaBlend
// @param eye_offset vec3 0.0,0.0,-150.0 "Eye Offset"
// false = Walkability, true = Projectile:
// @param test_type bool false "Test Type"
// @param max_distance float 0.0 "Max Distance"
// @status unverified-partial
void poeg_scenecolliderslos_fade_ps(vec3 vtx_pos, inout vec4 albedo, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, bool scene_los, bool blend_premultiplied, vec3 eye_offset, bool test_type, float max_distance) {
	vec3 eye = poe_transformfromdecomposed(eye_offset, emitter_pos, emitter_rot, emitter_scale);
	// TODO(port): PoE's scene-collider LOS (source = eye, target = vtx_pos, check walkability =
	// !test_type, check projectile = test_type, distance = max_distance) reads the game's collision
	// grid; no Godot source. The caller runs the test and passes the result as scene_los.
	float f = scene_los ? 1.0 : 0.0;
	albedo.w *= f;
	albedo.xyz = blend_premultiplied ? albedo.xyz * f : albedo.xyz;
}

// ---------------------------------------------------------------- displacement_local
// @graph gpuparticles/render/vtx/displacement_local.fxgraph
// @stage LocalTransform VertexOutput
// @slot in vtx_uv VertexUV
// @slot inout vtx_pos VertexPosition
// @slot inout vtx_normal VertexNormal
// @slot inout vtx_tangent VertexTangent
// @slot out vtx_binormal VertexBinormal
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// @engine time Time
// StartTime = max(tool time, emitter start time):
// @engine start_time StartTime
// ModelTransformDecompose scale of the GPU particle draw = emitter scale:
// @engine emitter_scale EmitterScale
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// Read at U, V, or Radial = length(uv - 0.5) * 2 (0..1.414; above 1 the curve holds its last key):
// @param displacement_over_uvs curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Displacement Over UVs"
// @param uv_coordinates int{U_Coordinate,V_Coordinate,Radial} U_Coordinate "UV Coordinates"
// @param noise_offset_method int{Random,per_Emitter,per_Object,per_Group,per_Particle,No_Offset} No_Offset "Noise Offset Method"
// @param scrolling_time int{Time} Time "Scrolling Time"
// @param displacement_amplitude vec2 45.0,45.0 "Displacement Amplitude"
// @param frequency vec2 1.0,1.0 "Frequency"
// @param scrolling vec3 0.0,0.0,0.0 "Scrolling"
// @param displacement_amplitude_xyz vec3 1.0,1.0,1.0 "DIsplacement Amplitude ( XYZ )"
// @param frequency_xyz vec3 1.0,1.0,1.0 "Frequency ( XYZ )"
// @param displacement_lock bool false "Displacement Lock"
// @status unverified
void poeg_displacement_local(vec2 vtx_uv, inout vec3 vtx_pos, inout vec3 vtx_normal, inout vec4 vtx_tangent, out vec3 vtx_binormal, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, float time, float start_time, vec3 emitter_scale, int randomness_type, sampler2D displacement_over_uvs, int uv_coordinates, int noise_offset_method, int scrolling_time, vec2 displacement_amplitude, vec2 frequency, vec3 scrolling, vec3 displacement_amplitude_xyz, vec3 frequency_xyz, bool displacement_lock) {
	vec3 hash01 = poe_hs(poep02_hashpos(uint(max(randomness_type, 0)), -0.577, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	// No Offset (100) selects vec3(0) from SelectChannel3, which is still hashed.
	vec3 hash02 = poe_hs(poep02_hashpos(poep02_noiseoffset(noise_offset_method), 0.883, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	float uv_sel = poe_selectchannel(vec4(vtx_uv.x, vtx_uv.y, length(vtx_uv - 0.5) * 2.0, 0.0), uint(max(uv_coordinates, 0)));
	float uv_mask = max(poe_curvetex(displacement_over_uvs, uv_sel), 0.0);
	float scroll_t = poe_selectchannel(vec4(time - start_time, 0.0, 0.0, 0.0), uint(max(scrolling_time, 0)));
	vec3 sa = abs(emitter_scale);
	float object_scale = poe_power(sa.x * sa.y * sa.z, 1.0 / 3.0);
	vec3 deformed;
	vec3 n_out;
	vec3 t_out;
	vec3 b_out;
	poep02_vertexdeform(vtx_pos, vtx_normal, vtx_tangent, hash01, hash02, uv_mask, scroll_t, object_scale, displacement_amplitude, frequency, scrolling, displacement_amplitude_xyz, frequency_xyz, displacement_lock, false, mat4(1.0), deformed, n_out, t_out, b_out);
	vtx_pos = deformed;
	vtx_normal = n_out;
	vtx_tangent = vec4(t_out, vtx_tangent.w);
	vtx_binormal = b_out;
	// ---- VertexOutput: FixZPrepassPrecision on the vertex connection (engine depth-prepass flag),
	// no Godot counterpart.
}

// ---------------------------------------------------------------- displacement_world
// @graph gpuparticles/render/vtx/displacement_world.fxgraph
// @stage WorldTransform VertexOutput
// @slot in vtx_uv VertexUV
// @slot inout vtx_pos VertexPosition
// @slot inout vtx_normal VertexNormal
// @slot inout vtx_tangent VertexTangent
// @slot out vtx_binormal VertexBinormal
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// @engine time Time
// StartTime = max(tool time, emitter start time):
// @engine start_time StartTime
// ModelTransformDecompose translation / scale of the GPU particle draw = emitter transform:
// @engine emitter_pos EmitterTranslation
// @engine emitter_scale EmitterScale
// ObjectTransform (not in the .ffx node files; taken as the object world matrix):
// @engine model Model
// @param lock_transform bool false "Lock Transform"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// Read at U, V, or Radial = length(uv - 0.5) * 2 (0..1.414; above 1 the curve holds its last key):
// @param displacement_over_uvs curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Displacement Over UVs"
// @param uv_coordinates int{U_Coordinate,V_Coordinate,Radial} U_Coordinate "UV Coordinates"
// @param noise_offset_method int{Random,per_Emitter,per_Object,per_Group,per_Particle,No_Offset} No_Offset "Noise Offset Method"
// @param scrolling_time int{Time} Time "Scrolling Time"
// @param displacement_amplitude vec2 45.0,45.0 "Displacement Amplitude"
// @param frequency vec2 1.0,1.0 "Frequency"
// @param scrolling vec3 0.0,0.0,0.0 "Scrolling"
// @param displacement_amplitude_xyz vec3 1.0,1.0,1.0 "DIsplacement Amplitude ( XYZ )"
// @param displacement_lock bool false "Displacement Lock"
// @param lock_displacement_space bool false "Lock Displacement Space"
// @status unverified
void poeg_displacement_world(vec2 vtx_uv, inout vec3 vtx_pos, inout vec3 vtx_normal, inout vec4 vtx_tangent, out vec3 vtx_binormal, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, float time, float start_time, vec3 emitter_pos, vec3 emitter_scale, mat4 model, bool lock_transform, int randomness_type, sampler2D displacement_over_uvs, int uv_coordinates, int noise_offset_method, int scrolling_time, vec2 displacement_amplitude, vec2 frequency, vec3 scrolling, vec3 displacement_amplitude_xyz, bool displacement_lock, bool lock_displacement_space) {
	// The per-Group hash01 position differs from the shared one: (GraphIDHash + synced, emitter seed, group index).
	uint rt = uint(max(randomness_type, 0));
	vec3 p01 = rt == 3u ? vec3(graph_id_hash + synced_rand, em_seed, float(group_index)) : poep02_hashpos(rt, -0.577, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index);
	vec3 hash01 = poe_hs(p01);
	// No Offset (100) selects vec3(0) from SelectChannel3, which is still hashed.
	vec3 hash02 = poe_hs(poep02_hashpos(poep02_noiseoffset(noise_offset_method), 0.883, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	float uv_sel = poe_selectchannel(vec4(vtx_uv.x, vtx_uv.y, length(vtx_uv - 0.5) * 2.0, 0.0), uint(max(uv_coordinates, 0)));
	float uv_mask = max(poe_curvetex(displacement_over_uvs, uv_sel), 0.0);
	float scroll_t = poe_selectchannel(vec4(time - start_time, 0.0, 0.0, 0.0), uint(max(scrolling_time, 0)));
	vec3 sa = abs(emitter_scale);
	float object_scale = poe_power(sa.x * sa.y * sa.z, 1.0 / 3.0);
	vec3 world_p = lock_transform ? vtx_pos - emitter_pos : vtx_pos;
	vec3 deformed;
	vec3 n_out;
	vec3 t_out;
	vec3 b_out;
	// This graph has no "Frequency ( XYZ )": PoE: vec3(1.0)
	poep02_vertexdeform(world_p, vtx_normal, vtx_tangent, hash01, hash02, uv_mask, scroll_t, object_scale, displacement_amplitude, frequency, scrolling, displacement_amplitude_xyz, vec3(1.0), displacement_lock, lock_displacement_space, model, deformed, n_out, t_out, b_out);
	vtx_pos = lock_transform ? deformed + emitter_pos : deformed;
	vtx_normal = n_out;
	vtx_tangent = vec4(t_out, vtx_tangent.w);
	vtx_binormal = b_out;
	// ---- VertexOutput: FixZPrepassPrecision on the vertex connection (engine depth-prepass flag),
	// no Godot counterpart.
}

#endif
