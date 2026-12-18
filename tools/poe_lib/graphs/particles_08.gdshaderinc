// PoE particle graph port, batch particles_08 (GPU particle graphs: scale over life, update speed
// modifiers, wind physics (turbulence, world XYZ, drag, environment wind, velocity multipliers,
// vortex), vertex-group assembly, and the lightning_storm_call / balllightning / incinerate /
// sandgolemancer spell graphs: box and ring emitters, ground snap, emission control, 3D light
// lifetime, release, vortex force).
// One function per .fxgraph. PoE space (cm, Z up), no conversion inside. See tools/poe_lib/REGISTRY.md.
// Requires poe_nodes.gdshaderinc, poe_nodes_shared.gdshaderinc and graphs/particles_01..04.gdshaderinc
// to be included first: this batch calls particles_01's nodes (poe_divide, poe_normalize3,
// poe_subtractuint, poe_hashuint11, poe_inversequat, poe_rotatevecbyquat, poe_transformfromdecomposed,
// poe_samplespline5, poe_selectchannel) and Lifetime helpers (poep01_lifetime, poep01_lt),
// particles_02's nodes (poe_selectchannel3, poe_compose3x3), particles_03's poe_setchannel and
// particles_04's poe_selectflag and group helper (poep04_groupalpha) without redefining them.
#ifndef POEG_PARTICLES_08_INC
#define POEG_PARTICLES_08_INC
#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ================================================================ new nodes (shared, guarded)

// EmitBoxShape (gpuparticles.ffx): random point in a box with a hollow centre. The box is split into
// 3x3x3 cells (outer shell of width (1 - cutout) / 2, inner cell of width cutout); the centre cell is
// skipped, and random_seed.w walks the remaining cells by volume to pick one; random_seed.xyz places
// the point inside it. Result in 0..1 box space.
#ifndef POE_NODE_EMITBOXSHAPE
#define POE_NODE_EMITBOXSHAPE
vec3 poe_emitboxshape(vec3 normalized_cutout, vec4 random_seed) {
	vec3 cut = clamp(normalized_cutout, vec3(0.0), vec3(1.0));
	vec3 w = (1.0 - cut) * 0.5;
	vec3 o = cut + w;
	float total = (1.0 - cut.x * cut.y * cut.z) * random_seed.w;
	vec3 pos = vec3(0.0);
	for (int z = 0; z < 3; z++) {
		float oz = z == 2 ? o.z : (z == 1 ? w.z : 0.0);
		float wz = z == 1 ? cut.z : w.z;
		for (int y = 0; y < 3; y++) {
			float oy = y == 2 ? o.y : (y == 1 ? w.y : 0.0);
			float wy = y == 1 ? cut.y : w.y;
			for (int x = 0; x < 3; x++) {
				if (x == 1 && y == 1 && z == 1) {
					continue;
				}
				float ox = x == 2 ? o.x : (x == 1 ? w.x : 0.0);
				float wx = x == 1 ? cut.x : w.x;
				float v = wx * wy * wz;
				if (v > 0.0 && total > 0.0) {
					pos = vec3(ox, oy, oz) + random_seed.xyz * vec3(wx, wy, wz);
					total -= v;
				}
			}
		}
	}
	return pos;
}
#endif

// OrthonormalBasis (utilitynodes.ffx, GetOrthonormalBasis; branchless Frisvad / Duff et al.):
// normal = normalized dir, tangent and binormal complete the basis.
#ifndef POE_NODE_ORTHONORMALBASIS
#define POE_NODE_ORTHONORMALBASIS
void poe_orthonormalbasis(vec3 dir, out vec3 normal, out vec3 tangent, out vec3 binormal) {
	vec3 v = dir / max(length(dir), 1e-7);
	float s = v.z < 0.0 ? -1.0 : 1.0;
	float a = -1.0 / (s + v.z);
	float b = v.x * v.y * a;
	normal = v;
	tangent = vec3(1.0 + s * v.x * v.x * a, s * b, -s * v.x);
	binormal = vec3(b, s + v.y * v.y * a, -v.y);
}
#endif

// ---------------------------------------------------------------- batch helpers

// The standard Lifetime node (6-option dropdown), same wiring as every particles_0x graph.
float poep08_life(int lifetime_type, float p_phase, float p_custom, float e_phase, float p_duration, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration) {
	return poep01_lifetime(poep01_lt(lifetime_type),
			vec4(p_phase, em_phase, e_phase, poe_divide(p_phase * p_duration, emitter_particle_duration)),
			vec4(p_custom, clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0), vec4(0.0));
}

// Condition gate used by the wind graphs: Or(NotEquals(Condition Behavior, SelectFlag(flags,
// Condition)), Equals(Condition, 4 = None)).
bool poep08_gate(bool condition_behavior, bool f0, bool f1, bool f2, bool f3, int condition) {
	uint c = uint(max(condition, 0));
	return (condition_behavior != poe_selectflag(f0, f1, f2, f3, c)) || c == 4u;
}

// Randomness Type (Per Particle / Per Emission / Per Group) hash inputs, PoE wiring:
// "seed" input = Per Group ? GroupIndex : (Per Emission ? hash_a : ParticleSeed),
// "hash" input = Per Group ? hash_b + HashUInt11(ParticlePhaseIndex) : hash_b.
float poep08_rseed(uint rt, uint group_index, float hash_a, float p_seed) {
	return rt == 2u ? float(group_index) : (rt == 1u ? hash_a : p_seed);
}
float poep08_rhash(uint rt, float hash_b, uint p_phase_index) {
	return rt == 2u ? hash_b + poe_hashuint11(p_phase_index) : hash_b;
}

// PoE (custom_vortexforce SplineGrayscale#0, unexposed, all keys Linear):
// (0, 0) (0.2567726671695709, 0.19259962439537048) (0.3698468804359436, 1) (1, 1).
float poep08_vortexdepth(float x) {
	float t = clamp(x, 0.0, 1.0);
	if (t < 0.2567726671695709) {
		return mix(0.0, 0.19259962439537048, t / 0.2567726671695709);
	}
	if (t < 0.3698468804359436) {
		return mix(0.19259962439537048, 1.0, (t - 0.2567726671695709) / (0.3698468804359436 - 0.2567726671695709));
	}
	return 1.0;
}

// custom_ringemitter's placement: Emitter Orientation rotates, Emitter Scale (or Emitter Velocity)
// lock scales.
vec3 poep08_ringplace(vec3 v, vec4 q, vec3 s, bool lock_scale, bool orient) {
	vec3 sv = lock_scale ? v * s : v;
	return orient ? poe_rotatevecbyquat(sv, q) : sv;
}

// ================================================================ graphs

// ---------------------------------------------------------------- scale_update
// @graph gpuparticles/update/scale.fxgraph
// @stage ParticlesUpdate
// @slot inout p_uscale UniformScale
// @slot in p_phase ParticlePhase
// @slot in p_seed ParticleSeed
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// Spline5:
// @param emit_scale curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Emit Scale"
// @param emit_scale_variance float 0.0 "Emit Scale (variance)"
// @status unverified
void poeg_scale_update(inout float p_uscale, float p_phase, float p_seed, float node_id_hash0, float node_id_hash1, sampler2D emit_scale, float emit_scale_variance) {
	vec3 h = poe_hs(vec3(node_id_hash0, node_id_hash1, p_seed));
	p_uscale *= poe_samplespline5(emit_scale, emit_scale_variance, p_phase, h.y);
}

// ---------------------------------------------------------------- custom_forceemitonground
// @graph spells/lightning_storm_call/graphs/custom_forceemitonground.fxgraph
// @stage ParticlesUpdate
// @slot inout p_pos Position
// TerrainHeightMap(world_pos = Position, mip_level = 0).projected_world_pos (ground point under the particle):
// @engine terrain_pos TerrainPosition
// @status unverified-partial
void poeg_custom_forceemitonground(inout vec3 p_pos, vec3 terrain_pos) {
	// TODO(port): TerrainHeightMap has no Godot source; the driver feeds the projected ground point.
	p_pos = vec3(terrain_pos.xy, terrain_pos.z); // Dummy3(projected_world_pos.xy, projected_world_pos.z)
}

// ---------------------------------------------------------------- custom_particlesemissionctrl
// @graph spells/lightning_storm_call/graphs/custom_particlesemissionctrl.fxgraph
// @stage ParticlesEmit
// @slot inout p_respawned IsRespawned
// @engine particle_index ParticleIndex
// ReadParticleEmitterData.particle_count:
// @engine particle_count ParticleCount
// @param remap curve 0.0,0.0,0.0,0.0;1.0,1.0,0.0,0.0 "Remap"
// DynamicFloat (custom_dynamic "rainBuff_CTRLs"):
// @param rain_buff_ctrls float 0.0 "rainBuff_CTRLs"
// @status unverified
void poeg_custom_particlesemissionctrl(inout bool p_respawned, uint particle_index, uint particle_count, sampler2D remap, float rain_buff_ctrls) {
	float frac = poe_divide(float(particle_index) + 0.5, float(particle_count));
	p_respawned = p_respawned && poe_curvetex(remap, rain_buff_ctrls) > frac;
}

// ---------------------------------------------------------------- updatespeedondeath
// @graph gpuparticles/update/updatespeedondeath.fxgraph
// @stage ParticlesUpdate
// @slot inout p_update_speed ParticleUpdateSpeed
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @param update_speed float 1.0 "Update Speed"
// @param on_stopped_emission bool true "On Stopped Emission"
// @param on_animation_ended bool true "On Animation Ended"
// @param on_condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "On Condition"
// ReadParticleEmitterFlags:
// @param is_alive bool true "Emitter Is Alive"
// @param is_interrupted bool false "Emitter Is Interrupted"
// @status unverified
void poeg_updatespeedondeath(inout float p_update_speed, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, float update_speed, bool on_stopped_emission, bool on_animation_ended, int on_condition, bool is_alive, bool is_interrupted) {
	bool cond = (!on_stopped_emission || is_alive) && !(is_interrupted && on_animation_ended)
			&& !poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, uint(max(on_condition, 0)));
	p_update_speed *= cond ? max(update_speed, 1.0) : 1.0;
}

// ---------------------------------------------------------------- custom_3dlight_lifetime
// @graph spells/lightning_balllightning/graphs/custom_3dlight_lifetime.fxgraph
// @stage ParticlesEmit
// @slot inout p_duration ParticleDuration
// @status unverified
void poeg_custom_3dlight_lifetime_emit(inout float p_duration) {
	// PoE writes ParticleDuration (ParticlesEmit), ParticleUpdateSpeed (ParticlesLifetimeInit) and
	// ParticlePhaseDelta (ParticlesLifetimeCalc) back unchanged: pass-through only.
}

// @graph spells/lightning_balllightning/graphs/custom_3dlight_lifetime.fxgraph
// @stage ParticlesUpdate
// @slot inout p_custom CustomData
// @slot inout p_alive IsAlive
// @slot in p_phase_delta ParticlePhaseDelta
// @slot in p_update_speed ParticleUpdateSpeed
// @slot in p_duration ParticleDuration
// @engine particle_delta_time ParticleDeltaTime
// @status unverified
void poeg_custom_3dlight_lifetime_update(inout float p_custom, inout bool p_alive, float p_phase_delta, float p_update_speed, float p_duration, float particle_delta_time) {
	float fade = 0.125; // PoE: ConstantFloat#1 0.125
	float m0 = max(p_duration - fade, 1e-4);
	p_custom += (particle_delta_time * poe_divide(p_phase_delta * p_update_speed, max(p_phase_delta, 1e-4))) / m0;
	p_alive = p_custom > (fade + m0) / m0 ? false : p_alive;
}

// ---------------------------------------------------------------- custom_release
// @graph spells/lightning_balllightning/graphs/custom_release.fxgraph
// @stage ParticlesEmit
// @slot in p_respawned IsRespawned
// @slot inout p_custom CustomData
// @slot inout p_flag0 CustomFlag0
// @status unverified
void poeg_custom_release_emit(bool p_respawned, inout float p_custom, inout bool p_flag0) {
	p_custom = p_respawned ? 0.0 : p_custom;
	p_flag0 = p_respawned ? false : p_flag0;
}

// @graph spells/lightning_balllightning/graphs/custom_release.fxgraph
// @stage ParticlesUpdate
// @slot inout p_custom CustomData
// @slot inout p_flag0 CustomFlag0
// @slot inout p_culled_now IsCulledThisFrame
// @engine emitter_pos EmitterTranslation
// @engine emitter_prev_pos EmitterLastTranslation
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// @engine node_id_hash NodeIDHash
// SyncedRandomSeed (renamed: `synced_seed` is a global uniform name):
// @engine synced_rand SyncedRandomSeed
// @status unverified
void poeg_custom_release_update(inout float p_custom, inout bool p_flag0, inout bool p_culled_now, vec3 emitter_pos, vec3 emitter_prev_pos, uint group_member, uint group_index, uint group_size, float node_id_hash, float synced_rand) {
	// Distance travelled by the emitter, accumulated; the flag (release) trips once it passes a
	// per-group-member distance of 75..250 cm scaled by the member's position in the group.
	float c = p_custom + length(emitter_pos - emitter_prev_pos);
	vec3 h = poe_hs(vec3(float(group_index), node_id_hash, synced_rand));
	float thr = poep04_groupalpha(group_member, group_size) * mix(75.0, 250.0, h.z); // PoE: ConstantFloat2 75, 250
	bool flag_in = p_flag0;
	p_culled_now = p_culled_now || !flag_in;
	p_flag0 = flag_in || c > thr;
	p_custom = c;
}

// ---------------------------------------------------------------- spawnassembled
// @graph gpuparticles/update/vertexgroups/spawnassembled.fxgraph
// @stage ParticlesEmit
// @slot in p_group_vtx VertexGroupID
// @slot in frame_frac FrameFrac
// @slot inout s_pos SpawnPosition
// @slot inout s_rot SpawnRotation
// @slot in s_scale SpawnScale
// @slot in s_bone_on SpawnBoneEmitter
// @slot in s_bone_index SpawnBoneIndex
// @slot in s_bone_frac SpawnBoneFrac
// @slot in s_mesh_on SpawnMeshEmitter
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// GetVertexGroup(VertexGroupID).position / .rotation (animated vertex-group transform):
// @engine vgroup_pos VertexGroupPosition
// @engine vgroup_rot VertexGroupRotation
// ParticleApplyLockModeScale(scale = SpawnScale, the spawn bone / mesh slots, frame_frac, is_respawned
// = true, custom flags 0, 1, 2, 2).scale:
// @engine lock_scale LockModeScale
// @status unverified-partial
void poeg_spawnassembled(uint p_group_vtx, float frame_frac, inout vec3 s_pos, inout vec4 s_rot, vec3 s_scale, bool s_bone_on, uint s_bone_index, float s_bone_frac, bool s_mesh_on, bool p_flag0, bool p_flag1, bool p_flag2, vec3 vgroup_pos, vec4 vgroup_rot, vec3 lock_scale) {
	// TODO(port): GetVertexGroup and ParticleApplyLockModeScale (engine-only lock modes) have no Godot
	// source; the driver feeds vgroup_pos / vgroup_rot (indexed by p_group_vtx) and lock_scale (from
	// s_scale, the spawn bone / mesh slots, frame_frac and the flags; PoE wires CustomFlag2 into both
	// custom_flag_2 and custom_flag_3).
	vec3 pos = poe_transformfromdecomposed(vgroup_pos, s_pos, s_rot, lock_scale);
	s_rot = poe_qmul(s_rot, vgroup_rot); // MultiplyQuat(SpawnRotation, group rotation)
	s_pos = pos;
}

// ---------------------------------------------------------------- customwindturbulence
// @graph gpuparticles/update/physics/wind/customwindturbulence.fxgraph
// @stage ParticlesUpdate ParticlesPhysic
// @slot in p_pos Position
// @slot in p_phase ParticlePhase
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_duration ParticleDuration
// @slot in p_custom CustomData
// @slot in p_seed ParticleSeed
// @slot in e_phase EmitterPhase
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot inout ph_wind WindVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// Three NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// @engine time Time
// @param turbulence_frequency vec2 1.0,1.0 "Turbulence Frequency"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param turbulence_scrolling vec3 0.0,0.0,0.0 "Turbulence Scrolling"
// false = Unlocked, true = Locked to Object Rotation:
// @param turbulence_scrolling_lock bool false "Turbulence Scrolling Lock"
// @param turbulence_offset_method int{Per_Emission,Per_Group,No_Offset} No_Offset "Turbulence Offset Method"
// @param turbulence_velocity vec2 500.0,500.0 "Turbulence Velocity"
// @param axis_multiplier vec3 1.0,1.0,1.0 "Axis Multiplier"
// false = Unlocked, true = Locked to Object Rotation:
// @param axis_multiplier_lock bool false "Axis Multiplier Lock"
// Spline5:
// @param dampening_over_life curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Dampening Over Life"
// @param dampening_over_life_variance float 0.0 "Dampening Over Life (variance)"
// @param dampening_lifetime int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Dampening Lifetime"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// false = Unlocked, true = Locked to Object Scale:
// @param wind_velocity_lock bool false "Wind Velocity Lock"
// false = Enable, true = Disable:
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @param group_behavior int{First_Index,Full_Group,Last_Index} First_Index "Group Behavior"
// @status unverified
void poeg_customwindturbulence(vec3 p_pos, float p_phase, uint p_phase_index, float p_duration, float p_custom, float p_seed, float e_phase, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, inout vec3 ph_wind, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, vec4 emitter_rot, vec3 emitter_scale, float node_id_hash0, float node_id_hash1, float node_id_hash2, uint group_member, uint group_index, uint group_size, float time, vec2 turbulence_frequency, int randomness_type, vec3 turbulence_scrolling, bool turbulence_scrolling_lock, int turbulence_offset_method, vec2 turbulence_velocity, vec3 axis_multiplier, bool axis_multiplier_lock, sampler2D dampening_over_life, float dampening_over_life_variance, int dampening_lifetime, sampler2D over_group_multiplier, bool wind_velocity_lock, bool condition_behavior, int condition, int group_behavior) {
	uint rt = uint(max(randomness_type, 0));
	uint om = uint(max(turbulence_offset_method, 0));
	vec3 h0 = poe_hs(vec3(poep08_rhash(rt, node_id_hash1, p_phase_index), em_seed, poep08_rseed(rt, group_index, node_id_hash0, p_seed)));
	float freq = mix(turbulence_frequency.x, turbulence_frequency.y, h0.x);
	vec3 scroll = turbulence_scrolling * time;
	scroll = turbulence_scrolling_lock ? poe_rotatevecbyquat(scroll, emitter_rot) : scroll;
	vec3 off = om == 2u ? vec3(0.0) : poe_hs(vec3(node_id_hash2, em_seed, om == 1u ? float(group_index) : em_seed)) * 100.0;
	vec3 P = p_pos * 0.005 * freq + scroll + off; // PoE: 0.005 frequency scale
	vec3 n = vec3(poe_perlinnoise31(P + vec3(9.0, -2.0, 0.7)), poe_perlinnoise31(P + vec3(-0.3, 7.0, -3.0)), poe_perlinnoise31(P + vec3(-4.0, 2.0, 8.0)));
	vec3 v = (n - 0.5) * 2.0 * mix(turbulence_velocity.x, turbulence_velocity.y, h0.z);
	vec4 inv = poe_inversequat(emitter_rot);
	vec3 a = axis_multiplier_lock ? poe_rotatevecbyquat(poe_rotatevecbyquat(v, inv) * axis_multiplier, emitter_rot) : v * axis_multiplier;
	float life = poep08_life(dampening_lifetime, p_phase, p_custom, e_phase, p_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration);
	vec3 m = a * clamp(poe_samplespline5(dampening_over_life, dampening_over_life_variance, life, h0.y), 0.0, 1.0)
			* poe_curvetex(over_group_multiplier, poep04_groupalpha(group_member, group_size));
	vec3 w = wind_velocity_lock ? poe_rotatevecbyquat(poe_rotatevecbyquat(m, inv) * abs(emitter_scale), emitter_rot) : m;
	bool enabled = poep08_gate(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	bool group_ok = poe_selectflag(group_member == 0u, true, group_member == poe_subtractuint(group_size, 1u), false, uint(max(group_behavior, 0)));
	ph_wind = (group_ok && enabled) ? ph_wind + w : ph_wind;
}

// ---------------------------------------------------------------- customwindworldxyz
// @graph gpuparticles/update/physics/wind/customwindworldxyz.fxgraph
// @stage ParticlesPhysic
// @slot in p_phase ParticlePhase
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_duration ParticleDuration
// @slot in p_custom CustomData
// @slot in p_seed ParticleSeed
// @slot in e_phase EmitterPhase
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot inout ph_wind WindVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// @engine subscene SubSceneToWorld
// Spline5 (cm/s); the Curve resource needs min/max_value covering the authored velocities:
// @param x_axis_world curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "X Axis (World)"
// @param x_axis_world_variance float 0.0 "X Axis (World) (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// Spline5 (cm/s), as above:
// @param y_axis_world curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Y Axis (World)"
// @param y_axis_world_variance float 0.0 "Y Axis (World) (variance)"
// Spline5 (cm/s), as above:
// @param z_axis_world curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Z Axis (World)"
// @param z_axis_world_variance float 0.0 "Z Axis (World) (variance)"
// @param local_to_subscene bool true "Local to Subscene"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// false = Enable, true = Disable:
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @param group_behavior int{First_Index,Full_Group,Last_Index} First_Index "Group Behavior"
// @status unverified
void poeg_customwindworldxyz(float p_phase, uint p_phase_index, float p_duration, float p_custom, float p_seed, float e_phase, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, inout vec3 ph_wind, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float node_id_hash0, float node_id_hash1, uint group_member, uint group_index, uint group_size, mat4 subscene, sampler2D x_axis_world, float x_axis_world_variance, int lifetime_type, int randomness_type, sampler2D y_axis_world, float y_axis_world_variance, sampler2D z_axis_world, float z_axis_world_variance, bool local_to_subscene, sampler2D over_group_multiplier, bool condition_behavior, int condition, int group_behavior) {
	uint rt = uint(max(randomness_type, 0));
	vec3 h = poe_hs(vec3(poep08_rseed(rt, group_index, node_id_hash0, p_seed), poep08_rhash(rt, node_id_hash1, p_phase_index), em_seed));
	float life = poep08_life(lifetime_type, p_phase, p_custom, e_phase, p_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration);
	vec3 d = vec3(poe_samplespline5(x_axis_world, x_axis_world_variance, life, h.z),
			poe_samplespline5(y_axis_world, y_axis_world_variance, life, h.x),
			poe_samplespline5(z_axis_world, z_axis_world_variance, life, h.y));
	vec3 v = local_to_subscene ? (subscene * vec4(d, 0.0)).xyz : d; // Transform4(float4(d, 0), SubSceneToWorld)
	vec3 add = v * poe_curvetex(over_group_multiplier, poep04_groupalpha(group_member, group_size));
	bool enabled = poep08_gate(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	bool group_ok = poe_selectflag(group_member == 0u, true, group_member == poe_subtractuint(group_size, 1u), false, uint(max(group_behavior, 0)));
	ph_wind = (group_ok && enabled) ? ph_wind + add : ph_wind;
}

// ---------------------------------------------------------------- drag_wind
// @graph gpuparticles/update/physics/wind/drag.fxgraph
// @stage ParticlesIntegrateInit
// @slot in frame_frac FrameFrac
// @slot in ph_on EnablePhysics
// @slot in ph_wind WindVelocity
// @slot inout p_vel Velocity
// @slot inout p_pos Position
// @slot in p_phase ParticlePhase
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_duration ParticleDuration
// @slot in p_custom CustomData
// @slot in p_seed ParticleSeed
// @slot in e_phase EmitterPhase
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @engine delta_time DeltaTime
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// @param additional_drag_coefficient curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Additional Drag Coefficient"
// @param drag_lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Drag Lifetime Type"
// @param coefficient_multiplier vec2 1.0,1.0 "Coefficient Multiplier"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// false = Enable Drag, true = Disable Drag:
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @status unverified-partial
void poeg_drag_wind(float frame_frac, bool ph_on, vec3 ph_wind, inout vec3 p_vel, inout vec3 p_pos, float p_phase, uint p_phase_index, float p_duration, float p_custom, float p_seed, float e_phase, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, float delta_time, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float node_id_hash0, float node_id_hash1, uint group_member, uint group_index, uint group_size, sampler2D additional_drag_coefficient, int drag_lifetime_type, vec2 coefficient_multiplier, int randomness_type, sampler2D over_group_multiplier, bool condition_behavior, int condition) {
	// TODO(port): PoE's step is FrameFrac * DeltaTime; Godot passes frame_frac = 0, so the drag is zero
	// until the driver feeds a real sub-frame fraction (or 1).
	uint rt = uint(max(randomness_type, 0));
	vec3 h = poe_hs(vec3(poep08_rhash(rt, node_id_hash1, p_phase_index), poep08_rseed(rt, group_index, node_id_hash0, p_seed), em_seed));
	float life = poep08_life(drag_lifetime_type, p_phase, p_custom, e_phase, p_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration);
	float dt = frame_frac * delta_time;
	vec3 diff = ph_wind - p_vel;
	float coef = max(poe_curvetex(additional_drag_coefficient, life), 0.0) * mix(coefficient_multiplier.x, coefficient_multiplier.y, h.y)
			* max(poe_curvetex(over_group_multiplier, poep04_groupalpha(group_member, group_size)), 0.0);
	float k = clamp(0.001 * length(diff) * coef * dt, 0.0, 1.0); // PoE: 0.001 drag scale
	vec3 dv = diff * k;
	bool on = poep08_gate(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition) && ph_on;
	p_vel += on ? dv : vec3(0.0);
	p_pos += on ? dv * dt : vec3(0.0);
}

// ---------------------------------------------------------------- environmentwind_wind
// @graph gpuparticles/update/physics/wind/environmentwind.fxgraph
// @stage ParticlesPhysic
// @slot in p_pos Position
// @slot in p_phase ParticlePhase
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_seed ParticleSeed
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot inout ph_wind WindVelocity
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// SampleGlobalWind(Position, Physics wind decay height) (global wind field at the particle):
// @engine global_wind GlobalWind
// DynamicFloat4 (custom_dynamic "WindVector"; xyz direction, w strength):
// @param wind_vector vec4 0.0,0.0,0.0,0.0 "WindVector"
// Feeds SampleGlobalWind only (the driver uses it for global_wind):
// @param physics_wind_decay_height float 300.0 "Physics wind decay height"
// @param influence vec2 1.0,1.0 "Influence"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// false = Enable, true = Disable:
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// false = Lead Only, true = Full Group:
// @param group_behavior bool false "Group Behavior"
// @status unverified-partial
void poeg_environmentwind_wind(vec3 p_pos, float p_phase, uint p_phase_index, float p_seed, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, inout vec3 ph_wind, float node_id_hash0, float node_id_hash1, uint group_member, uint group_index, uint group_size, vec3 global_wind, vec4 wind_vector, float physics_wind_decay_height, vec2 influence, int randomness_type, sampler2D over_group_multiplier, bool condition_behavior, int condition, bool group_behavior) {
	// TODO(port): SampleGlobalWind has no Godot source; the driver samples its wind at p_pos with
	// physics_wind_decay_height and feeds global_wind.
	uint rt = uint(max(randomness_type, 0));
	vec3 h = poe_hs(vec3(poep08_rseed(rt, group_index, node_id_hash1, p_seed), poep08_rhash(rt, node_id_hash0, p_phase_index), p_phase));
	vec3 add = (wind_vector.xyz * wind_vector.w * -8.0 + global_wind) // PoE: -8 WindVector scale
			* (0.1 * mix(influence.x, influence.y, h.x) * poe_curvetex(over_group_multiplier, poep04_groupalpha(group_member, group_size)));
	bool enabled = poep08_gate(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	ph_wind = (group_member == 0u || group_behavior) ? (enabled ? ph_wind + add : ph_wind) : ph_wind;
}

// ---------------------------------------------------------------- updatespeedscale
// @graph gpuparticles/update/updatespeedscale.fxgraph
// @stage ParticlesUpdate
// @slot inout p_update_speed ParticleUpdateSpeed
// @slot in p_vel Velocity
// @slot in p_kin_vel KinematicVelocity
// @slot in e_vel EmitterVelocity
// @slot in p_bone_on BoneEmitter
// @slot in p_bone_index BoneIndex
// @slot in p_bone_frac BoneFrac
// @slot in p_mesh_on MeshEmitter
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @engine delta_time DeltaTime
// ParticleEmitterShapeTransform (current and last frame position of the emit shape). Its inputs:
// bone_emitter = Reference == Override ? true : (== Bone Emitter ? BoneEmitter : false),
// bone_frac = Override ? Bone Lerp.x : (Bone Emitter ? BoneFrac : 0) (Lerp with no alpha),
// bone_index = Override ? Target Bone : (Bone Emitter ? BoneIndex : 0), mesh_emitter = MeshEmitter.
// @engine shape_emit_pos EmitterShapeTranslation
// @engine shape_emit_last_pos EmitterShapeLastTranslation
// @param min_max_lifetime_multiplier vec2 1.0,2.0 "Min Max Lifetime Multiplier"
// @param reference int{Object,Bone_Emitter,Override,Emitter_Velocity,Particle} Emitter_Velocity "Reference"
// @param target_bone int 0 "Target Bone"
// @param bone_lerp vec2 0.0,0.0 "Bone Lerp"
// @param update_speed_threshold vec2 0.0,100.0 "Update Speed Threshold"
// false = Enable, true = Disable:
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @status unverified-partial
void poeg_updatespeedscale(inout float p_update_speed, vec3 p_vel, vec3 p_kin_vel, vec3 e_vel, bool p_bone_on, uint p_bone_index, float p_bone_frac, bool p_mesh_on, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, float delta_time, vec3 shape_emit_pos, vec3 shape_emit_last_pos, vec2 min_max_lifetime_multiplier, int reference, int target_bone, vec2 bone_lerp, vec2 update_speed_threshold, bool condition_behavior, int condition) {
	// TODO(port): ParticleEmitterShapeTransform (bone / mesh emit shape) has no Godot source; the
	// shape positions come in as params. target_bone, bone_lerp and the bone / mesh slots only choose them.
	uint ref = uint(max(reference, 0));
	float speed = ref == 4u ? length(p_vel + p_kin_vel)
			: (ref == 3u ? length(e_vel) : length(shape_emit_pos - shape_emit_last_pos) / max(delta_time, 1e-4));
	float lo = min(update_speed_threshold.x, update_speed_threshold.y);
	float rng = max(update_speed_threshold.x, update_speed_threshold.y) - lo;
	float alpha = (speed - lo) / (rng > 1e-4 ? rng : 1.0);
	float mult = max(mix(min_max_lifetime_multiplier.x, min_max_lifetime_multiplier.y, alpha), 1.0);
	p_update_speed *= poep08_gate(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition) ? mult : 1.0;
}

// ---------------------------------------------------------------- windvelocity_beamlengthmultiplier
// @graph gpuparticles/update/windvelocity_beamlengthmultiplier.fxgraph
// @stage ParticlesPhysic
// @slot in p_pos Position
// @slot in p_phase ParticlePhase
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_duration ParticleDuration
// @slot in p_custom CustomData
// @slot in p_seed ParticleSeed
// @slot in e_phase EmitterPhase
// @slot inout ph_wind WindVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine group_index GroupIndex
// GetEmitterBonePosition at bone 0 and 1 (emitter-local, Reverse Bones applied by the driver):
// @engine bone_p0 EmitterBonePosition0
// @engine bone_p1 EmitterBonePosition1
// @param velocity_multiplier vec2 1.0,1.0 "Velocity Multiplier"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param over_length_multiplier curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Over-Length Multiplier"
// ReadParticleEmitterFlags (feeds GetEmitterBonePosition only; the driver applies it to bone_p0/1):
// @param reverse_bones bool false "Reverse Bones"
// @param beam_length float 500.0 "Beam Length"
// @param over_life_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @status unverified-partial
void poeg_windvelocity_beamlengthmultiplier(vec3 p_pos, float p_phase, uint p_phase_index, float p_duration, float p_custom, float p_seed, float e_phase, inout vec3 ph_wind, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, float node_id_hash1, float node_id_hash2, uint group_index, vec3 bone_p0, vec3 bone_p1, vec2 velocity_multiplier, int randomness_type, sampler2D over_length_multiplier, bool reverse_bones, float beam_length, sampler2D over_life_multiplier, int lifetime_type) {
	// TODO(port): GetEmitterBonePosition has no Godot source; the driver feeds bone_p0 / bone_p1.
	uint rt = uint(max(randomness_type, 0));
	vec3 h = poe_hs(vec3(poep08_rseed(rt, group_index, node_id_hash2, p_seed), em_seed, poep08_rhash(rt, node_id_hash1, p_phase_index)));
	vec3 b0 = poe_transformfromdecomposed(bone_p0, emitter_pos, emitter_rot, emitter_scale);
	vec3 b1 = poe_transformfromdecomposed(bone_p1, emitter_pos, emitter_rot, emitter_scale);
	vec3 seg = b1 - b0;
	float t = dot(p_pos - b0, seg) / max(dot(seg, seg), 1e-4);
	float life = poep08_life(lifetime_type, p_phase, p_custom, e_phase, p_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration);
	ph_wind *= mix(velocity_multiplier.x, velocity_multiplier.y, h.x)
			* (poe_curvetex(over_length_multiplier, t) * (length(seg) / max(beam_length, 1e-4)))
			* poe_curvetex(over_life_multiplier, life);
}

// ---------------------------------------------------------------- windvelocitymultiplier
// @graph gpuparticles/update/windvelocitymultiplier.fxgraph
// @stage ParticlesPhysic
// @slot in p_phase ParticlePhase
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_duration ParticleDuration
// @slot in p_custom CustomData
// @slot in p_seed ParticleSeed
// @slot in e_phase EmitterPhase
// @slot inout ph_wind WindVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine group_index GroupIndex
// @param velocity_multiplier vec2 1.0,1.0 "Velocity Multiplier"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// PoE stores this curve with no points (a flat 1 at runtime):
// @param over_life_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @status unverified
void poeg_windvelocitymultiplier(float p_phase, uint p_phase_index, float p_duration, float p_custom, float p_seed, float e_phase, inout vec3 ph_wind, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float node_id_hash1, float node_id_hash2, uint group_index, vec2 velocity_multiplier, int randomness_type, sampler2D over_life_multiplier, int lifetime_type) {
	uint rt = uint(max(randomness_type, 0));
	vec3 h = poe_hs(vec3(poep08_rseed(rt, group_index, node_id_hash2, p_seed), em_seed, poep08_rhash(rt, node_id_hash1, p_phase_index)));
	float life = poep08_life(lifetime_type, p_phase, p_custom, e_phase, p_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration);
	ph_wind *= mix(velocity_multiplier.x, velocity_multiplier.y, h.x) * poe_curvetex(over_life_multiplier, life);
}

// ---------------------------------------------------------------- custom_vortex
// @graph spells/fire_incinerate/graphs/custom_vortex.fxgraph
// @stage ParticlesUpdate
// @slot in p_pos Position
// @slot in p_along AlongDirection
// @slot in p_phase ParticlePhase
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_duration ParticleDuration
// @slot in p_custom CustomData
// @slot in p_seed ParticleSeed
// @slot in e_phase EmitterPhase
// @slot in p_bone_on BoneEmitter
// @slot in p_bone_index BoneIndex
// @slot in p_bone_frac BoneFrac
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot inout ph_wind WindVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine delta_time DeltaTime
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// Three NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// GetEmitterBonePosition at BoneIndex and BoneIndex + 1 (emitter-local, Reverse Bones applied by the driver):
// @engine bone_p0 EmitterBonePosition0
// @engine bone_p1 EmitterBonePosition1
// ParticleEmitterShapeTransform #1 .translation (emit shape position). Its inputs: bone_emitter =
// BoneEmitter && Vortex Axis Locking, bone_frac = BoneFrac, bone_index = BoneIndex, mesh not connected.
// @engine shape_emit_pos EmitterShapeTranslation
// @param axis_selection int{X_Axis,Y_Axis,Z_Axis,Bone_Direction,Along_Direction} Z_Axis "Axis Selection"
// false = Local Space, true = World Space:
// @param rotation_coordinate_system bool false "Rotation Coordinate System"
// ReadParticleEmitterFlags (feeds GetEmitterBonePosition only; the driver applies it to bone_p0/1):
// @param reverse_bones bool false "Reverse Bones"
// false = Unlocked, true = Locked to Bone:
// @param vortex_axis_locking bool false "Vortex Axis Locking"
// Spline5 (cm/s); the Curve resource needs min/max_value covering the authored velocities:
// @param wind_velocity curve 0.0,100.0,0.0,0.0;1.0,100.0,0.0,0.0 "Wind Velocity"
// @param wind_velocity_variance float 0.0 "Wind Velocity (variance)"
// @param wind_velocity_lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Wind Velocity Lifetime Type"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// Spline5:
// @param filled_radius curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Filled Radius"
// @param filled_radius_variance float 0.0 "Filled Radius (variance)"
// @param filled_radius_lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Filled Radius Lifetime Type"
// @param filled_behavior int{Particle_Driven,Group_Driven} Particle_Driven "Filled Behavior"
// Spline5 (cm); the Curve resource needs min/max_value covering the authored radii:
// @param radius curve 0.0,100.0,0.0,0.0;1.0,100.0,0.0,0.0 "Radius"
// @param radius_variance float 0.0 "Radius (variance)"
// @param radius_lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Radius Lifetime Type"
// false = Default, true = Velocity Decay:
// @param outside_radius_behavior bool false "Outside Radius Behavior"
// Spline5:
// @param vortex_simulation_time curve 0.0,0.5,0.0,0.0;1.0,0.5,0.0,0.0 "Vortex Simulation Time"
// @param vortex_simulation_time_variance float 0.0 "Vortex Simulation Time (variance)"
// @param simulation_time_lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Simulation Time Lifetime Type"
// false = Enable, true = Disable:
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// false = Lead Only, true = Full Group:
// @param group_behavior bool false "Group Behavior"
// @status unverified-partial
void poeg_custom_vortex(vec3 p_pos, vec3 p_along, float p_phase, uint p_phase_index, float p_duration, float p_custom, float p_seed, float e_phase, bool p_bone_on, uint p_bone_index, float p_bone_frac, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, inout vec3 ph_wind, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float delta_time, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, float node_id_hash0, float node_id_hash1, float node_id_hash2, uint group_member, uint group_index, uint group_size, vec3 bone_p0, vec3 bone_p1, vec3 shape_emit_pos, int axis_selection, bool rotation_coordinate_system, bool reverse_bones, bool vortex_axis_locking, sampler2D wind_velocity, float wind_velocity_variance, int wind_velocity_lifetime_type, int randomness_type, sampler2D over_group_multiplier, sampler2D filled_radius, float filled_radius_variance, int filled_radius_lifetime_type, int filled_behavior, sampler2D radius, float radius_variance, int radius_lifetime_type, bool outside_radius_behavior, sampler2D vortex_simulation_time, float vortex_simulation_time_variance, int simulation_time_lifetime_type, bool condition_behavior, int condition, bool group_behavior) {
	// TODO(port): GetEmitterBonePosition and ParticleEmitterShapeTransform have no Godot source; the
	// driver feeds bone_p0 / bone_p1 and shape_emit_pos (p_bone_* and vortex_axis_locking choose them).
	uint rt = uint(max(randomness_type, 0));
	uint ax = uint(max(axis_selection, 0));
	vec3 h0 = poe_hs(vec3(poep08_rseed(rt, group_index, node_id_hash0, p_seed), em_seed, poep08_rhash(rt, node_id_hash1, p_phase_index)));
	vec3 h1 = poe_hs(vec3(node_id_hash2 + poe_hashuint11(p_phase_index), em_seed, filled_behavior == 1 ? float(group_index) : p_seed));

	// Vortex axis.
	vec3 base = poe_setchannel(vec4(0.0), 1.0, ax).xyz;
	vec3 axv = rotation_coordinate_system ? base : poe_rotatevecbyquat(base, emitter_rot);
	vec3 bonedir = poe_transformfromdecomposed(bone_p1, emitter_pos, emitter_rot, emitter_scale)
			- poe_transformfromdecomposed(bone_p0, emitter_pos, emitter_rot, emitter_scale);
	vec3 sel = ax == 4u ? p_along : (ax == 3u ? bonedir : axv);
	vec3 dir = sel / max(length(sel), 1e-4);
	vec3 bn;
	vec3 bt;
	vec3 bb;
	poe_orthonormalbasis(dir, bn, bt, bb);

	// Particle offset from the vortex centre, split into the plane around the axis.
	vec3 rel = shape_emit_pos - p_pos;
	float dt0 = dot(bt, rel);
	float db = dot(bb, rel);
	vec3 radial = bt * dt0 + bb * db;
	float len4 = length(radial);
	vec3 tang = bb * (-dt0) + bt * db;

	float life_wv = poep08_life(wind_velocity_lifetime_type, p_phase, p_custom, e_phase, p_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration);
	float life_fr = poep08_life(filled_radius_lifetime_type, p_phase, p_custom, e_phase, p_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration);
	float life_r = poep08_life(radius_lifetime_type, p_phase, p_custom, e_phase, p_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration);
	float life_st = poep08_life(simulation_time_lifetime_type, p_phase, p_custom, e_phase, p_duration, em_phase, emitter_particle_duration, emitter_time, emitter_duration);
	float pr = (1.0 - poe_sat(poe_samplespline5(filled_radius, filled_radius_variance, life_fr, h0.z)) * h1.y)
			* max(poe_samplespline5(radius, radius_variance, life_r, h0.x), 0.0);
	float pv = poe_samplespline5(wind_velocity, wind_velocity_variance, life_wv, h0.y)
			* poe_curvetex(over_group_multiplier, poep04_groupalpha(group_member, group_size));

	// Group 2: tangential speed profile (Rankine-like: rises inside the radius, decays outside).
	float dist = outside_radius_behavior ? len4 : min(pr, len4);
	float prof = dist > pr * 5.0 ? pr * (10.0 / 7.0) : (dist > pr ? pr * 2.0 - (dist - pr) / 7.0 : pr * 2.0); // PoE: 5, 10, 7, 2
	float vel2 = pv * poe_divide(dist, dist * dist + pr * pr) * prof;

	// Group 1: one step of the vortex simulation (x = tangential, y = radial).
	vec2 vin = vec2(vel2, 0.0);
	vec2 start = vec2(0.0, len4);
	float st = poe_samplespline5(vortex_simulation_time, vortex_simulation_time_variance, life_st, h1.x);
	vec2 N = -(vin * (-st) + start);
	float L = length(N);
	float c = clamp(L > pr ? L - pr : 0.0, -vel2, vel2) / max(L * delta_time, 1e-4);
	vec2 A = N * c + vin;
	vec2 sim = A * (min(length(A), vel2) / max(length(A), 1e-4));

	// Dead root in PoE: Multiply#28 = pv * (pr / (pr + (max(pr, len4) - pr) * ConstantFloat#5)),
	// ConstantFloat#5 unset (0); it feeds nothing:
	// float unused = pv * poe_divide(pr, pr + (max(pr, len4) - pr) * 0.0);

	vec3 w = (-radial) / max(len4, 1e-4) * sim.y + tang / max(length(tang), 1e-4) * sim.x;
	bool enabled = poep08_gate(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	ph_wind = (group_member == 0u || group_behavior) ? (enabled ? ph_wind + w : ph_wind) : ph_wind;
}

// ---------------------------------------------------------------- custom_boxemitter
// @graph spells/lightning_storm_call/graphs/custom_boxemitter.fxgraph
// @stage ParticlesEmitInit
// @slot in p_seed ParticleSeed
// @slot in frame_frac FrameFrac
// @slot inout p_respawned IsRespawned
// @slot out s_pos SpawnPosition
// @slot out e_pos EmitterPosition
// @slot out e_size EmitterSize
// @slot out s_dir SpawnDirection
// @slot out s_emitter_uv SpawnEmitterUVs
// @slot out e_vel EmitterVelocity
// @engine em_seed EmitterSeed
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine delta_time DeltaTime
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// DynamicFloat (custom_dynamic "emitterRectangle_CTRLs"; hollow-box cutout along X, 1 = no spawn):
// @param emitter_rectangle_ctrls float 0.0 "emitterRectangle_CTRLs"
// @param box_align vec3 0.5,0.5,0.5 "Box Align"
// @param box_size vec3 100.0,100.0,100.0 "Box Size"
// false = Unlocked, true = Locked to Object:
// @param emitter_scale_lock bool true "Emitter Scale"
// @status unverified
void poeg_custom_boxemitter(float p_seed, float frame_frac, inout bool p_respawned, out vec3 s_pos, out vec3 e_pos, out vec3 e_size, out vec3 s_dir, out vec2 s_emitter_uv, out vec3 e_vel, float em_seed, float node_id_hash1, float node_id_hash2, float delta_time, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, float emitter_rectangle_ctrls, vec3 box_align, vec3 box_size, bool emitter_scale_lock) {
	vec3 sc_now = emitter_scale_lock ? emitter_scale : vec3(1.0);
	vec3 sc_prev = emitter_scale_lock ? emitter_prev_scale : vec3(1.0);
	mat3 g_now = poe_compose3x3(emitter_rot, sc_now);
	mat3 g_prev = poe_compose3x3(emitter_prev_rot, sc_prev);
	vec3 cut = vec3(emitter_rectangle_ctrls, 1.0, 1.0); // PoE: cutout y, z = 1
	vec4 rs = vec4(poe_hs(vec3(p_seed, em_seed, node_id_hash1)), poe_hs(vec3(node_id_hash2, em_seed, p_seed)).x);
	vec3 np = poe_emitboxshape(cut, rs);
	vec3 local = (np - box_align) * box_size;
	s_pos = mix(g_now * local + emitter_pos, g_prev * local + emitter_prev_pos, frame_frac);
	e_size = mix(box_size * sc_now, box_size * sc_prev, frame_frac);
	e_pos = mix(emitter_pos, emitter_prev_pos, frame_frac) + box_align * e_size;
	s_dir = poe_normalize3(mix(g_now * vec3(0.0, 0.0, -1.0), g_prev * vec3(0.0, 0.0, -1.0), frame_frac));
	s_emitter_uv = np.xy;
	e_vel = (emitter_pos - emitter_prev_pos) / max(delta_time, 1e-4);
	p_respawned = p_respawned && (cut.x * cut.y * cut.z < 1.0);
}

// ---------------------------------------------------------------- custom_ringemitter
// @graph spells/lightning_storm_call/graphs/custom_ringemitter.fxgraph
// @stage ParticlesEmitInit
// @slot in p_seed ParticleSeed
// @slot in frame_frac FrameFrac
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
// @engine em_phase EmitterPhase
// Emitter phase of the previous frame (lerped by FrameFrac):
// @engine em_prev_phase EmitterPrevPhase
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// Three NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash3 NodeIDHash
// @engine node_id_hash4 NodeIDHash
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
// DynamicFloat2 (custom_dynamic "emitterCircle_CTRLs"; x = cone fill, y = ring fill):
// @param emitter_circle_ctrls vec2 0.0,0.0 "emitterCircle_CTRLs"
// @param cone_behavior int{Mirrored,Left_Aligned,Right_Aligned} Mirrored "Cone Behavior"
// Spline5 (cm); the Curve resource needs min/max_value covering the authored radii:
// @param radius curve 0.0,100.0,0.0,0.0;1.0,100.0,0.0,0.0 "Radius"
// @param radius_variance float 0.0 "Radius (variance)"
// false = Default, true = Once:
// @param emitter_lifetime bool false "Emitter Lifetime"
// false = Per Emission, true = Per Group:
// @param randomness_type bool false "Randomness Type"
// @param actorvisual_fx_scale_affects_radius bool false "ActorVisual FX Scale affects Radius"
// Spline5:
// @param shape curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Shape"
// @param shape_variance float 0.0 "Shape (variance)"
// false = Unlocked, true = Locked to Object:
// @param emitter_scale_lock bool true "Emitter Scale"
// @param emitter_orientation bool true "Emitter Orientation"
// @param combine_with_previous_emitter bool false "Combine with Previous Emitter"
// @param along_direction_type int{Radial,Tangential,Orthogonal} Radial "Along Direction Type"
// Spline5 (cm/s); the Curve resource needs min/max_value covering the authored velocities:
// @param emit_velocity curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Emit Velocity"
// @param emit_velocity_variance float 0.0 "Emit Velocity (variance)"
// false = Unlocked, true = Locked to Object:
// @param emitter_velocity bool false "Emitter Velocity"
// ReadParticleEmitterFlags:
// @param is_infinite bool false "Emitter Is Infinite"
// @status unverified
void poeg_custom_ringemitter(float p_seed, float frame_frac, inout vec3 s_pos, inout vec3 e_pos, inout vec3 e_size, inout vec3 s_dir, inout vec3 s_vel, inout vec2 s_emitter_uv, inout bool s_bone_on, inout uint s_bone_index, inout float s_bone_frac, inout vec3 e_vel, float em_seed, float em_phase, float em_prev_phase, float emitter_time, float emitter_duration, float node_id_hash0, float node_id_hash3, float node_id_hash4, uint group_index, uint group_member, uint group_size, float synced_rand, float delta_time, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, vec3 actor_visual_size, vec2 emitter_circle_ctrls, int cone_behavior, sampler2D radius, float radius_variance, bool emitter_lifetime, bool randomness_type, bool actorvisual_fx_scale_affects_radius, sampler2D shape, float shape_variance, bool emitter_scale_lock, bool emitter_orientation, bool combine_with_previous_emitter, int along_direction_type, sampler2D emit_velocity, float emit_velocity_variance, bool emitter_velocity, bool is_infinite) {
	float ff = frame_frac;
	float alpha = combine_with_previous_emitter ? poep04_groupalpha(group_member, group_size) : 1.0;
	float ph0 = mix(em_phase, em_prev_phase, ff);
	float phase = emitter_lifetime ? poe_sat(poe_divide(emitter_time, emitter_duration)) : poe_sat(is_infinite ? fract(ph0) : ph0);
	vec3 h0 = poe_hs(vec3(em_seed, p_seed, node_id_hash0));
	float rs = randomness_type ? poe_hashuint11(group_index) : synced_rand;
	vec3 h3 = poe_hs(vec3(node_id_hash3, em_seed, rs));
	vec3 h4 = poe_hs(vec3(em_seed, rs, node_id_hash4));

	// Angle around the ring: the cone fill (x) opens from the Cone Behavior start towards a full circle.
	float start_u = poe_selectchannel(vec4(0.5, 0.0, 1.0, 0.0), uint(max(cone_behavior, 0)));
	float cn = poe_sat(emitter_circle_ctrls.x);
	float u = (1.0 - cn) * start_u + cn * h0.x;
	float ang = 6.283185307179586 * u;
	vec2 cs = vec2(cos(ang), sin(ang));
	float r = poe_samplespline5(radius, radius_variance, phase, h3.x);
	r = actorvisual_fx_scale_affects_radius ? r * actor_visual_size.y : r;
	float fill = 1.0 - poe_sat(emitter_circle_ctrls.y);
	float rr = sqrt(mix(fill * fill, 1.0, h0.y));
	vec2 m1 = cs * (max(r, 0.0) * rr);
	float shp = max(poe_samplespline5(shape, shape_variance, u, h4.z), 0.0);
	vec3 local = vec3(m1 * shp, 0.0);

	vec3 pn = emitter_pos + poep08_ringplace(local, emitter_rot, emitter_scale, emitter_scale_lock, emitter_orientation);
	vec3 pp = emitter_prev_pos + poep08_ringplace(local, emitter_prev_rot, emitter_prev_scale, emitter_scale_lock, emitter_orientation);
	s_pos = mix(s_pos, mix(pn, pp, ff), alpha);
	e_pos = mix(e_pos, mix(emitter_pos, emitter_prev_pos, ff), alpha);
	vec3 rsz = vec3(r, r, 0.0);
	e_size = mix(e_size, abs(mix(poep08_ringplace(rsz, emitter_rot, emitter_scale, emitter_scale_lock, emitter_orientation),
			poep08_ringplace(rsz, emitter_prev_rot, emitter_prev_scale, emitter_scale_lock, emitter_orientation), ff)), alpha);

	vec2 d2 = m1 / max(length(local), 1e-4);
	vec3 dirv = poe_selectchannel3(vec3(d2, 0.0), vec3(-d2.y, d2.x, 0.0), vec3(0.0, 0.0, -1.0), vec3(0.0), uint(max(along_direction_type, 0)));
	vec3 dn = emitter_orientation ? poe_rotatevecbyquat(dirv, emitter_rot) : dirv;
	vec3 dp = emitter_orientation ? poe_rotatevecbyquat(dirv, emitter_prev_rot) : dirv;
	s_dir = mix(s_dir, mix(dn, dp, ff), alpha);

	vec2 m4 = d2 * poe_samplespline5(emit_velocity, emit_velocity_variance, phase, h4.y);
	vec3 vv = vec3(-m4.y, m4.x, 0.0);
	vec3 vn = poep08_ringplace(vv, emitter_rot, emitter_scale, emitter_velocity, emitter_orientation);
	vec3 vp = poep08_ringplace(vv, emitter_prev_rot, emitter_prev_scale, emitter_velocity, emitter_orientation);
	s_vel = mix(s_vel, s_vel + mix(vn, vp, ff), alpha);
	s_emitter_uv = mix(s_emitter_uv, vec2(u, rr), alpha);

	// Bone slots: kept only on the first member of a combined group, cleared otherwise.
	bool wr = group_member == poe_subtractuint(group_size, 1u) || !combine_with_previous_emitter;
	bool first = group_member == 0u;
	s_bone_on = wr ? false : (first ? s_bone_on : false);
	s_bone_index = wr ? 0u : (first ? s_bone_index : 0u);
	s_bone_frac = wr ? 0.0 : (first ? s_bone_frac : 0.0);
	e_vel = mix(e_vel, (pn - pp) / max(delta_time, 1e-4), alpha);
}

// ---------------------------------------------------------------- custom_vortexforce
// @graph spells/monsters_effects/act2_four/sandgolemancer/graph/custom_vortexforce.fxgraph
// @stage ParticlesEmit
// @slot inout s_pos SpawnPosition
// @status unverified
void poeg_custom_vortexforce_emit(inout vec3 s_pos) {
	// PoE writes ParticleSeed, SpawnPosition, EmitterPosition, SpawnDirection, SpawnVelocity,
	// SpawnColor, SpawnEmitterUVs, SpawnRotation, SpawnAngularVelocity and SpawnScale back
	// unchanged at ParticlesEmit: pass-through only.
}

// @graph spells/monsters_effects/act2_four/sandgolemancer/graph/custom_vortexforce.fxgraph
// @stage ParticlesUpdate
// @slot in p_pos Position
// @slot in e_pos EmitterPosition
// @slot inout p_accel Acceleration
// @engine random_seed RandomSeed
// @status unverified
void poeg_custom_vortexforce_update(vec3 p_pos, vec3 e_pos, inout vec3 p_accel, float random_seed) {
	// Swirl around the emitter's vertical axis, pull towards it scaled by depth (0 at the emitter
	// height, full from about -555 cm down), and a constant -Z push.
	vec3 d = (p_pos - e_pos) * vec3(1.0, 1.0, 0.0);
	float depth = poep08_vortexdepth(poe_fit(p_pos.z, 0.0, -1500.0, 0.0, 1.0)); // PoE: FitRange 0, -1500 -> 0, 1
	vec3 pull = (-d) * (2.0 * length(-d) * (depth * poe_hs(vec3(random_seed)).x));
	p_accel = (p_accel + cross(d, vec3(0.0, 0.0, -1.0))) * 5.0 + pull + vec3(0.0, 0.0, -1.0) * 500.0; // PoE: 5, 500
}

#endif
