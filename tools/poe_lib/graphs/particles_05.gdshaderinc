// PoE particle graph port, batch particles_05 (GPU particle update graphs, emit stages: emitter shapes
// (bone tube, circle, directional circle, point, sphere), emitter offsets, ground blocking / forcing,
// emit velocities, flips, tile-ground UVs, scene-collider cull, group flag broadcast).
// One function per .fxgraph. PoE space (cm, Z up), no conversion inside. See tools/poe_lib/REGISTRY.md.
// Requires poe_nodes.gdshaderinc, poe_nodes_shared.gdshaderinc, graphs/particles_01.gdshaderinc,
// graphs/particles_02.gdshaderinc AND graphs/particles_03.gdshaderinc to be included first: this batch
// calls particles_01's nodes (poe_divide3, poe_subtractuint, poe_hashuint11, poe_makequat,
// poe_inversequat, poe_rotatevecbyquat, poe_quatslerp, poe_randomdirectionincone,
// poe_transformfromdecomposed, poe_makehermitespline, poe_samplehermitespline,
// poe_samplehermitesplinederivative, poe_samplespline5) and particles_02's poe_selectchannel3 without
// redefining them.
#ifndef POEG_PARTICLES_05_INC
#define POEG_PARTICLES_05_INC
#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ================================================================ new nodes (shared, guarded)


#ifndef POE_NODE_SETFLAG
#define POE_NODE_SETFLAG
// SetFlag (utilitynodes.ffx): copies the four flags and overwrites flag_<index> with value.
void poe_setflag(inout bool f0, inout bool f1, inout bool f2, inout bool f3, bool value, uint index) {
	if (index == 0u) {
		f0 = value;
	} else if (index == 1u) {
		f1 = value;
	} else if (index == 2u) {
		f2 = value;
	} else if (index == 3u) {
		f3 = value;
	}
}
#endif

#ifndef POE_NODE_DIVIDEUINT
#define POE_NODE_DIVIDEUINT
// DivideUInt (utilitynodes.ffx).
uint poe_divideuint(uint a, uint b) { return (b == 0u) ? 0u : a / b; }
#endif

// ================================================================ batch-local helpers

// SelectFlag (utilitynodes.ffx): flag_<index>, false past 3. Batch-local: POE_NODE_SELECTFLAG copies in
// other batches disagree, so this batch does not add a third body under that guard.
bool poep05_selectflag(bool f0, bool f1, bool f2, bool f3, uint index) {
	if (index == 0u) {
		return f0;
	} else if (index == 1u) {
		return f1;
	} else if (index == 2u) {
		return f2;
	} else if (index == 3u) {
		return f3;
	}
	return false;
}

// The "Better Emitter Phase" group (ReadParticleEmitterPhase + FrameFrac): lerp of the current and
// previous emitter phase, wrapped when the emitter is infinite, saturated. ReadParticleEmitterPhase
// divides raw (no zero guard) in PoE; kept raw.
float poep05_groupphase(float emitter_time, float emitter_prev_time, float emitter_duration, float frame_frac, bool is_infinite) {
	float ph = max(0.0, emitter_time / emitter_duration);
	float pp = max(0.0, emitter_prev_time / emitter_duration);
	float l = mix(ph, pp, frame_frac);
	return clamp(is_infinite ? fract(l) : l, 0.0, 1.0);
}
// "Emitter Lifetime" bool (false "Better Emitter Phase", true "Once"): Once = saturate(time / duration).
float poep05_emitterlifetime(bool once, float group_phase, float emitter_time, float emitter_duration) {
	return once ? clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0) : group_phase;
}
// "Emitter Scale" / "Emitter Orientation" lock pair: scale, then rotate, each only when locked.
vec3 poep05_lock(vec3 v, bool scale_on, bool orient_on, vec3 s, vec4 r) {
	vec3 a = scale_on ? v * s : v;
	return orient_on ? poe_rotatevecbyquat(a, r) : a;
}

// Emitter bones. TODO(port): PoE reads the emitter's bone buffer; Godot has none. These read a
// driver-fed texture instead: row 0 = current frame, row 1 = previous frame, texel i = bone i
// (xyz = position local to the emitter, w = cumulative distance along the chain to bone i).
vec4 poep05_bonefetch(sampler2D bone_data, uint i, float alpha) {
	return mix(texelFetch(bone_data, ivec2(int(i), 0), 0), texelFetch(bone_data, ivec2(int(i), 1), 0), alpha);
}
// GetParticleEmitterBoneAtIndex: alpha 0 = GetEmitterBonePosition, 1 = GetEmitterPrevBonePosition.
vec3 poep05_boneatindex(sampler2D bone_data, uint bone_count, uint index, bool reverse_bones, float alpha) {
	if (bone_count == 0u) {
		return vec3(0.0);
	}
	uint n = max(1u, bone_count);
	uint i = min(index, n - 1u);
	uint off = reverse_bones ? n - (i + 1u) : i;
	return poep05_bonefetch(bone_data, off, alpha).xyz;
}
// GetEmitterBoneGroupLength(frame_frac).
float poep05_grouplength(sampler2D bone_data, uint bone_count, float alpha) {
	if (bone_count == 0u) {
		return 0.0;
	}
	return poep05_bonefetch(bone_data, max(1u, bone_count) - 1u, alpha).w;
}
// FindEmitterBoneIndex(distance_along, frame_frac): 5-step binary search over cumulative distances.
void poep05_findbone(sampler2D bone_data, uint bone_count, float dist, float alpha, out uint index_0, out uint index_1, out float fraction) {
	uint cl = max(1u, bone_count) - 1u;
	uint l = 0u;
	uint r = bone_count;
	for (int k = 0; k < 5; k++) {
		uint m = (l + r) / 2u;
		float d = poep05_bonefetch(bone_data, min(m, cl), alpha).w;
		if (m < bone_count) {
			if (d > dist) {
				r = m;
			} else {
				l = m;
			}
		}
	}
	uint m = (l + r) / 2u;
	float ld = poep05_bonefetch(bone_data, min(m, cl), alpha).w;
	float rd = poep05_bonefetch(bone_data, min(m + 1u, cl), alpha).w;
	uint idx;
	float fr;
	if (m + 1u >= bone_count) {
		idx = m == 0u ? 0u : m - 1u;
		fr = m == 0u ? 0.0 : 1.0;
	} else {
		idx = m;
		fr = clamp((clamp(dist, ld, rd) - ld) / max(1e-7, rd - ld), 0.0, 1.0);
	}
	index_0 = idx;
	index_1 = idx + 1u;
	fraction = fr;
}
// "Combine with Previous Emitter" weight: group member / max(group size - 1, 1), or 1.
float poep05_combine(bool combine, uint group_member, uint group_size) {
	return combine ? poe_divide(float(group_member), float(max(poe_subtractuint(group_size, 1u), 1u))) : 1.0;
}

// ================================================================ graphs

// ---------------------------------------------------------------- bonetubeemitter
// @graph gpuparticles/update/emitter/bonetubeemitter.fxgraph
// @stage ParticlesEmitInit
// @slot in frame_frac FrameFrac
// @slot in p_seed ParticleSeed
// @slot inout s_pos SpawnPosition
// @slot inout e_pos EmitterPosition
// @slot inout s_dir SpawnDirection
// @slot inout s_emitter_uv SpawnEmitterUVs
// @slot inout s_bone_on SpawnBoneEmitter
// @slot inout s_bone_index SpawnBoneIndex
// @slot inout s_bone_frac SpawnBoneFrac
// @slot inout e_vel EmitterVelocity
// @engine em_seed EmitterSeed
// @engine synced_rand SyncedRandomSeed
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// Four NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine node_id_hash3 NodeIDHash
// @engine node_id_hash4 NodeIDHash
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @engine emitter_time EmitterTime
// @engine emitter_prev_time EmitterPrevTime
// @engine emitter_duration EmitterDuration
// @engine delta_time DeltaTime
// @engine actor_visual_size ActorVisualSizeInformation
// Emitter bone buffer as a texture (see poep05_bonefetch) and its bone count:
// @engine bone_data EmitterBoneData
// @engine bone_count EmitterBoneCount
// @param start_offset vec2 0.0,0.0 "Start Offset"
// PoE opts: false "Per Emission", true "Per Group".
// @param randomness_type bool false "Randomness Type"
// @param end_offset vec2 1.0,1.0 "End Offset"
// @param spline_strength float 1.0 "Spline Strength"
// Spline5; curve y is 10: the Curve resource needs max_value >= 10.
// @param radius curve 0.0,10.0,0.0,0.0;1.0,10.0,0.0,0.0 "Radius"
// @param radius_variance float 0.0 "Radius (variance)"
// PoE opts: false "Better Emitter Phase", true "Once".
// @param emitter_lifetime bool false "Emitter Lifetime"
// @param actorvisual_fx_scale_affects_radius bool false "ActorVisual FX Scale affects Radius"
// "Emitter Scale" (opts Unlocked / Locked to Object); renamed: emitter_scale is the engine input.
// @param emitter_scale_lock bool false "Emitter Scale"
// @param tube_shape curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Tube Shape"
// Spline5
// @param filled_emitter curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Filled Emitter"
// @param filled_emitter_variance float 0.0 "Filled Emitter (variance)"
// PoE opts: false "No", true "Yes".
// @param combine_with_previous_emitter bool false "Combine with Previous Emitter"
// @param along_direction int{Along,Radial,Tangential} Along "Along Direction"
// @param is_infinite bool false "Emitter Is Infinite"
// @param reverse_bones bool false "Emitter Reverse Bones"
// @status unverified-partial
void poeg_bonetubeemitter_emitter(float frame_frac, float p_seed, inout vec3 s_pos, inout vec3 e_pos, inout vec3 s_dir, inout vec2 s_emitter_uv, inout bool s_bone_on, inout uint s_bone_index, inout float s_bone_frac, inout vec3 e_vel, float em_seed, float synced_rand, uint group_member, uint group_index, uint group_size, float node_id_hash1, float node_id_hash2, float node_id_hash3, float node_id_hash4, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, float emitter_time, float emitter_prev_time, float emitter_duration, float delta_time, vec3 actor_visual_size, sampler2D bone_data, uint bone_count, vec2 start_offset, bool randomness_type, vec2 end_offset, float spline_strength, sampler2D radius, float radius_variance, bool emitter_lifetime, bool actorvisual_fx_scale_affects_radius, bool emitter_scale_lock, sampler2D tube_shape, sampler2D filled_emitter, float filled_emitter_variance, bool combine_with_previous_emitter, int along_direction, bool is_infinite, bool reverse_bones) {
	// TODO(port): emitter bones (GetEmitterBoneGroupLength, FindEmitterBoneIndex, GetEmitterBonePosition /
	// Prev) have no Godot source; they read bone_data, which a driver script would have to fill.
	float ff = frame_frac;
	float gp = poep05_groupphase(emitter_time, emitter_prev_time, emitter_duration, ff, is_infinite);
	float t = poep05_emitterlifetime(emitter_lifetime, gp, emitter_time, emitter_duration);
	float rsel = randomness_type ? poe_hashuint11(group_index) : synced_rand;
	// distance along the chain
	float glen = poep05_grouplength(bone_data, bone_count, ff);
	vec3 h5 = poe_hs(vec3(rsel, node_id_hash4, em_seed));
	float so = mix(start_offset.x, start_offset.y, h5.x) * glen;
	float eo = (glen - so) * mix(end_offset.x, end_offset.y, h5.y);
	vec3 h2 = poe_hs(vec3(p_seed, em_seed, node_id_hash1));
	float da = eo * h2.x + so;
	float dist = reverse_bones ? glen - da : da;
	uint i0;
	uint i1;
	float fr;
	poep05_findbone(bone_data, bone_count, dist, ff, i0, i1, fr);
	// Hermite spline through the four bones around the hit, current and previous frame
	vec4 nx;
	vec4 ny;
	vec4 nz;
	poe_makehermitespline(
		poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, poe_subtractuint(i0, 1u), false, 0.0), emitter_pos, emitter_rot, emitter_scale),
		poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, i0, false, 0.0), emitter_pos, emitter_rot, emitter_scale),
		poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, i1, false, 0.0), emitter_pos, emitter_rot, emitter_scale),
		poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, i1 + 1u, false, 0.0), emitter_pos, emitter_rot, emitter_scale),
		spline_strength, nx, ny, nz);
	vec4 px;
	vec4 py;
	vec4 pz;
	poe_makehermitespline(
		poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, poe_subtractuint(i0, 1u), false, 1.0), emitter_prev_pos, emitter_prev_rot, emitter_prev_scale),
		poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, i0, false, 1.0), emitter_prev_pos, emitter_prev_rot, emitter_prev_scale),
		poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, i1, false, 1.0), emitter_prev_pos, emitter_prev_rot, emitter_prev_scale),
		poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, i1 + 1u, false, 1.0), emitter_prev_pos, emitter_prev_rot, emitter_prev_scale),
		spline_strength, px, py, pz);
	vec3 hn = poe_samplehermitespline(nx, ny, nz, fr);
	vec3 hp = poe_samplehermitespline(px, py, pz, fr);
	vec3 c = mix(hn, hp, ff);
	vec3 dd = mix(poe_samplehermitesplinederivative(nx, ny, nz, fr), poe_samplehermitesplinederivative(px, py, pz, fr), ff);
	vec3 tg = dd / max(length(dd), 1e-4);
	// fallback normal: cross of the least-aligned axis with the tangent
	float ax = abs(dot(vec3(1.0, 0.0, 0.0), tg));
	float ay = abs(dot(vec3(0.0, 1.0, 0.0), tg));
	float az = abs(dot(vec3(0.0, 0.0, 1.0), tg));
	vec3 a0 = ax < ay ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
	vec3 a1 = az < min(ax, ay) ? vec3(0.0, 0.0, 1.0) : a0;
	vec3 nf = cross(a1, tg);
	// preferred normal: towards the first bone
	vec3 b0 = mix(poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, 0u, reverse_bones, 0.0), emitter_pos, emitter_rot, emitter_scale),
		poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, 0u, reverse_bones, 1.0), emitter_prev_pos, emitter_prev_rot, emitter_prev_scale), ff);
	vec3 dv = b0 - c;
	vec3 dvn = dv / max(length(dv), 1e-4);
	vec3 c2 = cross(dvn, tg);
	vec3 ns = length(c2) > 0.009999999776482582 ? c2 : nf;
	vec3 nn = ns / max(length(ns), 1e-4);
	vec3 bc = cross(tg, ns);
	vec3 bn = bc / max(length(bc), 1e-4);
	// tube radius
	vec3 h3 = poe_hs(vec3(node_id_hash2, h2.z, p_seed));
	float ang = h3.x * 6.28318530718;
	vec3 h4 = poe_hs(vec3(em_seed, rsel, node_id_hash3));
	float rs = poe_samplespline5(radius, radius_variance, t, h4.y);
	float rad = max(actorvisual_fx_scale_affects_radius ? rs * actor_visual_size.y : rs, 0.0);
	float lk0 = poe_power(abs(emitter_scale.x) * abs(emitter_scale.y) * abs(emitter_scale.z), poe_divide(1.0, 3.0));
	float lk1 = poe_power(abs(emitter_prev_scale.x) * abs(emitter_prev_scale.y) * abs(emitter_prev_scale.z), poe_divide(1.0, 3.0));
	float lks = emitter_scale_lock ? mix(lk0, lk1, ff) : 1.0;
	float fill = clamp(poe_samplespline5(filled_emitter, filled_emitter_variance, t, h4.z), 0.0, 1.0);
	float of = 1.0 - fill;
	float r = rad * lks * clamp(poe_curvetex(tube_shape, h2.x), 0.0, 1.0) * sqrt(mix(of * of, 1.0, h2.y));
	vec3 off = nn * (sin(ang) * r) + bn * (cos(ang) * r);
	float cw = poep05_combine(combine_with_previous_emitter, group_member, group_size);
	s_pos = mix(s_pos, c + off, cw);
	e_pos = mix(e_pos, mix(emitter_pos, emitter_prev_pos, ff), cw);
	vec3 dt = reverse_bones ? -tg : tg;
	vec3 rd = off / max(length(off), 1e-4);
	s_dir = mix(s_dir, poe_selectchannel3(dt, rd, cross(rd, dt), vec3(0.0), uint(along_direction)), cw);
	s_emitter_uv = mix(s_emitter_uv, vec2(h3.x, h2.x), cw);
	bool first = group_member == 0u;
	bool last = group_member == poe_subtractuint(group_size, 1u) || !combine_with_previous_emitter;
	s_bone_on = last ? true : (first ? s_bone_on : false);
	s_bone_index = last ? i0 : (first ? s_bone_index : 0u);
	s_bone_frac = last ? fr : (first ? s_bone_frac : 0.0);
	e_vel = mix(e_vel, (hn - hp) / max(1e-4, delta_time), cw);
}

// ---------------------------------------------------------------- circleemitter
// @graph gpuparticles/update/emitter/circleemitter.fxgraph
// @stage ParticlesEmitInit
// @slot in frame_frac FrameFrac
// @slot in p_seed ParticleSeed
// @slot inout s_pos SpawnPosition
// @slot inout e_pos EmitterPosition
// @slot inout e_size EmitterSize
// @slot inout s_dir SpawnDirection
// @slot inout s_vel SpawnVelocity
// @slot inout s_emitter_uv SpawnEmitterUVs
// @slot inout s_bone_on SpawnBoneEmitter
// @slot inout s_bone_index SpawnBoneIndex
// @slot inout s_bone_frac SpawnBoneFrac
// @slot inout e_vel EmitterVelocity
// @engine em_seed EmitterSeed
// @engine synced_rand SyncedRandomSeed
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// Three NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash3 NodeIDHash
// @engine node_id_hash4 NodeIDHash
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @engine emitter_time EmitterTime
// @engine emitter_prev_time EmitterPrevTime
// @engine emitter_duration EmitterDuration
// @engine delta_time DeltaTime
// @engine actor_visual_size ActorVisualSizeInformation
// Spline5
// @param cone curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Cone"
// @param cone_variance float 0.0 "Cone (variance)"
// PoE opts: false "Better Emitter Phase", true "Once".
// @param emitter_lifetime bool false "Emitter Lifetime"
// PoE opts: false "Per Emission", true "Per Group".
// @param randomness_type bool false "Randomness Type"
// @param cone_behavior int{Mirrored,Left_Aligned,Right_Aligned} Mirrored "Cone Behavior"
// Spline5; curve y is 100: the Curve resource needs max_value >= 100.
// @param radius curve 0.0,100.0,0.0,0.0;1.0,100.0,0.0,0.0 "Radius"
// @param radius_variance float 0.0 "Radius (variance)"
// @param actorvisual_fx_scale_affects_radius bool false "ActorVisual FX Scale affects Radius"
// Spline5
// @param filled_emitter curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Filled Emitter"
// @param filled_emitter_variance float 0.0 "Filled Emitter (variance)"
// Spline5
// @param shape curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Shape"
// @param shape_variance float 0.0 "Shape (variance)"
// "Emitter Scale" (opts Unlocked / Locked to Object); renamed: emitter_scale is the engine input.
// @param emitter_scale_lock bool true "Emitter Scale"
// PoE opts: false "Unlocked", true "Locked to Object".
// @param emitter_orientation bool true "Emitter Orientation"
// PoE opts: false "No", true "Yes".
// @param combine_with_previous_emitter bool false "Combine with Previous Emitter"
// @param along_direction_type int{Radial,Tangential,Orthogonal} Radial "Along Direction Type"
// Spline5
// @param emit_velocity curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Emit Velocity"
// @param emit_velocity_variance float 0.0 "Emit Velocity (variance)"
// @param emitter_velocity bool false "Emitter Velocity"
// @param is_infinite bool false "Emitter Is Infinite"
// @status unverified
void poeg_circleemitter_emitter(float frame_frac, float p_seed, inout vec3 s_pos, inout vec3 e_pos, inout vec3 e_size, inout vec3 s_dir, inout vec3 s_vel, inout vec2 s_emitter_uv, inout bool s_bone_on, inout uint s_bone_index, inout float s_bone_frac, inout vec3 e_vel, float em_seed, float synced_rand, uint group_member, uint group_index, uint group_size, float node_id_hash0, float node_id_hash3, float node_id_hash4, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, float emitter_time, float emitter_prev_time, float emitter_duration, float delta_time, vec3 actor_visual_size, sampler2D cone, float cone_variance, bool emitter_lifetime, bool randomness_type, int cone_behavior, sampler2D radius, float radius_variance, bool actorvisual_fx_scale_affects_radius, sampler2D filled_emitter, float filled_emitter_variance, sampler2D shape, float shape_variance, bool emitter_scale_lock, bool emitter_orientation, bool combine_with_previous_emitter, int along_direction_type, sampler2D emit_velocity, float emit_velocity_variance, bool emitter_velocity, bool is_infinite) {
	float ff = frame_frac;
	float gp = poep05_groupphase(emitter_time, emitter_prev_time, emitter_duration, ff, is_infinite);
	float t = poep05_emitterlifetime(emitter_lifetime, gp, emitter_time, emitter_duration);
	float rsel = randomness_type ? poe_hashuint11(group_index) : synced_rand;
	vec3 h3 = poe_hs(vec3(node_id_hash3, em_seed, rsel));
	float cs = clamp(poe_samplespline5(cone, cone_variance, t, h3.y), 0.0, 1.0);
	vec3 h0 = poe_hs(vec3(em_seed, p_seed, node_id_hash0));
	float u = (1.0 - cs) * poe_selectchannel(vec4(0.5, 0.0, 1.0, 0.0), uint(cone_behavior)) + cs * h0.x;
	float ang = 6.28318530718 * u;
	vec2 cv = vec2(cos(ang), sin(ang));
	float rs = poe_samplespline5(radius, radius_variance, t, h3.x);
	float rsl = actorvisual_fx_scale_affects_radius ? rs * actor_visual_size.y : rs;
	float rr = max(rsl, 0.0);
	float fill = clamp(poe_samplespline5(filled_emitter, filled_emitter_variance, t, h3.z), 0.0, 1.0);
	float of = 1.0 - fill;
	float sq = sqrt(mix(of * of, 1.0, h0.y));
	vec2 m1 = cv * (rr * sq);
	vec3 h4 = poe_hs(vec3(em_seed, rsel, node_id_hash4));
	vec3 v3 = vec3(m1 * max(poe_samplespline5(shape, shape_variance, u, h4.z), 0.0), 0.0);
	vec3 pn = emitter_pos + poep05_lock(v3, emitter_scale_lock, emitter_orientation, emitter_scale, emitter_rot);
	vec3 pp = emitter_prev_pos + poep05_lock(v3, emitter_scale_lock, emitter_orientation, emitter_prev_scale, emitter_prev_rot);
	float cw = poep05_combine(combine_with_previous_emitter, group_member, group_size);
	s_pos = mix(s_pos, mix(pn, pp, ff), cw);
	e_pos = mix(e_pos, mix(emitter_pos, emitter_prev_pos, ff), cw);
	vec3 rv = vec3(rsl, rsl, 0.0);
	e_size = mix(e_size, abs(mix(poep05_lock(rv, emitter_scale_lock, emitter_orientation, emitter_scale, emitter_rot), poep05_lock(rv, emitter_scale_lock, emitter_orientation, emitter_prev_scale, emitter_prev_rot), ff)), cw);
	vec2 n2 = m1 / max(length(v3), 1e-4);
	vec3 d = poe_selectchannel3(vec3(n2, 0.0), vec3(-n2.y, n2.x, 0.0), vec3(0.0, 0.0, -1.0), vec3(0.0), uint(along_direction_type));
	vec3 dn = emitter_orientation ? poe_rotatevecbyquat(d, emitter_rot) : d;
	vec3 dp = emitter_orientation ? poe_rotatevecbyquat(d, emitter_prev_rot) : d;
	s_dir = mix(s_dir, mix(dn, dp, ff), cw);
	vec2 vv = n2 * poe_samplespline5(emit_velocity, emit_velocity_variance, t, h4.y);
	vec3 vt = vec3(-vv.y, vv.x, 0.0);
	vec3 vn = poep05_lock(vt, emitter_velocity, emitter_orientation, emitter_scale, emitter_rot);
	vec3 vp = poep05_lock(vt, emitter_velocity, emitter_orientation, emitter_prev_scale, emitter_prev_rot);
	s_vel = mix(s_vel, s_vel + mix(vn, vp, ff), cw);
	s_emitter_uv = mix(s_emitter_uv, vec2(u, sq), cw);
	bool first = group_member == 0u;
	bool last = group_member == poe_subtractuint(group_size, 1u) || !combine_with_previous_emitter;
	s_bone_on = last ? false : (first ? s_bone_on : false);
	s_bone_index = last ? 0u : (first ? s_bone_index : 0u);
	s_bone_frac = last ? 0.0 : (first ? s_bone_frac : 0.0);
	e_vel = mix(e_vel, (pn - pp) / max(delta_time, 1e-4), cw);
}

// ---------------------------------------------------------------- directionalcircleemitter
// @graph gpuparticles/update/emitter/directionalcircleemitter.fxgraph
// @stage ParticlesEmitInit
// @slot in frame_frac FrameFrac
// @slot in p_seed ParticleSeed
// @slot inout s_pos SpawnPosition
// @slot inout e_pos EmitterPosition
// @slot inout e_size EmitterSize
// @slot inout s_dir SpawnDirection
// @slot inout s_emitter_uv SpawnEmitterUVs
// @slot inout s_bone_on SpawnBoneEmitter
// @slot inout s_bone_index SpawnBoneIndex
// @slot inout s_bone_frac SpawnBoneFrac
// @slot inout e_vel EmitterVelocity
// @engine em_seed EmitterSeed
// @engine synced_rand SyncedRandomSeed
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// Three NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @engine emitter_time EmitterTime
// @engine emitter_prev_time EmitterPrevTime
// @engine emitter_duration EmitterDuration
// @engine emitter_particle_count EmitterParticleCount
// @engine delta_time DeltaTime
// @engine actor_visual_size ActorVisualSizeInformation
// @param duration int{Emitter_Duration_(_or_Period_),Override,Instant} Emitter_Duration_(_or_Period_) "Duration"
// @param duration_override vec2 1.0,1.0 "Duration Override"
// PoE opts: false "Per Emission", true "Per Group".
// @param randomness_type bool false "Randomness Type"
// @param emit_pattern_direction int{Forward,Backward,Back_and_Forth} Forward "Emit Pattern Direction"
// Spline5
// @param cone curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Cone"
// @param cone_variance float 0.0 "Cone (variance)"
// @param cone_behavior int{Mirrored,Left_Aligned,Right_Aligned} Mirrored "Cone Behavior"
// Spline5; curve y is 100: the Curve resource needs max_value >= 100.
// @param radius curve 0.0,100.0,0.0,0.0;1.0,100.0,0.0,0.0 "Radius"
// @param radius_variance float 0.0 "Radius (variance)"
// @param actorvisual_fx_scale_affects_radius bool false "ActorVisual FX Scale affects Radius"
// Spline5
// @param filled_emitter curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Filled Emitter"
// @param filled_emitter_variance float 0.0 "Filled Emitter (variance)"
// @param fill_spiral_count float 0.0 "Fill Spiral Count"
// Spline5
// @param shape curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Shape"
// @param shape_variance float 0.0 "Shape (variance)"
// "Emitter Scale" (opts Unlocked / Locked to Object); renamed: emitter_scale is the engine input.
// @param emitter_scale_lock bool true "Emitter Scale"
// PoE opts: false "Unlocked", true "Locked to Object".
// @param emitter_orientation bool true "Emitter Orientation"
// PoE opts: false "No", true "Yes".
// @param combine_with_previous_emitter bool false "Combine with Previous Emitter"
// @param along_direction_type int{Radial,Tangential,Orthogonal} Radial "Along Direction Type"
// @param is_infinite bool false "Emitter Is Infinite"
// @status unverified
void poeg_directionalcircleemitter(float frame_frac, float p_seed, inout vec3 s_pos, inout vec3 e_pos, inout vec3 e_size, inout vec3 s_dir, inout vec2 s_emitter_uv, inout bool s_bone_on, inout uint s_bone_index, inout float s_bone_frac, inout vec3 e_vel, float em_seed, float synced_rand, uint group_member, uint group_index, uint group_size, float node_id_hash0, float node_id_hash1, float node_id_hash2, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, float emitter_time, float emitter_prev_time, float emitter_duration, uint emitter_particle_count, float delta_time, vec3 actor_visual_size, int duration, vec2 duration_override, bool randomness_type, int emit_pattern_direction, sampler2D cone, float cone_variance, int cone_behavior, sampler2D radius, float radius_variance, bool actorvisual_fx_scale_affects_radius, sampler2D filled_emitter, float filled_emitter_variance, float fill_spiral_count, sampler2D shape, float shape_variance, bool emitter_scale_lock, bool emitter_orientation, bool combine_with_previous_emitter, int along_direction_type, bool is_infinite) {
	float ff = frame_frac;
	float ph = poep05_groupphase(emitter_time, emitter_prev_time, emitter_duration, ff, is_infinite);
	float rsel = randomness_type ? poe_hashuint11(group_index) : synced_rand;
	// emit pattern position
	uint dtp = uint(duration);
	float tm = mix(emitter_time, emitter_prev_time, ff);
	float xin = dtp == 2u ? float(group_index) : tm;
	vec3 h0 = poe_hs(vec3(em_seed, rsel, node_id_hash0));
	float dur = poe_selectchannel(vec4(emitter_duration, mix(duration_override.x, duration_override.y, h0.z), float(poe_divideuint(emitter_particle_count, group_size)), 0.0), dtp);
	float x = poe_divide(xin, dur);
	float f = fract(x);
	float fx = floor(x);
	bool bf = abs(floor(fx * 0.5) * 2.0 - fx) < 0.5;
	bool flip = poep05_selectflag(false, true, bf, false, uint(emit_pattern_direction));
	float pf = flip ? 1.0 - f : f;
	float cs = clamp(poe_samplespline5(cone, cone_variance, ph, h0.y), 0.0, 1.0);
	float u = pf * cs + (1.0 - cs) * poe_selectchannel(vec4(0.5, 0.0, 1.0, 0.0), uint(cone_behavior));
	float ang = 6.28318530718 * u;
	vec2 cv = vec2(cos(ang), sin(ang));
	// radius and fill spiral
	vec3 h1 = poe_hs(vec3(rsel, node_id_hash1, em_seed));
	float rs = poe_samplespline5(radius, radius_variance, ph, h1.z);
	float rr0 = max(actorvisual_fx_scale_affects_radius ? rs * actor_visual_size.y : rs, 0.0);
	float fill = clamp(poe_samplespline5(filled_emitter, filled_emitter_variance, ph, h1.y), 0.0, 1.0);
	float sa = abs(fill_spiral_count);
	float fs = fract(poe_divide(x, max(sa, 1e-4)));
	float sf = fill_spiral_count > 0.0 ? 1.0 - fs : fs;
	vec3 h2 = poe_hs(vec3(em_seed, node_id_hash2, p_seed));
	float alpha = sa < 1e-4 ? h2.x : sf;
	float of = 1.0 - fill;
	float sq = sqrt(mix(of * of, 1.0, alpha));
	float rr = rr0 * sq;
	vec3 v3 = vec3(cv * (rr * max(poe_samplespline5(shape, shape_variance, u, h0.x), 0.0)), 0.0);
	vec3 pn = emitter_pos + poep05_lock(v3, emitter_scale_lock, emitter_orientation, emitter_scale, emitter_rot);
	vec3 pp = emitter_prev_pos + poep05_lock(v3, emitter_scale_lock, emitter_orientation, emitter_prev_scale, emitter_prev_rot);
	float cw = poep05_combine(combine_with_previous_emitter, group_member, group_size);
	s_pos = mix(s_pos, mix(pn, pp, ff), cw);
	e_pos = mix(e_pos, mix(emitter_pos, emitter_prev_pos, ff), cw);
	vec3 rv = vec3(rr, rr, 0.0);
	e_size = mix(e_size, mix(poep05_lock(rv, emitter_scale_lock, emitter_orientation, emitter_scale, emitter_rot), poep05_lock(rv, emitter_scale_lock, emitter_orientation, emitter_prev_scale, emitter_prev_rot), ff), cw);
	vec3 tang = vec3(-cv.y, cv.x, 0.0);
	vec3 d = poe_selectchannel3(vec3(cv, 0.0), flip ? -tang : tang, vec3(0.0, 0.0, -1.0), vec3(0.0), uint(along_direction_type));
	vec3 dn = emitter_orientation ? poe_rotatevecbyquat(d, emitter_rot) : d;
	vec3 dp = emitter_orientation ? poe_rotatevecbyquat(d, emitter_prev_rot) : d;
	s_dir = mix(s_dir, mix(dn, dp, ff), cw);
	s_emitter_uv = mix(s_emitter_uv, vec2(u, sq), cw);
	bool first = group_member == 0u;
	bool last = group_member == poe_subtractuint(group_size, 1u) || !combine_with_previous_emitter;
	s_bone_on = last ? false : (first ? s_bone_on : false);
	s_bone_index = last ? 0u : (first ? s_bone_index : 0u);
	s_bone_frac = last ? 0.0 : (first ? s_bone_frac : 0.0);
	e_vel = mix(e_vel, (pn - pp) / max(delta_time, 1e-4), cw);
}

// ---------------------------------------------------------------- pointemitter
// @graph gpuparticles/update/emitter/pointemitter.fxgraph
// @stage ParticlesEmitInit
// @slot in frame_frac FrameFrac
// @slot out s_pos SpawnPosition
// @slot out e_pos EmitterPosition
// @slot out s_dir SpawnDirection
// @slot out s_bone_on SpawnBoneEmitter
// @slot out s_bone_index SpawnBoneIndex
// @slot out s_bone_frac SpawnBoneFrac
// @slot out e_vel EmitterVelocity
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine delta_time DeltaTime
// @param position_paremeter_type int{Object,Dynamic,EPK} Object "Position Paremeter Type"
// @param default_along_axis vec3 0.0,0.0,-1.0 "Default Along Axis"
// @param along_direction_parameter_type int{Default_(Axis),Dynamic,EPK} Default_(Axis) "Along Direction Parameter Type"
// DynamicFloat3 and EpkFloat3 share the PoE name pointEmitter_Pos (and pointEmitter_Dir); one param each:
// @param pointemitter_pos_dynamic vec3 0.0,0.0,0.0 "pointEmitter_Pos (Dynamic)"
// @param pointemitter_pos_epk vec3 0.0,0.0,0.0 "pointEmitter_Pos (EPK)"
// @param pointemitter_dir_dynamic vec3 0.0,0.0,0.0 "pointEmitter_Dir (Dynamic)"
// @param pointemitter_dir_epk vec3 0.0,0.0,0.0 "pointEmitter_Dir (EPK)"
// @status unverified
void poeg_pointemitter(float frame_frac, out vec3 s_pos, out vec3 e_pos, out vec3 s_dir, out bool s_bone_on, out uint s_bone_index, out float s_bone_frac, out vec3 e_vel, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_prev_pos, vec4 emitter_prev_rot, float delta_time, int position_paremeter_type, vec3 default_along_axis, int along_direction_parameter_type, vec3 pointemitter_pos_dynamic, vec3 pointemitter_pos_epk, vec3 pointemitter_dir_dynamic, vec3 pointemitter_dir_epk) {
	// (FrameFrac and PositionOnShape are written back unchanged in PoE.)
	vec3 pos = poe_selectchannel3(mix(emitter_pos, emitter_prev_pos, frame_frac), pointemitter_pos_dynamic, pointemitter_pos_epk, vec3(0.0), uint(position_paremeter_type));
	s_pos = pos;
	e_pos = pos;
	vec3 ax = mix(poe_rotatevecbyquat(default_along_axis, emitter_rot), poe_rotatevecbyquat(default_along_axis, emitter_prev_rot), frame_frac);
	s_dir = poe_selectchannel3(ax, pointemitter_dir_dynamic, pointemitter_dir_epk, vec3(0.0), uint(along_direction_parameter_type));
	s_bone_on = false;
	s_bone_index = 0u;
	s_bone_frac = 0.0;
	e_vel = (emitter_pos - emitter_prev_pos) / max(1e-4, delta_time);
}

// ---------------------------------------------------------------- sphereemitter
// @graph gpuparticles/update/emitter/sphereemitter.fxgraph
// @stage ParticlesEmitInit
// @slot in frame_frac FrameFrac
// @slot in p_seed ParticleSeed
// @slot inout s_pos SpawnPosition
// @slot inout e_pos EmitterPosition
// @slot inout e_size EmitterSize
// @slot inout s_dir SpawnDirection
// @slot inout s_emitter_uv SpawnEmitterUVs
// @slot inout s_bone_on SpawnBoneEmitter
// @slot inout s_bone_index SpawnBoneIndex
// @slot inout s_bone_frac SpawnBoneFrac
// @slot inout e_vel EmitterVelocity
// @engine em_seed EmitterSeed
// @engine synced_rand SyncedRandomSeed
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// Four NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine node_id_hash3 NodeIDHash
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @engine emitter_time EmitterTime
// @engine emitter_prev_time EmitterPrevTime
// @engine emitter_duration EmitterDuration
// @engine delta_time DeltaTime
// @engine actor_visual_size ActorVisualSizeInformation
// Spline5
// @param cone curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Cone"
// @param cone_variance float 0.0 "Cone (variance)"
// PoE opts: false "Better Emitter Phase", true "Once".
// @param emitter_lifetime bool false "Emitter Lifetime"
// @param cone_behavior int{Mirrored,Left_Aligned,Right_Aligned} Mirrored "Cone Behavior"
// Spline5
// @param ring_height curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Ring Height"
// @param ring_height_variance float 0.0 "Ring Height (variance)"
// @param ring_behaviour int{Center,Top,Bottom,Center_Inverse} Center "Ring Behaviour"
// Spline5
// @param filled_emitter curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Filled Emitter"
// @param filled_emitter_variance float 0.0 "Filled Emitter (variance)"
// Spline5; curve y is 100: the Curve resource needs max_value >= 100.
// @param radius curve 0.0,100.0,0.0,0.0;1.0,100.0,0.0,0.0 "Radius"
// @param radius_variance float 0.0 "Radius (variance)"
// PoE opts: false "Per Emission", true "Per Group".
// @param randomness_type bool false "Randomness Type"
// @param actorvisual_fx_scale_affects_radius bool false "ActorVisual FX Scale affects Radius"
// PoE opts: false "Unlocked", true "Locked to Object".
// @param emitter_orientation bool true "Emitter Orientation"
// "Emitter Scale" (opts Unlocked / Locked to Object); renamed: emitter_scale is the engine input.
// @param emitter_scale_lock bool true "Emitter Scale"
// PoE opts: false "No", true "Yes".
// @param combine_with_previous_emitter bool false "Combine with Previous Emitter"
// @param is_infinite bool false "Emitter Is Infinite"
// @status unverified
void poeg_sphereemitter_emitter(float frame_frac, float p_seed, inout vec3 s_pos, inout vec3 e_pos, inout vec3 e_size, inout vec3 s_dir, inout vec2 s_emitter_uv, inout bool s_bone_on, inout uint s_bone_index, inout float s_bone_frac, inout vec3 e_vel, float em_seed, float synced_rand, uint group_member, uint group_index, uint group_size, float node_id_hash0, float node_id_hash1, float node_id_hash2, float node_id_hash3, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, float emitter_time, float emitter_prev_time, float emitter_duration, float delta_time, vec3 actor_visual_size, sampler2D cone, float cone_variance, bool emitter_lifetime, int cone_behavior, sampler2D ring_height, float ring_height_variance, int ring_behaviour, sampler2D filled_emitter, float filled_emitter_variance, sampler2D radius, float radius_variance, bool randomness_type, bool actorvisual_fx_scale_affects_radius, bool emitter_orientation, bool emitter_scale_lock, bool combine_with_previous_emitter, bool is_infinite) {
	float ff = frame_frac;
	float gp = poep05_groupphase(emitter_time, emitter_prev_time, emitter_duration, ff, is_infinite);
	float t = poep05_emitterlifetime(emitter_lifetime, gp, emitter_time, emitter_duration);
	float rsel = randomness_type ? poe_hashuint11(group_index) : synced_rand;
	vec3 h0 = poe_hs(vec3(em_seed, p_seed, node_id_hash1));
	vec3 h1 = poe_hs(vec3(node_id_hash0, h0.x, p_seed));
	float cs = clamp(poe_samplespline5(cone, cone_variance, t, h1.x), 0.0, 1.0);
	float u = (1.0 - cs) * poe_selectchannel(vec4(0.5, 0.0, 1.0, 0.0), uint(cone_behavior)) + cs * h1.y;
	float ang = 6.28318530718 * u;
	vec3 h2 = poe_hs(vec3(p_seed, h1.z, node_id_hash2));
	float rh = clamp(poe_samplespline5(ring_height, ring_height_variance, t, h2.y), 0.0, 1.0);
	float d = h0.y;
	float m18 = (d - 0.5) * rh;
	float ring = poe_selectchannel(vec4(m18 + 0.5, d * rh, 1.0 - (1.0 - d) * rh, fract(m18 + 1.0)), uint(ring_behaviour));
	float z = (ring - 0.5) * 2.0;
	float sz = sqrt(clamp(1.0 - z * z, 0.0, 1.0));
	vec3 dir3 = vec3(cos(ang) * sz, sin(ang) * sz, z);
	float fill = clamp(poe_samplespline5(filled_emitter, filled_emitter_variance, t, h2.z), 0.0, 1.0);
	float of = 1.0 - fill;
	float k = poe_power(mix(of * of * of, 1.0, h0.z), 0.3333333432674408);
	vec3 h3 = poe_hs(vec3(rsel, em_seed, node_id_hash3));
	float rm = max(poe_samplespline5(radius, radius_variance, t, h3.z), 0.0);
	float rr = actorvisual_fx_scale_affects_radius ? rm * actor_visual_size.y : rm;
	vec4 rq = emitter_orientation ? emitter_rot : vec4(0.0, 0.0, 0.0, 1.0);
	vec4 rqp = emitter_orientation ? emitter_prev_rot : vec4(0.0, 0.0, 0.0, 1.0);
	vec3 sc = emitter_scale_lock ? emitter_scale : vec3(1.0);
	vec3 scp = emitter_scale_lock ? emitter_prev_scale : vec3(1.0);
	vec3 pn = poe_transformfromdecomposed(dir3 * (k * rr), emitter_pos, rq, sc);
	vec3 pp = poe_transformfromdecomposed(dir3 * (k * rr), emitter_prev_pos, rqp, scp);
	float cw = poep05_combine(combine_with_previous_emitter, group_member, group_size);
	s_pos = mix(s_pos, mix(pn, pp, ff), cw);
	e_pos = mix(e_pos, mix(poe_transformfromdecomposed(vec3(0.0), emitter_pos, rq, sc), poe_transformfromdecomposed(vec3(0.0), emitter_prev_pos, rqp, scp), ff), cw);
	e_size = mix(e_size, abs(mix(vec3(rr) * sc, vec3(rr) * scp, ff)), cw);
	vec3 dv = pn - emitter_pos;
	s_dir = mix(s_dir, dv / max(length(dv), 1e-4), cw);
	s_emitter_uv = mix(s_emitter_uv, vec2(u, ring), cw);
	bool first = group_member == 0u;
	bool last = group_member == poe_subtractuint(group_size, 1u) || !combine_with_previous_emitter;
	s_bone_on = last ? false : (first ? s_bone_on : false);
	s_bone_index = last ? 0u : (first ? s_bone_index : 0u);
	s_bone_frac = last ? 0.0 : (first ? s_bone_frac : 0.0);
	e_vel = mix(e_vel, (pn - pp) / max(1e-4, delta_time), cw);
}

// ---------------------------------------------------------------- emittergroundblocking
// @graph gpuparticles/update/emittergroundblocking.fxgraph
// @stage ParticlesEmit
// @slot inout s_pos SpawnPosition
// @slot inout e_pos EmitterPosition
// @slot in e_size EmitterSize
// TerrainHeightMap .projected_world_pos sampled at the EmitterPosition slot:
// @engine terrain_pos TerrainPosition
// @param clip_offset float 0.0 "Clip Offset"
// @param fixed_offset float 0.0 "Fixed Offset"
// @status unverified-partial
void poeg_emittergroundblocking(inout vec3 s_pos, inout vec3 e_pos, vec3 e_size, vec3 terrain_pos, float clip_offset, float fixed_offset) {
	// TODO(port): TerrainHeightMap has no Godot source here; the driver supplies the ground point under
	// the emitter position as terrain_pos.
	float dz = min((terrain_pos - e_pos).z - (mix(e_size.z, -e_size.z, clip_offset) + fixed_offset), 0.0);
	vec3 d = vec3(0.0, 0.0, dz);
	s_pos += d;
	e_pos += d;
}

// ---------------------------------------------------------------- emitteroffsetlocal
// @graph gpuparticles/update/emitteroffsetlocal.fxgraph
// @stage ParticlesEmit
// @slot in frame_frac FrameFrac
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_seed ParticleSeed
// @slot inout s_pos SpawnPosition
// @slot inout e_pos EmitterPosition
// @slot inout e_size EmitterSize
// @slot inout s_dir SpawnDirection
// @slot inout s_vel SpawnVelocity
// @slot inout s_ang_vel SpawnAngularVelocity
// @slot inout s_rot SpawnRotation
// @engine em_seed EmitterSeed
// @engine synced_rand SyncedRandomSeed
// @engine group_index GroupIndex
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash4 NodeIDHash
// @engine node_id_hash5 NodeIDHash
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @param rotation_y vec2 0.0,0.0 "Rotation Y"
// @param randomness_type int{Per_Emission,Per_Group,Per_Object,Per_Particle} Per_Emission "Randomness Type"
// @param rotation_x vec2 0.0,0.0 "Rotation X"
// @param rotation_z vec2 0.0,0.0 "Rotation Z"
// @param offset_x vec2 0.0,0.0 "Offset X"
// @param offset_y vec2 0.0,0.0 "Offset Y"
// @param offset_z vec2 0.0,0.0 "Offset Z"
// PoE opts: false "Unlocked", true "Locked to Object".
// @param offset_scale bool true "Offset Scale"
// @param rotate_offset bool false "Rotate Offset"
// @status unverified
void poeg_emitteroffsetlocal(float frame_frac, uint p_phase_index, float p_seed, inout vec3 s_pos, inout vec3 e_pos, inout vec3 e_size, inout vec3 s_dir, inout vec3 s_vel, inout vec3 s_ang_vel, inout vec4 s_rot, float em_seed, float synced_rand, uint group_index, float node_id_hash4, float node_id_hash5, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, vec2 rotation_y, int randomness_type, vec2 rotation_x, vec2 rotation_z, vec2 offset_x, vec2 offset_y, vec2 offset_z, bool offset_scale, bool rotate_offset) {
	float ff = frame_frac;
	uint rt = uint(randomness_type);
	float sf = rt == 1u ? node_id_hash5 + poe_hashuint11(p_phase_index) : node_id_hash5;
	float sc = poe_selectchannel(vec4(node_id_hash4, float(group_index), synced_rand, p_seed), rt);
	vec3 h4 = poe_hs(vec3(sf, sc, em_seed));
	float ay = mix(rotation_y.x, rotation_y.y, h4.x);
	float ax = mix(rotation_x.x, rotation_x.y, h4.y);
	float az = mix(rotation_z.x, rotation_z.y, h4.z);
	vec4 q = poe_qmul(poe_qmul(poe_makequat(poe_rotatevecbyquat(vec3(0.0, 1.0, 0.0), emitter_rot), ay), poe_makequat(poe_rotatevecbyquat(vec3(1.0, 0.0, 0.0), emitter_rot), ax)), poe_makequat(poe_rotatevecbyquat(vec3(0.0, 0.0, -1.0), emitter_rot), az));
	vec4 qp = poe_qmul(poe_qmul(poe_makequat(poe_rotatevecbyquat(vec3(0.0, 1.0, 0.0), emitter_prev_rot), ay), poe_makequat(poe_rotatevecbyquat(vec3(1.0, 0.0, 0.0), emitter_prev_rot), ax)), poe_makequat(poe_rotatevecbyquat(vec3(0.0, 0.0, -1.0), emitter_prev_rot), az));
	vec3 pos = mix(poe_rotatevecbyquat(s_pos - emitter_pos, q) + emitter_pos, poe_rotatevecbyquat(s_pos - emitter_prev_pos, qp) + emitter_prev_pos, ff);
	vec3 h5 = poe_hs(vec3(em_seed, sf, sc));
	vec3 off = vec3(mix(offset_x.x, offset_x.y, h5.z), mix(offset_y.x, offset_y.y, h5.y), mix(offset_z.x, offset_z.y, h5.x));
	vec3 offs = off * (offset_scale ? emitter_scale : vec3(1.0));
	vec3 offsp = off * (offset_scale ? emitter_prev_scale : vec3(1.0));
	vec3 ro = mix(poe_rotatevecbyquat(offs, rotate_offset ? poe_qmul(q, emitter_rot) : emitter_rot), poe_rotatevecbyquat(offsp, rotate_offset ? poe_qmul(qp, emitter_prev_rot) : emitter_prev_rot), ff);
	s_pos = pos + ro;
	e_pos += ro;
	e_size = abs(mix(poe_rotatevecbyquat(e_size, q), poe_rotatevecbyquat(e_size, qp), ff));
	s_dir = mix(poe_rotatevecbyquat(s_dir, q), poe_rotatevecbyquat(s_dir, qp), ff);
	s_vel = mix(poe_rotatevecbyquat(s_vel, q), poe_rotatevecbyquat(s_vel, qp), ff);
	s_ang_vel = mix(poe_rotatevecbyquat(s_ang_vel, q), poe_rotatevecbyquat(s_ang_vel, qp), ff);
	s_rot = poe_quatslerp(poe_qmul(q, s_rot), poe_qmul(qp, s_rot), ff);
}

// ---------------------------------------------------------------- emitteroffsettobone
// @graph gpuparticles/update/emitteroffsettobone.fxgraph
// @stage ParticlesEmit
// @slot in frame_frac FrameFrac
// @slot inout s_pos SpawnPosition
// @slot inout e_pos EmitterPosition
// @engine em_seed EmitterSeed
// @engine synced_rand SyncedRandomSeed
// @engine group_index GroupIndex
// ParticleEmitterShapeTransform (bone_emitter = true) reads the emitter transform and its bones:
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @engine bone_data EmitterBoneData
// @engine bone_count EmitterBoneCount
// ConstantUInt
// @param target_bone int 0 "Target Bone"
// @param bone_lerp vec2 0.0,0.0 "Bone Lerp"
// PoE opts: false "Per Emission", true "Per Group".
// @param randomness_type bool false "Randomness Type"
// @param reverse_bones bool false "Emitter Reverse Bones"
// @status unverified-partial
void poeg_emitteroffsettobone(float frame_frac, inout vec3 s_pos, inout vec3 e_pos, float em_seed, float synced_rand, uint group_index, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, sampler2D bone_data, uint bone_count, int target_bone, vec2 bone_lerp, bool randomness_type, bool reverse_bones) {
	// TODO(port): emitter bones have no Godot source; ParticleEmitterShapeTransform reads bone_data,
	// which a driver script would have to fill.
	float sel = randomness_type ? poe_hashuint11(group_index) : synced_rand;
	vec3 h = poe_hs(vec3(0.0, sel, em_seed)); // pos.x unconnected in PoE
	float fr = mix(bone_lerp.x, bone_lerp.y, h.z);
	uint bi = uint(max(target_bone, 0));
	vec3 r0 = mix(poep05_boneatindex(bone_data, bone_count, bi, reverse_bones, 0.0), poep05_boneatindex(bone_data, bone_count, bi + 1u, reverse_bones, 0.0), fr);
	vec3 r1 = mix(poep05_boneatindex(bone_data, bone_count, bi, reverse_bones, 1.0), poep05_boneatindex(bone_data, bone_count, bi + 1u, reverse_bones, 1.0), fr);
	vec3 tr = emitter_pos + poe_rotatevecbyquat(r0 * emitter_scale, emitter_rot);
	vec3 tl = emitter_prev_pos + poe_rotatevecbyquat(r1 * emitter_prev_scale, emitter_prev_rot);
	vec3 off = mix(tr, tl, frame_frac) - e_pos;
	s_pos = off + s_pos;
	e_pos = off + e_pos;
}

// ---------------------------------------------------------------- emitteroffsetworld
// @graph gpuparticles/update/emitteroffsetworld.fxgraph
// @stage ParticlesEmit
// @slot in frame_frac FrameFrac
// @slot inout s_pos SpawnPosition
// @slot inout e_pos EmitterPosition
// @slot inout e_size EmitterSize
// @slot inout s_dir SpawnDirection
// @slot inout s_vel SpawnVelocity
// @slot inout s_ang_vel SpawnAngularVelocity
// @slot inout s_rot SpawnRotation
// @engine em_seed EmitterSeed
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine emitter_pos EmitterTranslation
// @engine emitter_prev_pos EmitterLastTranslation
// @param rotation_y vec2 0.0,0.0 "Rotation Y"
// @param rotation_x vec2 0.0,0.0 "Rotation X"
// @param rotation_z vec2 0.0,0.0 "Rotation Z"
// @param offset_x vec2 0.0,0.0 "Offset X"
// @param offset_y vec2 0.0,0.0 "Offset Y"
// @param offset_z vec2 0.0,0.0 "Offset Z"
// @param rotate_offset bool false "Rotate Offset"
// @status unverified
void poeg_emitteroffsetworld(float frame_frac, inout vec3 s_pos, inout vec3 e_pos, inout vec3 e_size, inout vec3 s_dir, inout vec3 s_vel, inout vec3 s_ang_vel, inout vec4 s_rot, float em_seed, float node_id_hash0, float node_id_hash1, vec3 emitter_pos, vec3 emitter_prev_pos, vec2 rotation_y, vec2 rotation_x, vec2 rotation_z, vec2 offset_x, vec2 offset_y, vec2 offset_z, bool rotate_offset) {
	vec3 h0 = poe_hs(vec3(node_id_hash0, em_seed, node_id_hash1));
	vec4 qy = poe_makequat(vec3(0.0, 1.0, 0.0), mix(rotation_y.x, rotation_y.y, h0.y));
	vec4 qx = poe_makequat(vec3(1.0, 0.0, 0.0), mix(rotation_x.x, rotation_x.y, h0.x));
	vec4 qz = poe_makequat(vec3(0.0, 0.0, -1.0), mix(rotation_z.x, rotation_z.y, h0.z));
	vec4 q = poe_qmul(poe_qmul(qy, qx), qz);
	vec3 pos = mix(poe_rotatevecbyquat(s_pos - emitter_pos, q) + emitter_pos, poe_rotatevecbyquat(s_pos - emitter_prev_pos, q) + emitter_prev_pos, frame_frac);
	vec3 h1 = poe_hs(vec3(node_id_hash1, node_id_hash0, em_seed));
	vec3 off = vec3(mix(offset_x.x, offset_x.y, h1.x), mix(offset_y.x, offset_y.y, h1.y), mix(offset_z.x, offset_z.y, h1.z));
	vec3 ro = poe_rotatevecbyquat(off, rotate_offset ? q : vec4(0.0, 0.0, 0.0, 1.0));
	s_pos = pos + ro;
	e_pos += ro;
	e_size = abs(poe_rotatevecbyquat(e_size, q));
	s_dir = poe_rotatevecbyquat(s_dir, q);
	s_vel = poe_rotatevecbyquat(s_vel, q);
	s_ang_vel = poe_rotatevecbyquat(s_ang_vel, q);
	s_rot = poe_qmul(q, s_rot);
}

// ---------------------------------------------------------------- tileground_tospawnemitteruvs
// @graph gpuparticles/update/emitteruvs/tileground_tospawnemitteruvs.fxgraph
// @stage ParticlesEmitCalc
// @slot in p_group_vtx VertexGroupID
// @slot in s_pos SpawnPosition
// @slot in s_rot SpawnRotation
// @slot out s_color SpawnColor
// @slot out s_emitter_uv SpawnEmitterUVs
// GetVertexGroupBindingPose(VertexGroupID) .rotation:
// @engine binding_rot VertexGroupBindingRotation
// @engine tile_ground_tiling TileGroundTiling
// @engine ground_scalemove_uv GroundScaleMoveUV
// @status unverified-partial
void poeg_tileground_tospawnemitteruvs(uint p_group_vtx, vec3 s_pos, vec4 s_rot, out vec4 s_color, out vec2 s_emitter_uv, vec4 binding_rot, vec2 tile_ground_tiling, vec4 ground_scalemove_uv) {
	// TODO(port): GetVertexGroupBindingPose (vertex-group binding pose for p_group_vtx) has no Godot
	// source; the driver supplies that pose's rotation as binding_rot.
	s_color = poe_qmul(s_rot, poe_inversequat(binding_rot));
	s_emitter_uv = poe_tilegrounduvs(s_pos, false, tile_ground_tiling, ground_scalemove_uv);
}

// ---------------------------------------------------------------- emitvelocityalong
// @graph gpuparticles/update/emitvelocityalong.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot in s_dir SpawnDirection
// @slot inout s_vel SpawnVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine node_id_hash NodeIDHash
// @engine emitter_scale EmitterScale
// @engine group_member GroupMember
// Spline5
// @param velocity curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Velocity"
// @param velocity_variance float 0.0 "Velocity (variance)"
// Spline5
// @param cone_size curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Cone Size"
// @param cone_size_variance float 0.0 "Cone Size (variance)"
// PoE opts: false "Unlocked", true "Locked to Object Scale".
// @param velocity_lock bool false "Velocity Lock"
// PoE opts: false "Lead Only", true "Full Group".
// @param group_behavior bool false "Group Behavior"
// @status unverified
void poeg_emitvelocityalong(float p_seed, vec3 s_dir, inout vec3 s_vel, float em_seed, float em_phase, float node_id_hash, vec3 emitter_scale, uint group_member, sampler2D velocity, float velocity_variance, sampler2D cone_size, float cone_size_variance, bool velocity_lock, bool group_behavior) {
	vec3 h = poe_hs(vec3(p_seed, node_id_hash, em_seed));
	float sp = poe_samplespline5(velocity, velocity_variance, em_phase, h.z);
	float cone = poe_samplespline5(cone_size, cone_size_variance, em_phase, em_seed);
	vec3 v = poe_randomdirectionincone(s_dir * sp, cone, h.xy);
	float lk = poe_power(abs(emitter_scale.x) * abs(emitter_scale.y) * abs(emitter_scale.z), poe_divide(1.0, 3.0));
	vec3 vs = velocity_lock ? v * lk : v;
	s_vel = (group_member == 0u || group_behavior) ? s_vel + vs : s_vel;
}

// ---------------------------------------------------------------- emitvelocitylocalxyz
// @graph gpuparticles/update/emitvelocitylocalxyz.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot inout s_vel SpawnVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine group_member GroupMember
// Spline5
// @param x curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "X"
// @param x_variance float 0.0 "X (variance)"
// Spline5
// @param y curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Y"
// @param y_variance float 0.0 "Y (variance)"
// Spline5
// @param z curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Z"
// @param z_variance float 0.0 "Z (variance)"
// Spline5
// @param cone_size curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Cone Size"
// @param cone_size_variance float 0.0 "Cone Size (variance)"
// PoE opts: false "Lead Only", true "Full Group".
// @param group_behavior bool false "Group Behavior"
// @status unverified
void poeg_emitvelocitylocalxyz(float p_seed, inout vec3 s_vel, float em_seed, float em_phase, float node_id_hash0, float node_id_hash1, vec4 emitter_rot, vec3 emitter_scale, uint group_member, sampler2D x, float x_variance, sampler2D y, float y_variance, sampler2D z, float z_variance, sampler2D cone_size, float cone_size_variance, bool group_behavior) {
	vec3 h1 = poe_hs(vec3(em_seed, p_seed, node_id_hash1));
	vec3 d = vec3(poe_samplespline5(x, x_variance, em_phase, h1.x), poe_samplespline5(y, y_variance, em_phase, h1.y), poe_samplespline5(z, z_variance, em_phase, h1.z));
	vec3 h0 = poe_hs(vec3(p_seed, node_id_hash0, em_seed));
	float cone = poe_samplespline5(cone_size, cone_size_variance, em_phase, h0.z);
	vec3 v = poe_rotatevecbyquat(poe_randomdirectionincone(d, cone, h0.xy) * emitter_scale, emitter_rot);
	s_vel = (group_member == 0u || group_behavior) ? s_vel + v : s_vel;
}

// ---------------------------------------------------------------- emitvelocitymultiplier
// @graph gpuparticles/update/emitvelocitymultiplier.fxgraph
// @stage ParticlesEmit
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_seed ParticleSeed
// @slot inout s_vel SpawnVelocity
// @engine em_seed EmitterSeed
// @engine synced_rand SyncedRandomSeed
// @engine group_index GroupIndex
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @param velocity_multiplier vec2 1.0,1.0 "Velocity Multiplier"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group,Per_Object} Per_Particle "Randomness Type"
// @status unverified
void poeg_emitvelocitymultiplier(uint p_phase_index, float p_seed, inout vec3 s_vel, float em_seed, float synced_rand, uint group_index, float node_id_hash1, float node_id_hash2, vec2 velocity_multiplier, int randomness_type) {
	uint rt = uint(randomness_type);
	float sel = poe_selectchannel(vec4(p_seed, node_id_hash1, float(group_index), synced_rand), rt);
	float zz = rt == 2u ? node_id_hash2 + poe_hashuint11(p_phase_index) : node_id_hash2;
	vec3 h = poe_hs(vec3(sel, em_seed, zz));
	s_vel = s_vel * mix(velocity_multiplier.x, velocity_multiplier.y, h.y);
}

// ---------------------------------------------------------------- emitvelocityrandom
// @graph gpuparticles/update/emitvelocityrandom.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot inout s_vel SpawnVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine node_id_hash NodeIDHash
// @engine group_member GroupMember
// Spline5
// @param emit_velocity curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Emit Velocity"
// @param emit_velocity_variance float 0.0 "Emit Velocity (variance)"
// PoE opts: false "Lead Only", true "Full Group".
// @param group_behavior bool false "Group Behavior"
// @status unverified
void poeg_emitvelocityrandom(float p_seed, inout vec3 s_vel, float em_seed, float em_phase, float node_id_hash, uint group_member, sampler2D emit_velocity, float emit_velocity_variance, bool group_behavior) {
	float s = poe_samplespline5(emit_velocity, emit_velocity_variance, em_phase, p_seed);
	vec3 h = poe_hs(vec3(node_id_hash, em_seed, p_seed));
	float z = (h.x - 0.5) * 2.0;
	float r = sqrt(clamp(1.0 - z * z, 0.0, 1.0));
	float a = h.y * 6.28318530718;
	vec3 v = s * vec3(z, r * cos(a), r * sin(a));
	s_vel = (group_member == 0u || group_behavior) ? s_vel + v : s_vel;
}

// ---------------------------------------------------------------- emitvelocityworldxyz
// @graph gpuparticles/update/emitvelocityworldxyz.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot inout s_vel SpawnVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine subscene SubSceneToWorld
// @engine group_member GroupMember
// Spline5
// @param x curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "X"
// @param x_variance float 0.0 "X (variance)"
// Spline5
// @param y curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Y"
// @param y_variance float 0.0 "Y (variance)"
// Spline5
// @param z curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Z"
// @param z_variance float 0.0 "Z (variance)"
// @param local_to_subscene bool true "Local to Subscene"
// Spline5
// @param cone_size curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Cone Size"
// @param cone_size_variance float 0.0 "Cone Size (variance)"
// PoE opts: false "Lead Only", true "Full Group".
// @param group_behavior bool false "Group Behavior"
// @status unverified
void poeg_emitvelocityworldxyz(float p_seed, inout vec3 s_vel, float em_seed, float em_phase, float node_id_hash0, float node_id_hash1, mat4 subscene, uint group_member, sampler2D x, float x_variance, sampler2D y, float y_variance, sampler2D z, float z_variance, bool local_to_subscene, sampler2D cone_size, float cone_size_variance, bool group_behavior) {
	vec3 h1 = poe_hs(vec3(em_seed, node_id_hash1, p_seed));
	vec3 d0 = vec3(poe_samplespline5(x, x_variance, em_phase, h1.x), poe_samplespline5(y, y_variance, em_phase, h1.y), poe_samplespline5(z, z_variance, em_phase, h1.z));
	vec3 d = local_to_subscene ? (subscene * vec4(d0, 0.0)).xyz : d0;
	vec3 h0 = poe_hs(vec3(p_seed, node_id_hash0, em_seed));
	vec3 v = poe_randomdirectionincone(d, poe_samplespline5(cone_size, cone_size_variance, em_phase, h0.z), h0.xy);
	s_vel = (group_member == 0u || group_behavior) ? s_vel + v : s_vel;
}

// ---------------------------------------------------------------- flip
// @graph gpuparticles/update/flip.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot inout s_scale SpawnScale
// @engine em_seed EmitterSeed
// @engine node_id_hash NodeIDHash
// @param flip_x bool false "Flip X"
// @param flip_y bool false "Flip Y"
// @param flip_z bool false "Flip Z"
// @status unverified
void poeg_flip(float p_seed, inout vec3 s_scale, float em_seed, float node_id_hash, bool flip_x, bool flip_y, bool flip_z) {
	vec3 h = poe_hs(vec3(node_id_hash, em_seed, p_seed));
	s_scale *= vec3(mix(1.0, -1.0, float(h.x > 0.5 && flip_x)), mix(1.0, -1.0, float(h.y > 0.5 && flip_y)), mix(1.0, -1.0, float(h.z > 0.5 && flip_z)));
}

// ---------------------------------------------------------------- fliprotate
// @graph gpuparticles/update/fliprotate.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot inout s_scale SpawnScale
// @engine em_seed EmitterSeed
// @engine node_id_hash NodeIDHash
// @param flip_x bool false "Flip X"
// @param flip_y bool false "Flip Y"
// @param flip_z bool false "Flip Z"
// @status unverified
void poeg_fliprotate(float p_seed, inout vec3 s_scale, float em_seed, float node_id_hash, bool flip_x, bool flip_y, bool flip_z) {
	vec3 h = poe_hs(vec3(p_seed, em_seed, node_id_hash));
	vec3 m = mix(vec3(1.0), vec3(1.0, -1.0, -1.0), float(h.x > 0.5 && flip_x))
		* mix(vec3(1.0), vec3(-1.0, 1.0, -1.0), float(h.y > 0.5 && flip_y))
		* mix(vec3(1.0), vec3(-1.0, -1.0, 1.0), float(h.z > 0.5 && flip_z));
	s_scale *= m;
}

// ---------------------------------------------------------------- forceemitonground
// @graph gpuparticles/update/forceemitonground.fxgraph
// @stage ParticlesEmitCalc
// @slot in e_phase EmitterPhase
// @slot in s_scale SpawnScale
// @slot in s_size SpawnSize
// @slot inout s_pos SpawnPosition
// @engine em_phase EmitterPhase
// @engine emitter_scale EmitterScale
// @engine group_member GroupMember
// @engine group_size GroupSize
// TerrainHeightMap (mip 0) .projected_world_pos sampled at the SpawnPosition slot:
// @engine terrain_pos TerrainPosition
// @param clip_offset float 0.5 "Clip Offset"
// @param restore_original_position_control curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Restore Original Position Control"
// @param lifetime_type int{Emitter_Duration,At_Spawn_Time} Emitter_Duration "Lifetime Type"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// @status unverified-partial
void poeg_forceemitonground(float e_phase, vec3 s_scale, float s_size, inout vec3 s_pos, float em_phase, vec3 emitter_scale, uint group_member, uint group_size, vec3 terrain_pos, float clip_offset, sampler2D restore_original_position_control, int lifetime_type, sampler2D over_group_multiplier) {
	// TODO(port): TerrainHeightMap has no Godot source here; the driver supplies the ground point under
	// the spawn position as terrain_pos.
	float hf = 0.5 * length(s_scale) * s_size;
	vec3 g = vec3(terrain_pos.xy, mix(-hf, hf, clip_offset) + terrain_pos.z);
	float t = lifetime_type == 1 ? e_phase : em_phase;
	vec3 a = mix(g, s_pos, poe_curvetex(restore_original_position_control, t));
	float gm = max(poe_curvetex(over_group_multiplier, poe_divide(float(group_member), float(max(poe_subtractuint(group_size, 1u), 1u)))), 0.0);
	// (dead root in PoE: Power(|scale.x| * |scale.y| * |scale.z|, 1 / 3) of EmitterScale feeds nothing)
	float dead_lock = poe_power(abs(emitter_scale.x) * abs(emitter_scale.y) * abs(emitter_scale.z), poe_divide(1.0, 3.0));
	s_pos = mix(s_pos, a, gm);
}

// ---------------------------------------------------------------- forceemitteronground
// @graph gpuparticles/update/forceemitteronground.fxgraph
// @stage ParticlesEmitCalc
// @slot in e_phase EmitterPhase
// @slot in frame_frac FrameFrac
// @slot inout s_pos SpawnPosition
// @slot inout e_pos EmitterPosition
// @engine em_phase EmitterPhase
// @engine emitter_pos EmitterTranslation
// @engine emitter_prev_pos EmitterLastTranslation
// TerrainHeightMap (mip 0) .projected_world_pos sampled at the chosen base (see project_on_ground):
// @engine terrain_pos TerrainPosition
// PoE opts: false "Object" (emitter transform), true "Emitter" (EmitterPosition slot).
// @param project_on_ground bool false "Project on Ground"
// @param restore_original_position_control curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Restore Original Position Control"
// @param lifetime_type int{Emitter_Duration,At_Spawn_Time} Emitter_Duration "Lifetime Type"
// @status unverified-partial
void poeg_forceemitteronground(float e_phase, float frame_frac, inout vec3 s_pos, inout vec3 e_pos, float em_phase, vec3 emitter_pos, vec3 emitter_prev_pos, vec3 terrain_pos, bool project_on_ground, sampler2D restore_original_position_control, int lifetime_type) {
	// TODO(port): TerrainHeightMap has no Godot source here; the driver supplies the ground point under
	// the base position as terrain_pos.
	vec3 base = project_on_ground ? e_pos : mix(emitter_pos, emitter_prev_pos, frame_frac);
	vec3 p = s_pos + (terrain_pos - base);
	float t = lifetime_type == 1 ? e_phase : em_phase;
	vec3 np = mix(p, s_pos, poe_curvetex(restore_original_position_control, t));
	e_pos = e_pos + (np - s_pos);
	s_pos = np;
}

// ---------------------------------------------------------------- cullbyscenecolliders (gameplay)
// @graph gpuparticles/update/gameplay/cullbyscenecolliders.fxgraph
// @stage ParticlesEmit
// @slot in s_pos SpawnPosition
// @slot in p_respawned IsRespawned
// @slot inout p_culled IsCulled
// SceneColliders sampled at the SpawnPosition slot:
// @engine walkability SceneColliderWalkability
// @engine projectile SceneColliderProjectile
// @param walkability_threshold float 0.0 "Walkability Threshold"
// @param projectile_threshold float 0.0 "Projectile Threshold"
// @status unverified-partial
void poeg_cullbyscenecolliders_gameplay(vec3 s_pos, bool p_respawned, inout bool p_culled, float walkability, float projectile, float walkability_threshold, float projectile_threshold) {
	// TODO(port): SceneColliders has no Godot source; the driver supplies walkability / projectile at
	// s_pos.
	p_culled = p_culled || (p_respawned && (walkability < walkability_threshold || projectile < projectile_threshold));
}

// ---------------------------------------------------------------- broadcastcondition
// @graph gpuparticles/update/groups/broadcastcondition.fxgraph
// @stage ParticlesUpdateInit
// @slot inout p_flag0 CustomFlag0
// @slot inout p_flag1 CustomFlag1
// @slot inout p_flag2 CustomFlag2
// @slot inout p_flag3 CustomFlag3
// BroadcastParticleGroupBoolAny: OR of the selected flag over the particle group:
// @engine broadcast_any ParticleGroupBoolAny
// @param custom_flag int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3} Custom_Flag_0 "Custom Flag"
// @status unverified-partial
void poeg_broadcastcondition(inout bool p_flag0, inout bool p_flag1, inout bool p_flag2, inout bool p_flag3, bool broadcast_any, int custom_flag) {
	// TODO(port): BroadcastParticleGroupBoolAny reads the other particles of the group; a Godot particle
	// sees only itself. broadcast_any stands in for the group OR (own flag is OR-ed in below).
	// (Position, Rotation, Scale are written back unchanged in PoE.)
	uint cf = uint(custom_flag);
	bool sel = poep05_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, cf);
	bool any_set = sel || broadcast_any;
	poe_setflag(p_flag0, p_flag1, p_flag2, p_flag3, any_set, cf);
}

#endif
