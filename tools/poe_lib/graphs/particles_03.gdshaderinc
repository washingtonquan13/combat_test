// PoE particle graph port, batch particles_03 (GPU particle draw graphs, vertex stages: per-particle
// translate / rotate / scale, their over-life variants, lifetime to vertex colour, vertex displacement
// over life, extra quads).
// One function per .fxgraph. PoE space (cm, Z up), no conversion inside. See tools/poe_lib/REGISTRY.md.
// Requires poe_nodes.gdshaderinc, poe_nodes_shared.gdshaderinc, graphs/particles_01.gdshaderinc AND
// graphs/particles_02.gdshaderinc to be included first: this batch calls particles_01's nodes
// (poe_makequat) and Lifetime helper (poep01_lifetime), and particles_02's nodes (poe_compose3x3) and
// helpers (poep02_life12, poep02_hashpos, poep02_noiseoffset, poep02_vertexdeform) without
// redefining them.
#ifndef POEG_PARTICLES_03_INC
#define POEG_PARTICLES_03_INC
#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ================================================================ new nodes (shared, guarded)

#ifndef POE_NODE_SETCHANNEL
#define POE_NODE_SETCHANNEL
// PoE SetChannel(input; value; uint index): input with component index (0..3) replaced; other index = input.
vec4 poe_setchannel(vec4 v, float value, uint i) {
	vec4 o = v;
	if (i == 0u) { o.x = value; }
	else if (i == 1u) { o.y = value; }
	else if (i == 2u) { o.z = value; }
	else if (i == 3u) { o.w = value; }
	return o;
}
#endif

#ifndef POE_NODE_GETPLANENORMAL
#define POE_NODE_GETPLANENORMAL
// PoE GetPlaneNormal(plane) = PlaneGetNormal: plane.xyz (plane = (n, -dot(p, n)), see poe_makeplane).
vec3 poe_getplanenormal(vec4 plane) {
	return plane.xyz;
}
#endif

#ifndef POE_NODE_CLOSESTPOINTONPLANE
#define POE_NODE_CLOSESTPOINTONPLANE
// PoE ClosestPointOnPlane(in_point; plane) = PlaneClosestPoint: p - (dot(p, n) + w) * n.
vec3 poe_closestpointonplane(vec3 p, vec4 plane) {
	return p - (dot(p, plane.xyz) + plane.w) * plane.xyz;
}
#endif

// ================================================================ batch-local helpers

// The shared hash position (poep02_hashpos) with the per-Particle row (index 4) replaced: most graphs
// of this batch order the per-Particle Dummy3 (RandomSeed, EmitterSeed, constant) differently.
vec3 poep03_hp(uint rt, vec3 per_particle, float k, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index) {
	return rt == 4u ? per_particle : poep02_hashpos(rt, k, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index);
}

// 11-option Lifetime Type (no Custom Data option): list index -> PoE value. Particle Duration 0,
// Emitter Duration 1, Emitter Duration (Once) 4, At Spawn Time 2, Particle Age 3, Timeline 01..06 5..10.
uint poep03_lt11(int i) {
	if (i == 2) { return 4u; }
	if (i == 3) { return 2u; }
	if (i == 4) { return 3u; }
	return uint(max(i, 0));
}

// ================================================================ graphs

// ---------------------------------------------------------------- translate_world
// @graph gpuparticles/render/vtx/translate_world.fxgraph
// @stage WorldTransform
// @slot inout vtx_pos VertexPosition
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// @param offset_x vec2 0.0,0.0 "Offset X"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param offset_y vec2 0.0,0.0 "Offset Y"
// @param offset_z vec2 0.0,0.0 "Offset Z"
// @status unverified
void poeg_translate_world(inout vec3 vtx_pos, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, vec2 offset_x, int randomness_type, vec2 offset_y, vec2 offset_z) {
	float k = -1.169; // PoE: -1.169
	vec3 h = poe_hs(poep03_hp(uint(max(randomness_type, 0)), vec3(em_seed, random_seed, k), k, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	vtx_pos += vec3(mix(offset_x.x, offset_x.y, h.z), mix(offset_y.x, offset_y.y, h.y), mix(offset_z.x, offset_z.y, h.x));
}

// ---------------------------------------------------------------- scale (poeg_scale_vtx)
// @graph gpuparticles/render/vtx/scale.fxgraph
// @stage VertexInit LocalTransform
// @slot inout particle_scale VertexParticleScale
// @slot inout vtx_pos VertexPosition
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// @param scale vec2 1.0,1.0 "Scale"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// false = VertexPosition ( Local ), true = ParticleScale ( Local ):
// @param what_to_scale bool true "What to Scale"
// @status unverified
void poeg_scale_vtx(inout vec3 particle_scale, inout vec3 vtx_pos, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, vec2 scale, int randomness_type, bool what_to_scale) {
	float k = 0.023; // PoE: 0.023
	vec3 h = poe_hs(poep03_hp(uint(max(randomness_type, 0)), vec3(random_seed, em_seed, k), k, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	float s = mix(scale.x, scale.y, h.z);
	particle_scale = what_to_scale ? particle_scale * s : particle_scale;
	vtx_pos = what_to_scale ? vtx_pos : vtx_pos * s;
}

// ---------------------------------------------------------------- translate_local
// @graph gpuparticles/render/vtx/translate_local.fxgraph
// @stage LocalTransform_Calc
// @slot inout vtx_pos VertexPosition
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// ModelTransformDecompose scale of the GPU particle draw = emitter scale:
// @engine emitter_scale EmitterScale
// @param offset_x vec2 0.0,0.0 "Offset X"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param offset_y vec2 0.0,0.0 "Offset Y"
// @param offset_z vec2 0.0,0.0 "Offset Z"
// @param lock_offset_to_object_scale bool false "Lock Offset to Object Scale"
// @status unverified
void poeg_translate_local(inout vec3 vtx_pos, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, vec3 emitter_scale, vec2 offset_x, int randomness_type, vec2 offset_y, vec2 offset_z, bool lock_offset_to_object_scale) {
	float k = 0.103; // PoE: 0.103
	vec3 h = poe_hs(poep03_hp(uint(max(randomness_type, 0)), vec3(random_seed, em_seed, k), k, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	vec3 off = vec3(mix(offset_x.x, offset_x.y, h.x), mix(offset_y.x, offset_y.y, h.y), mix(offset_z.x, offset_z.y, h.z));
	off = lock_offset_to_object_scale ? off * emitter_scale : off;
	vtx_pos += off;
}

// ---------------------------------------------------------------- rotate_local
// @graph gpuparticles/render/vtx/rotate_local.fxgraph
// @stage LocalTransform_Calc
// @slot inout vtx_pos VertexPosition
// @slot inout vtx_normal VertexNormal
// @slot inout vtx_tangent VertexTangent
// @slot inout vtx_binormal VertexBinormal
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// @param rotate_y vec2 0.0,0.0 "Rotate Y"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param rotate_x vec2 0.0,0.0 "Rotate X"
// @param rotate_z vec2 0.0,0.0 "Rotate Z"
// @status unverified
void poeg_rotate_local(inout vec3 vtx_pos, inout vec3 vtx_normal, inout vec4 vtx_tangent, inout vec3 vtx_binormal, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, vec2 rotate_y, int randomness_type, vec2 rotate_x, vec2 rotate_z) {
	float k = -0.364; // PoE: -0.364
	vec3 h = poe_hs(poep03_hp(uint(max(randomness_type, 0)), vec3(synced_rand, em_seed, random_seed), k, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	vec4 qy = poe_makequat(vec3(0.0, 1.0, 0.0), mix(rotate_y.x, rotate_y.y, h.y));
	vec4 qx = poe_makequat(vec3(1.0, 0.0, 0.0), mix(rotate_x.x, rotate_x.y, h.z));
	vec4 qz = poe_makequat(vec3(0.0, 0.0, -1.0), mix(rotate_z.x, rotate_z.y, h.x));
	mat3 g = poe_compose3x3(poe_qmul(poe_qmul(qy, qx), qz), vec3(1.0));
	vtx_pos = g * vtx_pos;
	vtx_normal = transpose(inverse(g)) * vtx_normal; // Transform(normal, TransposeMatrix(Inverse3x3(M)))
	vtx_tangent = vec4(g * vtx_tangent.xyz, vtx_tangent.w);
	vtx_binormal = g * vtx_binormal;
}

// ---------------------------------------------------------------- scale_xyz
// @graph gpuparticles/render/vtx/scale_xyz.fxgraph
// @stage VertexInit LocalTransform
// @slot inout particle_scale VertexParticleScale
// @slot inout vtx_pos VertexPosition
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// @param x_scale vec2 1.0,1.0 "X Scale"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param y_scale vec2 1.0,1.0 "Y Scale"
// @param z_scale vec2 1.0,1.0 "Z Scale"
// false = VertexPosition ( Local ), true = ParticleScale ( Local ):
// @param what_to_scale bool true "What to Scale"
// @status unverified
void poeg_scale_xyz(inout vec3 particle_scale, inout vec3 vtx_pos, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, vec2 x_scale, int randomness_type, vec2 y_scale, vec2 z_scale, bool what_to_scale) {
	float k = 0.641; // PoE: 0.641
	vec3 h = poe_hs(poep03_hp(uint(max(randomness_type, 0)), vec3(em_seed, k, random_seed), k, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	vec3 s = vec3(mix(x_scale.x, x_scale.y, h.z), mix(y_scale.x, y_scale.y, h.x), mix(z_scale.x, z_scale.y, h.y));
	particle_scale = what_to_scale ? particle_scale * s : particle_scale;
	vtx_pos = what_to_scale ? vtx_pos : vtx_pos * s;
}

// ---------------------------------------------------------------- scale_emitteruvs
// @graph gpuparticles/render/vtx/scale_emitteruvs.fxgraph
// @stage VertexInit LocalTransform
// @slot in emitter_uv VertexEmitterUVs
// @slot inout particle_scale VertexParticleScale
// @slot inout vtx_pos VertexPosition
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// @param scale vec2 1.0,1.0 "Scale"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param over_emitter_uvs_multiplier curve 0.0,0.0,0.0,0.0;0.5,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Over Emitter UVs Multiplier"
// false = Emitter U, true = Emitter V:
// @param uv_coordinates bool false "UV Coordinates"
// false = VertexPosition ( Local ), true = ParticleScale ( Local ):
// @param what_to_scale bool false "What to Scale"
// @status unverified
void poeg_scale_emitteruvs(vec2 emitter_uv, inout vec3 particle_scale, inout vec3 vtx_pos, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, vec2 scale, int randomness_type, sampler2D over_emitter_uvs_multiplier, bool uv_coordinates, bool what_to_scale) {
	float k = -0.045; // PoE: -0.045
	vec3 h = poe_hs(poep03_hp(uint(max(randomness_type, 0)), vec3(em_seed, k, random_seed), k, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	float s = mix(scale.x, scale.y, h.y) * poe_sat(poe_curvetex(over_emitter_uvs_multiplier, uv_coordinates ? emitter_uv.y : emitter_uv.x));
	particle_scale = what_to_scale ? particle_scale * s : particle_scale;
	vtx_pos = what_to_scale ? vtx_pos : vtx_pos * s;
}

// ---------------------------------------------------------------- lifetimedata_to_vertexcolor
// @graph gpuparticles/render/vtx/lifetime/lifetimedata_to_vertexcolor.fxgraph
// @stage VertexInit
// @slot in particle_phase VertexParticlePhase
// @slot in particle_custom VertexCustomData
// @slot in render_emitter_phase VertexEmitterPhase
// @slot in particle_duration VertexParticleDuration
// @slot inout vtx_color VertexColor
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param lifetime_control curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Lifetime Control"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data,Timeline_Float_01,Timeline_Float_02,Timeline_Float_03,Timeline_Float_04,Timeline_Float_05,Timeline_Float_06} Particle_Duration "Lifetime Type"
// @param channel int{VertexColor_-_X,VertexColor_-_Y,VertexColor_-_Z,VertexColor_-_W} VertexColor_-_X "Channel"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// TimelineFloat nodes (set by the effect timeline):
// @param timeline_01 float 0.0 "Timeline Float 01"
// @param timeline_02 float 0.0 "Timeline Float 02"
// @param timeline_03 float 0.0 "Timeline Float 03"
// @param timeline_04 float 0.0 "Timeline Float 04"
// @param timeline_05 float 0.0 "Timeline Float 05"
// @param timeline_06 float 0.0 "Timeline Float 06"
// @status unverified
void poeg_lifetimedata_to_vertexcolor(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec4 vtx_color, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D lifetime_control, int lifetime_type, int channel, float customdata_multiplier, float timeline_01, float timeline_02, float timeline_03, float timeline_04, float timeline_05, float timeline_06) {
	float life = poep02_life12(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier, timeline_01, timeline_02, timeline_03, timeline_04, timeline_05, timeline_06);
	vtx_color = poe_setchannel(vtx_color, poe_curvetex(lifetime_control, life), uint(max(channel, 0)));
}

// ---------------------------------------------------------------- scale_overlife
// @graph gpuparticles/render/vtx/lifetime/scale_overlife.fxgraph
// @stage VertexInit LocalTransform
// @slot in particle_phase VertexParticlePhase
// @slot in particle_custom VertexCustomData
// @slot in render_emitter_phase VertexEmitterPhase
// @slot in particle_duration VertexParticleDuration
// @slot inout particle_scale VertexParticleScale
// @slot inout vtx_pos VertexPosition
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param scale vec2 1.0,1.0 "Scale"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param over_life_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data,Timeline_Float_01,Timeline_Float_02,Timeline_Float_03,Timeline_Float_04,Timeline_Float_05,Timeline_Float_06} Particle_Duration "Lifetime Type"
// false = VertexPosition ( Local ), true = ParticleScale ( Local ):
// @param what_to_scale bool true "What to Scale"
// TimelineFloat nodes (set by the effect timeline):
// @param timeline_01 float 0.0 "Timeline Float 01"
// @param timeline_02 float 0.0 "Timeline Float 02"
// @param timeline_03 float 0.0 "Timeline Float 03"
// @param timeline_04 float 0.0 "Timeline Float 04"
// @param timeline_05 float 0.0 "Timeline Float 05"
// @param timeline_06 float 0.0 "Timeline Float 06"
// @status unverified
void poeg_scale_overlife(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec3 particle_scale, inout vec3 vtx_pos, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, vec2 scale, int randomness_type, sampler2D over_life_multiplier, int lifetime_type, bool what_to_scale, float timeline_01, float timeline_02, float timeline_03, float timeline_04, float timeline_05, float timeline_06) {
	vec3 h = poe_hs(poep02_hashpos(uint(max(randomness_type, 0)), -1.7777, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index)); // PoE: -1.7777
	float life = poep02_life12(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, 1.0, timeline_01, timeline_02, timeline_03, timeline_04, timeline_05, timeline_06); // PoE: CustomData Multiplier 1.0
	float s = mix(scale.x, scale.y, h.y) * max(poe_curvetex(over_life_multiplier, life), 0.0);
	particle_scale = what_to_scale ? particle_scale * s : particle_scale;
	vtx_pos = what_to_scale ? vtx_pos : vtx_pos * s;
}

// ---------------------------------------------------------------- translate_local_overlife
// @graph gpuparticles/render/vtx/lifetime/translate_local_overlife.fxgraph
// @stage VertexInit LocalTransform_Calc
// @slot in particle_phase VertexParticlePhase
// @slot in particle_custom VertexCustomData
// @slot in render_emitter_phase VertexEmitterPhase
// @slot in particle_duration VertexParticleDuration
// @slot inout vtx_pos VertexPosition
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// ModelTransformDecompose scale of the GPU particle draw = emitter scale:
// @engine emitter_scale EmitterScale
// @param offset_x vec2 0.0,0.0 "Offset X"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param over_life_multiplier_x curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier ( X )"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data,Timeline_Float_01,Timeline_Float_02,Timeline_Float_03,Timeline_Float_04,Timeline_Float_05,Timeline_Float_06} Particle_Duration "Lifetime Type"
// @param offset_y vec2 0.0,0.0 "Offset Y"
// @param over_life_multiplier_y curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier ( Y )"
// @param offset_z vec2 0.0,0.0 "Offset Z"
// @param over_life_multiplier_z curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier ( Z )"
// @param lock_offset_to_object_scale bool false "Lock Offset to Object Scale"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// TimelineFloat nodes (set by the effect timeline):
// @param timeline_01 float 0.0 "Timeline Float 01"
// @param timeline_02 float 0.0 "Timeline Float 02"
// @param timeline_03 float 0.0 "Timeline Float 03"
// @param timeline_04 float 0.0 "Timeline Float 04"
// @param timeline_05 float 0.0 "Timeline Float 05"
// @param timeline_06 float 0.0 "Timeline Float 06"
// @status unverified
void poeg_translate_local_overlife(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec3 vtx_pos, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, vec3 emitter_scale, vec2 offset_x, int randomness_type, sampler2D over_life_multiplier_x, int lifetime_type, vec2 offset_y, sampler2D over_life_multiplier_y, vec2 offset_z, sampler2D over_life_multiplier_z, bool lock_offset_to_object_scale, float customdata_multiplier, float timeline_01, float timeline_02, float timeline_03, float timeline_04, float timeline_05, float timeline_06) {
	float k = -2.0; // PoE: -2.0
	vec3 h = poe_hs(poep03_hp(uint(max(randomness_type, 0)), vec3(em_seed, k, random_seed), k, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	float life = poep02_life12(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier, timeline_01, timeline_02, timeline_03, timeline_04, timeline_05, timeline_06);
	vec3 off = vec3(
		mix(offset_x.x, offset_x.y, h.x) * max(poe_curvetex(over_life_multiplier_x, life), 0.0),
		mix(offset_y.x, offset_y.y, h.z) * max(poe_curvetex(over_life_multiplier_y, life), 0.0),
		mix(offset_z.x, offset_z.y, h.y) * max(poe_curvetex(over_life_multiplier_z, life), 0.0));
	off = lock_offset_to_object_scale ? off * emitter_scale : off;
	vtx_pos += off;
}

// ---------------------------------------------------------------- translate_world_overlife
// @graph gpuparticles/render/vtx/lifetime/translate_world_overlife.fxgraph
// @stage VertexInit WorldTransform
// @slot in particle_phase VertexParticlePhase
// @slot in particle_custom VertexCustomData
// @slot in render_emitter_phase VertexEmitterPhase
// @slot in particle_duration VertexParticleDuration
// @slot inout vtx_pos VertexPosition
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param offset_x vec2 0.0,0.0 "Offset X"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param over_life_multiplier_x curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier ( X )"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data,Timeline_Float_01,Timeline_Float_02,Timeline_Float_03,Timeline_Float_04,Timeline_Float_05,Timeline_Float_06} Particle_Duration "Lifetime Type"
// @param offset_y vec2 0.0,0.0 "Offset Y"
// @param over_life_multiplier_y curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier ( Y )"
// @param offset_z vec2 0.0,0.0 "Offset Z"
// @param over_life_multiplier_z curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier ( Z )"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// TimelineFloat nodes (set by the effect timeline):
// @param timeline_01 float 0.0 "Timeline Float 01"
// @param timeline_02 float 0.0 "Timeline Float 02"
// @param timeline_03 float 0.0 "Timeline Float 03"
// @param timeline_04 float 0.0 "Timeline Float 04"
// @param timeline_05 float 0.0 "Timeline Float 05"
// @param timeline_06 float 0.0 "Timeline Float 06"
// @status unverified
void poeg_translate_world_overlife(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec3 vtx_pos, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, vec2 offset_x, int randomness_type, sampler2D over_life_multiplier_x, int lifetime_type, vec2 offset_y, sampler2D over_life_multiplier_y, vec2 offset_z, sampler2D over_life_multiplier_z, float customdata_multiplier, float timeline_01, float timeline_02, float timeline_03, float timeline_04, float timeline_05, float timeline_06) {
	float k = 0.123; // PoE: 0.123
	vec3 h = poe_hs(poep03_hp(uint(max(randomness_type, 0)), vec3(random_seed, k, em_seed), k, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	float life = poep02_life12(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier, timeline_01, timeline_02, timeline_03, timeline_04, timeline_05, timeline_06);
	vtx_pos += vec3(
		mix(offset_x.x, offset_x.y, h.y) * max(poe_curvetex(over_life_multiplier_x, life), 0.0),
		mix(offset_y.x, offset_y.y, h.z) * max(poe_curvetex(over_life_multiplier_y, life), 0.0),
		mix(offset_z.x, offset_z.y, h.x) * max(poe_curvetex(over_life_multiplier_z, life), 0.0));
}

// ---------------------------------------------------------------- rotate_local_overlife
// @graph gpuparticles/render/vtx/lifetime/rotate_local_overlife.fxgraph
// @stage VertexInit LocalTransform_Calc
// @slot in particle_phase VertexParticlePhase
// @slot in particle_custom VertexCustomData
// @slot in render_emitter_phase VertexEmitterPhase
// @slot in particle_duration VertexParticleDuration
// @slot inout vtx_pos VertexPosition
// @slot inout vtx_normal VertexNormal
// @slot inout vtx_tangent VertexTangent
// @slot inout vtx_binormal VertexBinormal
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param rotate_y vec2 0.0,0.0 "Rotate Y"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param over_life_multiplier_y curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier ( Y )"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data,Timeline_Float_01,Timeline_Float_02,Timeline_Float_03,Timeline_Float_04,Timeline_Float_05,Timeline_Float_06} Particle_Duration "Lifetime Type"
// @param rotate_x vec2 0.0,0.0 "Rotate X"
// @param over_life_multiplier_x curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier ( X )"
// @param rotate_z vec2 0.0,0.0 "Rotate Z"
// @param over_life_multiplier_z curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier ( Z )"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// TimelineFloat nodes (set by the effect timeline):
// @param timeline_01 float 0.0 "Timeline Float 01"
// @param timeline_02 float 0.0 "Timeline Float 02"
// @param timeline_03 float 0.0 "Timeline Float 03"
// @param timeline_04 float 0.0 "Timeline Float 04"
// @param timeline_05 float 0.0 "Timeline Float 05"
// @param timeline_06 float 0.0 "Timeline Float 06"
// @status unverified
void poeg_rotate_local_overlife(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec3 vtx_pos, inout vec3 vtx_normal, inout vec4 vtx_tangent, inout vec3 vtx_binormal, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, vec2 rotate_y, int randomness_type, sampler2D over_life_multiplier_y, int lifetime_type, vec2 rotate_x, sampler2D over_life_multiplier_x, vec2 rotate_z, sampler2D over_life_multiplier_z, float customdata_multiplier, float timeline_01, float timeline_02, float timeline_03, float timeline_04, float timeline_05, float timeline_06) {
	float k = 0.5; // PoE: 0.5
	vec3 h = poe_hs(poep03_hp(uint(max(randomness_type, 0)), vec3(random_seed, k, em_seed), k, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	float life = poep02_life12(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier, timeline_01, timeline_02, timeline_03, timeline_04, timeline_05, timeline_06);
	float ay = mix(rotate_y.x, rotate_y.y, h.x) * max(poe_curvetex(over_life_multiplier_y, life), 0.0);
	float ax = mix(rotate_x.x, rotate_x.y, h.z) * max(poe_curvetex(over_life_multiplier_x, life), 0.0);
	float az = mix(rotate_z.x, rotate_z.y, h.y) * max(poe_curvetex(over_life_multiplier_z, life), 0.0);
	vec4 qy = poe_makequat(vec3(0.0, 1.0, 0.0), ay);
	vec4 qx = poe_makequat(vec3(1.0, 0.0, 0.0), ax);
	vec4 qz = poe_makequat(vec3(0.0, 0.0, -1.0), az);
	mat3 g = poe_compose3x3(poe_qmul(poe_qmul(qy, qx), qz), vec3(1.0));
	vtx_pos = g * vtx_pos;
	vtx_normal = transpose(inverse(g)) * vtx_normal; // Transform(normal, TransposeMatrix(Inverse3x3(M)))
	vtx_tangent = vec4(g * vtx_tangent.xyz, vtx_tangent.w);
	vtx_binormal = g * vtx_binormal;
}

// ---------------------------------------------------------------- scale_shake_overlife
// @graph gpuparticles/render/vtx/lifetime/scale_shake_overlife.fxgraph
// @stage VertexInit LocalTransform
// @slot in particle_phase VertexParticlePhase
// @slot in particle_custom VertexCustomData
// @slot in render_emitter_phase VertexEmitterPhase
// @slot in particle_duration VertexParticleDuration
// @slot inout particle_scale VertexParticleScale
// @slot inout vtx_pos VertexPosition
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine time Time
// @param wave_frequency vec2 100.0,100.0 "Wave Frequency"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param wave_amplitude vec2 0.25,1.5 "Wave Amplitude"
// @param wave_influence_overtime curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Wave Influence Overtime"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data,Timeline_Float_01,Timeline_Float_02,Timeline_Float_03,Timeline_Float_04,Timeline_Float_05,Timeline_Float_06} Particle_Duration "Lifetime Type"
// false = VertexPosition ( Local ), true = ParticleScale ( Local ):
// @param what_to_scale bool true "What to Scale"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// TimelineFloat nodes (set by the effect timeline):
// @param timeline_01 float 0.0 "Timeline Float 01"
// @param timeline_02 float 0.0 "Timeline Float 02"
// @param timeline_03 float 0.0 "Timeline Float 03"
// @param timeline_04 float 0.0 "Timeline Float 04"
// @param timeline_05 float 0.0 "Timeline Float 05"
// @param timeline_06 float 0.0 "Timeline Float 06"
// @status unverified
void poeg_scale_shake_overlife(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec3 particle_scale, inout vec3 vtx_pos, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float time, vec2 wave_frequency, int randomness_type, vec2 wave_amplitude, sampler2D wave_influence_overtime, int lifetime_type, bool what_to_scale, float customdata_multiplier, float timeline_01, float timeline_02, float timeline_03, float timeline_04, float timeline_05, float timeline_06) {
	float k = 0.888; // PoE: 0.888
	vec3 h = poe_hs(poep03_hp(uint(max(randomness_type, 0)), vec3(em_seed, random_seed, k), k, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	float life = poep02_life12(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier, timeline_01, timeline_02, timeline_03, timeline_04, timeline_05, timeline_06);
	// FitRangeFromInput(sin(Time * freq), in -1..1 (PoE: ConstantFloat2 [-1, 1]), out Wave Amplitude.x..y):
	float w = poe_fit(sin(time * mix(wave_frequency.x, wave_frequency.y, h.z)), -1.0, 1.0, wave_amplitude.x, wave_amplitude.y);
	float s = mix(1.0, w, poe_curvetex(wave_influence_overtime, life));
	particle_scale = what_to_scale ? particle_scale * s : particle_scale;
	vtx_pos = what_to_scale ? vtx_pos : vtx_pos * s;
}

// ---------------------------------------------------------------- scale_xyz_overlife
// @graph gpuparticles/render/vtx/lifetime/scale_xyz_overlife.fxgraph
// @stage VertexInit LocalTransform
// @slot in particle_phase VertexParticlePhase
// @slot in particle_custom VertexCustomData
// @slot in render_emitter_phase VertexEmitterPhase
// @slot in particle_duration VertexParticleDuration
// @slot inout particle_scale VertexParticleScale
// @slot inout vtx_pos VertexPosition
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param x_scale vec2 1.0,1.0 "X Scale"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param over_life_multiplier_x curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier ( X )"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data,Timeline_Float_01,Timeline_Float_02,Timeline_Float_03,Timeline_Float_04,Timeline_Float_05,Timeline_Float_06} Particle_Duration "Lifetime Type"
// @param y_scale vec2 1.0,1.0 "Y Scale"
// @param over_life_multiplier_y curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier ( Y )"
// @param z_scale vec2 1.0,1.0 "Z Scale"
// @param over_life_multiplier_z curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier ( Z )"
// false = VertexPosition ( Local ), true = ParticleScale ( Local ):
// @param what_to_scale bool true "What to Scale"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// TimelineFloat nodes (set by the effect timeline):
// @param timeline_01 float 0.0 "Timeline Float 01"
// @param timeline_02 float 0.0 "Timeline Float 02"
// @param timeline_03 float 0.0 "Timeline Float 03"
// @param timeline_04 float 0.0 "Timeline Float 04"
// @param timeline_05 float 0.0 "Timeline Float 05"
// @param timeline_06 float 0.0 "Timeline Float 06"
// @status unverified
void poeg_scale_xyz_overlife(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec3 particle_scale, inout vec3 vtx_pos, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, vec2 x_scale, int randomness_type, sampler2D over_life_multiplier_x, int lifetime_type, vec2 y_scale, sampler2D over_life_multiplier_y, vec2 z_scale, sampler2D over_life_multiplier_z, bool what_to_scale, float customdata_multiplier, float timeline_01, float timeline_02, float timeline_03, float timeline_04, float timeline_05, float timeline_06) {
	float k = 0.222; // PoE: 0.222
	vec3 h = poe_hs(poep03_hp(uint(max(randomness_type, 0)), vec3(em_seed, k, random_seed), k, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	float life = poep02_life12(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier, timeline_01, timeline_02, timeline_03, timeline_04, timeline_05, timeline_06);
	vec3 s = vec3(
		mix(x_scale.x, x_scale.y, h.z) * max(poe_curvetex(over_life_multiplier_x, life), 0.0),
		mix(y_scale.x, y_scale.y, h.y) * max(poe_curvetex(over_life_multiplier_y, life), 0.0),
		mix(z_scale.x, z_scale.y, h.x) * max(poe_curvetex(over_life_multiplier_z, life), 0.0));
	particle_scale = what_to_scale ? particle_scale * s : particle_scale;
	vtx_pos = what_to_scale ? vtx_pos : vtx_pos * s;
}

// ---------------------------------------------------------------- displacement_local_overlife
// @graph gpuparticles/render/vtx/lifetime/displacement_local_overlife.fxgraph
// @stage VertexInit LocalTransform VertexOutput
// @slot in particle_phase VertexParticlePhase
// @slot in particle_custom VertexCustomData
// @slot in render_emitter_phase VertexEmitterPhase
// @slot in particle_duration VertexParticleDuration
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
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine time Time
// StartTime = max(tool time, emitter start time):
// @engine start_time StartTime
// ModelTransformDecompose scale of the GPU particle draw = emitter scale:
// @engine emitter_scale EmitterScale
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param displacement_over_lifetime curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Displacement Over Lifetime"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data,Timeline_Float_01,Timeline_Float_02,Timeline_Float_03,Timeline_Float_04,Timeline_Float_05,Timeline_Float_06} Particle_Duration "Lifetime Type"
// Read at U, V, or Radial = length(uv - 0.5) * 2 (0..1.414; above 1 the curve holds its last key):
// @param displacement_over_uvs curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Displacement Over UVs"
// @param uv_coordinates int{U_Coordinate,V_Coordinate,Radial} U_Coordinate "UV Coordinates"
// @param noise_offset_method int{Random,per_Emitter,per_Object,per_Group,per_Particle,No_Offset} No_Offset "Noise Offset Method"
// @param scrolling_time int{Time,Lifetime} Time "Scrolling Time"
// @param displacement_amplitude vec2 45.0,45.0 "Displacement Amplitude"
// @param frequency vec2 1.0,1.0 "Frequency"
// @param scrolling vec3 0.0,0.0,0.0 "Scrolling"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @param displacement_amplitude_xyz vec3 1.0,1.0,1.0 "DIsplacement Amplitude ( XYZ )"
// @param frequency_xyz vec3 1.0,1.0,1.0 "Frequency ( XYZ )"
// @param displacement_lock bool false "Displacement Lock"
// TimelineFloat nodes (set by the effect timeline):
// @param timeline_01 float 0.0 "Timeline Float 01"
// @param timeline_02 float 0.0 "Timeline Float 02"
// @param timeline_03 float 0.0 "Timeline Float 03"
// @param timeline_04 float 0.0 "Timeline Float 04"
// @param timeline_05 float 0.0 "Timeline Float 05"
// @param timeline_06 float 0.0 "Timeline Float 06"
// @status unverified
void poeg_displacement_local_overlife(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, vec2 vtx_uv, inout vec3 vtx_pos, inout vec3 vtx_normal, inout vec4 vtx_tangent, out vec3 vtx_binormal, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float time, float start_time, vec3 emitter_scale, int randomness_type, sampler2D displacement_over_lifetime, int lifetime_type, sampler2D displacement_over_uvs, int uv_coordinates, int noise_offset_method, int scrolling_time, vec2 displacement_amplitude, vec2 frequency, vec3 scrolling, float customdata_multiplier, vec3 displacement_amplitude_xyz, vec3 frequency_xyz, bool displacement_lock, float timeline_01, float timeline_02, float timeline_03, float timeline_04, float timeline_05, float timeline_06) {
	vec3 hash01 = poe_hs(poep02_hashpos(uint(max(randomness_type, 0)), -0.577, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	// No Offset (100) selects vec3(0) from SelectChannel3, which is still hashed.
	vec3 hash02 = poe_hs(poep02_hashpos(poep02_noiseoffset(noise_offset_method), 0.883, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	float life = poep02_life12(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier, timeline_01, timeline_02, timeline_03, timeline_04, timeline_05, timeline_06);
	float life_mask = max(poe_curvetex(displacement_over_lifetime, life), 0.0);
	float uv_sel = poe_selectchannel(vec4(vtx_uv.x, vtx_uv.y, length(vtx_uv - 0.5) * 2.0, 0.0), uint(max(uv_coordinates, 0)));
	float uv_mask = max(poe_curvetex(displacement_over_uvs, uv_sel), 0.0);
	float scroll_t = poe_selectchannel(vec4(time - start_time, life_mask, 0.0, 0.0), uint(max(scrolling_time, 0)));
	vec3 sa = abs(emitter_scale);
	float object_scale = poe_power(sa.x * sa.y * sa.z, 1.0 / 3.0);
	vec3 deformed;
	vec3 n_out;
	vec3 t_out;
	vec3 b_out;
	// This graph's VertexDeform group multiplies the displacement by its `lifetime` input, then by
	// UV_Mask: both are scalars, so they are passed to the shared deform as one mask.
	poep02_vertexdeform(vtx_pos, vtx_normal, vtx_tangent, hash01, hash02, life_mask * uv_mask, scroll_t, object_scale, displacement_amplitude, frequency, scrolling, displacement_amplitude_xyz, frequency_xyz, displacement_lock, false, mat4(1.0), deformed, n_out, t_out, b_out);
	vtx_pos = deformed;
	vtx_normal = n_out;
	vtx_tangent = vec4(t_out, vtx_tangent.w);
	vtx_binormal = b_out;
	// ---- VertexOutput: FixZPrepassPrecision on the vertex connection (engine depth-prepass flag),
	// no Godot counterpart.
}

// ---------------------------------------------------------------- displacement_world_overlife
// @graph gpuparticles/render/vtx/lifetime/displacement_world_overlife.fxgraph
// @stage VertexInit WorldTransform VertexOutput
// @slot in particle_phase VertexParticlePhase
// @slot in particle_custom VertexCustomData
// @slot in render_emitter_phase VertexEmitterPhase
// @slot in particle_duration VertexParticleDuration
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
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine time Time
// StartTime = max(tool time, emitter start time):
// @engine start_time StartTime
// ModelTransformDecompose translation / scale of the GPU particle draw = emitter transform:
// @engine emitter_pos EmitterTranslation
// @engine emitter_scale EmitterScale
// @param lock_transform bool false "Lock Transform"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param displacement_over_lifetime curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Displacement Over Lifetime"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data,Timeline_Float_01,Timeline_Float_02,Timeline_Float_03,Timeline_Float_04,Timeline_Float_05,Timeline_Float_06} Particle_Duration "Lifetime Type"
// Read at U, V, or Radial = length(uv - 0.5) * 2 (0..1.414; above 1 the curve holds its last key):
// @param displacement_over_uvs curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Displacement Over UVs"
// @param uv_coordinates int{U_Coordinate,V_Coordinate,Radial} U_Coordinate "UV Coordinates"
// @param noise_offset_method int{Random,per_Emitter,per_Object,per_Group,per_Particle,No_Offset} No_Offset "Noise Offset Method"
// @param scrolling_time int{Time,Lifetime} Time "Scrolling Time"
// @param displacement_amplitude vec2 45.0,45.0 "Displacement Amplitude"
// @param frequency vec2 1.0,1.0 "Frequency"
// @param scrolling vec3 0.0,0.0,0.0 "Scrolling"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @param displacement_amplitude_xyz vec3 1.0,1.0,1.0 "DIsplacement Amplitude ( XYZ )"
// @param displacement_lock bool false "Displacement Lock"
// TimelineFloat nodes (set by the effect timeline):
// @param timeline_01 float 0.0 "Timeline Float 01"
// @param timeline_02 float 0.0 "Timeline Float 02"
// @param timeline_03 float 0.0 "Timeline Float 03"
// @param timeline_04 float 0.0 "Timeline Float 04"
// @param timeline_05 float 0.0 "Timeline Float 05"
// @param timeline_06 float 0.0 "Timeline Float 06"
// @status unverified
void poeg_displacement_world_overlife(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, vec2 vtx_uv, inout vec3 vtx_pos, inout vec3 vtx_normal, inout vec4 vtx_tangent, out vec3 vtx_binormal, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float time, float start_time, vec3 emitter_pos, vec3 emitter_scale, bool lock_transform, int randomness_type, sampler2D displacement_over_lifetime, int lifetime_type, sampler2D displacement_over_uvs, int uv_coordinates, int noise_offset_method, int scrolling_time, vec2 displacement_amplitude, vec2 frequency, vec3 scrolling, float customdata_multiplier, vec3 displacement_amplitude_xyz, bool displacement_lock, float timeline_01, float timeline_02, float timeline_03, float timeline_04, float timeline_05, float timeline_06) {
	// Unlike displacement_world, the per-Group hash01 position here is the shared one.
	vec3 hash01 = poe_hs(poep02_hashpos(uint(max(randomness_type, 0)), -0.577, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	// No Offset (100) selects vec3(0) from SelectChannel3, which is still hashed.
	vec3 hash02 = poe_hs(poep02_hashpos(poep02_noiseoffset(noise_offset_method), 0.883, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	float life = poep02_life12(lifetime_type, particle_phase, particle_custom, render_emitter_phase, particle_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration, customdata_multiplier, timeline_01, timeline_02, timeline_03, timeline_04, timeline_05, timeline_06);
	float life_mask = max(poe_curvetex(displacement_over_lifetime, life), 0.0);
	float uv_sel = poe_selectchannel(vec4(vtx_uv.x, vtx_uv.y, length(vtx_uv - 0.5) * 2.0, 0.0), uint(max(uv_coordinates, 0)));
	float uv_mask = max(poe_curvetex(displacement_over_uvs, uv_sel), 0.0);
	float scroll_t = poe_selectchannel(vec4(time - start_time, life_mask, 0.0, 0.0), uint(max(scrolling_time, 0)));
	vec3 sa = abs(emitter_scale);
	float object_scale = poe_power(sa.x * sa.y * sa.z, 1.0 / 3.0);
	vec3 world_p = lock_transform ? vtx_pos - emitter_pos : vtx_pos;
	vec3 deformed;
	vec3 n_out;
	vec3 t_out;
	vec3 b_out;
	// The VertexDeform group multiplies the displacement by `lifetime`, then UV_Mask (one scalar mask).
	// This graph has no "Frequency ( XYZ )" and no displacement-space lock: PoE: vec3(1.0), false.
	poep02_vertexdeform(world_p, vtx_normal, vtx_tangent, hash01, hash02, life_mask * uv_mask, scroll_t, object_scale, displacement_amplitude, frequency, scrolling, displacement_amplitude_xyz, vec3(1.0), displacement_lock, false, mat4(1.0), deformed, n_out, t_out, b_out);
	vtx_pos = lock_transform ? deformed + emitter_pos : deformed;
	vtx_normal = n_out;
	vtx_tangent = vec4(t_out, vtx_tangent.w);
	vtx_binormal = b_out;
	// ---- VertexOutput: FixZPrepassPrecision on the vertex connection (engine depth-prepass flag),
	// no Godot counterpart.
}

// ---------------------------------------------------------------- extraquads
// Extra quads: every vertex group but group 0 is a copy of the particle quad pushed out on a
// turbulent, spreading path, blocked by the ground and scene colliders, and hidden past a display
// percentage of the group count.
// @graph gpuparticles/render/vtx/extraquads.fxgraph
// @stage VertexInit LocalTransform WorldTransform
// @slot in particle_phase VertexParticlePhase
// @slot in particle_custom VertexCustomData
// @slot in render_emitter_phase VertexEmitterPhase
// @slot in particle_duration VertexParticleDuration
// @slot in p_group_vtx VertexGroupID
// @slot in particle_pos VertexParticlePosition
// @slot inout vtx_pos VertexPosition
// @slot inout vtx_normal VertexNormal
// @slot inout vtx_tangent VertexTangent
// @slot inout vtx_binormal VertexBinormal
// @slot inout particle_hidden VertexParticleHidden
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine node_id_hash NodeIDHash
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// GetVertexGroupCount (vertex groups per particle mesh):
// @engine group_count VertexGroupCount
// TerrainHeightMap position (mip 0) and TerrainHeightUpDir at the particle:
// @engine terrain_pos TerrainPosition
// @engine terrain_up TerrainUpDir
// SubSceneToWorld (HLSL rows stored as GLSL columns, so HLSL mul(v, M) == M * v here):
// @engine subscene SubSceneToWorld
// SceneColliderCollisionPlane at the displaced particle position (walkability = Scene Blocking 1,
// projectile = Scene Blocking 2): plane (n, -dot(p, n)) and its valid flag:
// @engine scene_plane SceneColliderCollisionPlane
// @engine scene_plane_valid SceneColliderCollisionPlaneValid
// @param extraquads_random_orientation bool false "ExtraQuads Random Orientation"
// @param turbulence_speed vec2 0.1,0.5 "Turbulence Speed"
// false = Default (VertexCustomData), true = Time (emitter time):
// @param turbulence_speed_type bool false "Turbulence Speed Type"
// @param initial_radius vec2 0.125,0.225 "Initial Radius"
// @param spreading_speed vec2 0.5,2.0 "Spreading Speed"
// @param spreading_cap vec2 5.0,5.0 "Spreading Cap"
// @param turbulence_amplitude_xy_z vec2 100.0,100.0 "Turbulence Amplitude ( XY & Z )"
// @param turbulence_amplitude_multiplier vec2 0.55,1.25 "Turbulence Amplitude Multiplier"
// @param over_life_controls curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Controls"
// 11 options (no Custom Data); PoE values 0, 1, 4, 2, 3, 5..10, see poep03_lt11:
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Timeline_Float_01,Timeline_Float_02,Timeline_Float_03,Timeline_Float_04,Timeline_Float_05,Timeline_Float_06} Particle_Duration "Lifetime Type"
// @param ground_blocking bool true "Ground Blocking"
// @param scene_blocking int{None,Walkability,Projectile} None "Scene Blocking"
// @param hide_extra_quads_on_collision bool true "Hide Extra Quads on Collision"
// @param display_percentage vec2 0.3,1.0 "Display Percentage"
// false = Per Particle, true = Per Object:
// @param display_seed bool false "Display Seed"
// TimelineFloat nodes (set by the effect timeline):
// @param timeline_01 float 0.0 "Timeline Float 01"
// @param timeline_02 float 0.0 "Timeline Float 02"
// @param timeline_03 float 0.0 "Timeline Float 03"
// @param timeline_04 float 0.0 "Timeline Float 04"
// @param timeline_05 float 0.0 "Timeline Float 05"
// @param timeline_06 float 0.0 "Timeline Float 06"
// @status unverified-partial
void poeg_extraquads(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, uint p_group_vtx, vec3 particle_pos, inout vec3 vtx_pos, inout vec3 vtx_normal, inout vec4 vtx_tangent, inout vec3 vtx_binormal, inout bool particle_hidden, float random_seed, float em_seed, float synced_rand, float node_id_hash, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, uint group_count, vec3 terrain_pos, vec3 terrain_up, mat4 subscene, vec4 scene_plane, bool scene_plane_valid, bool extraquads_random_orientation, vec2 turbulence_speed, bool turbulence_speed_type, vec2 initial_radius, vec2 spreading_speed, vec2 spreading_cap, vec2 turbulence_amplitude_xy_z, vec2 turbulence_amplitude_multiplier, sampler2D over_life_controls, int lifetime_type, bool ground_blocking, int scene_blocking, bool hide_extra_quads_on_collision, vec2 display_percentage, bool display_seed, float timeline_01, float timeline_02, float timeline_03, float timeline_04, float timeline_05, float timeline_06) {
	float gv = float(p_group_vtx);
	vec3 h0 = poe_hs(vec3(em_seed, random_seed, gv));
	vec3 h1 = poe_hs(vec3(random_seed, em_seed, gv));
	vec3 h2 = poe_hs(vec3(node_id_hash, em_seed, random_seed));
	vec3 h3 = poe_hs(vec3(2.0, synced_rand, 0.5));
	vec3 h4 = poe_hs(vec3(node_id_hash, gv, random_seed));
	bool base_group = p_group_vtx == 0u;

	// ---- LocalTransform: random orientation of the quad (all vertex groups).
	float pi = 3.1415927; // PoE: ConstantFloat2 [-3.1415927, 3.1415927] (x3)
	vec4 qy = poe_makequat(vec3(0.0, 1.0, 0.0), mix(-pi, pi, h4.y));
	vec4 qx = poe_makequat(vec3(1.0, 0.0, 0.0), mix(-pi, pi, h4.x));
	vec4 qz = poe_makequat(vec3(0.0, 0.0, -1.0), mix(-pi, pi, h4.z));
	mat3 g = poe_compose3x3(poe_qmul(poe_qmul(qy, qx), qz), vec3(1.0));
	vtx_pos = extraquads_random_orientation ? g * vtx_pos : vtx_pos;
	vtx_normal = extraquads_random_orientation ? transpose(inverse(g)) * vtx_normal : vtx_normal;
	vtx_tangent = extraquads_random_orientation ? vec4(g * vtx_tangent.xyz, vtx_tangent.w) : vtx_tangent;
	vtx_binormal = extraquads_random_orientation ? g * vtx_binormal : vtx_binormal;

	// ---- WorldTransform: turbulent offset.
	float life = poep01_lifetime(poep03_lt11(lifetime_type),
		vec4(particle_phase, em_phase, render_emitter_phase, poe_divide(particle_phase * particle_duration, emitter_particle_duration)),
		vec4(clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), timeline_01, timeline_02, timeline_03),
		vec4(timeline_04, timeline_05, timeline_06, 0.0));
	float speed_t = turbulence_speed_type ? emitter_time : particle_custom;
	vec3 m = (h0 - 0.5) * 6.28318530718; // PoE: Tau
	float sn = sin(m.x);
	float cs = cos(m.y);
	float r = sqrt(1.0 - (sn * sn + cs * cs));
	vec3 dir = vec3(sn, cs, h0.z > 0.5 ? -r : r) * 1.0; // PoE: MultiplyConst3 1.0
	vec3 npos = dir * (mix(turbulence_speed.x, turbulence_speed.y, h1.x) * speed_t + 1.0);
	vec3 perlin = vec3(
		poe_perlinnoise31(npos + vec3(9.0, -4.0, 1.2)),
		poe_perlinnoise31(npos + vec3(-0.457, 8.0, 0.124)),
		poe_perlinnoise31(npos + vec3(-8.856, 0.754, 6.0)));
	float height = poe_divide(dot(particle_pos - terrain_pos, terrain_up), 1.0); // PoE: 1.0
	float l2 = mix(0.5, 1.0, 1.0 - poe_sat(height)); // PoE: 0.5
	float lz = mix(l2, l2 - 1.0, perlin.z);
	vec3 v0 = vec3(perlin.xy - 0.5, lz) * 2.0;
	float spread = min((speed_t + mix(initial_radius.x, initial_radius.y, h2.z)) * mix(spreading_speed.x, spreading_speed.y, h1.y), mix(spreading_cap.x, spreading_cap.y, h2.z));
	vec3 amp = spread * vec3(turbulence_amplitude_xy_z.x, turbulence_amplitude_xy_z.x, turbulence_amplitude_xy_z.y) * mix(turbulence_amplitude_multiplier.x, turbulence_amplitude_multiplier.y, h2.y);
	vec3 m5 = v0 * amp * poe_curvetex(over_life_controls, life);
	vec3 t = (subscene * vec4(m5, 0.0)).xyz; // Transform4(float4(m5, 0), SubSceneToWorld)
	vec3 p = particle_pos + t;
	// TODO(port): TerrainHeightMap at p has no Godot source here; the terrain is taken as the plane
	// through terrain_pos (TerrainHeightMap at the particle) with normal terrain_up.
	vec3 terrain_p = p - dot(p - terrain_pos, terrain_up) * terrain_up;
	float ground_d = dot(p - terrain_p, terrain_up);
	vec3 ground = ground_blocking ? terrain_up * min(ground_d, 0.0) : vec3(0.0);
	// TODO(port): SceneColliderCollisionPlane reads PoE's static scene-collider data; the plane at p
	// arrives as the scene_plane / scene_plane_valid engine inputs.
	uint sb = uint(max(scene_blocking, 0));
	bool scene_on = (sb == 1u || sb == 2u) && scene_plane_valid;
	vec3 pn = poe_getplanenormal(scene_plane);
	float scene_d = -dot(poe_closestpointonplane(p, scene_plane) - p, pn);
	vec3 scene = scene_on ? min(scene_d, 0.0) * pn : vec3(0.0);
	vtx_pos = base_group ? vtx_pos : vtx_pos + ((t - ground) - scene);

	// ---- WorldTransform: hide on collision and past the display percentage.
	bool hide_ground = hide_extra_quads_on_collision ? ground_d < 0.0 : false;
	bool hide_scene = hide_extra_quads_on_collision ? (scene_d < 0.0 && scene_on) : false;
	float shown = mix(display_percentage.x, display_percentage.y, display_seed ? h3.y : h2.x);
	bool hide_count = poe_divide(gv, float(max(group_count - 1u, 1u))) > shown;
	particle_hidden = base_group ? particle_hidden : (((particle_hidden || hide_ground) || hide_scene) || hide_count);
	// ---- ParticlePosition: passed through (LocalTransform_Final zeroes it, WorldTransform restores it).
}

#endif
