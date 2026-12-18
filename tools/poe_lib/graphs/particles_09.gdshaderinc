// PoE particle graph port, batch particles_09 (legacy GPU particle graphs: 12.01.2024 wind
// (custom wind along, environment wind), 13_08_2024 physics (air resistance multiplier, scene
// collider cull, drag, inertia), 18.01.2024 presets (ashes, blood drop, curl-noise wind, sparks,
// water drop), 18_06_2024 emitters (bone line / point / tube, circle, sphere) and 20.12.2023
// collisions (ground bounce, screen-depth bounce)).
// One function per .fxgraph (per stage group where a graph has two). PoE space (cm, Z up), no
// conversion inside. See tools/poe_lib/REGISTRY.md.
// Requires poe_nodes.gdshaderinc, poe_nodes_shared.gdshaderinc and graphs/particles_01..06 to be
// included first: this batch calls particles_01's nodes (poe_subtractuint, poe_hashuint11,
// poe_rotatevecbyquat, poe_randomdirectionincone, poe_transformfromdecomposed, poe_makeplane,
// poe_makehermitespline, poe_samplehermitespline(derivative), poe_samplespline5), particles_02's
// poe_compose3x3, particles_03's poe_closestpointonplane, particles_04's poep04_groupalpha /
// poep04_boneslots, particles_05's bone helpers (poep05_boneatindex, poep05_grouplength,
// poep05_findbone, poep05_lock, poep05_combine) and particles_06's poe_firstfaceonbox,
// poep06_condok, poep06_grouptime and poep06_life6 without redefining them.
#ifndef POEG_PARTICLES_09_INC
#define POEG_PARTICLES_09_INC
#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ================================================================ graphs

// ---------------------------------------------------------------- customwindalong (legacy 12.01.2024)
// @graph legacy/graphs/12.01.2024/customwindalong.fxgraph
// @stage ParticlesPhysic
// @slot in p_along AlongDirection
// @slot in e_phase EmitterPhase
// @slot in p_custom CustomData
// @slot in p_phase ParticlePhase
// @slot in p_duration ParticleDuration
// @slot in p_seed ParticleSeed
// @slot in frame_frac FrameFrac
// @slot inout ph_wind WindVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine node_id_hash0 NodeIDHash
// @engine group_member GroupMember
// @engine emitter_scale EmitterScale
// @engine emitter_prev_scale EmitterLastScale
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// Spline5
// @param wind_velocity curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Wind Velocity"
// @param wind_velocity_variance float 0.0 "Wind Velocity (variance)"
// @param wind_lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Wind Lifetime Type"
// PoE opts: false "Unlocked", true "Locked to Object".
// @param wind_velocity_lock bool false "Wind Velocity Lock"
// SampleSpline5NoVariance (cone half-angle, radians):
// @param cone_size curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Cone Size"
// @param cone_lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Cone Lifetime Type"
// PoE opts: false "Lead Only", true "Full Group".
// @param group_behavior bool false "Group Behavior"
// @status unverified
void poeg_customwindalong_legacy_12_01_2024(vec3 p_along, float e_phase, float p_custom, float p_phase, float p_duration, float p_seed, float frame_frac, inout vec3 ph_wind, float em_seed, float em_phase, float node_id_hash0, uint group_member, vec3 emitter_scale, vec3 emitter_prev_scale, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D wind_velocity, float wind_velocity_variance, int wind_lifetime_type, bool wind_velocity_lock, sampler2D cone_size, int cone_lifetime_type, bool group_behavior) {
	vec3 h = poe_hs(vec3(em_seed, p_seed, node_id_hash0));
	float life_w = poep06_life6(wind_lifetime_type, p_phase, em_phase, e_phase, p_duration, emitter_particle_duration, p_custom, emitter_time, emitter_duration);
	float life_c = poep06_life6(cone_lifetime_type, p_phase, em_phase, e_phase, p_duration, emitter_particle_duration, p_custom, emitter_time, emitter_duration);
	vec3 m = p_along * poe_samplespline5(wind_velocity, wind_velocity_variance, life_w, h.x);
	vec3 dir = wind_velocity_lock ? mix(m * emitter_scale, m * emitter_prev_scale, frame_frac) : m;
	float cone = poe_curvetex(cone_size, life_c);
	bool group_ok = group_member == 0u || group_behavior;
	ph_wind = group_ok ? ph_wind + poe_randomdirectionincone(dir, cone, h.yz) : ph_wind;
}

// ---------------------------------------------------------------- environmentwind (legacy 12.01.2024)
// @graph legacy/graphs/12.01.2024/environmentwind.fxgraph
// @stage ParticlesPhysic
// @slot in p_pos Position
// @slot inout ph_wind WindVelocity
// SampleGlobalWind at the Position slot:
// @engine global_wind GlobalWind
// @param influence float 1.0 "Influence"
// @status unverified-partial
void poeg_environmentwind_legacy_12_01_2024(vec3 p_pos, inout vec3 ph_wind, vec3 global_wind, float influence) {
	// TODO(port): SampleGlobalWind has no Godot source; the driver supplies the global wind at p_pos.
	ph_wind += global_wind * influence;
}

// ---------------------------------------------------------------- airresistancemultiplier (legacy 13_08_2024)
// @graph legacy/graphs/13_08_2024/airresistancemultiplier.fxgraph
// @stage ParticlesPhysicInit
// @slot in e_phase EmitterPhase
// @slot in p_phase ParticlePhase
// @slot in p_seed ParticleSeed
// @slot inout ph_air_resistance AirResistance
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine node_id_hash0 NodeIDHash
// Spline5
// @param air_resistance_multiplier curve 0.0,0.0,0.0,0.0;1.0,1.0,0.0,0.0 "Air Resistance Multiplier"
// @param air_resistance_multiplier_variance float 0.0 "Air Resistance Multiplier (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,At_Spawn_Time} Particle_Duration "Lifetime Type"
// @status unverified
void poeg_airresistancemultiplier_legacy_13_08_2024(float e_phase, float p_phase, float p_seed, inout float ph_air_resistance, float em_seed, float em_phase, float node_id_hash0, sampler2D air_resistance_multiplier, float air_resistance_multiplier_variance, int lifetime_type) {
	float t = lifetime_type == 0 ? p_phase : (lifetime_type == 1 ? em_phase : e_phase);
	vec3 h = poe_hs(vec3(em_seed, p_seed, node_id_hash0));
	ph_air_resistance *= max(poe_samplespline5(air_resistance_multiplier, air_resistance_multiplier_variance, t, h.z), 0.0);
}

// ---------------------------------------------------------------- cullbyscenecolliders (legacy 13_08_2024)
// @graph legacy/graphs/13_08_2024/cullbyscenecolliders.fxgraph
// @stage ParticlesEmit
// @slot in s_pos SpawnPosition
// @slot in p_respawned IsRespawned
// @slot inout p_culled IsCulled
// SceneColliders sampled at the SpawnPosition slot:
// @engine walkability SceneColliderWalkability
// @engine projectile SceneColliderProjectile
// @param walkability_threshold float 0.5 "Walkability Threshold"
// @param projectile_threshold float 0.5 "Projectile Threshold"
// @status unverified-partial
void poeg_cullbyscenecolliders_legacy_13_08_2024(vec3 s_pos, bool p_respawned, inout bool p_culled, float walkability, float projectile, float walkability_threshold, float projectile_threshold) {
	// TODO(port): SceneColliders has no Godot source; the driver supplies walkability / projectile at
	// s_pos. Both thresholds are scaled by the graph's 10.87 constant.
	p_culled = p_culled || (p_respawned && (walkability < walkability_threshold * 10.869999885559082 || projectile < projectile_threshold * 10.869999885559082));
}

// ---------------------------------------------------------------- drag (legacy 13_08_2024)
// @graph legacy/graphs/13_08_2024/drag.fxgraph
// @stage ParticlesIntegrateInit
// @slot inout p_pos Position
// @slot inout p_vel Velocity
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_inv_mass InverseMass
// @slot in p_size Size
// @slot in p_seed ParticleSeed
// @slot in frame_frac FrameFrac
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot in ph_on EnablePhysics
// @slot inout ph_wind WindVelocity
// @slot inout ph_air_density AirDensity
// @slot in ph_air_resistance AirResistance
// @engine em_seed EmitterSeed
// @engine delta_time DeltaTime
// PoE gives each NodeIDHash node its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine group_index GroupIndex
// @param drag_coeficient vec2 0.0,0.0 "Drag Coeficient"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// PoE opts: false "Enable Drag", true "Disable Drag".
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @status unverified
void poeg_drag_legacy_13_08_2024(inout vec3 p_pos, inout vec3 p_vel, uint p_phase_index, float p_inv_mass, float p_size, float p_seed, float frame_frac, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, bool ph_on, inout vec3 ph_wind, inout float ph_air_density, float ph_air_resistance, float em_seed, float delta_time, float node_id_hash0, float node_id_hash1, uint group_index, vec2 drag_coeficient, int randomness_type, bool condition_behavior, int condition) {
	bool cond = poep06_condok(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition) && ph_on;
	vec3 h = poe_hs(vec3(randomness_type == 2 ? node_id_hash1 + poe_hashuint11(p_phase_index) : node_id_hash1, em_seed,
			randomness_type == 2 ? float(group_index) : (randomness_type == 1 ? node_id_hash0 : p_seed)));
	float dc = mix(drag_coeficient.x, drag_coeficient.y, h.z);
	vec3 wind_in = ph_wind;
	float density_in = ph_air_density;
	vec3 vel_in = p_vel;
	// Unused in PoE (dangling Multiply#5): the air-drag force magnitude
	// |wind - vel| * density * 0.001 * (pi (size/2)^2 * resistance/2) * inverse mass.
	float r = p_size * 0.5;
	float drag_force_unused = length(wind_in - vel_in) * (density_in * 0.0010000000474974513) * ((r * r) * 3.14159265359 * (0.5 * ph_air_resistance)) * p_inv_mass;
	float fdt = frame_frac * delta_time;
	float k = clamp((cond ? dc : 1.0) * fdt, 0.0, 1.0);
	vec3 dv = k * (wind_in - vel_in);
	p_pos += dv * fdt;
	p_vel = vel_in + dv;
	ph_wind = cond ? vec3(0.0) : wind_in;
	ph_air_density = cond ? dc : density_in;
}

// ---------------------------------------------------------------- inertia (legacy 13_08_2024)
// @graph legacy/graphs/13_08_2024/inertia.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot in e_vel EmitterVelocity
// @slot inout s_vel SpawnVelocity
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @engine em_seed EmitterSeed
// @engine node_id_hash0 NodeIDHash
// @engine group_member GroupMember
// @engine group_size GroupSize
// @param inertia_scale vec2 1.0,1.0 "Inertia Scale"
// SplineGrayscale, sampled at the position along the group:
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// PoE opts: false "Enable on Condition", true "Disable on Condition".
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// PoE opts: false "Lead Only", true "Full Group".
// @param group_behavior bool false "Group Behavior"
// @param is_teleported bool false "Emitter Is Teleported"
// @status unverified
void poeg_inertia_legacy_13_08_2024(float p_seed, vec3 e_vel, inout vec3 s_vel, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, float em_seed, float node_id_hash0, uint group_member, uint group_size, vec2 inertia_scale, sampler2D over_group_multiplier, bool condition_behavior, int condition, bool group_behavior, bool is_teleported) {
	vec3 h = poe_hs(vec3(em_seed, node_id_hash0, p_seed));
	vec3 add = (is_teleported ? vec3(0.0) : e_vel) * (mix(inertia_scale.x, inertia_scale.y, h.y) * poe_curvetex(over_group_multiplier, poep06_grouptime(group_member, group_size)));
	bool cond = poep06_condok(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	bool group_ok = group_member == 0u || group_behavior;
	s_vel = group_ok ? (cond ? s_vel + add : s_vel) : s_vel;
}

// ---------------------------------------------------------------- ashes (legacy 18.01.2024), emit
// @graph legacy/graphs/18.01.2024/ashes.fxgraph
// @stage ParticlesEmitInit
// @slot in p_seed ParticleSeed
// @slot out s_mass SpawnMass
// @slot out s_size SpawnSize
// PoE gives each NodeIDHash node its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @status unverified
void poeg_ashes_legacy_18_01_2024_emit(float p_seed, out float s_mass, out float s_size, float node_id_hash0, float node_id_hash1) {
	// mass = density (0.7..3.2, random) * sphere volume (4/3 pi r^3), r = 0.2 / 2
	float r = 0.2 * 0.5;
	float density = mix(0.699999988079071, 3.200000047683716, poe_hs(vec3(node_id_hash0, node_id_hash1, p_seed)).y);
	s_mass = density * (3.14159265359 * 4.0 / 3.0) * (r * (r * r));
	s_size = 0.20000000298023224;
}

// ---------------------------------------------------------------- ashes (legacy 18.01.2024), update
// @graph legacy/graphs/18.01.2024/ashes.fxgraph
// @stage ParticlesUpdateInit
// @slot out ph_air_resistance AirResistance
// @status unverified
void poeg_ashes_legacy_18_01_2024_update(out float ph_air_resistance) {
	ph_air_resistance = 0.4699999988079071;
}

// ---------------------------------------------------------------- blooddrop (legacy 18.01.2024), emit
// @graph legacy/graphs/18.01.2024/blooddrop.fxgraph
// @stage ParticlesEmitInit
// @slot out s_mass SpawnMass
// @slot out s_size SpawnSize
// @status unverified
void poeg_blooddrop_legacy_18_01_2024_emit(out float s_mass, out float s_size) {
	s_mass = 0.05119999870657921;
	s_size = 0.20000000298023224;
}

// ---------------------------------------------------------------- blooddrop (legacy 18.01.2024), update
// @graph legacy/graphs/18.01.2024/blooddrop.fxgraph
// @stage ParticlesUpdateInit
// @slot out ph_air_resistance AirResistance
// @status unverified
void poeg_blooddrop_legacy_18_01_2024_update(out float ph_air_resistance) {
	ph_air_resistance = 0.4699999988079071;
}

// ---------------------------------------------------------------- curlnoise_wind (legacy 18.01.2024)
// @graph legacy/graphs/18.01.2024/curlnoise_wind.fxgraph
// @stage ParticlesUpdate ParticlesPhysic
// @slot in e_phase EmitterPhase
// @slot in p_custom CustomData
// @slot in p_phase ParticlePhase
// @slot in p_duration ParticleDuration
// @slot in p_seed ParticleSeed
// @slot in p_pos Position
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot inout ph_wind WindVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// PoE gives each NodeIDHash node its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine group_index GroupIndex
// @engine group_member GroupMember
// @engine time Time
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param noise_frequency float 0.019999999552965164 "Noise Frequency"
// @param noise_scrolling vec3 0.0,0.0,0.5 "Noise Scrolling"
// PoE opts: false "Per Emission", true "Per Group".
// @param randomness_type bool false "Randomness Type"
// @param amplitude float 650.0 "Amplitude"
// @param amplitude_axis_multiplier vec3 1.0,1.0,1.0 "Amplitude Axis Multiplier"
// Spline5
// @param dampening_curve curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Dampening Curve"
// @param dampening_curve_variance float 0.0 "Dampening Curve (variance)"
// PoE opts: false "Emitter Lifetime", true "Particle Lifetime".
// @param dampening_function bool false "Dampening Function"
// PoE opts: false "Enable CurlNoise", true "Disable CurlNoise".
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// PoE opts: false "Lead Only", true "Full Group".
// @param group_behavior bool false "Group Behavior"
// Second "Dampening Function" control (a 6-option Lifetime dropdown); renamed. Its Lifetime output is
// not wired to anything in PoE:
// @param dampening_lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Dampening Function"
// @status unverified
void poeg_curlnoise_wind_legacy_18_01_2024(float e_phase, float p_custom, float p_phase, float p_duration, float p_seed, vec3 p_pos, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, inout vec3 ph_wind, float em_seed, float em_phase, float node_id_hash0, float node_id_hash1, uint group_index, uint group_member, float time, float emitter_particle_duration, float emitter_time, float emitter_duration, float noise_frequency, vec3 noise_scrolling, bool randomness_type, float amplitude, vec3 amplitude_axis_multiplier, sampler2D dampening_curve, float dampening_curve_variance, bool dampening_function, bool condition_behavior, int condition, bool group_behavior, int dampening_lifetime_type) {
	vec3 base = p_pos * noise_frequency + noise_scrolling * time
		+ poe_hs(vec3(em_seed, node_id_hash1, randomness_type ? float(group_index) : node_id_hash1)) * 100.0;
	vec3 q0 = base + vec3(290.0, 0.0, 0.0);
	vec3 q1 = base + vec3(0.0, 100.0, 0.0);
	vec3 q2 = base + vec3(0.0, 0.0, 1900.0);
	vec3 n = vec3(poe_noise31(q0), poe_noise31(q1), poe_noise31(q2));
	// Unused in PoE (dangling Dummy3#31 and the second Lifetime group):
	vec3 evolving_unused = vec3(poe_evolvingnoise21(q2.xy, q2.z), poe_evolvingnoise21(q1.xy, q1.z), poe_evolvingnoise21(q0.xy, q0.z));
	float life_unused = poep06_life6(dampening_lifetime_type, p_phase, em_phase, e_phase, p_duration, emitter_particle_duration, p_custom, emitter_time, emitter_duration);
	float damp_t = mix(em_phase, p_phase, dampening_function ? 1.0 : 0.0);
	float damp = clamp(poe_samplespline5(dampening_curve, dampening_curve_variance, damp_t, poe_hs(vec3(p_seed, node_id_hash0, em_seed)).z), 0.0, 1.0);
	vec3 w = (n - 0.5) * 2.0 * amplitude * amplitude_axis_multiplier * damp;
	bool cond = poep06_condok(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	bool group_ok = group_member == 0u || group_behavior;
	ph_wind = group_ok ? (cond ? ph_wind + w : ph_wind) : ph_wind;
}

// ---------------------------------------------------------------- sparks (legacy 18.01.2024), emit
// @graph legacy/graphs/18.01.2024/sparks.fxgraph
// @stage ParticlesEmitInit
// @slot out s_mass SpawnMass
// @slot out s_size SpawnSize
// @status unverified
void poeg_sparks_legacy_18_01_2024_emit(out float s_mass, out float s_size) {
	// mass = density 7.874 (iron) * sphere volume (pi (2 + 2) / (2 + 1) r^3), r = 0.5 / 2
	float r = 0.5 * 0.5;
	s_mass = 7.874000072479248 * (3.14159265359 * (2.0 + 2.0) / (2.0 + 1.0)) * (r * (r * r));
	s_size = 0.5;
}

// ---------------------------------------------------------------- sparks (legacy 18.01.2024), update
// @graph legacy/graphs/18.01.2024/sparks.fxgraph
// @stage ParticlesUpdateInit
// @slot out ph_air_resistance AirResistance
// @status unverified
void poeg_sparks_legacy_18_01_2024_update(out float ph_air_resistance) {
	ph_air_resistance = 0.5;
}

// ---------------------------------------------------------------- waterdrop (legacy 18.01.2024), emit
// @graph legacy/graphs/18.01.2024/waterdrop.fxgraph
// @stage ParticlesEmitInit
// @slot out s_mass SpawnMass
// @slot out s_size SpawnSize
// @status unverified
void poeg_waterdrop_legacy_18_01_2024_emit(out float s_mass, out float s_size) {
	s_mass = 0.05000000074505806;
	s_size = 0.20000000298023224;
}

// ---------------------------------------------------------------- waterdrop (legacy 18.01.2024), update
// @graph legacy/graphs/18.01.2024/waterdrop.fxgraph
// @stage ParticlesUpdateInit
// @slot out ph_air_resistance AirResistance
// @status unverified
void poeg_waterdrop_legacy_18_01_2024_update(out float ph_air_resistance) {
	ph_air_resistance = 0.4699999988079071;
}

// ---------------------------------------------------------------- bonelineemitter (legacy 18_06_2024)
// @graph legacy/graphs/18_06_2024/bonelineemitter.fxgraph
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
// @engine em_seed EmitterSeed
// PoE gives each NodeIDHash node its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine group_index GroupIndex
// @engine group_member GroupMember
// @engine group_size GroupSize
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @engine delta_time DeltaTime
// Emitter bone buffer as a texture (see poep05_bonefetch) and its bone count:
// @engine bone_data EmitterBoneData
// @engine bone_count EmitterBoneCount
// @param start_offset vec2 0.0,0.0 "Start Offset"
// @param per_group_random_seed bool false "Per Group Random Seed"
// @param end_offset vec2 1.0,1.0 "End Offset"
// @param spline_strength float 1.0 "Spline Strength"
// PoE opts: false "No", true "Yes".
// @param combine_with_previous_emitter bool false "Combine with Previous Emitter"
// @param reverse_bones bool false "Emitter Reverse Bones"
// @status unverified-partial
void poeg_bonelineemitter_legacy_18_06_2024(float p_seed, float frame_frac, inout vec3 s_pos, inout vec3 e_pos, inout vec3 s_dir, inout vec2 s_emitter_uv, inout bool s_bone_on, inout uint s_bone_index, inout float s_bone_frac, inout vec3 e_vel, float em_seed, float node_id_hash0, float node_id_hash1, uint group_index, uint group_member, uint group_size, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, float delta_time, sampler2D bone_data, uint bone_count, vec2 start_offset, bool per_group_random_seed, vec2 end_offset, float spline_strength, bool combine_with_previous_emitter, bool reverse_bones) {
	// TODO(port): emitter bones (GetEmitterBoneGroupLength, FindEmitterBoneIndex, GetEmitterBonePosition /
	// Prev) have no Godot source; they read bone_data, which a driver script would have to fill.
	float ff = frame_frac;
	vec3 h1 = poe_hs(vec3(node_id_hash1, per_group_random_seed ? poe_hashuint11(group_index) : node_id_hash1, em_seed));
	vec3 h0 = poe_hs(vec3(em_seed, node_id_hash0, p_seed));
	float glen = poep05_grouplength(bone_data, bone_count, ff);
	float so = mix(start_offset.x, start_offset.y, h1.x) * glen;
	float da = (glen - so) * mix(end_offset.x, end_offset.y, h1.y) * h0.x + so;
	float dist = reverse_bones ? glen - da : da;
	uint i0;
	uint i1;
	float fr;
	poep05_findbone(bone_data, bone_count, dist, ff, i0, i1, fr);
	// Hermite spline through the four bones around the hit, current and previous frame
	vec3 n1 = poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, i0, false, 0.0), emitter_pos, emitter_rot, emitter_scale);
	vec3 n2 = poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, i1, false, 0.0), emitter_pos, emitter_rot, emitter_scale);
	vec3 q1 = poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, i0, false, 1.0), emitter_prev_pos, emitter_prev_rot, emitter_prev_scale);
	vec3 q2 = poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, i1, false, 1.0), emitter_prev_pos, emitter_prev_rot, emitter_prev_scale);
	vec4 nx;
	vec4 ny;
	vec4 nz;
	poe_makehermitespline(
		poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, poe_subtractuint(i0, 1u), false, 0.0), emitter_pos, emitter_rot, emitter_scale),
		n1, n2,
		poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, i1 + 1u, false, 0.0), emitter_pos, emitter_rot, emitter_scale),
		spline_strength, nx, ny, nz);
	vec4 px;
	vec4 py;
	vec4 pz;
	poe_makehermitespline(
		poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, poe_subtractuint(i0, 1u), false, 1.0), emitter_prev_pos, emitter_prev_rot, emitter_prev_scale),
		q1, q2,
		poe_transformfromdecomposed(poep05_boneatindex(bone_data, bone_count, i1 + 1u, false, 1.0), emitter_prev_pos, emitter_prev_rot, emitter_prev_scale),
		spline_strength, px, py, pz);
	vec3 pos = mix(poe_samplehermitespline(nx, ny, nz, fr), poe_samplehermitespline(px, py, pz, fr), ff);
	vec3 der = mix(poe_samplehermitesplinederivative(nx, ny, nz, fr), poe_samplehermitesplinederivative(px, py, pz, fr), ff);
	vec3 dir = reverse_bones ? -der : der;
	float cw = poep05_combine(combine_with_previous_emitter, group_member, group_size);
	s_pos = mix(s_pos, pos, cw);
	e_pos = mix(e_pos, mix(emitter_pos, emitter_prev_pos, ff), cw);
	s_dir = mix(s_dir, dir / max(length(dir), 1e-4), cw);
	// PoE lerps the UVs the other way round: combine ? lerp(uv, SpawnEmitterUVs, alpha) : uv.
	vec2 uv = vec2(reverse_bones ? 1.0 - h0.x : h0.x, 0.0);
	s_emitter_uv = combine_with_previous_emitter ? mix(uv, s_emitter_uv, cw) : uv;
	bool first = group_member == 0u;
	bool last = group_member == poe_subtractuint(group_size, 1u) || !combine_with_previous_emitter;
	s_bone_on = last ? true : (first ? s_bone_on : false);
	s_bone_index = last ? (reverse_bones ? poe_subtractuint(bone_count, i1 + 1u) : i0) : (first ? s_bone_index : 0u);
	s_bone_frac = last ? (reverse_bones ? 1.0 - fr : fr) : (first ? s_bone_frac : 0.0);
	e_vel = mix(e_vel, (mix(n1, n2, fr) - mix(q1, q2, fr)) / max(delta_time, 1e-4), cw);
}

// ---------------------------------------------------------------- bonepointemitter (legacy 18_06_2024)
// @graph legacy/graphs/18_06_2024/bonepointemitter.fxgraph
// @stage ParticlesEmitInit
// @slot in frame_frac FrameFrac
// @slot inout s_pos SpawnPosition
// @slot inout e_pos EmitterPosition
// @slot inout s_dir SpawnDirection
// @slot inout s_scale SpawnScale
// @slot inout s_bone_on SpawnBoneEmitter
// @slot inout s_bone_index SpawnBoneIndex
// @slot inout s_bone_frac SpawnBoneFrac
// @slot inout e_vel EmitterVelocity
// @engine group_member GroupMember
// @engine group_size GroupSize
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @engine delta_time DeltaTime
// Emitter bone buffer as a texture (see poep05_bonefetch) and its bone count:
// @engine bone_data EmitterBoneData
// @engine bone_count EmitterBoneCount
// @param target_bone int 0 "Target Bone"
// @param bone_lerp float 0.0 "Bone Lerp"
// PoE opts: false "No", true "Yes".
// @param combine_with_previous_emitter bool false "Combine with Previous Emitter"
// @param scale_with_bone_length bool false "Scale with Bone Length"
// @param reverse_bones bool false "Emitter Reverse Bones"
// @status unverified-partial
void poeg_bonepointemitter_legacy_18_06_2024(float frame_frac, inout vec3 s_pos, inout vec3 e_pos, inout vec3 s_dir, inout vec3 s_scale, inout bool s_bone_on, inout uint s_bone_index, inout float s_bone_frac, inout vec3 e_vel, uint group_member, uint group_size, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, float delta_time, sampler2D bone_data, uint bone_count, int target_bone, float bone_lerp, bool combine_with_previous_emitter, bool scale_with_bone_length, bool reverse_bones) {
	// TODO(port): emitter bones (GetEmitterBonePosition / Prev) have no Godot source; they read
	// bone_data, which a driver script would have to fill.
	float ff = frame_frac;
	uint tb = uint(max(target_bone, 0));
	mat3 g_now = poe_compose3x3(emitter_rot, emitter_scale);
	mat3 g_prev = poe_compose3x3(emitter_prev_rot, emitter_prev_scale);
	vec3 b0_now = g_now * poep05_boneatindex(bone_data, bone_count, tb, reverse_bones, 0.0) + emitter_pos;
	vec3 b0_prev = g_prev * poep05_boneatindex(bone_data, bone_count, tb, reverse_bones, 1.0) + emitter_prev_pos;
	vec3 b0 = mix(b0_now, b0_prev, ff);
	vec3 b1 = mix(g_now * poep05_boneatindex(bone_data, bone_count, tb + 1u, reverse_bones, 0.0) + emitter_pos,
		g_prev * poep05_boneatindex(bone_data, bone_count, tb + 1u, reverse_bones, 1.0) + emitter_prev_pos, ff);
	vec3 b2 = mix(g_now * poep05_boneatindex(bone_data, bone_count, tb + 2u, reverse_bones, 0.0) + emitter_pos,
		g_prev * poep05_boneatindex(bone_data, bone_count, tb + 2u, reverse_bones, 1.0) + emitter_prev_pos, ff);
	bool has_next = bone_count > tb + 1u;
	float f = has_next ? bone_lerp : 0.0;
	vec3 seg = b1 - b0;
	vec3 p = b0 + f * seg;
	float cw = poep05_combine(combine_with_previous_emitter, group_member, group_size);
	s_pos = mix(s_pos, p, cw);
	e_pos = mix(e_pos, p, cw);
	s_dir = mix(s_dir, has_next ? seg / max(length(seg), 1e-4) : vec3(0.0, 0.0, -1.0), cw);
	s_scale = mix(s_scale, s_scale * ((scale_with_bone_length && bone_count > tb + 2u) ? length(b0 - b2) : 1.0), cw);
	bool last = group_member == poe_subtractuint(group_size, 1u) || !combine_with_previous_emitter;
	poep04_boneslots(s_bone_on, s_bone_index, s_bone_frac, last, group_member == 0u, tb, f);
	e_vel = mix(e_vel, (b0_now - b0_prev) / max(1e-4, delta_time), cw);
}

// ---------------------------------------------------------------- bonetubeemitter (legacy 18_06_2024)
// @graph legacy/graphs/18_06_2024/bonetubeemitter.fxgraph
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
// @engine em_phase EmitterPhase
// PoE gives each NodeIDHash node its own hash:
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine node_id_hash3 NodeIDHash
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @engine delta_time DeltaTime
// Emitter bone buffer as a texture (see poep05_bonefetch) and its bone count:
// @engine bone_data EmitterBoneData
// @engine bone_count EmitterBoneCount
// @param start_offset vec2 0.0,0.0 "Start Offset"
// @param per_group_random_seed bool false "Per Group Random Seed"
// @param end_offset vec2 1.0,1.0 "End Offset"
// @param spline_strength float 1.0 "Spline Strength"
// Spline5; curve y is 10: the Curve resource needs max_value >= 10.
// @param radius curve 0.0,10.0,0.0,0.0;1.0,10.0,0.0,0.0 "Radius"
// @param radius_variance float 0.0 "Radius (variance)"
// "Emitter Scale" (opts Unlocked / Locked to Object); renamed: emitter_scale is the engine input.
// @param emitter_scale_lock bool false "Emitter Scale"
// SplineGrayscale, sampled along the tube:
// @param tube_shape curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Tube Shape"
// Spline5
// @param filled_emitter curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Filled Emitter"
// @param filled_emitter_variance float 0.0 "Filled Emitter (variance)"
// PoE opts: false "No", true "Yes".
// @param combine_with_previous_emitter bool false "Combine with Previous Emitter"
// PoE opts: false "Along the Tube", true "Away from the Tube".
// @param along_direction bool false "Along Direction"
// @param reverse_bones bool false "Emitter Reverse Bones"
// @status unverified-partial
void poeg_bonetubeemitter_legacy_18_06_2024(float frame_frac, float p_seed, inout vec3 s_pos, inout vec3 e_pos, inout vec3 s_dir, inout vec2 s_emitter_uv, inout bool s_bone_on, inout uint s_bone_index, inout float s_bone_frac, inout vec3 e_vel, float em_seed, float em_phase, float node_id_hash1, float node_id_hash2, float node_id_hash3, uint group_member, uint group_index, uint group_size, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, float delta_time, sampler2D bone_data, uint bone_count, vec2 start_offset, bool per_group_random_seed, vec2 end_offset, float spline_strength, sampler2D radius, float radius_variance, bool emitter_scale_lock, sampler2D tube_shape, sampler2D filled_emitter, float filled_emitter_variance, bool combine_with_previous_emitter, bool along_direction, bool reverse_bones) {
	// TODO(port): emitter bones (GetEmitterBoneGroupLength, FindEmitterBoneIndex, GetEmitterBonePosition /
	// Prev) have no Godot source; they read bone_data, which a driver script would have to fill.
	float ff = frame_frac;
	// distance along the chain
	float glen = poep05_grouplength(bone_data, bone_count, ff);
	vec3 h4 = poe_hs(vec3(node_id_hash3, per_group_random_seed ? poe_hashuint11(group_index) : node_id_hash3, em_seed));
	float so = mix(start_offset.x, start_offset.y, h4.x) * glen;
	float eo = (glen - so) * mix(end_offset.x, end_offset.y, h4.y);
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
	float rad = max(poe_samplespline5(radius, radius_variance, em_phase, h3.y), 0.0);
	float lk0 = poe_power(abs(emitter_scale.x) * abs(emitter_scale.y) * abs(emitter_scale.z), poe_divide(1.0, 3.0));
	float lk1 = poe_power(abs(emitter_prev_scale.x) * abs(emitter_prev_scale.y) * abs(emitter_prev_scale.z), poe_divide(1.0, 3.0));
	float lks = emitter_scale_lock ? mix(lk0, lk1, ff) : 1.0;
	float fill = clamp(poe_samplespline5(filled_emitter, filled_emitter_variance, em_phase, h3.z), 0.0, 1.0);
	float of = 1.0 - fill;
	float r = rad * lks * clamp(poe_curvetex(tube_shape, h2.x), 0.0, 1.0) * sqrt(mix(of * of, 1.0, h2.y));
	vec3 off = nn * (sin(ang) * r) + bn * (cos(ang) * r);
	float cw = poep05_combine(combine_with_previous_emitter, group_member, group_size);
	s_pos = mix(s_pos, c + off, cw);
	e_pos = mix(e_pos, mix(emitter_pos, emitter_prev_pos, ff), cw);
	vec3 dt = reverse_bones ? -tg : tg;
	s_dir = mix(s_dir, along_direction ? off / max(length(off), 1e-4) : dt, cw);
	s_emitter_uv = mix(s_emitter_uv, vec2(h3.x, h2.x), cw);
	bool first = group_member == 0u;
	bool last = group_member == poe_subtractuint(group_size, 1u) || !combine_with_previous_emitter;
	s_bone_on = last ? true : (first ? s_bone_on : false);
	s_bone_index = last ? i0 : (first ? s_bone_index : 0u);
	s_bone_frac = last ? fr : (first ? s_bone_frac : 0.0);
	e_vel = mix(e_vel, (hn - hp) / max(1e-4, delta_time), cw);
}

// ---------------------------------------------------------------- circleemitter (legacy 18_06_2024)
// @graph legacy/graphs/18_06_2024/circleemitter.fxgraph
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
// @engine em_phase EmitterPhase
// PoE gives each NodeIDHash node its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine group_member GroupMember
// @engine group_size GroupSize
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @engine delta_time DeltaTime
// @engine actor_visual_size ActorVisualSizeInformation
// Spline5
// @param cone curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Cone"
// @param cone_variance float 0.0 "Cone (variance)"
// @param cone_behavior int{Mirrored,Left_Aligned,Right_Aligned} Mirrored "Cone Behavior"
// SampleSpline5NoVariance; curve y is 100: the Curve resource needs max_value >= 100.
// @param radius curve 0.0,100.0,0.0,0.0;1.0,100.0,0.0,0.0 "Radius"
// PoE opts: false "No", true "Yes".
// @param actorvisualsize_fx_scale_affects_radius bool false "ActorVisualSize FX Scale affects Radius"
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
// Spline5
// @param emit_velocity curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Emit Velocity"
// @param emit_velocity_variance float 0.0 "Emit Velocity (variance)"
// PoE opts: false "Unlocked", true "Locked to Object".
// @param velocity_lock bool false "Velocity Lock"
// @status unverified
void poeg_circleemitter_legacy_18_06_2024(float frame_frac, float p_seed, inout vec3 s_pos, inout vec3 e_pos, inout vec3 e_size, inout vec3 s_dir, inout vec3 s_vel, inout vec2 s_emitter_uv, inout bool s_bone_on, inout uint s_bone_index, inout float s_bone_frac, inout vec3 e_vel, float em_seed, float em_phase, float node_id_hash0, float node_id_hash1, float node_id_hash2, uint group_member, uint group_size, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, float delta_time, vec3 actor_visual_size, sampler2D cone, float cone_variance, int cone_behavior, sampler2D radius, bool actorvisualsize_fx_scale_affects_radius, sampler2D filled_emitter, float filled_emitter_variance, sampler2D shape, float shape_variance, bool emitter_scale_lock, bool emitter_orientation, bool combine_with_previous_emitter, sampler2D emit_velocity, float emit_velocity_variance, bool velocity_lock) {
	float ff = frame_frac;
	vec3 h0 = poe_hs(vec3(em_seed, p_seed, node_id_hash0));
	vec3 h1 = poe_hs(vec3(h0.z, node_id_hash1, p_seed));
	vec3 h2 = poe_hs(vec3(h1.x, node_id_hash2, p_seed));
	float cs = clamp(poe_samplespline5(cone, cone_variance, em_phase, h1.y), 0.0, 1.0);
	float u = (1.0 - cs) * poe_selectchannel(vec4(0.5, 0.0, 1.0, 0.0), uint(cone_behavior)) + cs * h0.x;
	float ang = 6.28318530718 * u;
	vec2 cv = vec2(cos(ang), sin(ang));
	float rs = poe_curvetex(radius, em_phase);
	float rsl = actorvisualsize_fx_scale_affects_radius ? rs * actor_visual_size.y : rs;
	float rr = max(rsl, 0.0);
	float fill = clamp(poe_samplespline5(filled_emitter, filled_emitter_variance, em_phase, h2.x), 0.0, 1.0);
	float of = 1.0 - fill;
	float sq = sqrt(mix(of * of, 1.0, h0.y));
	vec2 m1 = cv * (rr * sq);
	vec3 v3 = vec3(m1 * max(poe_samplespline5(shape, shape_variance, u, h2.y), 0.0), 0.0);
	vec3 pn = emitter_pos + poep05_lock(v3, emitter_scale_lock, emitter_orientation, emitter_scale, emitter_rot);
	vec3 pp = emitter_prev_pos + poep05_lock(v3, emitter_scale_lock, emitter_orientation, emitter_prev_scale, emitter_prev_rot);
	float cw = poep05_combine(combine_with_previous_emitter, group_member, group_size);
	s_pos = mix(s_pos, mix(pn, pp, ff), cw);
	e_pos = mix(e_pos, mix(emitter_pos, emitter_prev_pos, ff), cw);
	vec3 rv = vec3(rsl, rsl, 0.0);
	e_size = mix(e_size, abs(mix(poep05_lock(rv, emitter_scale_lock, emitter_orientation, emitter_scale, emitter_rot), poep05_lock(rv, emitter_scale_lock, emitter_orientation, emitter_prev_scale, emitter_prev_rot), ff)), cw);
	vec2 n2 = m1 / max(length(v3), 1e-4);
	vec3 d = vec3(n2, 0.0);
	vec3 dn = emitter_orientation ? poe_rotatevecbyquat(d, emitter_rot) : d;
	vec3 dp = emitter_orientation ? poe_rotatevecbyquat(d, emitter_prev_rot) : d;
	s_dir = mix(s_dir, mix(dn, dp, ff), cw);
	vec2 vv = n2 * poe_samplespline5(emit_velocity, emit_velocity_variance, em_phase, h1.z);
	vec3 vt = vec3(-vv.y, vv.x, 0.0);
	vec3 vn = poep05_lock(vt, velocity_lock, emitter_orientation, emitter_scale, emitter_rot);
	vec3 vp = poep05_lock(vt, velocity_lock, emitter_orientation, emitter_prev_scale, emitter_prev_rot);
	s_vel = mix(s_vel, s_vel + mix(vn, vp, ff), cw);
	s_emitter_uv = mix(s_emitter_uv, vec2(u, sq), cw);
	bool first = group_member == 0u;
	bool last = group_member == poe_subtractuint(group_size, 1u) || !combine_with_previous_emitter;
	s_bone_on = last ? false : (first ? s_bone_on : false);
	s_bone_index = last ? 0u : (first ? s_bone_index : 0u);
	s_bone_frac = last ? 0.0 : (first ? s_bone_frac : 0.0);
	e_vel = mix(e_vel, (pn - pp) / max(delta_time, 1e-4), cw);
}

// ---------------------------------------------------------------- sphereemitter (legacy 18_06_2024)
// @graph legacy/graphs/18_06_2024/sphereemitter.fxgraph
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
// @engine em_phase EmitterPhase
// PoE gives each NodeIDHash node its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine group_member GroupMember
// @engine group_size GroupSize
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @engine delta_time DeltaTime
// Spline5
// @param cone curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Cone"
// @param cone_variance float 0.0 "Cone (variance)"
// @param cone_behavior int{Mirrored,Left_Aligned,Right_Aligned} Mirrored "Cone Behavior"
// Spline5
// @param ring_height curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Ring Height"
// @param ring_height_variance float 0.0 "Ring Height (variance)"
// @param ring_behaviour int{Center,Top,Bottom,Center_Inverse} Center "Ring Behaviour"
// Spline5
// @param filled_emitter curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Filled Emitter"
// @param filled_emitter_variance float 0.0 "Filled Emitter (variance)"
// SampleSpline5NoVariance; curve y is 100: the Curve resource needs max_value >= 100.
// @param radius curve 0.0,100.0,0.0,0.0;1.0,100.0,0.0,0.0 "Radius"
// @param lock_rotation bool true "Lock Rotation"
// @param lock_scale bool true "Lock Scale"
// PoE opts: false "No", true "Yes".
// @param combine_with_previous_emitter bool false "Combine with Previous Emitter"
// @status unverified
void poeg_sphereemitter_legacy_18_06_2024(float frame_frac, float p_seed, inout vec3 s_pos, inout vec3 e_pos, inout vec3 e_size, inout vec3 s_dir, inout vec2 s_emitter_uv, inout bool s_bone_on, inout uint s_bone_index, inout float s_bone_frac, inout vec3 e_vel, float em_seed, float em_phase, float node_id_hash0, float node_id_hash1, float node_id_hash2, uint group_member, uint group_size, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, float delta_time, sampler2D cone, float cone_variance, int cone_behavior, sampler2D ring_height, float ring_height_variance, int ring_behaviour, sampler2D filled_emitter, float filled_emitter_variance, sampler2D radius, bool lock_rotation, bool lock_scale, bool combine_with_previous_emitter) {
	float ff = frame_frac;
	vec3 h0 = poe_hs(vec3(em_seed, p_seed, node_id_hash1));
	vec3 h1 = poe_hs(vec3(node_id_hash0, h0.x, p_seed));
	float cs = clamp(poe_samplespline5(cone, cone_variance, em_phase, h1.x), 0.0, 1.0);
	float u = (1.0 - cs) * poe_selectchannel(vec4(0.5, 0.0, 1.0, 0.0), uint(cone_behavior)) + cs * h1.y;
	float ang = 6.28318530718 * u;
	vec3 h2 = poe_hs(vec3(p_seed, h1.z, node_id_hash2));
	float rh = clamp(poe_samplespline5(ring_height, ring_height_variance, em_phase, h2.y), 0.0, 1.0);
	float d = h0.y;
	float m18 = (d - 0.5) * rh;
	float ring = poe_selectchannel(vec4(m18 + 0.5, d * rh, 1.0 - (1.0 - d) * rh, fract(m18 + 1.0)), uint(ring_behaviour));
	float z = (ring - 0.5) * 2.0;
	float sz = sqrt(clamp(1.0 - z * z, 0.0, 1.0));
	vec3 dir3 = vec3(cos(ang) * sz, sin(ang) * sz, z);
	float fill = clamp(poe_samplespline5(filled_emitter, filled_emitter_variance, em_phase, h2.z), 0.0, 1.0);
	float of = 1.0 - fill;
	float k = poe_power(mix(of * of * of, 1.0, h0.z), 0.3333333432674408);
	float rr = max(poe_curvetex(radius, em_phase), 0.0);
	vec4 rq = lock_rotation ? emitter_rot : vec4(0.0, 0.0, 0.0, 1.0);
	vec4 rqp = lock_rotation ? emitter_prev_rot : vec4(0.0, 0.0, 0.0, 1.0);
	vec3 sc = lock_scale ? emitter_scale : vec3(1.0);
	vec3 scp = lock_scale ? emitter_prev_scale : vec3(1.0);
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

// ---------------------------------------------------------------- bounceground (legacy 20.12.2023)
// @graph legacy/graphs/20.12.2023/bounceground.fxgraph
// @stage ParticlesCollision
// @slot in p_pos Position
// @slot in p_rot Rotation
// @slot in p_size Size
// @slot in p_box_size BoxSize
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
// TerrainHeightMap position, TerrainUpDir and terrain normal at the particle:
// @engine terrain_pos TerrainPosition
// @engine terrain_up TerrainUpDir
// @engine terrain_normal TerrainNormal
// Tile ground velocity (moving ground) and the height above which it no longer applies:
// @engine ground_velocity TileGroundVelocity
// @engine ground_height_threshold TileGroundHeightThreshold
// @param clip_offset float 0.0 "Clip Offset"
// @param bounciness float 0.4000000059604645 "Bounciness"
// @param friction float 0.11999999731779099 "Friction"
// @param collider_id int 0 "Collider ID"
// @param enable_rolling bool true "Enable Rolling"
// @status unverified-partial
void poeg_bounceground_legacy_20_12_2023(vec3 p_pos, vec4 p_rot, float p_size, vec3 p_box_size, inout bool ph_hit, out vec4 collision_plane, out vec3 collision_pos0, out vec3 collision_pos1, out vec3 collision_pos2, out vec3 collision_pos3, out vec3 collision_vel0, out vec3 collision_vel1, out vec3 collision_vel2, out vec3 collision_vel3, out float collision_bounce, out float collision_friction, out bool collision_enable, vec3 terrain_pos, vec3 terrain_up, vec3 terrain_normal, vec3 ground_velocity, float ground_height_threshold, float clip_offset, float bounciness, float friction, int collider_id, bool enable_rolling) {
	// TODO(port): terrain, tile ground velocity and RecordCollision (contact solve with rolling,
	// collider id) have no Godot source; FirstFaceOnBox is reconstructed (particles_06). The
	// collision is only flagged here (ph_hit, depth = distance below the plane); collider_id and
	// enable_rolling go to the driver. Position, Rotation, Size, BoxSize pass through.
	vec3 c0;
	vec3 c1;
	vec3 c2;
	vec3 c3;
	poe_firstfaceonbox(-terrain_normal, p_pos, p_box_size, p_rot, c0, c1, c2, c3);
	float hs = 0.5 * p_size;
	float clip = mix(-hs, hs, clip_offset);
	vec4 plane = poe_makeplane(terrain_normal, terrain_pos - vec3(0.0, 0.0, clip));
	collision_plane = plane;
	collision_pos0 = c0;
	collision_pos1 = c1;
	collision_pos2 = c2;
	collision_pos3 = c3;
	collision_vel0 = dot(terrain_up, poe_closestpointonplane(c0, plane)) > ground_height_threshold ? vec3(0.0) : ground_velocity;
	collision_vel1 = dot(terrain_up, poe_closestpointonplane(c1, plane)) > ground_height_threshold ? vec3(0.0) : ground_velocity;
	collision_vel2 = dot(terrain_up, poe_closestpointonplane(c2, plane)) > ground_height_threshold ? vec3(0.0) : ground_velocity;
	collision_vel3 = dot(terrain_up, poe_closestpointonplane(c3, plane)) > ground_height_threshold ? vec3(0.0) : ground_velocity;
	collision_bounce = bounciness;
	collision_friction = friction;
	collision_enable = true;
	float d0 = -(dot(c0, plane.xyz) + plane.w);
	float d1 = -(dot(c1, plane.xyz) + plane.w);
	float d2 = -(dot(c2, plane.xyz) + plane.w);
	float d3 = -(dot(c3, plane.xyz) + plane.w);
	ph_hit = ph_hit || (collision_enable && (d0 > 0.0 || d1 > 0.0 || d2 > 0.0 || d3 > 0.0));
}

// ---------------------------------------------------------------- bouncescreendepth (legacy 20.12.2023)
// @graph legacy/graphs/20.12.2023/bouncescreendepth.fxgraph
// @stage ParticlesCollision
// @slot in p_pos Position
// @slot in p_rot Rotation
// @slot in p_size Size
// @slot inout ph_hit Collision
// RecordCollision (one contact) cannot map: its plane, position, velocity, bounce, friction and
// enable come out here for a driver.
// @slot out collision_plane RecordCollisionPlane
// @slot out collision_pos RecordCollisionPosition
// @slot out collision_vel RecordCollisionVelocity
// @slot out collision_bounce RecordCollisionBounciness
// @slot out collision_friction RecordCollisionFriction
// @slot out collision_enable RecordCollisionEnable
// DepthProjection / DepthProjectionNormal (scene depth buffer) at the Position slot; the normal's
// max_sample_dist is Collider Size + Size (the driver applies it):
// @engine depth_pos SceneDepthPosition
// @engine depth_normal SceneDepthNormal
// @param collider_size float 20.0 "Collider Size"
// @param bounciness float 0.4000000059604645 "Bounciness"
// @param friction float 0.11999999731779099 "Friction"
// @param collider_id int 0 "Collider ID"
// @param collider_depth float 25.0 "Collider Depth"
// @param enable_rolling bool true "Enable Rolling"
// @status unverified-partial
void poeg_bouncescreendepth_legacy_20_12_2023(vec3 p_pos, vec4 p_rot, float p_size, inout bool ph_hit, out vec4 collision_plane, out vec3 collision_pos, out vec3 collision_vel, out float collision_bounce, out float collision_friction, out bool collision_enable, vec3 depth_pos, vec3 depth_normal, float collider_size, float bounciness, float friction, int collider_id, float collider_depth, bool enable_rolling) {
	// TODO(port): the scene depth projection and RecordCollision (contact solve with rolling, collider
	// id) have no Godot source; the driver supplies the depth hit (sampled within collider_size +
	// p_size) and consumes the record. The collision is only flagged here (ph_hit when the contact
	// point is below the plane). Position, Rotation, Size pass through.
	float max_sample_dist = collider_size + p_size;
	vec3 off = depth_normal * (p_size * 0.5);
	vec4 plane = poe_makeplane(depth_normal, depth_pos);
	collision_plane = plane;
	collision_pos = p_pos - off;
	collision_vel = vec3(0.0);
	collision_bounce = bounciness;
	collision_friction = friction;
	collision_enable = dot(p_pos + off, plane.xyz) + plane.w > -collider_depth;
	float depth = -(dot(collision_pos, plane.xyz) + plane.w);
	ph_hit = ph_hit || (collision_enable && depth > 0.0);
}

#endif
