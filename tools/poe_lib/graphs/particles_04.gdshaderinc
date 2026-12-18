// PoE particle graph port, batch particles_04 (GPU particle graphs: velocity-driven vertex scale,
// update conditions (collision, lifetime, orphaned, group id, timeline, tmp flags, elapsed time),
// dynamic culling triggers, emit-stage spawn modifiers (colour, direction, distribution, mass, size,
// rotation, scale) and the animated-mesh / bone emitters).
// One function per .fxgraph. PoE space (cm, Z up), no conversion inside. See tools/poe_lib/REGISTRY.md.
// Requires poe_nodes.gdshaderinc, poe_nodes_shared.gdshaderinc, graphs/particles_01.gdshaderinc,
// graphs/particles_02.gdshaderinc AND graphs/particles_03.gdshaderinc to be included first: this batch
// calls particles_01's nodes (poe_makequat, poe_rotatevecbyquat, poe_randomdirectionincone,
// poe_transformfromdecomposed, poe_makehermitespline, poe_samplehermitespline(derivative),
// poe_samplespline5, poe_hashuint11, poe_subtractuint) and Lifetime helpers (poep01_lifetime,
// poep01_lt), particles_02's nodes (poe_selectchannel3, poe_compose3x3) and particles_03's hash helper
// (poep03_hp) without redefining them.
#ifndef POEG_PARTICLES_04_INC
#define POEG_PARTICLES_04_INC
#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ================================================================ new nodes (shared, guarded)

// Copied verbatim from graphs/texturing_07.gdshaderinc.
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

// MakeAngularVelocity (utilitynodes.ffx): axis scaled to `angle`, zero for a degenerate axis.
#ifndef POE_NODE_MAKEANGULARVELOCITY
#define POE_NODE_MAKEANGULARVELOCITY
vec3 poe_makeangularvelocity(vec3 axis, float angle) {
	float l = length(axis);
	return l > 1e-3 ? axis * angle / l : vec3(0.0);
}
#endif

// SelectFlag: flag `index` of four (0..3), false otherwise.
#ifndef POE_NODE_SELECTFLAG
#define POE_NODE_SELECTFLAG
bool poe_selectflag(bool f0, bool f1, bool f2, bool f3, uint index) {
	return index == 0u ? f0 : (index == 1u ? f1 : (index == 2u ? f2 : (index == 3u ? f3 : false)));
}
#endif

// GetQuatFromBasis: rotation whose forward is `forward` and up follows `up` (PoE quaternion, xyzw).
#ifndef POE_NODE_GETQUATFROMBASIS
#define POE_NODE_GETQUATFROMBASIS
vec4 poe_getquatfrombasis(vec3 forward, vec3 up) {
	vec3 a = normalize(forward);
	vec3 c = normalize(up);
	vec3 b = cross(a, c);
	c = cross(a, b);
	float t = a.x + b.y + c.z;
	vec4 r;
	if (dot(c, c) < 1e-4) {
		r = poe_getquatfromtwovecs(vec3(1.0, 0.0, 0.0), a);
	} else if (t > 0.0) {
		float s0 = sqrt(t + 1.0);
		float s1 = 0.5 / s0;
		r = vec4((c.y - b.z) * s1, (a.z - c.x) * s1, (b.x - a.y) * s1, 0.5 * s0);
	} else if (a.x > b.y && a.x > c.z) {
		float s0 = sqrt(1.0 + a.x - b.y - c.z);
		float s1 = 0.5 / s0;
		r = vec4(0.5 * s0, (b.x + a.y) * s1, (a.z + c.x) * s1, (c.y - b.z) * s1);
	} else if (b.y > c.z) {
		float s0 = sqrt(1.0 + b.y - a.x - c.z);
		float s1 = 0.5 / s0;
		r = vec4((b.x + a.y) * s1, 0.5 * s0, (c.y + b.z) * s1, (a.z - c.x) * s1);
	} else {
		float s0 = sqrt(1.0 + c.z - a.x - b.y);
		float s1 = 0.5 / s0;
		r = vec4((a.z + c.x) * s1, (c.y + b.z) * s1, 0.5 * s0, (b.x - a.y) * s1);
	}
	return normalize(vec4(-r.xyz, r.w));
}
#endif

// ================================================================ batch-local helpers

// SetFlag: replace flag `index` (0..3) with `v`, keep the others.
void poep04_setflag(inout bool f0, inout bool f1, inout bool f2, inout bool f3, uint index, bool v) {
	f0 = index == 0u ? v : f0;
	f1 = index == 1u ? v : f1;
	f2 = index == 2u ? v : f2;
	f3 = index == 3u ? v : f3;
}

// Bone emitter Spawn bone slots: written when `write` (last group member, or not combining), kept on
// the first member, cleared otherwise.
void poep04_boneslots(inout bool s_bone_on, inout uint s_bone_index, inout float s_bone_frac, bool wr, bool first, uint index, float frac) {
	s_bone_on = wr ? true : (first ? s_bone_on : false);
	s_bone_index = wr ? index : (first ? s_bone_index : 0u);
	s_bone_frac = wr ? frac : (first ? s_bone_frac : 0.0);
}

// Combine-with-previous-emitter weight: member / max(size - 1, 1).
float poep04_groupalpha(uint group_member, uint group_size) {
	return poe_divide(float(group_member), float(max(poe_subtractuint(group_size, 1u), 1u)));
}

// ================================================================ graphs

// ---------------------------------------------------------------- velocityscale_xyz
// @graph gpuparticles/render/vtx/velocityscale_xyz.fxgraph
// @stage VertexInit LocalTransform
// @slot inout particle_scale VertexParticleScale
// @slot in particle_vel VertexParticleVelocity
// @slot inout vtx_pos VertexPosition
// @engine random_seed RandomSeed
// @engine em_seed EmitterSeed
// @engine graph_id_hash GraphIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine pass_id PassID
// @engine group_index GroupIndex
// @param max_min_x_scale vec2 1.0,1.0 "Max & Min X Scale"
// @param velocity vec2 500.0,0.0 "Velocity ( Max & Min )"
// @param x_scale_randomness vec2 1.0,1.0 "X Scale Randomness"
// @param randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param max_min_y_scale vec2 1.0,1.0 "Max & Min Y Scale"
// @param y_scale_randomness vec2 1.0,1.0 "Y Scale Randomness"
// @param max_min_z_scale vec2 1.0,1.0 "Max & Min Z Scale"
// @param z_scale_randomness vec2 1.0,1.0 "Z Scale Randomness"
// false = VertexPosition ( Local ), true = ParticleScale ( Local ):
// @param what_to_scale bool true "What to Scale"
// @status unverified
void poeg_velocityscale_xyz(inout vec3 particle_scale, vec3 particle_vel, inout vec3 vtx_pos, float random_seed, float em_seed, float graph_id_hash, float synced_rand, uint pass_id, uint group_index, vec2 max_min_x_scale, vec2 velocity, vec2 x_scale_randomness, int randomness_type, vec2 max_min_y_scale, vec2 y_scale_randomness, vec2 max_min_z_scale, vec2 z_scale_randomness, bool what_to_scale) {
	float range = velocity.x - velocity.y;
	float t = clamp(range < 1e-4 ? 0.0 : poe_divide(length(particle_vel) - velocity.y, range), 0.0, 1.0);
	float k = -0.804; // PoE: -0.8040000200271606
	vec3 h = poe_hs(poep03_hp(uint(max(randomness_type, 0)), vec3(k, em_seed, random_seed), k, random_seed, em_seed, graph_id_hash, synced_rand, pass_id, group_index));
	vec3 s = vec3(mix(max_min_x_scale.y, max_min_x_scale.x, t) * mix(x_scale_randomness.x, x_scale_randomness.y, h.y),
			mix(max_min_y_scale.y, max_min_y_scale.x, t) * mix(y_scale_randomness.x, y_scale_randomness.y, h.x),
			mix(max_min_z_scale.y, max_min_z_scale.x, t) * mix(z_scale_randomness.x, z_scale_randomness.y, h.z));
	particle_scale = what_to_scale ? particle_scale * s : particle_scale;
	vtx_pos = what_to_scale ? vtx_pos : vtx_pos * s;
}

// ---------------------------------------------------------------- condition_collision
// @graph gpuparticles/update/conditions/condition_collision.fxgraph
// @stage ParticlesEmitCalc
// @slot in p_respawned IsRespawned
// @slot inout p_flag0 CustomFlag0
// @slot inout p_flag1 CustomFlag1
// @slot inout p_flag2 CustomFlag2
// @slot inout p_flag3 CustomFlag3
// @param custom_flag int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3} Custom_Flag_0 "Custom Flag"
// @status unverified
void poeg_condition_collision_emit(bool p_respawned, inout bool p_flag0, inout bool p_flag1, inout bool p_flag2, inout bool p_flag3, int custom_flag) {
	uint cf = uint(max(custom_flag, 0));
	poep04_setflag(p_flag0, p_flag1, p_flag2, p_flag3, cf, p_respawned ? false : poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, cf));
}

// @graph gpuparticles/update/conditions/condition_collision.fxgraph
// @stage ParticlesPostIntegrate
// @slot inout p_flag0 CustomFlag0
// @slot inout p_flag1 CustomFlag1
// @slot inout p_flag2 CustomFlag2
// @slot inout p_flag3 CustomFlag3
// @slot in ph_collide_on EnableCollision
// @slot in ph_hit Collision
// IsColliderID(Collider ID): hit this frame:
// @engine trig_hit ColliderIDHit
// @param custom_flag int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3} Custom_Flag_0 "Custom Flag"
// Only selects which collider IsColliderID tests (the driver resolves trig_hit from it):
// @param collider_id int 0 "Collider ID"
// false = No, true = Yes:
// @param trigger_with_no_collision bool false "Trigger with no Collision"
// @status unverified-partial
void poeg_condition_collision_update(inout bool p_flag0, inout bool p_flag1, inout bool p_flag2, inout bool p_flag3, bool ph_collide_on, bool ph_hit, bool trig_hit, int custom_flag, int collider_id, bool trigger_with_no_collision) {
	// TODO(port): IsColliderID needs per-collider ids in the collision manifold; trig_hit comes from the
	// driver (Godot particle collision has no collider id). Collision (ph_hit) is passed through.
	uint cf = uint(max(custom_flag, 0));
	bool hit = trig_hit && (ph_collide_on || trigger_with_no_collision);
	poep04_setflag(p_flag0, p_flag1, p_flag2, p_flag3, cf, poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, cf) || hit);
}

// ---------------------------------------------------------------- condition_lifetime
// @graph gpuparticles/update/conditions/condition_lifetime.fxgraph
// @stage ParticlesUpdate
// @slot in p_respawned IsRespawned
// @slot in p_phase ParticlePhase
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_duration ParticleDuration
// @slot in p_custom CustomData
// @slot in p_seed ParticleSeed
// @slot in e_phase EmitterPhase
// @slot in p_group_vtx VertexGroupID
// @slot inout p_flag0 CustomFlag0
// @slot inout p_flag1 CustomFlag1
// @slot inout p_flag2 CustomFlag2
// @slot inout p_flag3 CustomFlag3
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// Three NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine group_index GroupIndex
// @engine group_member GroupMember
// @engine group_size GroupSize
// @engine group_count VertexGroupCount
// AnimationData.attached_animation_speed (speed multiplier of the attached animation; 1 when none):
// @engine attached_anim_speed AttachedAnimationSpeed
// @param custom_flag int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3} Custom_Flag_0 "Custom Flag"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param lifetime_percentage vec2 0.0,0.0 "Lifetime Percentage"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param animation_speed_influence int{None,Lifetime_+_Group_Delay,Lifetime_Percentage,Group_Delay} None "Animation Speed influence:"
// @param lifetime_group_delay vec2 0.0,0.0 "Lifetime Group Delay"
// @param group_delay_behavior int{Particle_Group,Reverse_Particle_Group,Vertex_Group,Reverse_Vertex_Group,Random} Particle_Group "Group Delay Behavior"
// false = Greater Than, true = Lesser Than:
// @param threshold_type bool false "Threshold Type"
// @status unverified-partial
void poeg_condition_lifetime(bool p_respawned, float p_phase, uint p_phase_index, float p_duration, float p_custom, float p_seed, float e_phase, uint p_group_vtx, inout bool p_flag0, inout bool p_flag1, inout bool p_flag2, inout bool p_flag3, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float node_id_hash0, float node_id_hash1, float node_id_hash2, uint group_index, uint group_member, uint group_size, uint group_count, float attached_anim_speed, int custom_flag, int lifetime_type, vec2 lifetime_percentage, int randomness_type, int animation_speed_influence, vec2 lifetime_group_delay, int group_delay_behavior, bool threshold_type) {
	// TODO(port): attached_anim_speed (AnimationData) has no Godot source; the driver feeds it.
	uint cf = uint(max(custom_flag, 0));
	uint rt = uint(max(randomness_type, 0));
	uint asi = uint(max(animation_speed_influence, 0));
	uint gdb = uint(max(group_delay_behavior, 0));
	float life = poep01_lifetime(poep01_lt(lifetime_type),
			vec4(p_phase, em_phase, e_phase, poe_divide(p_phase * p_duration, emitter_particle_duration)),
			vec4(p_custom, clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0), vec4(0.0));
	vec3 h2 = poe_hs(vec3(em_seed, rt == 2u ? node_id_hash1 + poe_hashuint11(p_phase_index) : node_id_hash1,
			rt == 2u ? float(group_index) : (rt == 1u ? node_id_hash2 : p_seed)));
	bool vg = gdb == 2u || gdb == 3u;
	uint idx = vg ? p_group_vtx : group_member;
	uint cnt = vg ? group_count : group_size;
	vec3 h1 = poe_hs(vec3(poe_hash3i(ivec3(int(idx), int(group_index), int(p_phase_index))).x, em_seed, node_id_hash0));
	float lp = mix(lifetime_percentage.x, lifetime_percentage.y, h2.x);
	lp = (asi == 1u || asi == 2u) ? poe_divide(lp, attached_anim_speed) : lp;
	float gd = mix(lifetime_group_delay.x, lifetime_group_delay.y, h2.y);
	gd = (asi == 1u || asi == 3u) ? poe_divide(gd, attached_anim_speed) : gd;
	uint order = (gdb == 1u || gdb == 3u) ? poe_subtractuint(cnt, idx + 1u) : idx;
	float ordered = poe_divide(gd, float(max(poe_subtractuint(cnt, 1u), 1u))) * float(order);
	float delay = !((gdb == 0u || gdb == 1u) || vg) ? gd * h1.y : ordered;
	float thr = lp + delay;
	bool ok = threshold_type ? life < thr : life > thr;
	bool cur = poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, cf);
	poep04_setflag(p_flag0, p_flag1, p_flag2, p_flag3, cf, p_respawned ? false : (cur || ok));
}

// ---------------------------------------------------------------- condition_orphaned
// @graph gpuparticles/update/conditions/condition_orphaned.fxgraph
// @stage ParticlesUpdate
// @slot in p_respawned IsRespawned
// @slot inout p_flag0 CustomFlag0
// @slot inout p_flag1 CustomFlag1
// @slot inout p_flag2 CustomFlag2
// @slot inout p_flag3 CustomFlag3
// @param custom_flag int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3} Custom_Flag_0 "Custom Flag"
// @param orphan_condition int{Emitter_Time_Expired,Orphaned_by_AO,Any} Emitter_Time_Expired "Orphan Condition"
// DynamicBool, only honoured in PoE's tool (IsTool):
// @param debug_make_orphan bool false "debug_MakeOrphan"
// ReadParticleEmitterFlags:
// @param is_alive bool true "Emitter Is Alive"
// @param is_interrupted bool false "Emitter Is Interrupted"
// @status unverified
void poeg_condition_orphaned(bool p_respawned, inout bool p_flag0, inout bool p_flag1, inout bool p_flag2, inout bool p_flag3, int custom_flag, int orphan_condition, bool debug_make_orphan, bool is_alive, bool is_interrupted) {
	uint cf = uint(max(custom_flag, 0));
	bool orphan = poe_selectflag(!is_alive, is_interrupted, !is_alive || is_interrupted, false, uint(max(orphan_condition, 0)));
	bool cur = poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, cf);
	poep04_setflag(p_flag0, p_flag1, p_flag2, p_flag3, cf, p_respawned ? false : (cur || orphan || (debug_make_orphan && false /* PoE: IsTool */)));
}

// ---------------------------------------------------------------- condition_particlegroupid
// @graph gpuparticles/update/conditions/condition_particlegroupid.fxgraph
// @stage ParticlesEmitInit
// @slot in p_respawned IsRespawned
// @slot inout p_flag0 CustomFlag0
// @slot inout p_flag1 CustomFlag1
// @slot inout p_flag2 CustomFlag2
// @slot inout p_flag3 CustomFlag3
// @engine group_member GroupMember
// @param custom_flag int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3} Custom_Flag_0 "Custom Flag"
// PoE range 0..63:
// @param min_group_id int 0 "Min Group ID"
// @param max_group_id int 0 "Max Group ID"
// @status unverified
void poeg_condition_particlegroupid(bool p_respawned, inout bool p_flag0, inout bool p_flag1, inout bool p_flag2, inout bool p_flag3, uint group_member, int custom_flag, int min_group_id, int max_group_id) {
	// IsRespawned is only passed through in PoE.
	uint cf = uint(max(custom_flag, 0));
	bool inside = !(group_member < uint(max(min_group_id, 0)) || group_member > uint(max(max_group_id, 0)));
	poep04_setflag(p_flag0, p_flag1, p_flag2, p_flag3, cf, poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, cf) || inside);
}

// ---------------------------------------------------------------- condition_timelineresume
// @graph gpuparticles/update/conditions/condition_timelineresume.fxgraph
// @stage ParticlesSetup
// @slot inout tmp_flag1 ComputeTmpFlag1
// @slot inout tmp_flag2 ComputeTmpFlag2
// @slot inout tmp_flag3 ComputeTmpFlag3
// @slot inout tmp_flag4 ComputeTmpFlag4
// @param condition_value float 0.0 "Condition Value"
// false = Greater Than, true = Less Than:
// @param condition_comparisson_type bool false "Condition Comparisson Type"
// @param custom_flag int{Custom_Tmp_1,Custom_Tmp_2,Custom_Tmp_3,Custom_Tmp_4} Custom_Tmp_1 "Custom Flag"
// TimelineFloat:
// @param resume_particle_ctrl float 0.0 "resume_PARTICLE_CTRL"
// @status unverified
void poeg_condition_timelineresume(inout bool tmp_flag1, inout bool tmp_flag2, inout bool tmp_flag3, inout bool tmp_flag4, float condition_value, bool condition_comparisson_type, int custom_flag, float resume_particle_ctrl) {
	bool v = (resume_particle_ctrl > condition_value) != condition_comparisson_type;
	poep04_setflag(tmp_flag1, tmp_flag2, tmp_flag3, tmp_flag4, uint(max(custom_flag, 0)), v);
}

// ---------------------------------------------------------------- elapsedfromcondition
// @graph gpuparticles/update/conditions/elapsedfromcondition.fxgraph
// @stage ParticlesEmit
// @slot in p_respawned IsRespawned
// @slot inout p_custom CustomData
// @status unverified
void poeg_elapsedfromcondition_emit(bool p_respawned, inout float p_custom) {
	p_custom = p_respawned ? 0.0 : p_custom;
}

// @graph gpuparticles/update/conditions/elapsedfromcondition.fxgraph
// (ParticlesUpdateInit only passes Spawn* slots through; nothing to compute there.)
// @stage ParticlesUpdateInit ParticlesUpdate
// @slot in p_seed ParticleSeed
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot inout p_custom CustomData
// @engine em_seed EmitterSeed
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine group_index GroupIndex
// @engine delta_time DeltaTime
// @engine particle_delta_time ParticleDeltaTime
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3} Custom_Flag_0 "Condition"
// false = Simulation Time, true = Particle Duration:
// @param time_selection bool true "Time Selection"
// @param time_override_range vec2 1.0,1.0 "Time Override"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @status unverified
void poeg_elapsedfromcondition_update(float p_seed, uint p_phase_index, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, inout float p_custom, float em_seed, float node_id_hash0, float node_id_hash1, uint group_index, float delta_time, float particle_delta_time, int condition, bool time_selection, vec2 time_override_range, int randomness_type) {
	uint rt = uint(max(randomness_type, 0));
	bool f = poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, uint(max(condition, 0)));
	float dt = time_selection ? particle_delta_time : delta_time;
	vec3 h = poe_hs(vec3(rt == 2u ? node_id_hash1 + poe_hashuint11(p_phase_index) : node_id_hash1, em_seed,
			rt == 2u ? float(group_index) : (rt == 1u ? node_id_hash0 : p_seed)));
	float tov = mix(time_override_range.x, time_override_range.y, h.y);
	float base = !f ? 0.0 : p_custom;
	p_custom = f ? base + poe_divide(dt, tov) : p_custom;
}

// ---------------------------------------------------------------- tmp_to_condition
// @graph gpuparticles/update/conditions/tmp_to_condition.fxgraph
// @stage ParticlesUpdate
// @slot in tmp_flag1 ComputeTmpFlag1
// @slot in tmp_flag2 ComputeTmpFlag2
// @slot in tmp_flag3 ComputeTmpFlag3
// @slot in tmp_flag4 ComputeTmpFlag4
// @slot inout p_flag0 CustomFlag0
// @slot inout p_flag1 CustomFlag1
// @slot inout p_flag2 CustomFlag2
// @slot inout p_flag3 CustomFlag3
// @param tmp_flag int{Tmp_Flag_1,Tmp_Flag_2,Tmp_Flag_3,Tmp_Flag_4} Tmp_Flag_1 "Tmp Flag"
// @param negate bool false "Negate"
// @param custom_flag int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3} Custom_Flag_0 "Custom Flag"
// false = No, true = Yes:
// @param retain_custom_flags_values bool false "Retain Custom Flags Values"
// @status unverified
void poeg_tmp_to_condition(bool tmp_flag1, bool tmp_flag2, bool tmp_flag3, bool tmp_flag4, inout bool p_flag0, inout bool p_flag1, inout bool p_flag2, inout bool p_flag3, int tmp_flag, bool negate, int custom_flag, bool retain_custom_flags_values) {
	uint cf = uint(max(custom_flag, 0));
	bool t = poe_selectflag(tmp_flag1, tmp_flag2, tmp_flag3, tmp_flag4, uint(max(tmp_flag, 0))) != negate;
	bool keep = poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, cf) && retain_custom_flags_values;
	poep04_setflag(p_flag0, p_flag1, p_flag2, p_flag3, cf, t || keep);
}

// ---------------------------------------------------------------- donttriggeronspawn
// @graph gpuparticles/update/dynamicculling/donttriggeronspawn.fxgraph
// @stage ParticlesEmitInit
// @slot in p_respawned IsRespawned
// @slot inout p_dyn_cull_trigger TriggerDynamicCulling
// @status unverified
void poeg_donttriggeronspawn(bool p_respawned, inout bool p_dyn_cull_trigger) {
	p_dyn_cull_trigger = !p_respawned && p_dyn_cull_trigger;
}

// ---------------------------------------------------------------- triggereveryframe
// @graph gpuparticles/update/dynamicculling/triggereveryframe.fxgraph
// (ParticlesUpdateInit only passes slots through.)
// @stage ParticlesUpdateInit ParticlesPostIntegrate
// @slot in p_pos Position
// @slot in p_respawned IsRespawned
// @slot in p_dyn_culled IsDynamicCulled
// @slot inout p_dyn_cull_trigger TriggerDynamicCulling
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// Project (PoE world position -> screen 0..1) needs the view-projection:
// @engine proj Projection
// @engine view View
// GetSubFrameIndex (asuint(frame_delta_time.w)); 0 when the sim runs one step per frame:
// @engine sub_frame_index SubFrameIndex
// @param trigger_off_screen bool true "Trigger Off Screen"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @status unverified-partial
void poeg_triggereveryframe(vec3 p_pos, bool p_respawned, bool p_dyn_culled, inout bool p_dyn_cull_trigger, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, mat4 proj, mat4 view, uint sub_frame_index, bool trigger_off_screen, int condition) {
	// TODO(port): sub_frame_index has no Godot source (0 for one step per frame); proj/view must map PoE
	// world space to clip space for the on-screen test.
	uint c = uint(max(condition, 0));
	vec2 pp = poe_project_world(proj, view, p_pos);
	bool onscreen = pp.x > 0.0 && pp.x < 1.0 && pp.y > 0.0 && pp.y < 1.0;
	bool cond = poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, c) || c == 4u;
	p_dyn_cull_trigger = p_dyn_cull_trigger || ((((trigger_off_screen || onscreen) && !p_respawned) && !p_dyn_culled) && (cond && sub_frame_index == 0u));
}

// ---------------------------------------------------------------- triggeronaggression
// @graph gpuparticles/update/dynamicculling/triggeronaggression.fxgraph
// @stage ParticlesPostIntegrate
// @slot in p_pos Position
// @slot in p_seed ParticleSeed
// @slot inout p_dyn_cull_trigger TriggerDynamicCulling
// @engine em_seed EmitterSeed
// @engine node_id_hash NodeIDHash
// Project (PoE world position -> screen 0..1) needs the view-projection:
// @engine proj Projection
// @engine view View
// DynamicCullingAggression: this frame's and last frame's aggression (0..1):
// @engine cull_aggression DynamicCullingAggression
// @engine cull_last_aggression DynamicCullingLastAggression
// GetSubFrameIndex (asuint(frame_delta_time.w)); 0 when the sim runs one step per frame:
// @engine sub_frame_index SubFrameIndex
// @param trigger_off_screen bool true "Trigger Off Screen"
// @param aggression_threshold vec2 0.25,0.25 "Aggression Threshold"
// @status unverified-partial
void poeg_triggeronaggression(vec3 p_pos, float p_seed, inout bool p_dyn_cull_trigger, float em_seed, float node_id_hash, mat4 proj, mat4 view, float cull_aggression, float cull_last_aggression, uint sub_frame_index, bool trigger_off_screen, vec2 aggression_threshold) {
	// TODO(port): dynamic-culling aggression and sub_frame_index have no Godot source; the driver feeds them.
	vec3 h = poe_hs(vec3(p_seed, node_id_hash, em_seed));
	vec2 pp = poe_project_world(proj, view, p_pos);
	bool onscreen = pp.x > 0.0 && pp.x < 1.0 && pp.y > 0.0 && pp.y < 1.0;
	bool aggr = cull_aggression > mix(aggression_threshold.x, aggression_threshold.y, h.y) && cull_aggression > min(cull_last_aggression, 1.0 - 1e-4);
	p_dyn_cull_trigger = p_dyn_cull_trigger || (((trigger_off_screen || onscreen) && aggr) && sub_frame_index == 0u);
}

// ---------------------------------------------------------------- emitcolour
// @graph gpuparticles/update/emitcolour.fxgraph
// @stage ParticlesEmit
// @slot inout s_color SpawnColor
// @engine em_phase EmitterPhase
// SplineColour, sampled at the emitter phase:
// @param emit_colour_r curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Emit Colour"
// @param emit_colour_g curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Emit Colour (G)"
// @param emit_colour_b curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Emit Colour (B)"
// @param emit_colour_a curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Emit Colour (A)"
// @status unverified
void poeg_emitcolour(inout vec4 s_color, float em_phase, sampler2D emit_colour_r, sampler2D emit_colour_g, sampler2D emit_colour_b, sampler2D emit_colour_a) {
	s_color *= vec4(poe_curvetex(emit_colour_r, em_phase), poe_curvetex(emit_colour_g, em_phase), poe_curvetex(emit_colour_b, em_phase), poe_curvetex(emit_colour_a, em_phase));
}

// ---------------------------------------------------------------- emitdirectiontarget_local
// @graph gpuparticles/update/emitdirectiontarget_local.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot in p_phase_index ParticlePhaseIndex
// @slot in frame_frac FrameFrac
// @slot in e_shape_pos PositionOnShape
// @slot in s_pos SpawnPosition
// @slot inout s_dir SpawnDirection
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine group_index GroupIndex
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// SplineGrayscale (emitter-local target offset, cm), sampled at the emitter phase; the Curve resources
// need min/max_value covering the authored offsets:
// @param x_position curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "X Position"
// @param y_position curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Y Position"
// @param z_position curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Z Position"
// false = Object, true = Point On Shape:
// @param target bool false "Target"
// false = Towards, true = Away:
// @param facing_mode bool false "Facing Mode"
// @param y_offset vec2 0.0,0.0 "Y Offset"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param x_offset vec2 0.0,0.0 "X Offset"
// @param z_offset vec2 0.0,0.0 "Z Offset"
// @status unverified
void poeg_emitdirectiontarget_local(float p_seed, uint p_phase_index, float frame_frac, vec3 e_shape_pos, vec3 s_pos, inout vec3 s_dir, float em_seed, float em_phase, float node_id_hash1, float node_id_hash2, uint group_index, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, sampler2D x_position, sampler2D y_position, sampler2D z_position, bool target, bool facing_mode, vec2 y_offset, int randomness_type, vec2 x_offset, vec2 z_offset) {
	uint rt = uint(max(randomness_type, 0));
	vec3 off = vec3(poe_curvetex(x_position, em_phase), poe_curvetex(y_position, em_phase), poe_curvetex(z_position, em_phase));
	vec3 obj = mix(poe_transformfromdecomposed(off, emitter_pos, emitter_rot, emitter_scale),
			poe_transformfromdecomposed(off, emitter_prev_pos, emitter_prev_rot, emitter_prev_scale), frame_frac);
	vec3 tgt = target ? e_shape_pos : obj;
	vec3 d = tgt - s_pos;
	d = facing_mode ? -d : d;
	vec3 dn = d / max(length(d), 1e-4);
	vec3 h = poe_hs(vec3(em_seed, rt == 2u ? node_id_hash1 + poe_hashuint11(p_phase_index) : node_id_hash1,
			rt == 2u ? float(group_index) : (rt == 1u ? node_id_hash2 : p_seed)));
	vec4 q = poe_qmul(poe_qmul(poe_makequat(vec3(0.0, 1.0, 0.0), mix(y_offset.x, y_offset.y, h.z)),
			poe_makequat(vec3(1.0, 0.0, 0.0), mix(x_offset.x, x_offset.y, h.y))),
			poe_makequat(vec3(0.0, 0.0, -1.0), mix(z_offset.x, z_offset.y, h.x)));
	s_dir = poe_rotatevecbyquat(dn, q);
}

// ---------------------------------------------------------------- emitdistributionalong
// @graph gpuparticles/update/emitdistributionalong.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot in p_phase_index ParticlePhaseIndex
// @slot in frame_frac FrameFrac
// @slot in s_dir SpawnDirection
// @slot inout s_pos SpawnPosition
// @engine em_seed EmitterSeed
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine group_index GroupIndex
// @engine group_member GroupMember
// @engine group_size GroupSize
// @engine emitter_scale EmitterScale
// @engine emitter_prev_scale EmitterLastScale
// @engine particle_index ParticleIndex
// ReadParticleEmitterData.particle_count:
// @engine particle_count ParticleCount
// @param distribution_distance vec2 100.0,100.0 "Distribution Distance"
// @param randomness_type int{Per_Emission,Per_Group} Per_Emission "Randomness Type"
// false = Unlocked, true = Locked to Object Scale:
// @param distribution_distance_locking bool false "Distribution Distance Locking"
// false = Group, true = Particle:
// @param distribution_type bool false "Distribution Type"
// @param cone_angle vec2 0.0,0.0 "Cone Angle"
// @param cone_size_behavior int{Particle-driven,Group-driven} Particle-driven "Cone Size Behavior"
// @status unverified
void poeg_emitdistributionalong(float p_seed, uint p_phase_index, float frame_frac, vec3 s_dir, inout vec3 s_pos, float em_seed, float node_id_hash0, float node_id_hash1, uint group_index, uint group_member, uint group_size, vec3 emitter_scale, vec3 emitter_prev_scale, uint particle_index, uint particle_count, vec2 distribution_distance, int randomness_type, bool distribution_distance_locking, bool distribution_type, vec2 cone_angle, int cone_size_behavior) {
	vec3 h0 = poe_hs(vec3(randomness_type == 1 ? float(group_index) : em_seed, em_seed, node_id_hash0));
	vec3 h1 = poe_hs(vec3(em_seed, cone_size_behavior == 1 ? float(group_index) : p_seed, node_id_hash1 + poe_hashuint11(p_phase_index)));
	float dist = mix(distribution_distance.x, distribution_distance.y, h0.y);
	vec3 sc = mix(emitter_scale, emitter_prev_scale, frame_frac);
	dist = distribution_distance_locking ? dist * poe_power(sc.x * sc.y * sc.z, 1.0 / 3.0) : dist;
	float den = distribution_type ? float(particle_count) : float(max(poe_subtractuint(group_size, 1u), 1u));
	float num = distribution_type ? float(particle_index) : float(group_member);
	vec3 dir = s_dir * (poe_divide(dist, den) * num);
	float cone = mix(cone_angle.x, cone_angle.y, h0.x) * 0.5;
	s_pos += poe_randomdirectionincone(dir, cone, h1.xz);
}

// ---------------------------------------------------------------- emitdistributionbetweenbones
// @graph gpuparticles/update/emitdistributionbetweenbones.fxgraph
// @stage ParticlesEmit
// @slot in s_dir SpawnDirection
// @slot inout s_pos SpawnPosition
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine group_member GroupMember
// @engine group_size GroupSize
// @engine particle_index ParticleIndex
// ReadParticleEmitterData.particle_count:
// @engine particle_count ParticleCount
// GetEmitterBonePosition(0) and (1), emitter-local, current frame (reverse_bones applied by the driver):
// @engine bone_p0 EmitterBonePosition0
// @engine bone_p1 EmitterBonePosition1
// false = Group, true = Particle:
// @param distribution_type bool false "Distribution Type"
// @status unverified-partial
void poeg_emitdistributionbetweenbones(vec3 s_dir, inout vec3 s_pos, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, uint group_member, uint group_size, uint particle_index, uint particle_count, vec3 bone_p0, vec3 bone_p1, bool distribution_type) {
	// TODO(port): emitter bone positions (GetEmitterBonePosition) come from the driver.
	vec3 b0 = poe_transformfromdecomposed(bone_p0, emitter_pos, emitter_rot, emitter_scale);
	vec3 b1 = poe_transformfromdecomposed(bone_p1, emitter_pos, emitter_rot, emitter_scale);
	float den = distribution_type ? float(particle_count) : float(max(poe_subtractuint(group_size, 1u), 1u));
	float num = distribution_type ? float(particle_index) : float(group_member);
	s_pos += s_dir * (poe_divide(length(b0 - b1), den) * num);
}

// ---------------------------------------------------------------- emitmassmultiplier
// @graph gpuparticles/update/emitmassmultiplier.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot inout s_mass SpawnMass
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine node_id_hash NodeIDHash
// Spline5:
// @param factor curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Factor"
// @param factor_variance float 0.0 "Factor (variance)"
// @status unverified
void poeg_emitmassmultiplier(float p_seed, inout float s_mass, float em_seed, float em_phase, float node_id_hash, sampler2D factor, float factor_variance) {
	vec3 h = poe_hs(vec3(p_seed, em_seed, node_id_hash));
	s_mass = max(s_mass * poe_samplespline5(factor, factor_variance, em_phase, h.x), 1e-4);
}

// ---------------------------------------------------------------- emitmasssize
// @graph gpuparticles/update/emitmasssize.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot inout s_mass SpawnMass
// @slot inout s_size SpawnSize
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine node_id_hash NodeIDHash
// Spline5; curve y is 500: the Curve resource needs max_value >= 500.
// @param mass curve 0.0,500.0,0.0,0.0;1.0,500.0,0.0,0.0 "Mass"
// @param mass_variance float 0.0 "Mass (variance)"
// Spline5; curve y is 10: the Curve resource needs max_value >= 10.
// @param size curve 0.0,10.0,0.0,0.0;1.0,10.0,0.0,0.0 "Size"
// @param size_variance float 0.0 "Size (variance)"
// @status unverified
void poeg_emitmasssize(float p_seed, inout float s_mass, inout float s_size, float em_seed, float em_phase, float node_id_hash, sampler2D mass, float mass_variance, sampler2D size, float size_variance) {
	vec3 h = poe_hs(vec3(em_seed, node_id_hash, p_seed));
	float m = poe_samplespline5(mass, mass_variance, em_phase, h.y);
	s_mass = m < 1e-4 ? -1.0 : m;
	s_size = max(poe_samplespline5(size, size_variance, em_phase, h.x), 1e-4);
}

// ---------------------------------------------------------------- emitrotatealong
// @graph gpuparticles/update/emitrotatealong.fxgraph
// @stage ParticlesEmit
// @slot in s_dir SpawnDirection
// @slot inout s_rot SpawnRotation
// @param reference int{Z_Axis,Y_Axis,X_Axis} Z_Axis "Reference"
// false = No, true = Yes:
// @param flip_axis_direction bool false "Flip Axis Direction"
// @status unverified
void poeg_emitrotatealong(vec3 s_dir, inout vec4 s_rot, int reference, bool flip_axis_direction) {
	vec3 axis = poe_selectchannel3(vec3(0.0, 0.0, -1.0), vec3(0.0, 1.0, 0.0), vec3(1.0, 0.0, 0.0), vec3(0.0), uint(max(reference, 0)));
	axis = flip_axis_direction ? -axis : axis;
	s_rot = poe_qmul(poe_getquatfromtwovecs(poe_rotatevecbyquat(axis, s_rot), s_dir), s_rot);
}

// ---------------------------------------------------------------- emitrotaterandom
// @graph gpuparticles/update/emitrotaterandom.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot inout s_rot SpawnRotation
// @engine em_seed EmitterSeed
// @engine node_id_hash NodeIDHash
// @status unverified
void poeg_emitrotaterandom(float p_seed, inout vec4 s_rot, float em_seed, float node_id_hash) {
	vec3 h = poe_hs(vec3(p_seed, em_seed, node_id_hash));
	float phi = h.x * 6.28318530718;
	float z = (h.z - 0.5) * 2.0;
	float r = sqrt(clamp(1.0 - z * z, 0.0, 1.0));
	vec3 dir = vec3(cos(phi) * r, r * sin(phi), z);
	s_rot = poe_qmul(s_rot, poe_getquatfromtwovecs(vec3(0.0, 0.0, -1.0), dir));
}

// ---------------------------------------------------------------- emitrotationspeedrandom
// @graph gpuparticles/update/emitrotationspeedrandom.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot inout s_ang_vel SpawnAngularVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine node_id_hash NodeIDHash
// Spline5 (rad/s); the Curve resource needs min/max_value covering the authored speeds:
// @param rotation_speed curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Rotation Speed"
// @param rotation_speed_variance float 0.0 "Rotation Speed (variance)"
// @status unverified
void poeg_emitrotationspeedrandom(float p_seed, inout vec3 s_ang_vel, float em_seed, float em_phase, float node_id_hash, sampler2D rotation_speed, float rotation_speed_variance) {
	vec3 h = poe_hs(vec3(em_seed, p_seed, node_id_hash));
	float phi = h.x * 6.28318530718;
	float z = (h.y - 0.5) * 2.0;
	float r = sqrt(clamp(1.0 - z * z, 0.0, 1.0));
	vec3 axis = vec3(cos(phi) * r, r * sin(phi), z);
	s_ang_vel += poe_makeangularvelocity(axis, poe_samplespline5(rotation_speed, rotation_speed_variance, em_phase, h.z));
}

// ---------------------------------------------------------------- emitscale
// @graph gpuparticles/update/emitscale.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot in p_phase_index ParticlePhaseIndex
// @slot inout s_scale SpawnScale
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine group_index GroupIndex
// Spline5:
// @param emit_scale curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Emit Scale"
// @param emit_scale_variance float 0.0 "Emit Scale (variance)"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @status unverified
void poeg_emitscale(float p_seed, uint p_phase_index, inout vec3 s_scale, float em_seed, float em_phase, float node_id_hash1, float node_id_hash2, uint group_index, sampler2D emit_scale, float emit_scale_variance, int randomness_type) {
	uint rt = uint(max(randomness_type, 0));
	vec3 h = poe_hs(vec3(rt == 2u ? node_id_hash2 + poe_hashuint11(p_phase_index) : node_id_hash2, em_seed,
			rt == 2u ? float(group_index) : (rt == 1u ? node_id_hash1 : p_seed)));
	s_scale *= poe_samplespline5(emit_scale, emit_scale_variance, em_phase, h.z);
}

// ---------------------------------------------------------------- emitscalexyz
// @graph gpuparticles/update/emitscalexyz.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot in p_phase_index ParticlePhaseIndex
// @slot inout s_scale SpawnScale
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash4 NodeIDHash
// @engine group_index GroupIndex
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// Spline5:
// @param emit_scale_x curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Emit Scale X"
// @param emit_scale_x_variance float 0.0 "Emit Scale X (variance)"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group,Per_Object} Per_Particle "Randomness Type"
// @param emit_scale_y curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Emit Scale Y"
// @param emit_scale_y_variance float 0.0 "Emit Scale Y (variance)"
// @param emit_scale_z curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Emit Scale Z"
// @param emit_scale_z_variance float 0.0 "Emit Scale Z (variance)"
// @status unverified
void poeg_emitscalexyz(float p_seed, uint p_phase_index, inout vec3 s_scale, float em_seed, float em_phase, float node_id_hash1, float node_id_hash4, uint group_index, float synced_rand, sampler2D emit_scale_x, float emit_scale_x_variance, int randomness_type, sampler2D emit_scale_y, float emit_scale_y_variance, sampler2D emit_scale_z, float emit_scale_z_variance) {
	uint rt = uint(max(randomness_type, 0));
	vec3 h = poe_hs(vec3(rt == 2u ? node_id_hash4 + poe_hashuint11(p_phase_index) : node_id_hash4,
			poe_selectchannel(vec4(p_seed, node_id_hash1, float(group_index), synced_rand), rt),
			rt == 3u ? 0.0 : em_seed));
	s_scale *= vec3(poe_samplespline5(emit_scale_x, emit_scale_x_variance, em_phase, h.x),
			poe_samplespline5(emit_scale_y, emit_scale_y_variance, em_phase, h.y),
			poe_samplespline5(emit_scale_z, emit_scale_z_variance, em_phase, h.z));
}

// ---------------------------------------------------------------- emitspeedscale
// @graph gpuparticles/update/emitspeedscale.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot in p_respawned IsRespawned
// @slot in e_vel EmitterVelocity
// @slot inout p_culled IsCulled
// (SpawnColor is only passed through in PoE.)
// @slot in s_color SpawnColor
// @engine em_seed EmitterSeed
// @engine node_id_hash NodeIDHash
// @param particles vec2 0.0,1.0 "Particles"
// @param emitter_velocity vec2 0.0,200.0 "Emitter Velocity"
// @status unverified
void poeg_emitspeedscale(float p_seed, bool p_respawned, vec3 e_vel, inout bool p_culled, vec4 s_color, float em_seed, float node_id_hash, vec2 particles, vec2 emitter_velocity) {
	float lo = min(emitter_velocity.x, emitter_velocity.y);
	float range = max(emitter_velocity.x, emitter_velocity.y) - lo;
	float t = clamp(poe_divide(length(e_vel) - lo, range > 1e-4 ? range : 1.0), 0.0, 1.0);
	float h = poe_hs(vec3(node_id_hash, em_seed, p_seed)).x;
	p_culled = p_culled || (!(h < mix(particles.x, particles.y, t)) && p_respawned);
}

// ---------------------------------------------------------------- animatedmeshemitter
// @graph gpuparticles/update/emitter/animatedmeshemitter.fxgraph
// @stage ParticlesEmitInit
// @slot in p_seed ParticleSeed
// @slot in frame_frac FrameFrac
// @slot inout s_pos SpawnPosition
// @slot inout e_pos EmitterPosition
// @slot inout e_size EmitterSize
// @slot inout s_dir SpawnDirection
// @slot inout s_color SpawnColor
// @slot inout s_emitter_uv SpawnEmitterUVs
// @slot inout s_rot SpawnRotation
// @slot inout s_bone_on SpawnBoneEmitter
// @slot inout s_mesh_on SpawnMeshEmitter
// @slot inout s_bone_index SpawnBoneIndex
// @slot inout s_bone_frac SpawnBoneFrac
// @slot inout e_vel EmitterVelocity
// GetMeshEmitterParams/Polygon pick seed Hash33Stable(EmitterSeed, ParticleSeed, NodeIDHash#0): the driver
// picks the polygon and point from it:
// @slot out mesh_pick_seed MeshEmitterPickSeed
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine group_index GroupIndex
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine delta_time DeltaTime
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// ParticleSubFrameFrameFrac(0) and (1):
// @engine sub_frame_frac0 SubFrameFrac0
// @engine sub_frame_frac1 SubFrameFrac1
// Mesh emitter point (emitter-local), current and previous animation frame:
// @engine mesh_pos MeshEmitterPosition
// @engine mesh_prev_pos MeshEmitterPrevPosition
// @engine mesh_normal MeshEmitterNormal
// @engine mesh_prev_normal MeshEmitterPrevNormal
// @engine mesh_tangent MeshEmitterTangent
// @engine mesh_prev_tangent MeshEmitterPrevTangent
// @engine mesh_color MeshEmitterColor
// @engine mesh_uv MeshEmitterUV
// @engine mesh_uv2 MeshEmitterUV2
// @engine mesh_polygon_index MeshEmitterPolygonIndex
// @engine mesh_polygon_frac MeshEmitterPolygonFrac
// Spline5 (cm); the Curve resource needs min/max_value covering the authored offsets:
// @param surface_distance_offset curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Surface Distance Offset"
// @param surface_distance_offset_variance float 0.0 "Surface Distance Offset (variance)"
// false = Default, true = Once:
// @param shape_lifetime bool false "Shape Lifetime"
// false = Per Emission, true = Per Group:
// @param randomness_type bool false "Randomness Type"
// false = UV Set 1, true = UV Set 2:
// @param emitter_uv_set bool false "Emitter UV Set"
// false = None, true = Along Surface Normals:
// @param initial_orientation bool false "Initial Orientation"
// @status unverified-partial
void poeg_animatedmeshemitter(float p_seed, float frame_frac, inout vec3 s_pos, inout vec3 e_pos, inout vec3 e_size, inout vec3 s_dir, inout vec4 s_color, inout vec2 s_emitter_uv, inout vec4 s_rot, inout bool s_bone_on, inout bool s_mesh_on, inout uint s_bone_index, inout float s_bone_frac, inout vec3 e_vel, out vec3 mesh_pick_seed, float em_seed, float em_phase, float emitter_time, float emitter_duration, float node_id_hash0, float node_id_hash1, uint group_index, float synced_rand, float delta_time, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, float sub_frame_frac0, float sub_frame_frac1, vec3 mesh_pos, vec3 mesh_prev_pos, vec3 mesh_normal, vec3 mesh_prev_normal, vec3 mesh_tangent, vec3 mesh_prev_tangent, vec4 mesh_color, vec2 mesh_uv, vec2 mesh_uv2, uint mesh_polygon_index, float mesh_polygon_frac, sampler2D surface_distance_offset, float surface_distance_offset_variance, bool shape_lifetime, bool randomness_type, bool emitter_uv_set, bool initial_orientation) {
	// TODO(port): the mesh emitter (polygon pick, skinned point, normal, tangent, colour, UVs, current and
	// previous animation frame) has no Godot source; the driver samples it from mesh_pick_seed.
	mesh_pick_seed = poe_hs(vec3(em_seed, p_seed, node_id_hash0));
	vec3 p_now = poe_transformfromdecomposed(mix(mesh_pos, mesh_prev_pos, sub_frame_frac0), emitter_pos, emitter_rot, emitter_scale);
	vec3 p_prev = poe_transformfromdecomposed(mix(mesh_pos, mesh_prev_pos, sub_frame_frac1), emitter_prev_pos, emitter_prev_rot, emitter_prev_scale);
	vec3 pos = mix(p_now, p_prev, frame_frac);
	vec3 n = mix(poe_rotatevecbyquat(mix(mesh_normal, mesh_prev_normal, sub_frame_frac0) * emitter_scale, emitter_rot),
			poe_rotatevecbyquat(mix(mesh_normal, mesh_prev_normal, sub_frame_frac1) * emitter_prev_scale, emitter_prev_rot), frame_frac);
	vec3 tn = mix(poe_rotatevecbyquat(mix(mesh_tangent, mesh_prev_tangent, sub_frame_frac0) * emitter_scale, emitter_rot),
			poe_rotatevecbyquat(mix(mesh_tangent, mesh_prev_tangent, sub_frame_frac1) * emitter_prev_scale, emitter_prev_rot), frame_frac);
	float phase = shape_lifetime ? clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0) : em_phase;
	vec3 h = poe_hs(vec3(node_id_hash1, p_seed, randomness_type ? poe_hashuint11(group_index) : synced_rand));
	float off = poe_samplespline5(surface_distance_offset, surface_distance_offset_variance, phase, h.z);
	s_pos = pos + n * off;
	e_pos = mix(emitter_pos, emitter_prev_pos, frame_frac);
	e_size = vec3(0.0);
	s_dir = n;
	s_color = mesh_color * s_color;
	s_emitter_uv = emitter_uv_set ? mesh_uv2 : mesh_uv;
	s_rot = initial_orientation ? poe_getquatfrombasis(tn, n) : s_rot;
	s_bone_on = false;
	s_mesh_on = true;
	s_bone_index = mesh_polygon_index;
	s_bone_frac = mesh_polygon_frac;
	e_vel = (p_now - p_prev) / max(delta_time, 1e-4);
}

// ---------------------------------------------------------------- bonelineemitter
// @graph gpuparticles/update/emitter/bonelineemitter.fxgraph
// @stage ParticlesEmitInit
// @slot in p_seed ParticleSeed
// @slot in frame_frac FrameFrac
// @slot inout s_pos SpawnPosition
// @slot inout e_pos EmitterPosition
// @slot inout s_dir SpawnDirection
// @slot inout s_emitter_uv SpawnEmitterUVs
// @slot inout s_bone_on SpawnBoneEmitter
// @slot inout s_bone_index SpawnBoneIndex
// @slot inout s_bone_frac SpawnBoneFrac
// @slot inout e_vel EmitterVelocity
// FindEmitterBoneIndex input (distance along the bone chain, cm): the driver resolves bone_index0 and
// bone_frac from it (PoE does this inside the same pass):
// @slot out bone_find_dist FindEmitterBoneIndexDistance
// @engine em_seed EmitterSeed
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine group_index GroupIndex
// @engine group_member GroupMember
// @engine group_size GroupSize
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine delta_time DeltaTime
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// ReadParticleEmitterData.bone_count:
// @engine bone_count EmitterBoneCount
// GetEmitterBoneGroupLength (cm):
// @engine bone_group_length EmitterBoneGroupLength
// FindEmitterBoneIndex results: index_0 (index_1 = index_0 + 1) and the fraction between them:
// @engine bone_index0 EmitterBoneIndex0
// @engine bone_frac EmitterBoneFrac
// GetEmitterBonePosition at index_0 - 1, index_0, index_1, index_1 + 1 (emitter-local), current frame:
// @engine bone_p0 EmitterBonePosition0
// @engine bone_p1 EmitterBonePosition1
// @engine bone_p2 EmitterBonePosition2
// @engine bone_p3 EmitterBonePosition3
// GetEmitterPrevBonePosition, same indices, previous frame:
// @engine bone_prev_p0 EmitterPrevBonePosition0
// @engine bone_prev_p1 EmitterPrevBonePosition1
// @engine bone_prev_p2 EmitterPrevBonePosition2
// @engine bone_prev_p3 EmitterPrevBonePosition3
// @param start_offset vec2 0.0,0.0 "Start Offset"
// false = Per Emitter, true = Per Group:
// @param randomness_type bool false "Randomness Type"
// @param end_offset vec2 1.0,1.0 "End Offset"
// @param distribution_distance vec2 0.0,0.0 "Distribution Distance"
// @param allow_distribution_overshoot bool false "Allow Distribution Overshoot"
// @param spline_strength float 1.0 "Spline Strength"
// false = No, true = Yes:
// @param combine_with_previous_emitter bool false "Combine with Previous Emitter"
// ReadParticleEmitterFlags:
// @param reverse_bones bool false "Reverse Bones"
// @status unverified-partial
void poeg_bonelineemitter_emitter(float p_seed, float frame_frac, inout vec3 s_pos, inout vec3 e_pos, inout vec3 s_dir, inout vec2 s_emitter_uv, inout bool s_bone_on, inout uint s_bone_index, inout float s_bone_frac, inout vec3 e_vel, out float bone_find_dist, float em_seed, float node_id_hash0, float node_id_hash1, uint group_index, uint group_member, uint group_size, float synced_rand, float delta_time, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, uint bone_count, float bone_group_length, uint bone_index0, float bone_frac, vec3 bone_p0, vec3 bone_p1, vec3 bone_p2, vec3 bone_p3, vec3 bone_prev_p0, vec3 bone_prev_p1, vec3 bone_prev_p2, vec3 bone_prev_p3, vec2 start_offset, bool randomness_type, vec2 end_offset, vec2 distribution_distance, bool allow_distribution_overshoot, float spline_strength, bool combine_with_previous_emitter, bool reverse_bones) {
	// TODO(port): emitter bones (positions, chain length, FindEmitterBoneIndex) come from the driver;
	// FindEmitterBoneIndex depends on bone_find_dist computed here, so it is a two-pass loop in Godot.
	vec3 h1 = poe_hs(vec3(randomness_type ? poe_hashuint11(group_index) : synced_rand, node_id_hash1, em_seed));
	vec3 h0 = poe_hs(vec3(em_seed, node_id_hash0, p_seed));
	float len = bone_group_length;
	float alpha = poep04_groupalpha(group_member, group_size);
	float m2 = mix(start_offset.x, start_offset.y, h1.x) * len;
	float along = ((len - m2) * mix(end_offset.x, end_offset.y, h1.y)) * h0.x + m2;
	float m5 = len * (alpha * mix(distribution_distance.x, distribution_distance.y, h1.z));
	float add1 = along + (allow_distribution_overshoot ? m5 : min(m5, len - along));
	bone_find_dist = reverse_bones ? len - add1 : add1;
	vec3 n0 = poe_transformfromdecomposed(bone_p0, emitter_pos, emitter_rot, emitter_scale);
	vec3 n1 = poe_transformfromdecomposed(bone_p1, emitter_pos, emitter_rot, emitter_scale);
	vec3 n2 = poe_transformfromdecomposed(bone_p2, emitter_pos, emitter_rot, emitter_scale);
	vec3 n3 = poe_transformfromdecomposed(bone_p3, emitter_pos, emitter_rot, emitter_scale);
	vec3 q0 = poe_transformfromdecomposed(bone_prev_p0, emitter_prev_pos, emitter_prev_rot, emitter_prev_scale);
	vec3 q1 = poe_transformfromdecomposed(bone_prev_p1, emitter_prev_pos, emitter_prev_rot, emitter_prev_scale);
	vec3 q2 = poe_transformfromdecomposed(bone_prev_p2, emitter_prev_pos, emitter_prev_rot, emitter_prev_scale);
	vec3 q3 = poe_transformfromdecomposed(bone_prev_p3, emitter_prev_pos, emitter_prev_rot, emitter_prev_scale);
	vec4 nx, ny, nz, qx, qy, qz;
	poe_makehermitespline(n0, n1, n2, n3, spline_strength, nx, ny, nz);
	poe_makehermitespline(q0, q1, q2, q3, spline_strength, qx, qy, qz);
	vec3 pos = mix(poe_samplehermitespline(nx, ny, nz, bone_frac), poe_samplehermitespline(qx, qy, qz, bone_frac), frame_frac);
	vec3 der = mix(poe_samplehermitesplinederivative(nx, ny, nz, bone_frac), poe_samplehermitesplinederivative(qx, qy, qz, bone_frac), frame_frac);
	vec3 dir = reverse_bones ? -der : der;
	vec3 dn = dir / max(length(dir), 1e-4);
	vec3 p = pos + dn * abs(min(len - add1, 0.0));
	s_pos = combine_with_previous_emitter ? mix(s_pos, p, alpha) : p;
	vec3 ep = mix(emitter_pos, emitter_prev_pos, frame_frac);
	e_pos = combine_with_previous_emitter ? mix(e_pos, ep, alpha) : ep;
	s_dir = combine_with_previous_emitter ? mix(s_dir, dn, alpha) : dn;
	vec2 uv = vec2(reverse_bones ? 1.0 - h0.x : h0.x, 0.0);
	s_emitter_uv = combine_with_previous_emitter ? mix(uv, s_emitter_uv, alpha) : uv;
	bool wr = (group_member == poe_subtractuint(group_size, 1u)) || !combine_with_previous_emitter;
	poep04_boneslots(s_bone_on, s_bone_index, s_bone_frac, wr, group_member == 0u,
			reverse_bones ? poe_subtractuint(bone_count, bone_index0 + 2u) : bone_index0,
			reverse_bones ? 1.0 - bone_frac : bone_frac);
	vec3 v = (mix(n1, n2, bone_frac) - mix(q1, q2, bone_frac)) / max(delta_time, 1e-4);
	e_vel = combine_with_previous_emitter ? mix(e_vel, v, alpha) : v;
}

// ---------------------------------------------------------------- bonepointemitter
// @graph gpuparticles/update/emitter/bonepointemitter.fxgraph
// @stage ParticlesEmitInit
// @slot in p_seed ParticleSeed
// @slot in p_phase_index ParticlePhaseIndex
// @slot in frame_frac FrameFrac
// @slot inout s_pos SpawnPosition
// @slot inout e_pos EmitterPosition
// @slot inout s_dir SpawnDirection
// @slot inout s_scale SpawnScale
// @slot inout s_bone_on SpawnBoneEmitter
// @slot inout s_bone_index SpawnBoneIndex
// @slot inout s_bone_frac SpawnBoneFrac
// @slot inout e_vel EmitterVelocity
// @engine em_seed EmitterSeed
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine group_index GroupIndex
// @engine group_member GroupMember
// @engine group_size GroupSize
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine delta_time DeltaTime
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// ReadParticleEmitterData.bone_count:
// @engine bone_count EmitterBoneCount
// GetEmitterBonePosition at Target Bone, +1, +2 (emitter-local), current frame (reverse_bones applied by
// the driver):
// @engine bone_p0 EmitterBonePosition0
// @engine bone_p1 EmitterBonePosition1
// @engine bone_p2 EmitterBonePosition2
// GetEmitterPrevBonePosition, same bones, previous frame:
// @engine bone_prev_p0 EmitterPrevBonePosition0
// @engine bone_prev_p1 EmitterPrevBonePosition1
// @engine bone_prev_p2 EmitterPrevBonePosition2
// @param target_bone int 0 "Target Bone"
// @param bone_lerp vec2 0.0,0.0 "Bone Lerp"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group,Per_Object} Per_Emission "Randomness Type"
// false = No, true = Yes:
// @param combine_with_previous_emitter bool false "Combine with Previous Emitter"
// false = No, true = Yes:
// @param scale_with_bone_length bool false "Scale with Bone Length"
// @status unverified-partial
void poeg_bonepointemitter_emitter(float p_seed, uint p_phase_index, float frame_frac, inout vec3 s_pos, inout vec3 e_pos, inout vec3 s_dir, inout vec3 s_scale, inout bool s_bone_on, inout uint s_bone_index, inout float s_bone_frac, inout vec3 e_vel, float em_seed, float node_id_hash1, float node_id_hash2, uint group_index, uint group_member, uint group_size, float synced_rand, float delta_time, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, uint bone_count, vec3 bone_p0, vec3 bone_p1, vec3 bone_p2, vec3 bone_prev_p0, vec3 bone_prev_p1, vec3 bone_prev_p2, int target_bone, vec2 bone_lerp, int randomness_type, bool combine_with_previous_emitter, bool scale_with_bone_length) {
	// TODO(port): emitter bone positions (GetEmitterBonePosition / Prev) come from the driver.
	uint tb = uint(max(target_bone, 0));
	uint rt = uint(max(randomness_type, 0));
	float alpha = combine_with_previous_emitter ? poep04_groupalpha(group_member, group_size) : 1.0;
	mat3 g_now = poe_compose3x3(emitter_rot, emitter_scale);
	mat3 g_prev = poe_compose3x3(emitter_prev_rot, emitter_prev_scale);
	vec3 b0_now = g_now * bone_p0 + emitter_pos;
	vec3 b0_prev = g_prev * bone_prev_p0 + emitter_prev_pos;
	vec3 b0 = mix(b0_now, b0_prev, frame_frac);
	vec3 b1 = mix(g_now * bone_p1 + emitter_pos, g_prev * bone_prev_p1 + emitter_prev_pos, frame_frac);
	vec3 b2 = mix(g_now * bone_p2 + emitter_pos, g_prev * bone_prev_p2 + emitter_prev_pos, frame_frac);
	bool has_next = bone_count > tb + 1u;
	vec3 h = poe_hs(vec3(rt == 2u ? node_id_hash2 + poe_hashuint11(p_phase_index) : synced_rand,
			poe_selectchannel(vec4(p_seed, node_id_hash1, float(group_index), synced_rand), rt),
			rt == 3u ? 0.0 : em_seed));
	float f = has_next ? mix(bone_lerp.x, bone_lerp.y, h.z) : 0.0;
	vec3 p = b0 + f * (b1 - b0);
	s_pos = mix(s_pos, p, alpha);
	e_pos = mix(e_pos, p, alpha);
	vec3 seg = b1 - b0;
	s_dir = mix(s_dir, has_next ? seg / max(length(seg), 1e-4) : vec3(0.0, 0.0, -1.0), alpha);
	s_scale = mix(s_scale, s_scale * ((scale_with_bone_length && bone_count > tb + 2u) ? length(b0 - b2) : 1.0), alpha);
	bool wr = (group_member == poe_subtractuint(group_size, 1u)) || !combine_with_previous_emitter;
	poep04_boneslots(s_bone_on, s_bone_index, s_bone_frac, wr, group_member == 0u, tb, f);
	e_vel = mix(e_vel, (b0_now - b0_prev) / max(1e-4, delta_time), alpha);
}

// ---------------------------------------------------------------- bonesphereemitter
// @graph gpuparticles/update/emitter/bonesphereemitter.fxgraph
// @stage ParticlesEmitInit
// @slot in p_seed ParticleSeed
// @slot in frame_frac FrameFrac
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
// @engine em_phase EmitterPhase
// Emitter phase of the previous frame (lerped by FrameFrac):
// @engine em_prev_phase EmitterPrevPhase
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// Three NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash3 NodeIDHash
// @engine group_index GroupIndex
// @engine group_member GroupMember
// @engine group_size GroupSize
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @engine delta_time DeltaTime
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @engine actor_visual_size ActorVisualSizeInformation
// GetEmitterBonePosition at Target Bone and +1 (emitter-local), current frame:
// @engine bone_p0 EmitterBonePosition0
// @engine bone_p1 EmitterBonePosition1
// GetEmitterPrevBonePosition, same bones, previous frame:
// @engine bone_prev_p0 EmitterPrevBonePosition0
// @engine bone_prev_p1 EmitterPrevBonePosition1
// @param target_bone int 0 "Target Bone"
// @param bone_lerp vec2 0.0,0.0 "Bone Lerp"
// false = Per Emitter, true = Per Group:
// @param randomness_type bool false "Randomness Type"
// Spline5:
// @param filled_emitter curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Filled Emitter"
// @param filled_emitter_variance float 0.0 "Filled Emitter (variance)"
// false = Default, true = Once:
// @param emitter_lifetime bool false "Emitter Lifetime"
// Spline5 (fraction of the bone length):
// @param radius curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Radius"
// @param radius_variance float 0.0 "Radius (variance)"
// false = No, true = Yes:
// @param actorvisual_fx_scale_affects_radius bool false "ActorVisual FX Scale affects Radius"
// Spline5:
// @param cone curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Cone"
// @param cone_variance float 0.0 "Cone (variance)"
// @param cone_behavior int{Mirrored,Left_Aligned,Right_Aligned} Mirrored "Cone Behavior"
// false = No, true = Yes:
// @param combine_with_previous_emitter bool false "Combine with Previous Emitter"
// ReadParticleEmitterFlags:
// @param is_infinite bool false "Emitter Is Infinite"
// @status unverified-partial
void poeg_bonesphereemitter(float p_seed, float frame_frac, inout vec3 s_pos, inout vec3 e_pos, inout vec3 e_size, inout vec3 s_dir, inout vec2 s_emitter_uv, inout bool s_bone_on, inout uint s_bone_index, inout float s_bone_frac, inout vec3 e_vel, float em_seed, float em_phase, float em_prev_phase, float emitter_time, float emitter_duration, float node_id_hash0, float node_id_hash1, float node_id_hash3, uint group_index, uint group_member, uint group_size, float synced_rand, float delta_time, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, vec3 actor_visual_size, vec3 bone_p0, vec3 bone_p1, vec3 bone_prev_p0, vec3 bone_prev_p1, int target_bone, vec2 bone_lerp, bool randomness_type, sampler2D filled_emitter, float filled_emitter_variance, bool emitter_lifetime, sampler2D radius, float radius_variance, bool actorvisual_fx_scale_affects_radius, sampler2D cone, float cone_variance, int cone_behavior, bool combine_with_previous_emitter, bool is_infinite) {
	// TODO(port): emitter bone positions (GetEmitterBonePosition / Prev) and the previous emitter phase
	// come from the driver.
	uint tb = uint(max(target_bone, 0));
	float alpha = combine_with_previous_emitter ? poep04_groupalpha(group_member, group_size) : 1.0;
	mat3 g_now = poe_compose3x3(emitter_rot, emitter_scale);
	mat3 g_prev = poe_compose3x3(emitter_prev_rot, emitter_prev_scale);
	vec3 b0_now = g_now * bone_p0 + emitter_pos;
	vec3 b0_prev = g_prev * bone_prev_p0 + emitter_prev_pos;
	vec3 b0 = mix(b0_now, b0_prev, frame_frac);
	vec3 b1 = mix(g_now * bone_p1 + emitter_pos, g_prev * bone_prev_p1 + emitter_prev_pos, frame_frac);
	vec3 h3 = poe_hs(vec3(node_id_hash3, em_seed, randomness_type ? poe_hashuint11(group_index) : synced_rand));
	float blv = mix(bone_lerp.x, bone_lerp.y, h3.y);
	vec3 centre = mix(b0, b1, blv);
	vec3 h0 = poe_hs(vec3(p_seed, node_id_hash0, em_seed));
	vec3 h1 = poe_hs(vec3(node_id_hash1, h0.z, p_seed));
	float ph0 = mix(em_phase, em_prev_phase, frame_frac);
	float phase = emitter_lifetime ? clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0) : clamp(is_infinite ? fract(ph0) : ph0, 0.0, 1.0);
	float fill = 1.0 - clamp(poe_samplespline5(filled_emitter, filled_emitter_variance, phase, h1.y), 0.0, 1.0);
	float len = length(b0 - b1);
	float rad = poe_power(mix(fill * fill * fill, 1.0, h1.x), 0.3333333432674408) * len * poe_samplespline5(radius, radius_variance, phase, h3.x);
	rad = actorvisual_fx_scale_affects_radius ? rad * actor_visual_size.y : rad;
	vec4 q = poe_getquatfromtwovecs(vec3(1.0, 0.0, 0.0), len > 1e-4 ? (b0 - b1) / max(len, 1e-4) : vec3(1.0, 0.0, 0.0));
	float cn = clamp(poe_samplespline5(cone, cone_variance, phase, h1.z), 0.0, 1.0);
	float sel = poe_selectchannel(vec4(0.5, 0.0, 1.0, 0.0), uint(max(cone_behavior, 0)));
	float u = (1.0 - cn) * sel + cn * h0.x;
	float ang = 6.28318530718 * u;
	float zz = (h0.y - 0.5) * 2.0;
	float sq = sqrt(clamp(1.0 - zz * zz, 0.0, 1.0));
	vec3 dir = poe_rotatevecbyquat(vec3(1.0, 0.0, 0.0), q) * (cos(ang) * sq)
			+ poe_rotatevecbyquat(vec3(0.0, 1.0, 0.0), q) * (sin(ang) * sq)
			+ poe_rotatevecbyquat(vec3(0.0, 0.0, -1.0), q) * zz;
	s_pos = mix(s_pos, centre + rad * dir, alpha);
	e_pos = mix(e_pos, b0, alpha);
	e_size = mix(e_size, vec3(len), alpha);
	s_dir = mix(s_dir, dir, alpha);
	s_emitter_uv = mix(s_emitter_uv, vec2(u, h0.y), alpha);
	bool wr = (group_member == poe_subtractuint(group_size, 1u)) || !combine_with_previous_emitter;
	poep04_boneslots(s_bone_on, s_bone_index, s_bone_frac, wr, group_member == 0u, tb, blv);
	e_vel = mix(e_vel, (b0_now - b0_prev) / max(1e-4, delta_time), alpha);
}

#endif
