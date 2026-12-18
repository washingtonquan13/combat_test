// PoE particle graph port, batch particles_06 (GPU particle update graphs: groups (flag constraint,
// lead lock, synced spawn), hacks, infinite particles, kill on collision, kinematic attraction /
// rotation / velocity, curl-noise emit position, local offset, physics behaviours (air, collision,
// gravity) and box ground bounce).
// One function per .fxgraph. PoE space (cm, Z up), no conversion inside. See tools/poe_lib/REGISTRY.md.
// Requires poe_nodes.gdshaderinc, poe_nodes_shared.gdshaderinc, graphs/particles_01.gdshaderinc,
// graphs/particles_02.gdshaderinc AND graphs/particles_03.gdshaderinc to be included first: this
// batch calls particles_01's nodes (poe_divide3, poe_subtractuint, poe_hashuint11, poe_makequat,
// poe_inversequat, poe_rotatevecbyquat, poe_quatslerp, poe_randomdirectionincone,
// poe_transformfromdecomposed(inverse), poe_makeplane, poe_samplespline5) and Lifetime helpers
// (poep01_lifetime, poep01_lt), particles_02's poe_normalize4 and particles_03's poe_setchannel and
// poe_closestpointonplane without redefining them.
#ifndef POEG_PARTICLES_06_INC
#define POEG_PARTICLES_06_INC
#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ================================================================ new nodes (shared, guarded)

// Batch-local copy (another batch guards a different POE_NODE_SELECTFLAG body).
// PoE SelectFlag(flag_0..flag_3; uint index): flag[index]; index > 3 -> false.
bool poep06_selectflag(bool f0, bool f1, bool f2, bool f3, uint index) {
	if (index == 0u) {
		return f0;
	}
	if (index == 1u) {
		return f1;
	}
	if (index == 2u) {
		return f2;
	}
	if (index == 3u) {
		return f3;
	}
	return false;
}

#ifndef POE_NODE_SETFLAG
#define POE_NODE_SETFLAG
// PoE SetFlag(flag_0..flag_3; value; uint index): flag[index] = value; index > 3 changes nothing.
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

// Batch-local copy (another batch guards a different POE_NODE_MAKEANGULARVELOCITY body).
// PoE MakeAngularVelocity(axis; angle): axis scaled to length angle (rad/s); a (near) zero axis
// gives zero. No ffx source in the dump: reconstructed from its uses.
vec3 poep06_makeangularvelocity(vec3 axis, float angle) {
	float l = length(axis);
	return l > 1e-3 ? axis * (angle / l) : vec3(0.0);
}

#ifndef POE_NODE_MOVEPLANE
#define POE_NODE_MOVEPLANE
// PoE MovePlane(plane; offset): plane (n, -dot(p, n)) moved along its normal by offset.
// plane_utility's body is not in the dump: reconstructed (unverified).
vec4 poe_moveplane(vec4 plane, float offset) {
	return vec4(plane.xyz, plane.w - offset);
}
#endif

#ifndef POE_NODE_FIRSTFACEONBOX
#define POE_NODE_FIRSTFACEONBOX
// PoE FirstFaceOnBox(direction; box_center; box_size; box_rotation) -> p0..p3: the four corners of
// the box face whose outward normal is closest to direction. box_utility's body is not in the
// dump: reconstructed (box_size = full extents, corners wound around the face; unverified).
void poe_firstfaceonbox(vec3 direction, vec3 box_center, vec3 box_size, vec4 box_rotation, out vec3 p0, out vec3 p1, out vec3 p2, out vec3 p3) {
	vec3 d = poe_rotatevecbyquat(direction, poe_inversequat(box_rotation));
	vec3 a = abs(d);
	vec3 h = box_size * 0.5;
	vec3 c0;
	vec3 c1;
	vec3 c2;
	vec3 c3;
	if (a.x >= a.y && a.x >= a.z) {
		float f = d.x < 0.0 ? -h.x : h.x;
		c0 = vec3(f, h.y, h.z);
		c1 = vec3(f, -h.y, h.z);
		c2 = vec3(f, -h.y, -h.z);
		c3 = vec3(f, h.y, -h.z);
	} else if (a.y >= a.z) {
		float f = d.y < 0.0 ? -h.y : h.y;
		c0 = vec3(h.x, f, h.z);
		c1 = vec3(-h.x, f, h.z);
		c2 = vec3(-h.x, f, -h.z);
		c3 = vec3(h.x, f, -h.z);
	} else {
		float f = d.z < 0.0 ? -h.z : h.z;
		c0 = vec3(h.x, h.y, f);
		c1 = vec3(-h.x, h.y, f);
		c2 = vec3(-h.x, -h.y, f);
		c3 = vec3(h.x, -h.y, f);
	}
	p0 = box_center + poe_rotatevecbyquat(c0, box_rotation);
	p1 = box_center + poe_rotatevecbyquat(c1, box_rotation);
	p2 = box_center + poe_rotatevecbyquat(c2, box_rotation);
	p3 = box_center + poe_rotatevecbyquat(c3, box_rotation);
}
#endif

// ================================================================ batch-local helpers

// The usual condition pair: (Condition Behavior != SelectFlag(flags, Condition)) || Condition == 4
// (None / No Condition).
bool poep06_condok(bool condition_behavior, bool f0, bool f1, bool f2, bool f3, int condition) {
	return (condition_behavior != poep06_selectflag(f0, f1, f2, f3, uint(condition))) || uint(condition) == 4u;
}
// "Group Behaviour" (First Index 0, Full Group 1, Last Index 2):
// SelectFlag(id == 0, true, id == size - 1, false, behaviour).
bool poep06_groupsel(uint group_member, uint group_size, int group_behaviour) {
	return poep06_selectflag(group_member == 0u, true, group_member == poe_subtractuint(group_size, 1u), false, uint(group_behaviour));
}
// Position along the group: id / max(size - 1, 1).
float poep06_grouptime(uint group_member, uint group_size) {
	return poe_divide(float(group_member), float(max(poe_subtractuint(group_size, 1u), 1u)));
}
// The 6-option Lifetime group (Particle Duration, Emitter Duration, Emitter Duration (Once),
// At Spawn Time, Particle Age, Custom Data). custom_term is CustomData (already divided by the
// CustomData Multiplier where the graph has one).
float poep06_life6(int lifetime_type, float p_phase, float em_phase, float e_phase, float p_duration, float emitter_particle_duration, float custom_term, float emitter_time, float emitter_duration) {
	return poep01_lifetime(poep01_lt(lifetime_type),
		vec4(p_phase, em_phase, e_phase, poe_divide(p_phase * p_duration, emitter_particle_duration)),
		vec4(custom_term, clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0),
		vec4(0.0));
}
// "Spline Behavior": Original 0 = s, Prevent Negative 1 = max(s, 0), Prevent Positive 2 = min(s, 0).
float poep06_splinebehave(float s, int spline_behavior) {
	if (spline_behavior == 1) {
		return max(s, 0.0);
	}
	if (spline_behavior == 2) {
		return min(s, 0.0);
	}
	return s;
}

// ================================================================ graphs

// ---------------------------------------------------------------- groups/flagconstraint
// @graph gpuparticles/update/groups/flagconstraint.fxgraph
// @stage ParticlesPhysicCalc ParticlesPostIntegrate
// @slot inout p_pos Position
// @slot inout p_vel Velocity
// @slot in p_bone_on BoneEmitter
// @slot in p_bone_index BoneIndex
// @slot in p_bone_frac BoneFrac
// @slot in p_phase ParticlePhase
// @slot in e_phase EmitterPhase
// @slot in p_duration ParticleDuration
// @slot in p_custom CustomData
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine delta_time DeltaTime
// @engine node_id_hash NodeIDHash
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// ParticleEmitterShapeTransform #0 (velocity threshold reference). Its inputs:
// bone_emitter = Reference == Override ? true : (== Bone Emitter ? BoneEmitter : false),
// bone_frac = Override ? 0 : (Bone Emitter ? BoneFrac : 0),
// bone_index = Override ? Target Bone : (Bone Emitter ? BoneIndex : 0), mesh_emitter unlinked.
// @engine shape_pos EmitterShapeTranslation
// @engine shape_last_pos EmitterShapeLastTranslation
// @engine shape_scale EmitterShapeScale
// BroadcastParticleGroup1Float4AtOffset (PhysicCalc Position of the group neighbour at offset
// Reverse Order ? +1 : -1, clamped to the group):
// @engine group_offset_pos ParticleGroupOffsetPosition
// BroadcastParticleGroup1Float4AtIndex (constrained Position / Velocity of the lead particle,
// index Reverse Order ? size - 1 : 0), used when the emitter teleported:
// @engine group_lead_pos ParticleGroupLeadPosition
// @engine group_lead_vel ParticleGroupLeadVelocity
// @param reverse_order bool false "Reverse Order"
// @param max_length vec2 100.0,100.0 "Max Length"
// @param velocity_threshold_reference int{Object,Bone_Emitter,Override} Object "Velocity Threshold Reference"
// @param target_bone int 0 "Target Bone"
// @param flag_length_lock bool false "Flag Length Lock"
// @param velocity_threshold float 0.0 "Velocity Threshold"
// @param length_overtime curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Length Overtime"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param amplitude_over_group curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Amplitude Over Group"
// @param dampening float 0.05 "Dampening"
// @param friction float 0.4 "Friction"
// ReadParticleEmitterFlags:
// @param is_teleported bool false "Emitter Is Teleported"
// @status unverified-partial
void poeg_flagconstraint(inout vec3 p_pos, inout vec3 p_vel, bool p_bone_on, uint p_bone_index, float p_bone_frac, float p_phase, float e_phase, float p_duration, float p_custom, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float delta_time, float node_id_hash, uint group_member, uint group_index, uint group_size, vec3 shape_pos, vec3 shape_last_pos, vec3 shape_scale, vec3 group_offset_pos, vec3 group_lead_pos, vec3 group_lead_vel, bool reverse_order, vec2 max_length, int velocity_threshold_reference, int target_bone, bool flag_length_lock, float velocity_threshold, sampler2D length_overtime, int lifetime_type, sampler2D amplitude_over_group, float dampening, float friction, bool is_teleported) {
	// TODO(port): the constraint reads other particles of the group (neighbour at +-1 before and
	// inside each of the 3 solver passes, lead particle after) and the emit-shape transform; Godot
	// sees one particle, so these arrive as params and every pass reuses the PhysicCalc neighbour.
	// velocity_threshold_reference, target_bone, p_bone_* only choose the shape transform.
	// ---- ParticlesPhysicCalc
	// Position passes through; its value feeds the neighbour broadcast (group_offset_pos).
	// ---- ParticlesPostIntegrate
	vec3 h = poe_hs(vec3(em_seed, node_id_hash, float(group_index)));
	float len0 = mix(max_length.x, max_length.y, h.x);
	vec3 sa = abs(shape_scale);
	float lock_scale = poe_power(sa.x * sa.y * sa.z, poe_divide(1.0, 3.0));
	float len1 = flag_length_lock ? len0 * lock_scale : len0;
	float shape_speed = poe_divide(length(shape_pos - shape_last_pos), max(delta_time, 1e-4));
	float vel_fac = (delta_time > 1e-4 && velocity_threshold > 1e-4) ? poe_divide(1.0, poe_divide(shape_speed, max(velocity_threshold, 1e-4)) + 1.0) : 1.0;
	float life = poep06_life6(lifetime_type, p_phase, em_phase, e_phase, p_duration, emitter_particle_duration, p_custom, emitter_time, emitter_duration);
	float over_life = max(poe_curvetex(length_overtime, life), 0.0);
	float over_group = max(poe_curvetex(amplitude_over_group, poep06_grouptime(group_member, group_size)), 0.0);
	float flag_len = len1 * vel_fac * (over_life * over_group); // (Dummy#0 passes it on)
	float damp = 1.0 - clamp(dampening, 0.0, 1.0);
	float seg = poe_divide(flag_len, float(max(poe_subtractuint(group_size, 1u), 1u)));
	uint anchor = reverse_order ? poe_subtractuint(group_size, 1u) : 0u;
	bool free_member = !(group_member == anchor);
	vec3 pos = p_pos;
	vec3 vel = p_vel;
	vec3 off = group_offset_pos;
	for (int pass = 0; pass < 3; pass++) { // PoE: ConstantUInt 3 (loop count)
		vec3 to_off = off - pos;
		float dl = length(to_off);
		bool act = dl > seg && free_member;
		vec3 np = poe_divide3(to_off, vec3(max(dl, 1e-4))) * (-seg) + off;
		vec3 mv = np - pos;
		float ml = length(mv);
		vec3 mdir = poe_divide3(mv, vec3(max(ml, 1e-4)));
		float vd = dot(vel, mdir);
		float sp = delta_time > 1e-4 ? poe_divide(ml, max(delta_time, 1e-4)) : 0.0;
		vec3 tang = vel - vd * mdir;
		float fr = clamp(poe_divide(-min(vd, 0.0) + sp, max(length(tang), 1e-4)) * friction, 0.0, 1.0);
		vec3 nv = tang * (1.0 - fr) + mdir * (sp * damp);
		pos = act ? np : pos;
		vel = act ? nv : vel;
		// PoE re-broadcasts the neighbour's updated position at offset Reverse ? +1 : -1 here.
		off = group_offset_pos;
	}
	p_pos = is_teleported ? group_lead_pos : pos;
	p_vel = is_teleported ? group_lead_vel : vel;
}

// ---------------------------------------------------------------- groups/lockleadposition
// @graph gpuparticles/update/groups/lockleadposition.fxgraph
// @stage ParticlesUpdateInit ParticlesPostIntegrate
// @slot inout p_pos Position
// @slot inout p_vel Velocity
// @slot inout p_accel Acceleration
// @slot in p_bone_on BoneEmitter
// @slot in p_mesh_on MeshEmitter
// @slot in p_bone_index BoneIndex
// @slot in p_bone_frac BoneFrac
// @slot in frame_frac FrameFrac
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @engine group_member GroupMember
// @engine group_size GroupSize
// ParticleEmitterShapeTransform #0 (bone_emitter = Lock to Bone && BoneEmitter, bone_index,
// bone_frac, mesh_emitter from the particle at UpdateInit):
// @engine shape_pos EmitterShapeTranslation
// @engine shape_rot EmitterShapeRotation
// @engine shape_scale EmitterShapeScale
// @engine shape_last_pos EmitterShapeLastTranslation
// @engine shape_last_rot EmitterShapeLastRotation
// @engine shape_last_scale EmitterShapeLastScale
// @param lock_to_bone bool true "Lock to Bone"
// @param maintain_offset bool false "Maintain Offset"
// Lead Index: false = First, true = Last.
// @param lead_index bool false "Lead Index"
// @param unlocking_flag int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Unlocking Flag"
// @status unverified-partial
void poeg_lockleadposition(inout vec3 p_pos, inout vec3 p_vel, inout vec3 p_accel, bool p_bone_on, bool p_mesh_on, uint p_bone_index, float p_bone_frac, float frame_frac, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, uint group_member, uint group_size, vec3 shape_pos, vec4 shape_rot, vec3 shape_scale, vec3 shape_last_pos, vec4 shape_last_rot, vec3 shape_last_scale, bool lock_to_bone, bool maintain_offset, bool lead_index, int unlocking_flag) {
	// TODO(port): ParticleEmitterShapeTransform has no Godot source; the shape transforms are
	// params (lock_to_bone, p_bone_*, p_mesh_on only choose them).
	// ---- ParticlesUpdateInit (Position, bone and FrameFrac slots captured here)
	vec3 pos0 = p_pos;
	float frame_frac0 = frame_frac;
	vec3 inv_s = poe_divide3(vec3(1.0), max(abs(shape_scale), vec3(1e-4))) * sign(shape_scale);
	vec3 inv_ls = poe_divide3(vec3(1.0), max(abs(shape_last_scale), vec3(1e-4))) * sign(shape_last_scale);
	vec3 local_cur = poe_transformfromdecomposedinverse(pos0, -shape_pos, poe_inversequat(shape_rot), inv_s);
	vec3 local_last = poe_transformfromdecomposedinverse(pos0, -shape_last_pos, poe_inversequat(shape_last_rot), inv_ls);
	vec3 local_off = maintain_offset ? mix(local_cur, local_last, frame_frac0) : vec3(0.0);
	vec3 locked = poe_transformfromdecomposed(local_off, shape_pos, shape_rot, shape_scale);
	// ---- ParticlesPostIntegrate
	bool is_lead = group_member == (lead_index ? poe_subtractuint(group_size, 1u) : 0u);
	bool lock = is_lead && !poep06_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, uint(unlocking_flag));
	p_pos = lock ? locked : p_pos;
	p_vel = lock ? vec3(0.0) : p_vel;
	p_accel = lock ? vec3(0.0) : p_accel;
}

// ---------------------------------------------------------------- groups/syncedspawn
// @graph gpuparticles/update/groups/syncedspawn.fxgraph
// @stage ParticlesEmitCalc
// @slot inout p_connection Connection
// @slot in p_seed ParticleSeed
// SetRandomSeed(connection, seed): the seed the connection's random stream continues from.
// @slot out random_seed RandomSeed
// @status unverified-partial
void poeg_syncedspawn_emit(inout uint p_connection, float p_seed, out float random_seed) {
	// TODO(port): SetRandomSeed reseeds PoE's per-connection random stream; Godot has none, so the
	// seed is only handed out. Connection passes through unchanged.
	random_seed = p_seed; // (Dummy#0 passes ParticleSeed on; ParticleSeed is written back unchanged)
}

// @graph gpuparticles/update/groups/syncedspawn.fxgraph
// @stage ParticlesLifetimeCalc
// @slot inout p_connection Connection
// @slot inout p_seed ParticleSeed
// @slot out random_seed RandomSeed
// BroadcastParticleGroup1Float4AtIndex(ParticleSeed, index 0): the group leader's seed.
// @engine group_leader_seed ParticleGroupLeaderSeed
// @status unverified-partial
void poeg_syncedspawn_update(inout uint p_connection, inout float p_seed, out float random_seed, float group_leader_seed) {
	// TODO(port): reading the leader's seed needs another particle (param); SetRandomSeed has no
	// Godot random stream, so the seed is only handed out.
	random_seed = group_leader_seed;
	p_seed = group_leader_seed;
}

// ---------------------------------------------------------------- groups/syncedspawnposition
// @graph gpuparticles/update/groups/syncedspawnposition.fxgraph
// @stage ParticlesEmitInit
// @slot inout s_pos SpawnPosition
// @slot inout e_pos EmitterPosition
// @slot inout s_dir SpawnDirection
// @slot inout s_rot SpawnRotation
// @slot inout s_scale SpawnScale
// @slot inout s_bone_frac SpawnBoneFrac
// @slot inout s_bone_on SpawnBoneEmitter
// @slot inout s_bone_index SpawnBoneIndex
// BroadcastParticleGroup1Float4/UInt4AtIndex(index 0): the group leader's spawn values.
// @engine group_leader_s_pos ParticleGroupLeaderSpawnPosition
// @engine group_leader_e_pos ParticleGroupLeaderEmitterPosition
// @engine group_leader_s_dir ParticleGroupLeaderSpawnDirection
// @engine group_leader_s_rot ParticleGroupLeaderSpawnRotation
// @engine group_leader_s_scale ParticleGroupLeaderSpawnScale
// @engine group_leader_s_bone_frac ParticleGroupLeaderSpawnBoneFrac
// @engine group_leader_s_bone_on ParticleGroupLeaderSpawnBoneEmitter
// @engine group_leader_s_bone_index ParticleGroupLeaderSpawnBoneIndex
// @status unverified-partial
void poeg_syncedspawnposition(inout vec3 s_pos, inout vec3 e_pos, inout vec3 s_dir, inout vec4 s_rot, inout vec3 s_scale, inout float s_bone_frac, inout bool s_bone_on, inout uint s_bone_index, vec3 group_leader_s_pos, vec3 group_leader_e_pos, vec3 group_leader_s_dir, vec4 group_leader_s_rot, vec3 group_leader_s_scale, float group_leader_s_bone_frac, bool group_leader_s_bone_on, uint group_leader_s_bone_index) {
	// TODO(port): the leader (group index 0) broadcasts its own slots; Godot cannot read another
	// particle, so the leader's values are params. The slots' own values feed only the broadcast.
	s_pos = group_leader_s_pos;
	e_pos = group_leader_e_pos;
	s_dir = group_leader_s_dir;
	s_rot = group_leader_s_rot;
	s_scale = group_leader_s_scale;
	s_bone_frac = group_leader_s_bone_frac;
	// The bone flag is packed as SelectUInt(0, 1, SpawnBoneEmitter) and unpacked as == 1.
	s_bone_on = (group_leader_s_bone_on ? 1u : 0u) == 1u;
	s_bone_index = group_leader_s_bone_index;
}

// ---------------------------------------------------------------- hacks/inertiafirstframefix
// @graph gpuparticles/update/hacks/inertiafirstframefix.fxgraph
// @stage ParticlesEmit
// @slot inout p_respawned IsRespawned
// @slot in p_new_emitter IsNewEmitter
// @status unverified
void poeg_inertiafirstframefix(inout bool p_respawned, bool p_new_emitter) {
	p_respawned = p_new_emitter ? false : p_respawned;
}

// ---------------------------------------------------------------- infiniteparticles
// @graph gpuparticles/update/infiniteparticles.fxgraph
// @stage ParticlesLifetime
// @slot in p_culled IsCulled
// @slot in p_dyn_culled IsDynamicCulled
// @slot in p_phase ParticlePhase
// @slot inout p_phase_delta ParticlePhaseDelta
// @slot inout p_alive IsAlive
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @param lifetime_percentage float 0.5 "Lifetime Percentage"
// @param resume_lifetime_condition int{Unspecified,Orphaned,Ignore_Orphaned} Unspecified "Resume Lifetime Condition"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @param latch bool false "Latch"
// @param condition_fail_check bool false "Condition Fail-check"
// ReadParticleEmitterFlags:
// @param is_alive bool true "Emitter Is Alive"
// @param is_interrupted bool false "Emitter Is Interrupted"
// @param is_persistent bool false "Emitter Is Persistent"
// @status unverified
void poeg_infiniteparticles(bool p_culled, bool p_dyn_culled, float p_phase, inout float p_phase_delta, inout bool p_alive, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, float lifetime_percentage, int resume_lifetime_condition, int condition, bool latch, bool condition_fail_check, bool is_alive, bool is_interrupted, bool is_persistent) {
	bool emitter_ok = ((resume_lifetime_condition == 0 ? is_alive : (is_alive && !is_interrupted)) || is_persistent) && !(is_interrupted && resume_lifetime_condition == 1);
	bool hold = !(p_culled || p_dyn_culled) && emitter_ok;
	bool no_flag = !poep06_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, uint(condition));
	bool freeze = hold && no_flag && !(latch && p_phase > lifetime_percentage);
	p_phase_delta = freeze ? min(lifetime_percentage - p_phase, p_phase_delta) : p_phase_delta;
	p_alive = (no_flag && (!hold && condition_fail_check) && uint(condition) < 4u) ? false : p_alive;
}

// ---------------------------------------------------------------- killoncollision
// @graph gpuparticles/update/killoncollision.fxgraph
// @stage ParticlesPostIntegrate
// @slot inout p_alive IsAlive
// @slot in p_seed ParticleSeed
// @slot in p_phase_index ParticlePhaseIndex
// @slot in ph_hit Collision
// @engine em_seed EmitterSeed
// PoE gives each NodeIDHash node its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine node_id_hash3 NodeIDHash
// @engine group_index GroupIndex
// @engine synced_rand SyncedRandomSeed
// IsColliderID(Collider ID): this particle hit that collider this frame:
// @engine trig_hit ColliderIDHit
// @param collider_id int 0 "Collider ID"
// @param kill_percentage vec2 1.0,1.0 "Kill Percentage"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group,Per_Object} Per_Particle "Randomness Type"
// @param chance_selection int{Per_Particle,Per_Emission,Per_Group,Per_Object} Per_Particle "Chance Selection"
// @status unverified-partial
void poeg_killoncollision(inout bool p_alive, float p_seed, uint p_phase_index, bool ph_hit, float em_seed, float node_id_hash0, float node_id_hash1, float node_id_hash2, float node_id_hash3, uint group_index, float synced_rand, bool trig_hit, int collider_id, vec2 kill_percentage, int randomness_type, int chance_selection) {
	// TODO(port): colliders by id have no Godot source; trig_hit stands in for IsColliderID(collider_id).
	// Collision passes through unchanged.
	vec3 h0 = poe_hs(vec3(randomness_type == 2 ? node_id_hash0 + poe_hashuint11(p_phase_index) : node_id_hash0, poe_selectchannel(vec4(p_seed, node_id_hash2, float(group_index), synced_rand), uint(randomness_type)), em_seed));
	vec3 h1 = poe_hs(vec3(em_seed, chance_selection == 2 ? node_id_hash3 + poe_hashuint11(p_phase_index) : node_id_hash3, poe_selectchannel(vec4(p_seed, node_id_hash1, float(group_index), synced_rand), uint(chance_selection))));
	bool kill = trig_hit && mix(kill_percentage.x, kill_percentage.y, h0.z) > h1.y;
	p_alive = p_alive && !kill;
}

// ---------------------------------------------------------------- kinematic/pointattraction_lifetime
// @graph gpuparticles/update/kinematic/pointattraction_lifetime.fxgraph
// @stage ParticlesUpdate ParticlesPostIntegrate
// @slot inout p_pos Position
// @slot inout p_vel Velocity
// @slot inout p_kin_vel KinematicVelocity
// @slot inout p_alive IsAlive
// @slot inout p_flag0 CustomFlag0
// @slot inout p_flag1 CustomFlag1
// @slot inout p_flag2 CustomFlag2
// @slot inout p_flag3 CustomFlag3
// @slot in p_phase ParticlePhase
// @slot in p_phase_delta ParticlePhaseDelta
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_duration ParticleDuration
// @slot in p_seed ParticleSeed
// @slot in p_custom CustomData
// @slot in e_phase EmitterPhase
// @slot in e_shape_pos PositionOnShape
// @slot in p_respawned IsRespawned
// @slot in p_bone_on BoneEmitter
// @slot in p_bone_index BoneIndex
// @slot in p_bone_frac BoneFrac
// @slot in p_mesh_on MeshEmitter
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine delta_time DeltaTime
// @engine particle_delta_time ParticleDeltaTime
// PoE gives each NodeIDHash node its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// ParticleEmitterShapeTransform #0 (attraction point). Its inputs:
// bone_emitter = Reference Point == Override ? true : (== Bone Emitter ? BoneEmitter : false),
// bone_frac = Override ? lerp(Bone Lerp, hash.z) : (Bone Emitter ? BoneFrac : 0),
// bone_index = Override ? Target Bone : (Bone Emitter ? BoneIndex : 0), mesh_emitter = MeshEmitter.
// @engine shape_pos EmitterShapeTranslation
// @engine shape_rot EmitterShapeRotation
// @engine shape_scale EmitterShapeScale
// @param offset vec3 0.0,0.0,0.0 "Offset"
// @param reference_point int{Object,Bone_Emitter,Override} Override "Reference Point"
// @param target_bone int 0 "Target Bone"
// @param bone_lerp vec2 0.0,0.0 "Bone Lerp"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// Attraction Position: false = Default, true = Custom Shape (PositionOnShape).
// @param attraction_position bool false "Attraction Position"
// @param start_lifetime vec2 0.0,0.0 "Start Lifetime"
// @param end_lifetime vec2 1.0,1.0 "End Lifetime"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param on_end_behaviour int{Stick_to_AO,Let_Loose,Die} Stick_to_AO "On End Behaviour"
// @param group_behaviour int{First_Index,Full_Group,Last_Index} First_Index "Group Behaviour"
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @param inertia vec2 0.0,0.0 "Inertia"
// @param goal_condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Goal Condition"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// ReadParticleEmitterFlags:
// @param is_teleported bool false "Emitter Is Teleported"
// @status unverified-partial
void poeg_pointattraction_lifetime(inout vec3 p_pos, inout vec3 p_vel, inout vec3 p_kin_vel, inout bool p_alive, inout bool p_flag0, inout bool p_flag1, inout bool p_flag2, inout bool p_flag3, float p_phase, float p_phase_delta, uint p_phase_index, float p_duration, float p_seed, float p_custom, float e_phase, vec3 e_shape_pos, bool p_respawned, bool p_bone_on, uint p_bone_index, float p_bone_frac, bool p_mesh_on, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float delta_time, float particle_delta_time, float node_id_hash0, float node_id_hash1, uint group_member, uint group_index, uint group_size, vec3 shape_pos, vec4 shape_rot, vec3 shape_scale, vec3 offset, int reference_point, int target_bone, vec2 bone_lerp, int randomness_type, bool attraction_position, vec2 start_lifetime, vec2 end_lifetime, sampler2D over_group_multiplier, int lifetime_type, int on_end_behaviour, int group_behaviour, bool condition_behavior, int condition, vec2 inertia, int goal_condition, float customdata_multiplier, bool is_teleported) {
	// TODO(port): ParticleEmitterShapeTransform has no Godot source; the shape transform is a param
	// (reference_point, target_bone, bone_lerp, p_bone_*, p_mesh_on only choose it).
	// ---- ParticlesUpdate
	vec3 h = poe_hs(vec3(randomness_type == 2 ? node_id_hash1 + poe_hashuint11(p_phase_index) : node_id_hash1, em_seed, randomness_type == 2 ? float(group_index) : (randomness_type == 1 ? node_id_hash0 : p_seed)));
	vec3 target = attraction_position ? e_shape_pos : shape_pos + poe_rotatevecbyquat(offset * shape_scale, shape_rot);
	float t_start = mix(start_lifetime.x, start_lifetime.y, h.y);
	float t_end0 = mix(end_lifetime.x, end_lifetime.y, h.x);
	float gm = poe_curvetex(over_group_multiplier, poep06_grouptime(group_member, group_size));
	float t_end = t_start + poe_divide(max(t_start, t_end0) - t_start, max(gm, 1e-4));
	float life = poep06_life6(lifetime_type, p_phase, em_phase, e_phase, p_duration, emitter_particle_duration, poe_divide(p_custom, max(customdata_multiplier, 1e-4)), emitter_time, emitter_duration);
	float remain = t_end - life;
	float remain_t = remain * p_duration;
	bool active = remain_t > 1e-4;
	float alpha = t_start < life ? (active ? clamp(poe_divide(particle_delta_time, max(remain_t, 1e-4)), 0.0, 1.0) : 1.0) : 0.0;
	vec3 pos_in = p_pos;
	vec3 lerped = mix(pos_in, target, alpha);
	bool in_group = poep06_groupsel(group_member, group_size, group_behaviour);
	bool attract = (active || on_end_behaviour == 0) && in_group && !(gm < 1e-4);
	bool cond_ok = poep06_condok(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	bool moving = attract && cond_ok;
	p_pos = moving ? lerped : p_pos;
	vec3 vel_est = poe_divide3(lerped - pos_in, vec3(max(delta_time, 1e-4)));
	vec3 released_vel = p_vel + (is_teleported ? vec3(0.0) : vel_est) * mix(inertia.x, inertia.y, h.z);
	bool release = active && !((remain - p_phase_delta) * p_duration > 1e-4) && delta_time > 0.0 && on_end_behaviour == 1 && in_group && cond_ok;
	p_vel = release ? released_vel : p_vel;
	p_alive = p_alive && (active || on_end_behaviour != 2);
	bool goal = (poep06_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, uint(goal_condition)) || (!active && cond_ok)) && !p_respawned;
	poe_setflag(p_flag0, p_flag1, p_flag2, p_flag3, goal, uint(goal_condition));
	// ---- ParticlesPostIntegrate
	p_kin_vel = p_kin_vel + (moving ? vel_est : vec3(0.0));
}

// ---------------------------------------------------------------- kinematic/rotationaroundcenter
// @graph gpuparticles/update/kinematic/rotationaroundcenter.fxgraph
// @stage ParticlesUpdate ParticlesPostIntegrate
// @slot inout p_pos Position
// @slot inout p_vel Velocity
// @slot inout p_rot Rotation
// @slot inout p_ang_vel AngularVelocity
// @slot inout p_kin_vel KinematicVelocity
// @slot inout ph_on EnablePhysics
// @slot inout ph_collide_on EnableCollision
// @slot in p_bone_on BoneEmitter
// @slot in p_bone_index BoneIndex
// @slot in p_bone_frac BoneFrac
// @slot in p_along AlongDirection
// @slot in p_phase ParticlePhase
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_duration ParticleDuration
// @slot in p_seed ParticleSeed
// @slot in p_custom CustomData
// @slot in e_phase EmitterPhase
// @slot in frame_frac FrameFrac
// @slot in p_respawned IsRespawned
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine delta_time DeltaTime
// @engine particle_delta_time ParticleDeltaTime
// PoE gives each NodeIDHash node its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// ParticleEmitterShapeTransform #0 (bone_emitter = Lock to Bone && BoneEmitter, bone_index =
// BoneIndex, bone_frac = BoneFrac, mesh_emitter unlinked):
// @engine shape_pos EmitterShapeTranslation
// @engine shape_rot EmitterShapeRotation
// @engine shape_scale EmitterShapeScale
// @engine shape_last_pos EmitterShapeLastTranslation
// @engine shape_last_rot EmitterShapeLastRotation
// @engine shape_last_scale EmitterShapeLastScale
// GetEmitterBonePosition(BoneIndex) and (BoneIndex + 1), with the emitter's reverse_bones flag:
// @engine bone_pos EmitterBonePosition
// @engine bone_next_pos EmitterNextBonePosition
// @param lock_to_bone bool false "Lock to Bone"
// Rotation Coordinate System: false = Local, true = World Space.
// @param rotation_coordinate_system bool false "Rotation Coordinate System"
// @param ignore_scale bool false "Ignore Scale"
// @param axis_selection int{X_Axis,Y_Axis,Z_Axis,Bone_Direction,Along_Direction} Z_Axis "Axis Selection"
// @param axis_cone_size vec2 0.0,0.0 "Axis Cone Size"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param cone_size_behavior int{Particle_driven,Group_driven} Particle_driven "Cone Size Behavior"
// Time Selection: false = Simulation Time, true = Particle Duration.
// @param time_selection bool true "Time Selection"
// @param rotation_speed vec2 3.1415927,3.1415927 "Rotation Speed"
// @param rotation_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Rotation Multiplier"
// @param rotation_multiplier_lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Rotation Multiplier Lifetime Type"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// @param condition_behavior bool false "Condition Behavior"
// @param custom_flag int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Custom Flag"
// @param group_behaviour int{First_Index,Full_Group,Last_Index} Full_Group "Group Behaviour"
// @param free_physics bool false "Free Physics"
// ReadParticleEmitterFlags (feeds the bone lookups only):
// @param reverse_bones bool false "Emitter Reverse Bones"
// @status unverified-partial
void poeg_rotationaroundcenter(inout vec3 p_pos, inout vec3 p_vel, inout vec4 p_rot, inout vec3 p_ang_vel, inout vec3 p_kin_vel, inout bool ph_on, inout bool ph_collide_on, bool p_bone_on, uint p_bone_index, float p_bone_frac, vec3 p_along, float p_phase, uint p_phase_index, float p_duration, float p_seed, float p_custom, float e_phase, float frame_frac, bool p_respawned, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float delta_time, float particle_delta_time, float node_id_hash0, float node_id_hash1, float node_id_hash2, uint group_member, uint group_index, uint group_size, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 shape_pos, vec4 shape_rot, vec3 shape_scale, vec3 shape_last_pos, vec4 shape_last_rot, vec3 shape_last_scale, vec3 bone_pos, vec3 bone_next_pos, bool lock_to_bone, bool rotation_coordinate_system, bool ignore_scale, int axis_selection, vec2 axis_cone_size, int randomness_type, int cone_size_behavior, bool time_selection, vec2 rotation_speed, sampler2D rotation_multiplier, int rotation_multiplier_lifetime_type, sampler2D over_group_multiplier, bool condition_behavior, int custom_flag, int group_behaviour, bool free_physics, bool reverse_bones) {
	// TODO(port): ParticleEmitterShapeTransform and GetEmitterBonePosition have no Godot source;
	// shape transforms and bone positions are params (lock_to_bone, p_bone_*, reverse_bones only
	// choose them).
	// ---- ParticlesUpdate
	bool world = rotation_coordinate_system;
	vec4 ident = vec4(0.0, 0.0, 0.0, 1.0); // PoE: ConstantFloat4 (0, 0, 0, 1)
	vec4 rot_last = world ? ident : shape_last_rot;
	vec4 rot_cur = world ? ident : shape_rot;
	vec3 scl_last = ignore_scale ? vec3(1.0) : shape_last_scale;
	vec3 scl_cur = ignore_scale ? vec3(1.0) : shape_scale;
	vec3 inv_scl = poe_divide3(vec3(1.0), max(abs(scl_last), vec3(1e-4))) * sign(scl_last);
	vec3 local = poe_transformfromdecomposedinverse(p_pos, -shape_last_pos, poe_inversequat(rot_last), inv_scl);
	vec3 axis_xyz = poe_setchannel(vec4(0.0), 1.0, uint(axis_selection)).xyz;
	vec3 b0 = world ? poe_transformfromdecomposed(bone_pos, emitter_pos, emitter_rot, emitter_scale) : bone_pos;
	vec3 b1 = world ? poe_transformfromdecomposed(bone_next_pos, emitter_pos, emitter_rot, emitter_scale) : bone_next_pos;
	vec3 axis = axis_selection == 3 ? b1 - b0 : (axis_selection == 4 ? p_along : axis_xyz);
	vec3 h0 = poe_hs(vec3(randomness_type == 2 ? float(group_index) : (randomness_type == 1 ? node_id_hash1 : p_seed), em_seed, randomness_type == 2 ? node_id_hash0 + poe_hashuint11(p_phase_index) : node_id_hash0));
	float cone = mix(axis_cone_size.x, axis_cone_size.y, h0.x);
	vec3 h1 = poe_hs(vec3(em_seed, cone_size_behavior == 1 ? float(group_index) : p_seed, node_id_hash2 + poe_hashuint11(p_phase_index)));
	vec3 dir = poe_randomdirectionincone(axis, cone, h1.xz);
	float dt = time_selection ? particle_delta_time : delta_time;
	float life = poep06_life6(rotation_multiplier_lifetime_type, p_phase, em_phase, e_phase, p_duration, emitter_particle_duration, p_custom, emitter_time, emitter_duration);
	float speed = mix(rotation_speed.x, rotation_speed.y, h0.z) * (poe_curvetex(rotation_multiplier, life) * poe_curvetex(over_group_multiplier, poep06_grouptime(group_member, group_size)));
	vec4 q = poe_makequat(dir, dt * speed);
	vec3 rv = poe_rotatevecbyquat(local, q);
	float ff = p_respawned ? frame_frac : 0.0;
	vec3 newpos = mix(poe_transformfromdecomposed(rv, shape_pos, rot_cur, scl_cur), poe_transformfromdecomposed(rv, shape_last_pos, rot_last, scl_last), ff);
	bool en = poep06_condok(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, custom_flag) && poep06_groupsel(group_member, group_size, group_behaviour);
	p_pos = en ? newpos : p_pos;
	p_vel = free_physics ? p_vel : (en ? vec3(0.0) : p_vel);
	vec4 m1 = poe_qmul(q, poe_qmul(poe_inversequat(rot_last), p_rot));
	p_rot = en ? poe_normalize4(poe_quatslerp(poe_qmul(rot_cur, m1), poe_qmul(rot_last, m1), ff)) : p_rot;
	p_ang_vel = free_physics ? p_ang_vel : (en ? vec3(0.0) : p_ang_vel);
	ph_on = free_physics ? ph_on : (en ? false : ph_on);
	ph_collide_on = free_physics ? ph_collide_on : (en ? false : ph_collide_on);
	// ---- ParticlesPostIntegrate
	vec3 d = rv - local;
	vec3 dw = mix(poe_transformfromdecomposed(d, vec3(0.0), rot_cur, scl_cur), poe_transformfromdecomposed(d, vec3(0.0), rot_last, scl_last), ff);
	p_kin_vel = p_kin_vel + (en ? poe_divide(speed * length(local), max(1e-4, length(dw))) * dw : vec3(0.0));
}

// ---------------------------------------------------------------- kinematic/rotationspeedalong
// @graph gpuparticles/update/kinematic/rotationspeedalong.fxgraph
// @stage ParticlesUpdate
// @slot inout p_kin_ang_vel KinematicAngularVelocity
// @slot in p_along AlongDirection
// @slot in p_phase ParticlePhase
// @slot in p_duration ParticleDuration
// @slot in p_seed ParticleSeed
// @slot in p_custom CustomData
// @slot in e_phase EmitterPhase
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine node_id_hash NodeIDHash
// @param angle float 0.0 "Angle"
// Curve y is 6.28: the Curve resource needs max_value >= 6.28.
// @param rotation_speed curve 0.0,6.28,-6.28,-6.28;1.0,0.0,-6.28,-6.28 "Rotation Speed"
// @param rotation_speed_variance float 0.0 "Rotation Speed (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param spline_behavior int{Original_Behavior,Prevent_Negative_Values,Prevent_Positive_Values} Original_Behavior "Spline Behavior"
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @status unverified
void poeg_rotationspeedalong(inout vec3 p_kin_ang_vel, vec3 p_along, float p_phase, float p_duration, float p_seed, float p_custom, float e_phase, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float node_id_hash, float angle, sampler2D rotation_speed, float rotation_speed_variance, int lifetime_type, int spline_behavior, bool condition_behavior, int condition) {
	vec3 h = poe_hs(vec3(node_id_hash, em_seed, p_seed));
	float life = poep06_life6(lifetime_type, p_phase, em_phase, e_phase, p_duration, emitter_particle_duration, p_custom, emitter_time, emitter_duration);
	float s = poep06_splinebehave(poe_samplespline5(rotation_speed, rotation_speed_variance, life, h.z), spline_behavior);
	vec3 axis = poe_randomdirectionincone(p_along, angle, h.xy);
	bool ok = poep06_condok(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	p_kin_ang_vel = ok ? p_kin_ang_vel + poep06_makeangularvelocity(axis, s) : p_kin_ang_vel;
}

// ---------------------------------------------------------------- kinematic/rotationspeedworld
// @graph gpuparticles/update/kinematic/rotationspeedworld.fxgraph
// @stage ParticlesUpdate
// @slot inout p_kin_ang_vel KinematicAngularVelocity
// @slot in p_phase ParticlePhase
// @slot in p_seed ParticleSeed
// @slot in e_phase EmitterPhase
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine node_id_hash NodeIDHash
// @engine subscene SubSceneToWorld
// @param axis_to_rotate vec3 0.0,0.0,1.0 "Axis to Rotate"
// @param local_to_subscene bool true "Local to Subscene"
// Curve y is 6.28: the Curve resource needs max_value >= 6.28.
// @param rotation_speed curve 0.0,6.28,-6.28,-6.28;1.0,0.0,-6.28,-6.28 "Rotation Speed"
// @param rotation_speed_variance float 0.0 "Rotation Speed (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,At_Spawn_Time} Particle_Duration "Lifetime Type"
// @param spline_behavior int{Original_Behavior,Prevent_Negative_Values,Prevent_Positive_Values} Original_Behavior "Spline Behavior"
// @status unverified
void poeg_rotationspeedworld(inout vec3 p_kin_ang_vel, float p_phase, float p_seed, float e_phase, float em_seed, float em_phase, float node_id_hash, mat4 subscene, vec3 axis_to_rotate, bool local_to_subscene, sampler2D rotation_speed, float rotation_speed_variance, int lifetime_type, int spline_behavior) {
	vec3 h = poe_hs(vec3(p_seed, em_seed, node_id_hash));
	float life = poe_selectchannel(vec4(p_phase, em_phase, e_phase, 0.0), uint(lifetime_type));
	float s = poep06_splinebehave(poe_samplespline5(rotation_speed, rotation_speed_variance, life, h.x), spline_behavior);
	vec3 axis = local_to_subscene ? (subscene * vec4(axis_to_rotate, 0.0)).xyz : axis_to_rotate;
	p_kin_ang_vel = p_kin_ang_vel + poep06_makeangularvelocity(axis, s);
}

// ---------------------------------------------------------------- kinematic/triggerangularvelocity
// @graph gpuparticles/update/kinematic/triggerangularvelocity.fxgraph
// @stage ParticlesUpdateInit ParticlesPostIntegrate
// @slot inout p_ang_vel AngularVelocity
// @slot in p_seed ParticleSeed
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot in ph_hit Collision
// @engine em_seed EmitterSeed
// @engine node_id_hash NodeIDHash
// CustomFlag0..3 as they were at ParticlesUpdateInit (other graphs may set them before
// PostIntegrate; this graph fires on the rising edge):
// @engine flag0_init CustomFlag0AtUpdateInit
// @engine flag1_init CustomFlag1AtUpdateInit
// @engine flag2_init CustomFlag2AtUpdateInit
// @engine flag3_init CustomFlag3AtUpdateInit
// @param angular_velocity vec2 0.0,1.7453292608261108 "Angular Velocity"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3} Custom_Flag_0 "Condition"
// @status unverified-partial
void poeg_triggerangularvelocity(inout vec3 p_ang_vel, float p_seed, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, bool ph_hit, float em_seed, float node_id_hash, bool flag0_init, bool flag1_init, bool flag2_init, bool flag3_init, vec2 angular_velocity, int condition) {
	// TODO(port): the UpdateInit flag snapshot needs storage taken before the other update graphs
	// run; it arrives as params. Flags, ParticleSeed and Collision pass through unchanged.
	vec3 h = poe_hs(vec3(node_id_hash, em_seed, p_seed));
	vec3 axis = poe_randomdirectionincone(vec3(0.0, 0.0, -1.0), 6.28318530718, h.xz); // PoE: Tau
	float ang = mix(angular_velocity.x, angular_velocity.y, h.y);
	bool rising = !poep06_selectflag(flag0_init, flag1_init, flag2_init, flag3_init, uint(condition)) && poep06_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, uint(condition));
	p_ang_vel = (rising && !ph_hit) ? p_ang_vel + poep06_makeangularvelocity(axis, ang) : p_ang_vel;
}

// ---------------------------------------------------------------- kinematic/velocityalong
// @graph gpuparticles/update/kinematic/velocityalong.fxgraph
// @stage ParticlesUpdate
// @slot inout p_kin_vel KinematicVelocity
// @slot in p_along AlongDirection
// @slot in p_phase ParticlePhase
// @slot in p_duration ParticleDuration
// @slot in p_seed ParticleSeed
// @slot in e_phase EmitterPhase
// @slot in frame_frac FrameFrac
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// PoE gives each NodeIDHash node its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine group_member GroupMember
// @engine group_size GroupSize
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// Curve y is 100: the Curve resource needs max_value >= 100.
// @param velocity curve 0.0,100.0,-100.0,-100.0;1.0,0.0,-100.0,-100.0 "Velocity"
// @param velocity_variance float 0.0 "Velocity (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,At_Spawn_Time,Particle_Age} Particle_Duration "Lifetime Type"
// @param velocity_lock bool false "Velocity Lock"
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @param group_behaviour int{First_Index,Full_Group,Last_Index} First_Index "Group Behaviour"
// ReadParticleEmitterLockFlags:
// @param lock_movement bool false "Emitter Lock Movement"
// @status unverified
void poeg_velocityalong(inout vec3 p_kin_vel, vec3 p_along, float p_phase, float p_duration, float p_seed, float e_phase, float frame_frac, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, float em_phase, float emitter_particle_duration, float node_id_hash0, float node_id_hash1, uint group_member, uint group_size, vec4 emitter_rot, vec3 emitter_scale, vec4 emitter_prev_rot, vec3 emitter_prev_scale, sampler2D velocity, float velocity_variance, int lifetime_type, bool velocity_lock, bool condition_behavior, int condition, int group_behaviour, bool lock_movement) {
	vec3 h = poe_hs(vec3(node_id_hash0, p_seed, node_id_hash1));
	float life = poe_selectchannel(vec4(p_phase, em_phase, e_phase, poe_divide(p_phase * p_duration, emitter_particle_duration)), uint(lifetime_type));
	float s0 = poe_samplespline5(velocity, velocity_variance, life, h.x);
	vec3 sa = abs(emitter_scale);
	float s = velocity_lock ? s0 * poe_power(sa.x * sa.y * sa.z, poe_divide(1.0, 3.0)) : s0;
	vec3 d_cur = poe_rotatevecbyquat(poe_rotatevecbyquat(p_along, poe_inversequat(emitter_rot)) * emitter_scale, emitter_rot);
	vec3 d_last = poe_rotatevecbyquat(poe_rotatevecbyquat(p_along, poe_inversequat(emitter_prev_rot)) * emitter_prev_scale, emitter_prev_rot);
	vec3 dir = lock_movement ? mix(d_cur, d_last, frame_frac) : p_along;
	bool ok = poep06_condok(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	vec3 inner = ok ? p_kin_vel + s * dir : p_kin_vel;
	p_kin_vel = poep06_groupsel(group_member, group_size, group_behaviour) ? inner : p_kin_vel;
}

// ---------------------------------------------------------------- noises/curlnoise_emitpos
// @graph gpuparticles/update/noises/curlnoise_emitpos.fxgraph
// @stage ParticlesEmit
// @slot inout s_pos SpawnPosition
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine synced_rand SyncedRandomSeed
// PoE gives each NodeIDHash node its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// @param noise_frequency vec2 1.0,1.0 "Noise Frequency"
// Randomness Type: false = Per Emission, true = Per Group.
// @param randomness_type bool false "Randomness Type"
// @param noise_offset_method int{Per_Emission,Per_Group,No_Offset} No_Offset "Noise Offset Method"
// @param amplitude vec2 100.0,100.0 "Amplitude"
// @param amplitude_axis_multiplier vec3 1.0,1.0,1.0 "Amplitude Axis Multiplier"
// @param dampening_curve curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Dampening Curve"
// Dampening Function: false = Emitter Lifetime, true = Emitter Lifetime Once.
// @param dampening_function bool false "Dampening Function"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// @status unverified
void poeg_curlnoise_emitpos(inout vec3 s_pos, float em_seed, float em_phase, float emitter_time, float emitter_duration, float synced_rand, float node_id_hash0, float node_id_hash1, uint group_member, uint group_index, uint group_size, vec2 noise_frequency, bool randomness_type, int noise_offset_method, vec2 amplitude, vec3 amplitude_axis_multiplier, sampler2D dampening_curve, bool dampening_function, sampler2D over_group_multiplier) {
	// ParticlePhase, ParticlePhaseIndex and ParticleSeed pass through unchanged.
	vec3 h3 = poe_hs(vec3(node_id_hash0, randomness_type ? poe_hashuint11(group_index) : synced_rand, em_seed));
	float freq = mix(noise_frequency.x, noise_frequency.y, h3.y);
	vec3 h4 = poe_hs(vec3(uint(noise_offset_method) == 1u ? float(group_index) : em_seed, node_id_hash1, em_seed));
	vec3 off = uint(noise_offset_method) == 2u ? vec3(0.0) : h4 * 100.0;
	vec3 p = s_pos * 0.02 * freq + off;
	vec3 q0 = p + vec3(290.0, 0.0, 0.0);
	vec3 q1 = p + vec3(0.0, 100.0, 0.0);
	vec3 q2 = p + vec3(0.0, 0.0, 1900.0);
	vec3 n = vec3(poe_evolvingnoise21(q0.xy, q0.z), poe_evolvingnoise21(q1.xy, q1.z), poe_evolvingnoise21(q2.xy, q2.z));
	float amp = mix(amplitude.x, amplitude.y, h3.x);
	float damp = clamp(poe_curvetex(dampening_curve, dampening_function ? clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0) : em_phase), 0.0, 1.0);
	float og = max(poe_curvetex(over_group_multiplier, poep06_grouptime(group_member, group_size)), 0.0);
	s_pos = s_pos + (n - 0.5) * 2.0 * amp * amplitude_axis_multiplier * damp * og;
}

// ---------------------------------------------------------------- offsetlocal
// @graph gpuparticles/update/offsetlocal.fxgraph
// @stage ParticlesEmit
// @slot inout s_pos SpawnPosition
// @slot inout s_rot SpawnRotation
// @slot in p_seed ParticleSeed
// @engine em_seed EmitterSeed
// PoE gives each NodeIDHash node its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @param offset_x vec2 0.0,0.0 "Offset X"
// @param offset_y vec2 0.0,0.0 "Offset Y"
// @param offset_z vec2 0.0,0.0 "Offset Z"
// @param rotation_y vec2 0.0,0.0 "Rotation Y"
// @param rotation_x vec2 0.0,0.0 "Rotation X"
// @param rotation_z vec2 0.0,0.0 "Rotation Z"
// @param rotate_offset bool false "Rotate Offset"
// @status unverified
void poeg_offsetlocal(inout vec3 s_pos, inout vec4 s_rot, float p_seed, float em_seed, float node_id_hash0, float node_id_hash1, vec4 emitter_rot, vec3 emitter_scale, vec2 offset_x, vec2 offset_y, vec2 offset_z, vec2 rotation_y, vec2 rotation_x, vec2 rotation_z, bool rotate_offset) {
	vec3 h1 = poe_hs(vec3(em_seed, node_id_hash0, p_seed));
	vec3 off = vec3(mix(offset_x.x, offset_x.y, h1.x), mix(offset_y.x, offset_y.y, h1.y), mix(offset_z.x, offset_z.y, h1.z));
	vec3 h0 = poe_hs(vec3(p_seed, em_seed, node_id_hash1));
	vec4 qy = poe_makequat(vec3(0.0, 1.0, 0.0), mix(rotation_y.x, rotation_y.y, h0.y));
	vec4 qx = poe_makequat(vec3(1.0, 0.0, 0.0), mix(rotation_x.x, rotation_x.y, h0.x));
	vec4 qz = poe_makequat(vec3(0.0, 0.0, -1.0), mix(rotation_z.x, rotation_z.y, h0.z));
	vec4 q = poe_qmul(poe_qmul(qy, qx), qz);
	vec3 v = mix(off, poe_rotatevecbyquat(off, q), rotate_offset ? 1.0 : 0.0) * emitter_scale;
	s_pos = s_pos + poe_rotatevecbyquat(v, emitter_rot);
	s_rot = poe_qmul(s_rot, q);
}

// ---------------------------------------------------------------- physics/behaviour/air
// @graph gpuparticles/update/physics/behaviour/air.fxgraph
// @stage ParticlesIntegrateInit
// @slot inout p_pos Position
// @slot inout p_vel Velocity
// @slot in p_size Size
// @slot in p_inv_mass InverseMass
// @slot in frame_frac FrameFrac
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot in ph_on EnablePhysics
// @slot in ph_wind WindVelocity
// @slot in ph_air_density AirDensity
// @slot in ph_air_resistance AirResistance
// @engine delta_time DeltaTime
// Condition Behavior: false = Enable Air, true = Disable Air.
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @status unverified
void poeg_air(inout vec3 p_pos, inout vec3 p_vel, float p_size, float p_inv_mass, float frame_frac, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, bool ph_on, vec3 ph_wind, float ph_air_density, float ph_air_resistance, float delta_time, bool condition_behavior, int condition) {
	// (SetFlag#1 and SelectFlag#1 are unconnected in PoE.)
	bool on = poep06_condok(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition) && ph_on;
	float step_t = frame_frac * delta_time;
	vec3 dv = ph_wind - p_vel;
	float r = p_size * 0.5;
	float f = clamp(length(dv) * (ph_air_density * 0.001) * (r * r * POE_PI * (0.5 * ph_air_resistance)) * p_inv_mass * step_t, 0.0, 1.0);
	vec3 m0 = f * dv;
	p_pos = p_pos + (on ? m0 * step_t : vec3(0.0));
	p_vel = p_vel + (on ? m0 : vec3(0.0));
}

// ---------------------------------------------------------------- physics/behaviour/collision
// @graph gpuparticles/update/physics/behaviour/collision.fxgraph
// @stage ParticlesIntegrate
// @slot inout ph_collide_on EnableCollision
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,No_Condition} No_Condition "Condition"
// @status unverified
void poeg_collision(inout bool ph_collide_on, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, bool condition_behavior, int condition) {
	ph_collide_on = poep06_condok(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition) && ph_collide_on;
}

// ---------------------------------------------------------------- physics/behaviour/gravity
// @graph gpuparticles/update/physics/behaviour/gravity.fxgraph
// @stage ParticlesPhysicCalc
// @slot inout p_accel Acceleration
// @slot in p_size Size
// @slot in p_inv_mass InverseMass
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot in ph_on EnablePhysics
// @slot in ph_gravity Gravity
// @slot in ph_air_density AirDensity
// Condition Behavior: false = Enable Gravity, true = Disable Gravity.
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @status unverified
void poeg_gravity(inout vec3 p_accel, float p_size, float p_inv_mass, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, bool ph_on, vec3 ph_gravity, float ph_air_density, bool condition_behavior, int condition) {
	float r = p_size * 0.5;
	float buoyancy = r * (r * r) * POE_PI * (4.0 / 3.0) * (ph_air_density * 0.001) * p_inv_mass;
	bool on = ph_on && poep06_condok(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	p_accel = p_accel + (on ? ph_gravity * (1.0 - buoyancy) : vec3(0.0));
}

// ---------------------------------------------------------------- physics/bouncegroundbox
// @graph gpuparticles/update/physics/bouncegroundbox.fxgraph
// @stage ParticlesCollision
// @slot in p_pos Position
// @slot in p_rot Rotation
// @slot in p_size Size
// @slot in p_box_size BoxSize
// @slot in p_phase ParticlePhase
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_duration ParticleDuration
// @slot in p_seed ParticleSeed
// @slot in p_custom CustomData
// @slot in e_phase EmitterPhase
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot inout ph_hit Collision
// RecordCollision x4 (one per corner of the box face facing the ground) cannot map: its plane,
// contact positions, ground velocities, bounce, friction and enable come out here for a driver.
// @slot out collision_plane RecordCollisionPlane
// @slot out collision_pos0 RecordCollisionPosition0
// @slot out collision_pos1 RecordCollisionPosition1
// @slot out collision_pos2 RecordCollisionPosition2
// @slot out collision_pos3 RecordCollisionPosition3
// @slot out collision_vel0 RecordCollisionVelocity0
// @slot out collision_vel1 RecordCollisionVelocity1
// @slot out collision_vel2 RecordCollisionVelocity2
// @slot out collision_vel3 RecordCollisionVelocity3
// @slot out collision_bounce RecordCollisionBounciness
// @slot out collision_friction RecordCollisionFriction
// @slot out collision_enable RecordCollisionEnable
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// PoE gives each NodeIDHash node its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine group_index GroupIndex
// TerrainHeightMap position, TerrainUpDir and terrain normal at the particle:
// @engine terrain_pos TerrainPosition
// @engine terrain_up TerrainUpDir
// @engine terrain_normal TerrainNormal
// Tile ground velocity (moving ground) and the height above which it no longer applies:
// @engine ground_velocity TileGroundVelocity
// @engine ground_height_threshold TileGroundHeightThreshold
// @param box_dimensions vec3 1.0,1.0,1.0 "Box Dimensions"
// @param clip_offset vec2 1.0,1.0 "Clip Offset"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param ground_sinking_over_life curve 0.0,5.61476e-05,-5.61476e-05,-5.61476e-05;1.0,0.0,-5.61476e-05,-5.61476e-05 "Ground Sinking Over-Life"
// @param ground_sinking_lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Ground Sinking Lifetime Type"
// @param bounciness vec2 0.5,0.5 "Bounciness"
// @param friction vec2 0.15,0.15 "Friction"
// @param collider_id int 0 "Collider ID"
// Condition Behavior: false = Enable Collision, true = Disable Collision.
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @param enable_rolling bool true "Enable Rolling"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified-partial
void poeg_bouncegroundbox(vec3 p_pos, vec4 p_rot, float p_size, vec3 p_box_size, float p_phase, uint p_phase_index, float p_duration, float p_seed, float p_custom, float e_phase, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, inout bool ph_hit, out vec4 collision_plane, out vec3 collision_pos0, out vec3 collision_pos1, out vec3 collision_pos2, out vec3 collision_pos3, out vec3 collision_vel0, out vec3 collision_vel1, out vec3 collision_vel2, out vec3 collision_vel3, out float collision_bounce, out float collision_friction, out bool collision_enable, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float node_id_hash0, float node_id_hash1, uint group_index, vec3 terrain_pos, vec3 terrain_up, vec3 terrain_normal, vec3 ground_velocity, float ground_height_threshold, vec3 box_dimensions, vec2 clip_offset, int randomness_type, sampler2D ground_sinking_over_life, int ground_sinking_lifetime_type, vec2 bounciness, vec2 friction, int collider_id, bool condition_behavior, int condition, bool enable_rolling, float customdata_multiplier) {
	// TODO(port): terrain, tile ground velocity and RecordCollision (contact solve with rolling,
	// collider id) have no Godot source; FirstFaceOnBox and MovePlane are reconstructed. The
	// collision is only flagged here (ph_hit, depth = distance below the plane); collider_id and
	// enable_rolling go to the driver. Position, Rotation, CustomData, Size, BoxSize pass through.
	vec3 c0;
	vec3 c1;
	vec3 c2;
	vec3 c3;
	poe_firstfaceonbox(-terrain_normal, p_pos, p_box_size * box_dimensions, p_rot, c0, c1, c2, c3);
	vec3 h = poe_hs(vec3(randomness_type == 2 ? node_id_hash1 + poe_hashuint11(p_phase_index) : node_id_hash1, em_seed, randomness_type == 2 ? float(group_index) : (randomness_type == 1 ? node_id_hash0 : p_seed)));
	float life = poep06_life6(ground_sinking_lifetime_type, p_phase, em_phase, e_phase, p_duration, emitter_particle_duration, poe_divide(p_custom, max(customdata_multiplier, 1e-4)), emitter_time, emitter_duration);
	float sink = max(poe_curvetex(ground_sinking_over_life, life), 0.0);
	float clip = (mix(mix(clip_offset.x, clip_offset.y, h.z), -1.0, sink) - 1.0) * p_size;
	vec4 plane = poe_moveplane(poe_makeplane(terrain_normal, terrain_pos), clip);
	collision_plane = plane;
	collision_pos0 = c0;
	collision_pos1 = c1;
	collision_pos2 = c2;
	collision_pos3 = c3;
	collision_vel0 = dot(terrain_up, poe_closestpointonplane(c0, plane)) > ground_height_threshold ? vec3(0.0) : ground_velocity;
	collision_vel1 = dot(terrain_up, poe_closestpointonplane(c1, plane)) > ground_height_threshold ? vec3(0.0) : ground_velocity;
	collision_vel2 = dot(terrain_up, poe_closestpointonplane(c2, plane)) > ground_height_threshold ? vec3(0.0) : ground_velocity;
	collision_vel3 = dot(terrain_up, poe_closestpointonplane(c3, plane)) > ground_height_threshold ? vec3(0.0) : ground_velocity;
	collision_bounce = mix(bounciness.x, bounciness.y, h.x);
	collision_friction = mix(friction.x, friction.y, h.y);
	collision_enable = poep06_condok(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	float d0 = -(dot(c0, plane.xyz) + plane.w);
	float d1 = -(dot(c1, plane.xyz) + plane.w);
	float d2 = -(dot(c2, plane.xyz) + plane.w);
	float d3 = -(dot(c3, plane.xyz) + plane.w);
	ph_hit = ph_hit || (collision_enable && (d0 > 0.0 || d1 > 0.0 || d2 > 0.0 || d3 > 0.0));
}

#endif
