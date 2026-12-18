// PoE2 graph port, batch vertex_02 (siren curl-noise vertex anim + legacy 2024 particle-render vertex graphs).
// Lab/reference only: PoE-derived shader code never ships.
// Graphs work in PoE space (cm, PoE axes); callers convert. Multi-stage graphs are one
// function that runs its stages in PoE order: VertexInit -> LocalTransform(_Calc, _Final)
// -> WorldTransform(_Final) -> VertexOutput. Slots only passed through unchanged are left
// out of the signature (no effect) unless the graph has nothing else.
// Requires poe_nodes.gdshaderinc.
#ifndef POEG_VERTEX_02_INC
#define POEG_VERTEX_02_INC
#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"
// Shared nodes used: poe_divide, poe_selectchannel, poe_noise31.

// ================================================================ nodes

#ifndef POE_NODE_NODEIDHASH
#define POE_NODE_NODEIDHASH
// PoE NodeIDHash = HashUToF(HashU11(UNIQUE_NODE_ID)): a constant per node instance.
// We derive one per node from the material's node_id_hash and a per-graph node key k.
float poe_nodeidhash(float node_id_hash, float k) { return fract(node_id_hash + poe_nid(k)); }
#endif

// PoE SampleSpline5(track, saturate(time), random_seed): curve(t) + (seed - 0.5) * 2 * variance.
#ifndef POE_NODE_SAMPLESPLINE5
#define POE_NODE_SAMPLESPLINE5
float poe_samplespline5(sampler2D track, float variance, float t, float random_seed) {
	return poe_curvetex(track, clamp(t, 0.0, 1.0)) + (random_seed - 0.5) * 2.0 * variance;
}
#endif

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

#ifndef POE_NODE_INVERSE3X3
#define POE_NODE_INVERSE3X3
// PoE Inverse3x3 (matrix_operations), same index layout as poe_compose3x3; det 0 -> 1e-7.
mat3 poe_inverse3x3(mat3 m) {
	float det = m[0][0] * (m[1][1] * m[2][2] - m[2][1] * m[1][2])
			- m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0])
			+ m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0]);
	float invdet = 1.0 / (abs(det) > 0.0 ? det : 1e-7);
	mat3 res;
	res[0][0] = (m[1][1] * m[2][2] - m[2][1] * m[1][2]) * invdet;
	res[0][1] = (m[0][2] * m[2][1] - m[0][1] * m[2][2]) * invdet;
	res[0][2] = (m[0][1] * m[1][2] - m[0][2] * m[1][1]) * invdet;
	res[1][0] = (m[1][2] * m[2][0] - m[1][0] * m[2][2]) * invdet;
	res[1][1] = (m[0][0] * m[2][2] - m[0][2] * m[2][0]) * invdet;
	res[1][2] = (m[1][0] * m[0][2] - m[0][0] * m[1][2]) * invdet;
	res[2][0] = (m[1][0] * m[2][1] - m[2][0] * m[1][1]) * invdet;
	res[2][1] = (m[2][0] * m[0][1] - m[0][0] * m[2][1]) * invdet;
	res[2][2] = (m[0][0] * m[1][1] - m[1][0] * m[0][1]) * invdet;
	return res;
}
#endif

// ---------------------------------------------------------------- graph-local helpers

#ifndef POEG_V02_LT
#define POEG_V02_LT
// "Lifetime Type" dropdown index (option order of the .fxgraph) -> PoE value:
// Particle Duration 0, Emitter Duration 1, Emitter Duration (Once) 5, At Spawn Time 2, Particle Age 3, Custom Data 4.
uint poeg_v02_lt(int i) {
	if (i == 2) {
		return 5u;
	}
	if (i >= 3 && i <= 5) {
		return uint(i - 1);
	}
	return uint(max(i, 0));
}
#endif

#ifndef POEG_V02_LIFETIME
#define POEG_V02_LIFETIME
// The legacy "Lifetime" <Group> (identical in every legacy graph of this batch), node for node:
//   c0 = SelectChannel((phase, ReadParticleEmitterData.emitter_phase, VertexEmitterPhase,
//                      Divide(phase * duration, ReadParticleEmitterData.particle_duration)), sel)
//   c1 = SelectChannel((Divide(custom, Max(mult, Epsilon)), Saturate(Divide(emitter_time, emitter_duration)), 0, 0), ModUInt(sel, 4))
//   out = SelectChannel((c0, c1, 0, 0), DivideUInt(sel, 4))
float poeg_v02_lifetime(uint sel, float particle_phase, float em_phase, float render_emitter_phase,
		float particle_duration, float emitter_particle_duration, float particle_custom,
		float customdata_multiplier, float emitter_time, float emitter_duration) {
	float c0 = poe_selectchannel(vec4(particle_phase, em_phase, render_emitter_phase,
			poe_divide(particle_phase * particle_duration, emitter_particle_duration)), sel);
	float c1 = poe_selectchannel(vec4(poe_divide(particle_custom, max(customdata_multiplier, 1e-4)),
			clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0), sel % 4u); // PoE: ConstantUInt 4, Epsilon 1e-4
	uint hi = sel / 4u; // DivideUInt (b = 4, never 0)
	return poe_selectchannel(vec4(c0, c1, 0.0, 0.0), hi);
}
#endif

// ================================================================ graphs

// @graph   metadata/effects/spells/monsters_effects/act4_four/siren/graphs/water_dump_01/vtx_curlnoise_anim.fxgraph
// @stage   VertexInit LocalTransform_Calc
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_trail_phase VertexTrailPhase
// @slot    inout vtx_trail_pivot VertexTrailPivot
// @engine  time Time
// @engine  random_seed RandomSeed
// @engine  synced_rs SyncedRandomSeed
// @engine  node_id_hash NodeIDHash
// @engine  timeline TimelineFloat
// @param   amplitude vec2 1.0,1.0 "Amplitude"
// @param   randomness_type int{Desynchronized,Synchronized} Desynchronized "Randomness Type"
// @param   noise_frequency vec2 1.0,1.0 "Noise Frequency"
// @param   center_to_pivot bool false "Center to Pivot"
// @param   noise_scrolling vec3 0.0,0.0,0.0 "Noise Scrolling"
// @param   damp curve 0.0,0.0,1.0,1.0;1.0,1.0,1.0,1.0 "Damp"
// @param   x_axis_bias vec2 1.0,1.0 "X Axis Bias"
// @param   y_axis_bias vec2 1.0,1.0 "Y Axis Bias"
// @param   z_axis_bias vec2 1.0,1.0 "Z Axis Bias"
// @status  unverified
// Damp is read with SampleSpline5NoVariance (allow_variance false). Hash33Stable#1.z is unused.
// TimelineFloat is the graph's custom_dynamic (WO_CoreBrightness) timeline value.
// VertexTrailPhase is written back unchanged (pass-through).
void poeg_vtx_curlnoise_anim(inout vec3 vtx_pos, float vtx_trail_phase, inout vec3 vtx_trail_pivot,
		float time, float random_seed, float synced_rs, float node_id_hash, float timeline,
		vec2 amplitude, int randomness_type, vec2 noise_frequency, bool center_to_pivot,
		vec3 noise_scrolling, sampler2D damp, vec2 x_axis_bias, vec2 y_axis_bias, vec2 z_axis_bias) {
	float s = (uint(randomness_type) == 1u) ? synced_rs : random_seed; // EqualsUInt(type, OneUInt) -> SelectFloat
	vec3 h1 = poe_hs(vec3(s, poe_nodeidhash(node_id_hash, 6.0), poe_nodeidhash(node_id_hash, 5.0)));
	float amp = mix(amplitude.x, amplitude.y, h1.y) * 100.0; // PoE: MultiplyConst 100
	float fr = mix(noise_frequency.x, noise_frequency.y, h1.x);
	vec3 base = center_to_pivot ? vtx_trail_pivot : vtx_pos;
	vec3 h0 = poe_hs(vec3(poe_nodeidhash(node_id_hash, 3.0), poe_nodeidhash(node_id_hash, 4.0), s));
	vec3 q = fr * (base * 0.01) + noise_scrolling * time + (h0 - 0.5) * 200.0; // PoE: 0.01, AddConst -0.5, 200
	vec3 n = vec3(poe_noise31(q + vec3(poe_nodeidhash(node_id_hash, 2.0), 0.0, 0.0)),
			poe_noise31(q + vec3(0.0, poe_nodeidhash(node_id_hash, 0.0), 0.0)),
			poe_noise31(q + vec3(0.0, 0.0, poe_nodeidhash(node_id_hash, 1.0))));
	vec3 bias = vec3(mix(x_axis_bias.x, x_axis_bias.y, h0.x), mix(y_axis_bias.x, y_axis_bias.y, h0.y),
			mix(z_axis_bias.x, z_axis_bias.y, h0.z));
	vec3 d = amp * ((n - 0.5) * 2.0) * poe_curvetex(damp, clamp(vtx_trail_phase, 0.0, 1.0)) * bias; // PoE: Half, Two
	vec3 piv = vtx_trail_pivot;
	vtx_pos = mix(vtx_pos + d, vtx_pos, timeline);
	vtx_trail_pivot = center_to_pivot ? piv + d : piv;
}

// @graph   metadata/legacy/graphs/03_10_2024/data_timedata_to_vtxc.fxgraph
// @stage   VertexInit
// @slot    in particle_phase VertexParticlePhase
// @slot    in render_emitter_phase VertexEmitterPhase
// @slot    in particle_duration VertexParticleDuration
// @slot    in particle_custom VertexCustomData
// @slot    inout vtx_color VertexColor
// @engine  random_seed RandomSeed
// @engine  emit_seed ParticleEmitterSeed
// @engine  node_id_hash NodeIDHash
// @engine  em_phase EmitterPhase
// @engine  emitter_particle_duration EmitterParticleDuration
// @engine  emitter_time EmitterTime
// @engine  emitter_duration EmitterDuration
// @param   lifetime_curve curve 0.0,1.0,-1.0,-1.0;1.0,0.0,-1.0,-1.0 "Lifetime Curve"
// @param   lifetime_curve_variance float 0.0 "Lifetime Curve (variance)"
// @param   lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param   vertex_color_channel int{X,Y,Z,W} X "Vertex Color Channel"
// Second "Lifetime Type" constant (ConstantUInt#4) drives the second Lifetime <Group>, whose output is connected to nothing:
// @param   lifetime_type_2 int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param   customdata_multiplier float 1.0 "CustomData Multiplier"
// @status  unverified
// ReadParticleEmitterData.seed = emit_seed; .emitter_phase = em_phase. Particle-render slots are passed through.
void poeg_data_timedata_to_vtxc(float particle_phase, float render_emitter_phase, float particle_duration,
		float particle_custom, inout vec4 vtx_color, float random_seed, float emit_seed, float node_id_hash,
		float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration,
		sampler2D lifetime_curve, float lifetime_curve_variance, int lifetime_type, int vertex_color_channel,
		int lifetime_type_2, float customdata_multiplier) {
	float life = poeg_v02_lifetime(poeg_v02_lt(lifetime_type), particle_phase, em_phase, render_emitter_phase,
			particle_duration, emitter_particle_duration, particle_custom, customdata_multiplier, emitter_time, emitter_duration);
	vec3 h = poe_hs(vec3(random_seed, emit_seed, poe_nodeidhash(node_id_hash, 1.0)));
	float v = poe_samplespline5(lifetime_curve, lifetime_curve_variance, life, h.x);
	vtx_color = poe_setchannel(vtx_color, v, uint(vertex_color_channel)); // dropdown X..W = PoE 0..3
}

// @graph   metadata/legacy/graphs/28_09_2024/colour.fxgraph
// @stage   VertexInit
// @slot    in particle_phase VertexParticlePhase
// @slot    inout vtx_color VertexColor
// @param   colour_r curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Colour"
// @param   colour_g curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Colour"
// @param   colour_b curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Colour"
// @param   colour_a curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Colour"
// @status  unverified
// One PoE SplineColour param ("Colour", four constant-1 tracks) = four curves R G B A.
// SampleSplineColour: time saturated, no variance.
void poeg_colour(float particle_phase, inout vec4 vtx_color, sampler2D colour_r, sampler2D colour_g,
		sampler2D colour_b, sampler2D colour_a) {
	float t = clamp(particle_phase, 0.0, 1.0);
	vtx_color = vtx_color * vec4(poe_curvetex(colour_r, t), poe_curvetex(colour_g, t),
			poe_curvetex(colour_b, t), poe_curvetex(colour_a, t));
}

// @graph   metadata/legacy/graphs/28_09_2024/offsetlocal.fxgraph
// @stage   LocalTransform_Calc
// @slot    inout vtx_pos VertexPosition
// @slot    inout vtx_normal VertexNormal
// @slot    inout vtx_tangent VertexTangent
// @slot    inout vtx_binormal VertexBinormal
// @engine  random_seed RandomSeed
// @param   offset_x vec2 0.0,0.0 "Offset X"
// @param   offset_y vec2 0.0,0.0 "Offset Y"
// @param   offset_z vec2 0.0,0.0 "Offset Z"
// @param   rotate_y vec2 0.0,0.0 "Rotate Y"
// @param   rotate_x vec2 0.0,0.0 "Rotate X"
// @param   rotate_z vec2 0.0,0.0 "Rotate Z"
// @param   rotate_offset bool false "Rotate Offset"
// @status  unverified
// q = (qY * qX) * qZ (QuatMul); Z axis is (0, 0, -Negate(One)) = (0,0,-1). M = Compose3x3(q, 1).
// Position: offset + Transform(pos, M). Normal: Transform(n, Transpose(Inverse3x3(M))).
// Tangent (w kept) and binormal: Transform(v, M). Transform = HLSL mul(v, M) = G * v here.
void poeg_offsetlocal_legacy_28_09_2024(inout vec3 vtx_pos, inout vec3 vtx_normal, inout vec4 vtx_tangent,
		inout vec3 vtx_binormal, float random_seed, vec2 offset_x, vec2 offset_y, vec2 offset_z,
		vec2 rotate_y, vec2 rotate_x, vec2 rotate_z, bool rotate_offset) {
	vec3 h0 = poe_hs(vec3(random_seed, 2.0, fract(random_seed * 2.0))); // PoE: Two
	vec3 off = vec3(mix(offset_x.x, offset_x.y, h0.x), mix(offset_y.x, offset_y.y, h0.y),
			mix(offset_z.x, offset_z.y, h0.z));
	vec3 h1 = poe_hs(vec3(1.0, random_seed, 2.0)); // PoE: One, Two
	vec4 qy = poe_quat(mix(rotate_y.x, rotate_y.y, h1.y), vec3(0.0, 1.0, 0.0)); // MakeQuat (unit axis)
	vec4 qx = poe_quat(mix(rotate_x.x, rotate_x.y, h1.x), vec3(1.0, 0.0, 0.0));
	vec4 qz = poe_quat(mix(rotate_z.x, rotate_z.y, h1.z), vec3(0.0, 0.0, -1.0));
	vec4 q = poe_qmul(poe_qmul(qy, qx), qz);
	vec3 roff = rotate_offset ? poe_qrot(q, off) : off; // RotateVecByQuat
	mat3 m = poe_compose3x3(q, vec3(1.0)); // PoE: scale One
	mat3 nm = transpose(poe_inverse3x3(m)); // TransposeMatrix(Inverse3x3)
	vtx_pos = roff + m * vtx_pos;
	vtx_normal = nm * vtx_normal;
	vtx_tangent.xyz = m * vtx_tangent.xyz;
	vtx_binormal = m * vtx_binormal;
}

// @graph   metadata/legacy/graphs/28_09_2024/scale.fxgraph
// @stage   VertexInit
// @slot    in particle_phase VertexParticlePhase
// @slot    in render_emitter_phase VertexEmitterPhase
// @slot    in particle_duration VertexParticleDuration
// @slot    in particle_custom VertexCustomData
// @slot    inout particle_scale VertexParticleScale
// @engine  random_seed RandomSeed
// @engine  emit_seed ParticleEmitterSeed
// @engine  node_id_hash NodeIDHash
// @engine  em_phase EmitterPhase
// @engine  emitter_particle_duration EmitterParticleDuration
// @engine  emitter_time EmitterTime
// @engine  emitter_duration EmitterDuration
// @param   scale curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Scale"
// @param   scale_variance float 0.0 "Scale (variance)"
// @param   lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param   customdata_multiplier float 1.0 "CustomData Multiplier"
// @status  unverified
// The second Lifetime <Group> (ConstantUInt#7, unexposed, PoE: 0) is connected to nothing.
void poeg_scale_legacy_28_09_2024(float particle_phase, float render_emitter_phase, float particle_duration,
		float particle_custom, inout vec3 particle_scale, float random_seed, float emit_seed, float node_id_hash,
		float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration,
		sampler2D scale, float scale_variance, int lifetime_type, float customdata_multiplier) {
	float life = poeg_v02_lifetime(poeg_v02_lt(lifetime_type), particle_phase, em_phase, render_emitter_phase,
			particle_duration, emitter_particle_duration, particle_custom, customdata_multiplier, emitter_time, emitter_duration);
	vec3 h = poe_hs(vec3(emit_seed, poe_nodeidhash(node_id_hash, 0.0), random_seed));
	particle_scale = particle_scale * poe_samplespline5(scale, scale_variance, life, h.y);
}

// @graph   metadata/legacy/graphs/28_09_2024/scalexyz.fxgraph
// @stage   VertexInit
// @slot    in particle_phase VertexParticlePhase
// @slot    in render_emitter_phase VertexEmitterPhase
// @slot    in particle_duration VertexParticleDuration
// @slot    in particle_custom VertexCustomData
// @slot    inout particle_scale VertexParticleScale
// @engine  random_seed RandomSeed
// @engine  em_phase EmitterPhase
// @engine  emitter_particle_duration EmitterParticleDuration
// @engine  emitter_time EmitterTime
// @engine  emitter_duration EmitterDuration
// @param   scale_x curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Scale X"
// @param   scale_x_variance float 0.0 "Scale X (variance)"
// @param   lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param   scale_y curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Scale Y"
// @param   scale_y_variance float 0.0 "Scale Y (variance)"
// @param   scale_z curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Scale Z"
// @param   scale_z_variance float 0.0 "Scale Z (variance)"
// @param   customdata_multiplier float 1.0 "CustomData Multiplier"
// @status  unverified
// Hash33Stable pos = (Two, unlinked 0, RandomSeed). The second Lifetime <Group> is connected to nothing
// (its selector ConstantUInt#4 is unexposed and unlinked).
void poeg_scalexyz(float particle_phase, float render_emitter_phase, float particle_duration,
		float particle_custom, inout vec3 particle_scale, float random_seed,
		float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration,
		sampler2D scale_x, float scale_x_variance, int lifetime_type, sampler2D scale_y, float scale_y_variance,
		sampler2D scale_z, float scale_z_variance, float customdata_multiplier) {
	float life = poeg_v02_lifetime(poeg_v02_lt(lifetime_type), particle_phase, em_phase, render_emitter_phase,
			particle_duration, emitter_particle_duration, particle_custom, customdata_multiplier, emitter_time, emitter_duration);
	vec3 h = poe_hs(vec3(2.0, 0.0, random_seed)); // PoE: Two
	particle_scale = particle_scale * vec3(poe_samplespline5(scale_x, scale_x_variance, life, h.x),
			poe_samplespline5(scale_y, scale_y_variance, life, h.y),
			poe_samplespline5(scale_z, scale_z_variance, life, h.z));
}

// @graph   metadata/legacy/graphs/28_09_2024/scalexyz_velocity.fxgraph
// @stage   LocalTransform_Calc
// @slot    inout vtx_pos VertexPosition
// @slot    in particle_vel VertexParticleVelocity
// @slot    in particle_phase VertexParticlePhase
// @slot    in render_emitter_phase VertexEmitterPhase
// @slot    in particle_duration VertexParticleDuration
// @slot    in particle_custom VertexCustomData
// @engine  random_seed RandomSeed
// @engine  em_phase EmitterPhase
// @engine  emitter_particle_duration EmitterParticleDuration
// @engine  emitter_time EmitterTime
// @engine  emitter_duration EmitterDuration
// @param   scale_x vec2 1.0,1.0 "Scale X"
// @param   velocity_max_min vec2 500.0,0.0 "Velocity ( Max & Min )"
// @param   dampen_curve curve 0.0,1.0,-1.0,-1.0;1.0,0.0,-1.0,-1.0 "Dampen Curve"
// @param   dampen_curve_variance float 0.0 "Dampen Curve (variance)"
// @param   lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param   scale_y vec2 1.0,1.0 "Scale Y"
// @param   scale_z vec2 1.0,1.0 "Scale Z"
// Second "Lifetime Type" constant (ConstantUInt#1) drives the second Lifetime <Group>, whose output is connected to nothing:
// @param   lifetime_type_2 int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param   customdata_multiplier float 1.0 "CustomData Multiplier"
// @status  unverified
// t = SelectFloat((|vel| - min) / (max - min), 0, (max - min) < Epsilon); k = sat(t * dampen(lifetime));
// scale = Lerp(scale.y, scale.x, k) per axis; pos.xyz *= scale (w kept). Velocity in cm/s.
void poeg_scalexyz_velocity(inout vec3 vtx_pos, vec3 particle_vel, float particle_phase, float render_emitter_phase,
		float particle_duration, float particle_custom, float random_seed,
		float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration,
		vec2 scale_x, vec2 velocity_max_min, sampler2D dampen_curve, float dampen_curve_variance,
		int lifetime_type, vec2 scale_y, vec2 scale_z, int lifetime_type_2, float customdata_multiplier) {
	float range = velocity_max_min.x - velocity_max_min.y;
	float t = (range < 1e-4) ? 0.0 : poe_divide(length(particle_vel) - velocity_max_min.y, range); // PoE: Epsilon, Zero
	float life = poeg_v02_lifetime(poeg_v02_lt(lifetime_type), particle_phase, em_phase, render_emitter_phase,
			particle_duration, emitter_particle_duration, particle_custom, customdata_multiplier, emitter_time, emitter_duration);
	vec3 h = poe_hs(vec3(2.0, 0.0, random_seed)); // PoE: Two; pos.y unlinked
	float k = clamp(t * poe_samplespline5(dampen_curve, dampen_curve_variance, life, h.x), 0.0, 1.0);
	vec3 s = vec3(mix(scale_x.y, scale_x.x, k), mix(scale_y.y, scale_y.x, k), mix(scale_z.y, scale_z.x, k));
	vtx_pos = vtx_pos * s;
}

#endif
