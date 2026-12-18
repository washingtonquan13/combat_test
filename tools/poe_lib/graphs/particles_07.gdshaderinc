// PoE particle graph port, batch particles_07 (GPU particle physics graphs: ground / scene / sphere
// bounce collisions, box and sphere explosions, emit impulses and inertia, custom and scaled gravity,
// physical object presets, spawn-without-collision, trigger inertia and the custom wind modules).
// One function per .fxgraph. PoE space (cm, Z up), no conversion inside. See tools/poe_lib/REGISTRY.md.
// Requires poe_nodes.gdshaderinc, poe_nodes_shared.gdshaderinc and graphs/particles_01.gdshaderinc ..
// graphs/particles_04.gdshaderinc to be included first: this batch calls particles_01's nodes
// (poe_rotatevecbyquat, poe_inversequat, poe_randomdirectionincone, poe_transformfromdecomposed,
// poe_makeplane, poe_samplespline5, poe_hashuint11, poe_subtractuint) and Lifetime helpers
// (poep01_lifetime, poep01_lt), and particles_04's nodes (poe_getplanenormal, poe_closestpointonplane,
// poe_selectflag) and flag writer (poep04_setflag) without redefining them.
#ifndef POEG_PARTICLES_07_INC
#define POEG_PARTICLES_07_INC
#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ================================================================ new nodes (shared, guarded)

// MovePlane (plane_utility.hlsl, body not in the dump). INFERRED: shifts the plane along its normal
// by `offset` (positive = toward +normal).
#ifndef POE_NODE_MOVEPLANE
#define POE_NODE_MOVEPLANE
vec4 poe_moveplane(vec4 plane, float offset) {
	// TODO(port): plane_utility MovePlane body unavailable; inferred as a shift along the normal.
	return vec4(plane.xyz, plane.w - offset);
}
#endif

// InverseMass (utilitynodes.ffx).
#ifndef POE_NODE_INVERSEMASS
#define POE_NODE_INVERSEMASS
float poe_inversemass(float mass, vec3 scale) {
	float m = abs(mass * scale.x * scale.y * scale.z);
	return mass > 1e-9 ? 1.0 / m : 0.0;
}
#endif

// InverseTensor (utilitynodes.ffx).
#ifndef POE_NODE_INVERSETENSOR
#define POE_NODE_INVERSETENSOR
float poe_inversetensor(float inverse_mass, float size, float factor) {
	return factor * 2.5 * inverse_mass / max(size * size, 1e-4);
}
#endif

// ScaleSphereSize (utilitynodes.ffx).
#ifndef POE_NODE_SCALESPHERESIZE
#define POE_NODE_SCALESPHERESIZE
float poe_scalespheresize(float size, vec3 scale) {
	float s = abs(scale.x * scale.y * scale.z);
	return size * pow(s, 1.0 / 3.0);
}
#endif

// InverseSquareFalloff (utilitynodes.ffx) = ExplosionStrengthAtDistance (explosion_utils.hlsl, body
// not in the dump). INFERRED: 1 at distance 0, falloff_factor at falloff_distance, inverse-square shape.
#ifndef POE_NODE_INVERSESQUAREFALLOFF
#define POE_NODE_INVERSESQUAREFALLOFF
float poe_inversesquarefalloff(float distance, float falloff_distance, float falloff_factor) {
	// TODO(port): explosion_utils ExplosionStrengthAtDistance body unavailable; curve inferred.
	float r = distance / max(falloff_distance, 1e-4);
	return 1.0 / (1.0 + (1.0 / max(falloff_factor, 1e-4) - 1.0) * r * r);
}
#endif

// ImpulseBoxExplosion (utilitynodes.ffx): impulse on a box from a point explosion, three faces.
#ifndef POE_NODE_IMPULSEBOXEXPLOSION
#define POE_NODE_IMPULSEBOXEXPLOSION
void poe_impulseboxexplosion(vec3 box_center, vec3 box_size, vec4 box_rot_quat, float inverse_mass, float inverse_tensor, vec3 origin, float pressure, float falloff_distance, float falloff_factor, out vec3 velocity, out vec3 angular_velocity) {
	vec3 area = abs(vec3(box_size.y * box_size.z, box_size.x * box_size.z, box_size.x * box_size.y));
	vec3 half_size = abs(box_size) * 0.5;
	vec3 explosion_pos = poe_rotatevecbyquat(origin - box_center, poe_inversequat(box_rot_quat));
	velocity = vec3(0.0);
	angular_velocity = vec3(0.0);
	for (int i = 0; i < 3; i++) {
		vec3 normal = vec3(0.0);
		normal[i] = sign(explosion_pos[i]);
		vec3 dir = (normal * dot(normal, explosion_pos)) - explosion_pos;
		vec3 adir = abs(dir);
		if (adir.x > adir.y && adir.x > adir.z) {
			dir *= half_size.x / max(adir.x, 1e-7);
		} else if (adir.y > adir.z) {
			dir *= half_size.y / max(adir.y, 1e-7);
		} else {
			dir *= half_size.z / max(adir.z, 1e-7);
		}
		vec3 p0 = normal * half_size;
		vec3 p1 = p0 - dir;
		vec3 p2 = p0 + dir;
		float strength = pressure * area[i] * dot(normal, p0 - explosion_pos) / max(length(p0 - explosion_pos), 1e-7);
		float s0 = poe_inversesquarefalloff(length(p0 - explosion_pos), falloff_distance, falloff_factor);
		float s1 = poe_inversesquarefalloff(length(p1 - explosion_pos), falloff_distance, falloff_factor);
		float s2 = poe_inversesquarefalloff(length(p2 - explosion_pos), falloff_distance, falloff_factor);
		velocity += normal * inverse_mass * (s0 + s1 + s2) * strength / 3.0;
		angular_velocity += inverse_tensor * cross(dir, normal) * strength * (s0 - s1);
		angular_velocity += inverse_tensor * cross(normal, dir) * strength * (s0 - s2);
	}
	velocity = poe_rotatevecbyquat(velocity, box_rot_quat);
	angular_velocity = poe_rotatevecbyquat(angular_velocity, box_rot_quat);
}
#endif

// ================================================================ batch-local helpers

// RecordCollision sets has_collision when the recorded contact has depth > 0. MakeCollisionData is
// not in the dump: depth INFERRED as the penetration of `position` behind `plane`.
bool poep07_collisionhit(bool hit, vec3 position, vec4 plane, bool enable) {
	return hit || (enable && -(dot(position, plane.xyz) + plane.w) > 0.0);
}
// The usual "Condition" group: Condition Behavior vs SelectFlag(Condition), None (4) always passes.
bool poep07_cond(bool behavior, bool f0, bool f1, bool f2, bool f3, int condition) {
	return (behavior != poe_selectflag(f0, f1, f2, f3, uint(max(condition, 0)))) || condition == 4;
}
// Over Group Multiplier time: GroupMember / max(GroupSize - 1, 1).
float poep07_groupt(uint member, uint size) {
	return poe_divide(float(member), float(max(poe_subtractuint(size, 1u), 1u)));
}
// Group Behavior: First Index / Full Group / Last Index.
bool poep07_groupon(uint member, uint size, int behavior) {
	return poe_selectflag(member == 0u, true, member == poe_subtractuint(size, 1u), false, uint(max(behavior, 0)));
}
// Wind Velocity Lock: v into emitter local space, scaled, back to world.
vec3 poep07_lockscale(vec3 v, vec4 rot, vec3 scale) {
	return poe_rotatevecbyquat(poe_rotatevecbyquat(v, poe_inversequat(rot)) * scale, rot);
}

// ================================================================ graphs

// ---------------------------------------------------------------- bouncegroundsphere
// @graph gpuparticles/update/physics/bouncegroundsphere.fxgraph
// @stage ParticlesCollision
// @slot in p_phase ParticlePhase
// @slot in p_duration ParticleDuration
// @slot in e_phase EmitterPhase
// @slot in p_custom CustomData
// @slot in p_seed ParticleSeed
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot in p_pos Position
// @slot in p_size Size
// @slot inout ph_hit Collision
// RecordCollision cannot map: its inputs come out here for a driver.
// @slot out collision_plane RecordCollisionPlane
// @slot out collision_pos RecordCollisionPosition
// @slot out collision_vel RecordCollisionVelocity
// @slot out collision_bounciness RecordCollisionBounciness
// @slot out collision_friction RecordCollisionFriction
// @slot out collision_id RecordCollisionID
// @slot out collision_rolling RecordCollisionRolling
// @slot out collision_enable RecordCollisionEnable
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine group_index GroupIndex
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// TerrainHeightMap position, up dir and normal at the particle:
// @engine terrain_pos TerrainPosition
// @engine terrain_up TerrainUpDir
// @engine terrain_normal TerrainNormal
// TileGroundVelocity: velocity = SubSceneToWorld * (-ground_speed.xy, 0, 0), threshold = ground_speed.z:
// @engine ground_vel TileGroundVelocity
// @engine ground_height_threshold TileGroundHeightThreshold
// @param clip_offset vec2 1.0,1.0 "Clip Offset"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param ground_sinking_over_life curve 0.0,5.615e-05,0.0,0.0;1.0,0.0,0.0,0.0 "Ground Sinking Over-Life"
// @param ground_sinking_lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Ground Sinking Lifetime Type"
// @param bounciness vec2 0.5,0.5 "Bounciness"
// @param friction vec2 0.15,0.15 "Friction"
// @param collider_id int 0 "Collider ID"
// false = Enable Collision, true = Disable Collision:
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @param enable_rolling bool true "Enable Rolling"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified-partial
void poeg_bouncegroundsphere(float p_phase, float p_duration, float e_phase, float p_custom, float p_seed, uint p_phase_index, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, vec3 p_pos, float p_size, inout bool ph_hit, out vec4 collision_plane, out vec3 collision_pos, out vec3 collision_vel, out float collision_bounciness, out float collision_friction, out int collision_id, out bool collision_rolling, out bool collision_enable, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, uint group_index, float node_id_hash0, float node_id_hash1, vec3 terrain_pos, vec3 terrain_up, vec3 terrain_normal, vec3 ground_vel, float ground_height_threshold, vec2 clip_offset, int randomness_type, sampler2D ground_sinking_over_life, int ground_sinking_lifetime_type, vec2 bounciness, vec2 friction, int collider_id, bool condition_behavior, int condition, bool enable_rolling, float customdata_multiplier) {
	// TODO(port): RecordCollision's contact solve (bounce, friction, rolling) has no Godot source;
	// its inputs go out as collision_* and ph_hit uses the inferred depth (poep07_collisionhit).
	// TerrainNormal, TileGroundVelocity and MovePlane are engine inputs / inferred.
	float life = poep01_lifetime(poep01_lt(ground_sinking_lifetime_type),
		vec4(p_phase, em_phase, e_phase, poe_divide(p_phase * p_duration, emitter_particle_duration)),
		vec4(poe_divide(p_custom, max(customdata_multiplier, 1e-4)), clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0),
		vec4(0.0));
	float sel_a = randomness_type == 2 ? float(group_index) : (randomness_type == 1 ? node_id_hash1 : p_seed);
	float sel_b = randomness_type == 2 ? node_id_hash0 + poe_hashuint11(p_phase_index) : node_id_hash0;
	vec3 h = poe_hs(vec3(sel_a, em_seed, sel_b));
	float sink = max(poe_curvetex(ground_sinking_over_life, life), 0.0);
	float off = mix(mix(clip_offset.x, clip_offset.y, h.x), -1.0 /* PoE: ConstantFloat */, sink) - 1.0;
	vec4 plane = poe_moveplane(poe_makeplane(terrain_normal, terrain_pos), p_size * off);
	vec3 position = p_pos - terrain_normal * (p_size * 0.5);
	vec3 vel = dot(terrain_up, poe_closestpointonplane(position, plane)) > ground_height_threshold ? vec3(0.0) : ground_vel;
	bool enable = poep07_cond(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	collision_plane = plane;
	collision_pos = position;
	collision_vel = vel;
	collision_bounciness = mix(bounciness.x, bounciness.y, h.z);
	collision_friction = mix(friction.x, friction.y, h.y);
	collision_id = collider_id;
	collision_rolling = enable_rolling;
	collision_enable = enable;
	ph_hit = poep07_collisionhit(ph_hit, position, plane, enable);
}

// ---------------------------------------------------------------- bouncescenecolliderssphere
// @graph gpuparticles/update/physics/bouncescenecolliderssphere.fxgraph
// @stage ParticlesUpdate ParticlesCollision
// @slot inout p_culled IsCulled
// @slot in p_seed ParticleSeed
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot in p_pos Position
// @slot in p_size Size
// @slot inout ph_hit Collision
// RecordCollision cannot map: its inputs come out here for a driver.
// @slot out collision_plane RecordCollisionPlane
// @slot out collision_pos RecordCollisionPosition
// @slot out collision_vel RecordCollisionVelocity
// @slot out collision_bounciness RecordCollisionBounciness
// @slot out collision_friction RecordCollisionFriction
// @slot out collision_id RecordCollisionID
// @slot out collision_rolling RecordCollisionRolling
// @slot out collision_enable RecordCollisionEnable
// @engine em_seed EmitterSeed
// @engine group_index GroupIndex
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine terrain_up TerrainUpDir
// SceneColliderCollisionPlane at p_pos (walkability when Collider Type is false, projectile hull when
// true): plane, valid flag and collision flag:
// @engine scene_plane SceneColliderCollisionPlane
// @engine scene_plane_valid SceneColliderCollisionPlaneValid
// @engine scene_plane_collision SceneColliderCollisionPlaneCollision
// TileGroundVelocity: velocity = SubSceneToWorld * (-ground_speed.xy, 0, 0), threshold = ground_speed.z:
// @engine ground_vel TileGroundVelocity
// @engine ground_height_threshold TileGroundHeightThreshold
// false = Walkability, true = Projectile Hull:
// @param collider_type bool false "Collider Type"
// @param clip_offset vec2 1.0,1.0 "Clip Offset"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param bounciness vec2 0.5,0.5 "Bounciness"
// @param friction vec2 0.15,0.15 "Friction"
// @param collider_id int 0 "Collider ID"
// false = Enable Collision, true = Disable Collision:
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @param enable_rolling bool true "Enable Rolling"
// @status unverified-partial
void poeg_bouncescenecolliderssphere(inout bool p_culled, float p_seed, uint p_phase_index, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, vec3 p_pos, float p_size, inout bool ph_hit, out vec4 collision_plane, out vec3 collision_pos, out vec3 collision_vel, out float collision_bounciness, out float collision_friction, out int collision_id, out bool collision_rolling, out bool collision_enable, float em_seed, uint group_index, float node_id_hash0, float node_id_hash1, vec3 terrain_up, vec4 scene_plane, bool scene_plane_valid, bool scene_plane_collision, vec3 ground_vel, float ground_height_threshold, bool collider_type, vec2 clip_offset, int randomness_type, vec2 bounciness, vec2 friction, int collider_id, bool condition_behavior, int condition, bool enable_rolling) {
	// TODO(port): SceneColliderCollisionPlane reads PoE's static scene colliders (collider_type picks
	// walkability or projectile hull); the plane comes in as engine inputs. RecordCollision's solve,
	// TileGroundVelocity and MovePlane as in bouncegroundsphere.
	p_culled = p_culled || (scene_plane_collision && !scene_plane_valid);
	float sel_a = randomness_type == 2 ? float(group_index) : (randomness_type == 1 ? node_id_hash1 : p_seed);
	float sel_b = randomness_type == 2 ? node_id_hash0 + poe_hashuint11(p_phase_index) : node_id_hash0;
	vec3 h = poe_hs(vec3(sel_a, em_seed, sel_b));
	vec4 plane = poe_moveplane(scene_plane, p_size * (mix(clip_offset.x, clip_offset.y, h.x) - 1.0));
	vec3 position = p_pos - poe_getplanenormal(scene_plane) * (p_size * 0.5);
	vec3 vel = dot(terrain_up, poe_closestpointonplane(position, plane)) > ground_height_threshold ? vec3(0.0) : ground_vel;
	bool enable = scene_plane_collision && poep07_cond(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	collision_plane = plane;
	collision_pos = position;
	collision_vel = vel;
	collision_bounciness = mix(bounciness.x, bounciness.y, h.z);
	collision_friction = mix(friction.x, friction.y, h.y);
	collision_id = collider_id;
	collision_rolling = enable_rolling;
	collision_enable = enable;
	ph_hit = poep07_collisionhit(ph_hit, position, plane, enable);
}

// ---------------------------------------------------------------- bouncespheresphere
// @graph gpuparticles/update/physics/bouncespheresphere.fxgraph
// @stage ParticlesCollision
// @slot in p_seed ParticleSeed
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot in p_pos Position
// @slot in p_size Size
// @slot inout ph_hit Collision
// RecordCollision cannot map: its inputs come out here for a driver.
// @slot out collision_plane RecordCollisionPlane
// @slot out collision_pos RecordCollisionPosition
// @slot out collision_vel RecordCollisionVelocity
// @slot out collision_bounciness RecordCollisionBounciness
// @slot out collision_friction RecordCollisionFriction
// @slot out collision_id RecordCollisionID
// @slot out collision_rolling RecordCollisionRolling
// @slot out collision_enable RecordCollisionEnable
// @engine em_seed EmitterSeed
// @engine delta_time DeltaTime
// @engine group_index GroupIndex
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// ParticleEmitterShapeTransform #0 (the collider sphere). Its inputs:
// bone_emitter = Collider Position == Override ? true : (== Bone Emitter ? BoneEmitter : false),
// bone_frac = Override ? Bone Lerp : (Bone Emitter ? BoneFrac : 0),
// bone_index = Override ? Target Bone : (Bone Emitter ? BoneIndex : 0).
// @engine shape_pos EmitterShapeTranslation
// @engine shape_rot EmitterShapeRotation
// @engine shape_scale EmitterShapeScale
// @engine shape_last_pos EmitterShapeLastTranslation
// @engine emitter_pos EmitterTranslation
// @engine emitter_prev_pos EmitterLastTranslation
// @param offset vec3 0.0,0.0,0.0 "Offset"
// @param collider_position int{Object,Bone_Emitter,Override} Override "Collider Position"
// @param target_bone int 0 "Target Bone"
// @param bone_lerp float 0.0 "Bone Lerp"
// @param flip_collision_surface bool false "Flip  Collision Surface"
// @param collider_radius vec2 100.0,100.0 "Collider Radius"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// false = Unlocked, true = Locked to Object Scale:
// @param collider_size bool false "Collider Size"
// @param clip_offset vec2 1.0,1.0 "Clip Offset"
// @param bounciness vec2 0.5,0.5 "Bounciness"
// @param friction vec2 0.15,0.15 "Friction"
// @param collider_id int 0 "Collider ID"
// false = Enable Collision, true = Disable Collision:
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @param enable_rolling bool true "Enable Rolling"
// ReadParticleEmitterFlags:
// @param is_teleported bool false "Emitter Is Teleported"
// ReadParticleEmitterLockFlags:
// @param lock_translation bool false "Lock Translation"
// @param lock_translation_bone bool false "Lock Translation Bone"
// @status unverified-partial
void poeg_bouncespheresphere(float p_seed, uint p_phase_index, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, vec3 p_pos, float p_size, inout bool ph_hit, out vec4 collision_plane, out vec3 collision_pos, out vec3 collision_vel, out float collision_bounciness, out float collision_friction, out int collision_id, out bool collision_rolling, out bool collision_enable, float em_seed, float delta_time, uint group_index, float node_id_hash0, float node_id_hash1, vec3 shape_pos, vec4 shape_rot, vec3 shape_scale, vec3 shape_last_pos, vec3 emitter_pos, vec3 emitter_prev_pos, vec3 offset, int collider_position, int target_bone, float bone_lerp, bool flip_collision_surface, vec2 collider_radius, int randomness_type, bool collider_size, vec2 clip_offset, vec2 bounciness, vec2 friction, int collider_id, bool condition_behavior, int condition, bool enable_rolling, bool is_teleported, bool lock_translation, bool lock_translation_bone) {
	// TODO(port): ParticleEmitterShapeTransform (bone / mesh shape) has no Godot source; the shape
	// transform comes in as engine inputs (collider_position, target_bone, bone_lerp only choose it).
	// RecordCollision's solve and MovePlane as in bouncegroundsphere.
	float sel_a = randomness_type == 2 ? float(group_index) : (randomness_type == 1 ? node_id_hash0 : p_seed);
	float sel_b = randomness_type == 2 ? node_id_hash1 + poe_hashuint11(p_phase_index) : node_id_hash1;
	vec3 h0 = poe_hs(vec3(sel_a, em_seed, sel_b));
	vec3 h1 = poe_hs(vec3(sel_b, sel_a, em_seed));
	vec3 centre = poe_transformfromdecomposed(offset, shape_pos, shape_rot, shape_scale);
	vec3 d = p_pos - centre;
	float len = length(d);
	vec3 n = len > 1e-4 ? d / max(len, 1e-4) : vec3(0.0, 0.0, -1.0);
	float r = mix(collider_radius.x, collider_radius.y, h0.x);
	float radius = collider_size ? r * poe_power(abs(shape_scale.x * shape_scale.y * shape_scale.z), poe_divide(1.0, 3.0)) : r;
	vec4 plane = poe_moveplane(poe_makeplane(flip_collision_surface ? -n : n, centre + n * radius), p_size * (mix(clip_offset.x, clip_offset.y, h0.y) - 1.0));
	vec3 position = p_pos + (flip_collision_surface ? n : -n) * (p_size * 0.5);
	vec3 shape_delta = shape_pos - shape_last_pos;
	vec3 em_delta = emitter_pos - emitter_prev_pos;
	vec3 moved = lock_translation_bone ? (lock_translation ? shape_delta - em_delta : shape_delta) : (lock_translation ? vec3(0.0) : em_delta);
	vec3 vel = (delta_time > 1e-4 && !is_teleported) ? moved / max(delta_time, 1e-4) : vec3(0.0);
	bool enable = poep07_cond(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	collision_plane = plane;
	collision_pos = position;
	collision_vel = vel;
	collision_bounciness = mix(bounciness.x, bounciness.y, h0.z);
	collision_friction = mix(friction.x, friction.y, h1.x);
	collision_id = collider_id;
	collision_rolling = enable_rolling;
	collision_enable = enable;
	ph_hit = poep07_collisionhit(ph_hit, position, plane, enable);
}

// ---------------------------------------------------------------- boxexplosion
// @graph gpuparticles/update/physics/boxexplosion.fxgraph
// @stage ParticlesUpdateInit ParticlesPhysic
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot in ph_on EnablePhysics
// @slot inout p_vel Velocity
// @slot inout p_ang_vel AngularVelocity
// @slot in p_pos Position
// @slot in p_rot Rotation
// @slot in p_scale Scale
// @slot in p_inv_mass InverseMass
// @slot in p_inv_tensor InverseTensor
// @slot in p_seed ParticleSeed
// @slot in e_shape_pos PositionOnShape
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine node_id_hash NodeIDHash
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @param box_dimensions vec3 1.0,1.0,1.0 "Box Dimensions"
// @param local_explosion_offset vec3 0.0,0.0,20.0 "Local Explosion Offset"
// false = Object, true = Point On Shape:
// @param box_explosion_reference bool false "Box Explosion Reference"
// @param world_explosion_offset vec3 0.0,0.0,0.0 "World Explosion Offset"
// @param pressure curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Pressure"
// @param pressure_variance float 0.0 "Pressure (variance)"
// @param lock_explosion_scale bool false "Lock Explosion Scale"
// @param falloff_radius float 100.0 "Falloff Radius"
// @param falloff_value float 0.5 "Falloff Value"
// @param trigger_condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3} Custom_Flag_0 "Trigger Condition"
// @status unverified-partial
void poeg_boxexplosion(bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, bool ph_on, inout vec3 p_vel, inout vec3 p_ang_vel, vec3 p_pos, vec4 p_rot, vec3 p_scale, float p_inv_mass, vec3 p_inv_tensor, float p_seed, vec3 e_shape_pos, float em_seed, float em_phase, float node_id_hash, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 box_dimensions, vec3 local_explosion_offset, bool box_explosion_reference, vec3 world_explosion_offset, sampler2D pressure, float pressure_variance, bool lock_explosion_scale, float falloff_radius, float falloff_value, int trigger_condition) {
	uint tsel = uint(max(trigger_condition, 0));
	// ---- ParticlesUpdateInit (values captured before the update)
	bool flag_init = poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, tsel);
	// ---- ParticlesPhysic
	// TODO(port): the trigger is a rising edge (flag off at UpdateInit, on at Physic). Captured in the
	// same call it never fires unless the driver sets the flag between the two stages.
	bool trigger = ph_on && (!flag_init && poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, tsel));
	// TODO(port): ImpulseBoxExplosion's falloff (ExplosionStrengthAtDistance) is inferred.
	float sc = lock_explosion_scale ? poe_power(abs(emitter_scale.x) * abs(emitter_scale.y) * abs(emitter_scale.z), poe_divide(1.0, 3.0)) : 1.0;
	vec3 origin = (box_explosion_reference ? e_shape_pos : poe_transformfromdecomposed(local_explosion_offset, emitter_pos, emitter_rot, emitter_scale)) + world_explosion_offset;
	float pr = poe_samplespline5(pressure, pressure_variance, em_phase, poe_hs(vec3(em_seed, p_seed, node_id_hash)).x) * sc;
	vec3 v;
	vec3 av;
	// InverseTensor slot is float3, the node input float: HLSL truncates to .x.
	poe_impulseboxexplosion(p_pos, p_scale * box_dimensions, p_rot, p_inv_mass, p_inv_tensor.x, origin, pr, sc * falloff_radius, falloff_value, v, av);
	p_vel = trigger ? p_vel + v : p_vel;
	p_ang_vel = trigger ? p_ang_vel + av : p_ang_vel;
}

// ---------------------------------------------------------------- customgravity
// @graph gpuparticles/update/physics/customgravity.fxgraph
// @stage ParticlesPhysic
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot inout ph_gravity Gravity
// SubSceneToWorld (HLSL rows stored as GLSL columns, so HLSL mul(v, M) == M * v here):
// @engine subscene SubSceneToWorld
// @param gravity vec3 0.0,0.0,981.0 "Gravity"
// @param local_to_subscene bool true "Local to Subscene"
// false = Enable Custom Gravity, true = Disable Custom Gravity:
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @status unverified
void poeg_customgravity(bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, inout vec3 ph_gravity, mat4 subscene, vec3 gravity, bool local_to_subscene, bool condition_behavior, int condition) {
	vec3 g = local_to_subscene ? (subscene * vec4(gravity, 0.0)).xyz : gravity;
	ph_gravity = poep07_cond(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition) ? g : ph_gravity;
}

// ---------------------------------------------------------------- emitboxexplosion
// @graph gpuparticles/update/physics/emitboxexplosion.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot in frame_frac FrameFrac
// @slot in s_pos SpawnPosition
// @slot in s_rot SpawnRotation
// @slot in s_scale SpawnScale
// @slot in s_size SpawnSize
// @slot in s_mass SpawnMass
// @slot in s_inv_tensor SpawnInverseTensor
// @slot inout s_vel SpawnVelocity
// @slot inout s_ang_vel SpawnAngularVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine node_id_hash NodeIDHash
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @param box_dimensions vec3 1.0,1.0,1.0 "Box Dimensions"
// @param explosion_offset vec3 0.0,0.0,20.0 "Explosion Offset"
// @param explosion_offset_world vec3 0.0,0.0,0.0 "Explosion Offset ( World )"
// @param pressure curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Pressure"
// @param pressure_variance float 0.0 "Pressure (variance)"
// @param lock_explosion_scale bool false "Lock Explosion Scale"
// @param falloff_radius float 100.0 "Falloff Radius"
// @param falloff_value float 0.5 "Falloff Value"
// @status unverified-partial
void poeg_emitboxexplosion(float p_seed, float frame_frac, vec3 s_pos, vec4 s_rot, vec3 s_scale, float s_size, float s_mass, vec3 s_inv_tensor, inout vec3 s_vel, inout vec3 s_ang_vel, float em_seed, float em_phase, float node_id_hash, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, vec3 box_dimensions, vec3 explosion_offset, vec3 explosion_offset_world, sampler2D pressure, float pressure_variance, bool lock_explosion_scale, float falloff_radius, float falloff_value) {
	// TODO(port): ImpulseBoxExplosion's falloff (ExplosionStrengthAtDistance) is inferred.
	vec3 es = abs(mix(emitter_scale, emitter_prev_scale, frame_frac));
	float sc = lock_explosion_scale ? poe_power(es.x * es.y * es.z, poe_divide(1.0, 3.0)) : 1.0;
	float inv_mass = poe_inversemass(s_mass, s_scale);
	// SpawnInverseTensor is float3, the node input float: HLSL truncates to .x.
	float inv_tensor = poe_inversetensor(inv_mass, s_size * poe_power(s_scale.x * s_scale.y * s_scale.z, poe_divide(1.0, 3.0)), s_inv_tensor.x);
	vec3 origin = mix(poe_transformfromdecomposed(explosion_offset, emitter_pos, emitter_rot, emitter_scale),
		poe_transformfromdecomposed(explosion_offset, emitter_prev_pos, emitter_prev_rot, emitter_prev_scale), frame_frac) + explosion_offset_world;
	float pr = poe_samplespline5(pressure, pressure_variance, em_phase, poe_hs(vec3(em_seed, p_seed, node_id_hash)).x) * sc;
	vec3 v;
	vec3 av;
	poe_impulseboxexplosion(s_pos, s_scale * (s_size * box_dimensions), s_rot, inv_mass, inv_tensor, origin, pr, falloff_radius * sc, falloff_value, v, av);
	s_vel += v;
	s_ang_vel += av;
}

// ---------------------------------------------------------------- emitimpulselocalxyz
// @graph gpuparticles/update/physics/emitimpulselocalxyz.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot in s_mass SpawnMass
// @slot in s_scale SpawnScale
// @slot inout s_vel SpawnVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @param x curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "X"
// @param x_variance float 0.0 "X (variance)"
// @param y curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Y"
// @param y_variance float 0.0 "Y (variance)"
// @param z curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Z"
// @param z_variance float 0.0 "Z (variance)"
// @param cone_size curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Cone Size"
// @param cone_size_variance float 0.0 "Cone Size (variance)"
// @status unverified
void poeg_emitimpulselocalxyz(float p_seed, float s_mass, vec3 s_scale, inout vec3 s_vel, float em_seed, float em_phase, float node_id_hash0, float node_id_hash1, vec4 emitter_rot, vec3 emitter_scale, sampler2D x, float x_variance, sampler2D y, float y_variance, sampler2D z, float z_variance, sampler2D cone_size, float cone_size_variance) {
	vec3 h1 = poe_hs(vec3(em_seed, p_seed, node_id_hash1));
	vec3 h0 = poe_hs(vec3(p_seed, node_id_hash0, em_seed));
	vec3 dir = vec3(poe_samplespline5(x, x_variance, em_phase, h1.x), poe_samplespline5(y, y_variance, em_phase, h1.y), poe_samplespline5(z, z_variance, em_phase, h1.z));
	float cone = poe_samplespline5(cone_size, cone_size_variance, em_phase, h0.z);
	vec3 v = poe_randomdirectionincone(dir, cone, h0.xy) * emitter_scale;
	s_vel += poe_rotatevecbyquat(v, emitter_rot) * 100000.0 /* PoE: MultiplyConst3 */ * poe_inversemass(s_mass, s_scale);
}

// ---------------------------------------------------------------- emitinertia
// @graph gpuparticles/update/physics/emitinertia.fxgraph
// @stage ParticlesEmit
// @slot in e_vel EmitterVelocity
// @slot inout s_vel SpawnVelocity
// @engine em_seed EmitterSeed
// @engine delta_time DeltaTime
// @engine group_index GroupIndex
// @engine group_member GroupMember
// @engine group_size GroupSize
// @engine node_id_hash NodeIDHash
// ParticleEmitterShapeTransform #0 (from SpawnBoneEmitter / SpawnBoneIndex / SpawnBoneFrac):
// @engine shape_pos EmitterShapeTranslation
// @engine shape_last_pos EmitterShapeLastTranslation
// false = Object, true = Bone Movement:
// @param read_movement_from bool false "Read Movement from"
// @param inertia_scale vec2 1.0,1.0 "Inertia Scale"
// @param randomness_type int{Per_Emission,Per_Group} Per_Emission "Randomness Type"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// @param group_behavior int{First_Index,Full_Group,Last_Index} First_Index "Group Behavior"
// ReadParticleEmitterFlags:
// @param is_teleported bool false "Emitter Is Teleported"
// @status unverified-partial
void poeg_emitinertia(vec3 e_vel, inout vec3 s_vel, float em_seed, float delta_time, uint group_index, uint group_member, uint group_size, float node_id_hash, vec3 shape_pos, vec3 shape_last_pos, bool read_movement_from, vec2 inertia_scale, int randomness_type, sampler2D over_group_multiplier, int group_behavior, bool is_teleported) {
	// TODO(port): ParticleEmitterShapeTransform (bone / mesh emit shape) has no Godot source; the
	// shape positions come in as engine inputs.
	vec3 h = poe_hs(vec3(randomness_type == 1 ? float(group_index) : em_seed, em_seed, node_id_hash));
	float mult = mix(inertia_scale.x, inertia_scale.y, h.z) * poe_curvetex(over_group_multiplier, poep07_groupt(group_member, group_size));
	vec3 mv = read_movement_from ? poe_divide3(shape_pos - shape_last_pos, vec3(delta_time)) : (is_teleported ? vec3(0.0) : e_vel);
	s_vel = poep07_groupon(group_member, group_size, group_behavior) ? s_vel + mv * mult : s_vel;
}

// ---------------------------------------------------------------- emitsphereexplosion
// @graph gpuparticles/update/physics/emitsphereexplosion.fxgraph
// @stage ParticlesEmit
// @slot in p_seed ParticleSeed
// @slot in frame_frac FrameFrac
// @slot in s_pos SpawnPosition
// @slot in s_scale SpawnScale
// @slot in s_size SpawnSize
// @slot in s_mass SpawnMass
// @slot inout s_vel SpawnVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine node_id_hash NodeIDHash
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @param explosion_offset vec3 0.0,0.0,20.0 "Explosion Offset"
// @param falloff_radius float 100.0 "Falloff Radius"
// @param lock_to_ao_scale bool false "Lock to AO Scale"
// @param falloff_value float 0.5 "Falloff Value"
// @param pressure curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Pressure"
// @param pressure_variance float 0.0 "Pressure (variance)"
// @status unverified-partial
void poeg_emitsphereexplosion(float p_seed, float frame_frac, vec3 s_pos, vec3 s_scale, float s_size, float s_mass, inout vec3 s_vel, float em_seed, float em_phase, float node_id_hash, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, vec3 explosion_offset, float falloff_radius, bool lock_to_ao_scale, float falloff_value, sampler2D pressure, float pressure_variance) {
	// TODO(port): InverseSquareFalloff (ExplosionStrengthAtDistance) is inferred.
	vec3 d = s_pos - mix(poe_transformfromdecomposed(explosion_offset, emitter_pos, emitter_rot, emitter_scale),
		poe_transformfromdecomposed(explosion_offset, emitter_prev_pos, emitter_prev_rot, emitter_prev_scale), frame_frac);
	float len = length(d);
	vec3 es = abs(emitter_scale);
	float fd = lock_to_ao_scale ? falloff_radius * poe_power(es.x * es.y * es.z, poe_divide(1.0, 3.0)) : falloff_radius;
	float r = poe_scalespheresize(s_size, s_scale) * 0.5;
	float area = r * r * 3.14159265 /* PoE: Pi */;
	float pr = poe_samplespline5(pressure, pressure_variance, em_phase, poe_hs(vec3(em_seed, p_seed, node_id_hash)).x);
	float f = poe_inversesquarefalloff(len, fd, falloff_value) * pr * area * poe_inversemass(s_mass, s_scale) / max(len, 1e-4);
	vec3 imp = d * f;
	s_vel += lock_to_ao_scale ? imp * es : imp;
}

// ---------------------------------------------------------------- gravitymultiplier
// @graph gpuparticles/update/physics/gravitymultiplier.fxgraph
// @stage ParticlesPhysic
// @slot inout ph_gravity Gravity
// @param factor float 1.0 "Factor"
// @status unverified
void poeg_gravitymultiplier(inout vec3 ph_gravity, float factor) {
	ph_gravity *= factor;
}

// ---------------------------------------------------------------- objectpreset
// @graph gpuparticles/update/physics/objectpreset.fxgraph
// @stage ParticlesEmitInit
// @slot inout s_size SpawnSize
// @slot inout s_mass SpawnMass
// @slot inout s_inv_tensor SpawnInverseTensor
// @param size float 100.0 "Size"
// @param material int{Custom,Volcanic_Ash,Blood,Water,Air,Paper,Rock,Snowflake,Iron_Steel,Wood,Ice,Fire_(Hot_Air),Lead,Sand,Glass,Dry_Leafs,Oil,Bone} Rock "Material"
// @param custom_density float 1.0 "Custom Density"
// @param inverse_tensor float 1.0 "Inverse Tensor"
// @status unverified
void poeg_objectpreset(inout float s_size, inout float s_mass, inout vec3 s_inv_tensor, float size, int material, float custom_density, float inverse_tensor) {
	// Density table: PoE picks [m / 16][(m / 4) % 4][m % 4] out of ConstantFloat4 rows; unset rows are 0.
	float dens[18] = float[18](custom_density, 1.95, 0.994, 0.997, 0.00129, 1.2, 2.65, 0.18, 7.86, 0.7, 0.92, 0.000617, 11.35, 1.602, 2.5, 0.4, 0.815, 1.3);
	uint m = uint(max(material, 0));
	float density = m < 18u ? dens[m] : 0.0;
	float sz = max(size, 1e-4);
	s_size = sz;
	float rr = 0.5 * sz;
	s_mass = density > 1e-4 ? (4.0 / 3.0) * 3.14159265 /* PoE: Pi */ * rr * rr * rr * density : -1.0;
	s_inv_tensor = vec3(inverse_tensor);
}

// ---------------------------------------------------------------- spawnwithnocollision
// One graph, two functions: the Emit stage runs in the emit pass, the rest in the update pass.
// @graph gpuparticles/update/physics/spawnwithnocollision.fxgraph
// @stage ParticlesEmit
// @slot in p_respawned IsRespawned
// @slot inout p_flag0 CustomFlag0
// @slot inout p_flag1 CustomFlag1
// @slot inout p_flag2 CustomFlag2
// @slot inout p_flag3 CustomFlag3
// @param flag_switch int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3} Custom_Flag_0 "Flag Switch"
// @status unverified
void poeg_spawnwithnocollision_emit(bool p_respawned, inout bool p_flag0, inout bool p_flag1, inout bool p_flag2, inout bool p_flag3, int flag_switch) {
	uint sw = uint(max(flag_switch, 0));
	bool cur = poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, sw);
	poep04_setflag(p_flag0, p_flag1, p_flag2, p_flag3, sw, p_respawned ? true : cur);
}

// @graph gpuparticles/update/physics/spawnwithnocollision.fxgraph
// @stage ParticlesUpdate ParticlesPostIntegrate
// @slot inout p_flag0 CustomFlag0
// @slot inout p_flag1 CustomFlag1
// @slot inout p_flag2 CustomFlag2
// @slot inout p_flag3 CustomFlag3
// @slot inout ph_on EnablePhysics
// @slot inout ph_collide_on EnableCollision
// @slot in ph_hit Collision
// @param flag_switch int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3} Custom_Flag_0 "Flag Switch"
// @param propagate_to_physics bool false "Propagate to Physics"
// @status unverified
void poeg_spawnwithnocollision_update(inout bool p_flag0, inout bool p_flag1, inout bool p_flag2, inout bool p_flag3, inout bool ph_on, inout bool ph_collide_on, bool ph_hit, int flag_switch, bool propagate_to_physics) {
	uint sw = uint(max(flag_switch, 0));
	// ---- ParticlesUpdate
	bool f = poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, sw);
	ph_collide_on = f ? false : ph_collide_on;
	ph_on = (f && propagate_to_physics) ? false : ph_on;
	// ---- ParticlesPostIntegrate
	bool cur = poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, sw);
	poep04_setflag(p_flag0, p_flag1, p_flag2, p_flag3, sw, !ph_hit ? false : cur);
}

// ---------------------------------------------------------------- triggerinertia
// @graph gpuparticles/update/physics/triggerinertia.fxgraph
// @stage ParticlesUpdateInit ParticlesPostIntegrate
// @slot in p_flag0 CustomFlag0
// @slot in p_flag1 CustomFlag1
// @slot in p_flag2 CustomFlag2
// @slot in p_flag3 CustomFlag3
// @slot in p_pos Position
// @slot inout p_vel Velocity
// @slot in p_seed ParticleSeed
// @slot in p_phase_index ParticlePhaseIndex
// @slot in ph_hit Collision
// @engine em_seed EmitterSeed
// @engine delta_time DeltaTime
// @engine group_index GroupIndex
// @engine group_member GroupMember
// @engine group_size GroupSize
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @param inertia_scale vec2 1.0,1.0 "Inertia Scale"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// @param trigger_condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3} Custom_Flag_0 "Trigger Condition"
// @status unverified-partial
void poeg_triggerinertia(bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, vec3 p_pos, inout vec3 p_vel, float p_seed, uint p_phase_index, bool ph_hit, float em_seed, float delta_time, uint group_index, uint group_member, uint group_size, float node_id_hash0, float node_id_hash1, vec2 inertia_scale, int randomness_type, sampler2D over_group_multiplier, int trigger_condition) {
	uint tsel = uint(max(trigger_condition, 0));
	// ---- ParticlesUpdateInit (values captured before the update)
	vec3 pos_init = p_pos;
	bool flag_init = poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, tsel);
	// ---- ParticlesPostIntegrate
	// TODO(port): PoE integrates between UpdateInit and PostIntegrate; captured in one call the
	// position delta is zero and the rising edge never fires unless the driver splits the stages.
	float sel_a = randomness_type == 2 ? node_id_hash1 + poe_hashuint11(p_phase_index) : node_id_hash1;
	float sel_b = randomness_type == 2 ? float(group_index) : (randomness_type == 1 ? node_id_hash0 : p_seed);
	vec3 h = poe_hs(vec3(sel_a, sel_b, em_seed));
	float mult = mix(inertia_scale.x, inertia_scale.y, h.x) * poe_curvetex(over_group_multiplier, poep07_groupt(group_member, group_size));
	vec3 v = delta_time > 1e-4 ? (p_pos - pos_init) / max(delta_time, 1e-4) : vec3(0.0);
	bool trigger = !flag_init && poe_selectflag(p_flag0, p_flag1, p_flag2, p_flag3, tsel) && !ph_hit;
	p_vel = trigger ? p_vel + v * mult : p_vel;
}

// ---------------------------------------------------------------- airresistancemultiplier (wind)
// @graph gpuparticles/update/physics/wind/airresistancemultiplier.fxgraph
// @stage ParticlesPhysic
// @slot in p_phase ParticlePhase
// @slot in p_duration ParticleDuration
// @slot in e_phase EmitterPhase
// @slot in p_custom CustomData
// @slot inout ph_air_resistance AirResistance
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine group_member GroupMember
// @engine group_size GroupSize
// @param air_resistance_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Air Resistance Multiplier"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// @status unverified
void poeg_airresistancemultiplier_wind(float p_phase, float p_duration, float e_phase, float p_custom, inout float ph_air_resistance, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, uint group_member, uint group_size, sampler2D air_resistance_multiplier, int lifetime_type, sampler2D over_group_multiplier) {
	float life = poep01_lifetime(poep01_lt(lifetime_type),
		vec4(p_phase, em_phase, e_phase, poe_divide(p_phase * p_duration, emitter_particle_duration)),
		vec4(poe_divide(p_custom, max(1.0 /* PoE: CustomData multiplier */, 1e-4)), clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0),
		vec4(0.0));
	ph_air_resistance *= max(poe_curvetex(air_resistance_multiplier, life), 0.0) * max(poe_curvetex(over_group_multiplier, poep07_groupt(group_member, group_size)), 0.0);
}

// ---------------------------------------------------------------- customwindalong (wind)
// @graph gpuparticles/update/physics/wind/customwindalong.fxgraph
// @stage ParticlesPhysic
// @slot in p_phase ParticlePhase
// @slot in p_duration ParticleDuration
// @slot in e_phase EmitterPhase
// @slot in p_custom CustomData
// @slot in p_seed ParticleSeed
// @slot in p_phase_index ParticlePhaseIndex
// @slot in p_along AlongDirection
// @slot in frame_frac FrameFrac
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
// @engine group_index GroupIndex
// @engine group_member GroupMember
// @engine group_size GroupSize
// Three NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine node_id_hash3 NodeIDHash
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @param wind_velocity curve 0.0,100.0,0.0,0.0;1.0,100.0,0.0,0.0 "Wind Velocity"
// @param wind_velocity_variance float 0.0 "Wind Velocity (variance)"
// @param wind_lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Wind Lifetime Type"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// false = Unlocked, true = Locked to Object Scale:
// @param wind_velocity_lock bool false "Wind Velocity Lock"
// @param cone_size curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Cone Size"
// @param cone_size_variance float 0.0 "Cone Size (variance)"
// @param cone_lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Cone Lifetime Type"
// @param cone_size_behavior int{Particle_driven,Group_driven} Particle_driven "Cone Size Behavior"
// false = Enable on Condition, true = Disable on Condition:
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @param group_behavior int{First_Index,Full_Group,Last_Index} First_Index "Group Behavior"
// @status unverified
void poeg_customwindalong_wind(float p_phase, float p_duration, float e_phase, float p_custom, float p_seed, uint p_phase_index, vec3 p_along, float frame_frac, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, inout vec3 ph_wind, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, uint group_index, uint group_member, uint group_size, float node_id_hash1, float node_id_hash2, float node_id_hash3, vec4 emitter_rot, vec3 emitter_scale, vec4 emitter_prev_rot, vec3 emitter_prev_scale, sampler2D wind_velocity, float wind_velocity_variance, int wind_lifetime_type, int randomness_type, sampler2D over_group_multiplier, bool wind_velocity_lock, sampler2D cone_size, float cone_size_variance, int cone_lifetime_type, int cone_size_behavior, bool condition_behavior, int condition, int group_behavior) {
	vec4 lx = vec4(p_phase, em_phase, e_phase, poe_divide(p_phase * p_duration, emitter_particle_duration));
	vec4 ly = vec4(p_custom, clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0);
	float life_wind = poep01_lifetime(poep01_lt(wind_lifetime_type), lx, ly, vec4(0.0));
	float life_cone = poep01_lifetime(poep01_lt(cone_lifetime_type), lx, ly, vec4(0.0));
	float sel_a = randomness_type == 2 ? node_id_hash2 + poe_hashuint11(p_phase_index) : node_id_hash2;
	float sel_b = randomness_type == 2 ? float(group_index) : (randomness_type == 1 ? node_id_hash1 : p_seed);
	vec3 h1 = poe_hs(vec3(sel_a, sel_b, em_seed));
	vec3 h2 = poe_hs(vec3(em_seed, cone_size_behavior == 1 ? float(group_index) : p_seed, node_id_hash3 + poe_hashuint11(p_phase_index)));
	vec3 v = p_along * poe_samplespline5(wind_velocity, wind_velocity_variance, life_wind, h1.x) * poe_curvetex(over_group_multiplier, poep07_groupt(group_member, group_size));
	vec3 dir = wind_velocity_lock ? mix(poep07_lockscale(v, emitter_rot, emitter_scale), poep07_lockscale(v, emitter_prev_rot, emitter_prev_scale), frame_frac) : v;
	float cone = poe_samplespline5(cone_size, cone_size_variance, life_cone, h1.z);
	bool on = poep07_groupon(group_member, group_size, group_behavior) && poep07_cond(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	ph_wind = on ? ph_wind + poe_randomdirectionincone(dir, cone, h2.xz) : ph_wind;
}

// ---------------------------------------------------------------- customwindattraction
// @graph gpuparticles/update/physics/wind/customwindattraction.fxgraph
// @stage ParticlesPhysic
// @slot in p_pos Position
// @slot in p_phase ParticlePhase
// @slot in p_duration ParticleDuration
// @slot in e_phase EmitterPhase
// @slot in p_custom CustomData
// @slot in p_seed ParticleSeed
// @slot in p_phase_index ParticlePhaseIndex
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
// @engine group_index GroupIndex
// @engine group_member GroupMember
// @engine group_size GroupSize
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// ParticleEmitterShapeTransform #0 (the attraction point). Its inputs:
// bone_emitter = Attraction Reference Point == Override ? true : (== Bone Emitter ? BoneEmitter : false),
// bone_frac = Override ? Bone Lerp : (Bone Emitter ? BoneFrac : 0),
// bone_index = Override ? Target Bone : (Bone Emitter ? BoneIndex : 0).
// @engine shape_pos EmitterShapeTranslation
// @engine shape_rot EmitterShapeRotation
// @engine shape_scale EmitterShapeScale
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @param position_offset vec3 0.0,0.0,0.0 "Position Offset"
// @param attraction_reference_point int{Object,Bone_Emitter,Override} Override "Attraction Reference Point"
// @param target_bone int 0 "Target Bone"
// @param bone_lerp float 0.0 "Bone Lerp"
// @param lock_offset_scale bool false "Lock Offset Scale"
// @param lock_offset_rotation bool false "Lock Offset Rotation"
// @param attraction_strength curve 0.0,500.0,0.0,0.0;1.0,500.0,0.0,0.0 "Attraction Strength"
// @param attraction_strength_variance float 0.0 "Attraction Strength (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// Read at distance / field size; past 1 the curve holds its end key (poe_curvetex clamps):
// @param attraction_zone_shape curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Attraction Zone Shape"
// @param wind_attraction_field_size vec2 500.0,500.0 "Wind Attraction Field Size"
// @param attraction_field_lock bool false "Attraction Field Lock"
// false = Unlocked, true = Locked to Object Scale:
// @param wind_velocity_lock bool false "Wind Velocity Lock"
// false = Enable on Condition, true = Disable on Condition:
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @param group_behavior int{First_Index,Full_Group,Last_Index} First_Index "Group Behavior"
// @status unverified-partial
void poeg_customwindattraction(vec3 p_pos, float p_phase, float p_duration, float e_phase, float p_custom, float p_seed, uint p_phase_index, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, inout vec3 ph_wind, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, uint group_index, uint group_member, uint group_size, float node_id_hash0, float node_id_hash1, vec3 shape_pos, vec4 shape_rot, vec3 shape_scale, vec4 emitter_rot, vec3 emitter_scale, vec3 position_offset, int attraction_reference_point, int target_bone, float bone_lerp, bool lock_offset_scale, bool lock_offset_rotation, sampler2D attraction_strength, float attraction_strength_variance, int lifetime_type, int randomness_type, sampler2D over_group_multiplier, sampler2D attraction_zone_shape, vec2 wind_attraction_field_size, bool attraction_field_lock, bool wind_velocity_lock, bool condition_behavior, int condition, int group_behavior) {
	// TODO(port): ParticleEmitterShapeTransform (bone / mesh shape) has no Godot source; the shape
	// transform comes in as engine inputs (attraction_reference_point, target_bone, bone_lerp only
	// choose it).
	float life = poep01_lifetime(poep01_lt(lifetime_type),
		vec4(p_phase, em_phase, e_phase, poe_divide(p_phase * p_duration, emitter_particle_duration)),
		vec4(p_custom, clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0),
		vec4(0.0));
	vec3 off = lock_offset_scale ? position_offset * shape_scale : position_offset;
	off = lock_offset_rotation ? poe_rotatevecbyquat(off, shape_rot) : off;
	vec3 d = (off + shape_pos) - p_pos;
	float len = length(d);
	float sel_a = randomness_type == 2 ? node_id_hash1 + poe_hashuint11(p_phase_index) : node_id_hash1;
	float sel_c = randomness_type == 2 ? float(group_index) : (randomness_type == 1 ? node_id_hash0 : p_seed);
	vec3 h = poe_hs(vec3(sel_a, em_seed, sel_c));
	float strength = poe_samplespline5(attraction_strength, attraction_strength_variance, life, h.z) / max(len, 1e-4) * poe_curvetex(over_group_multiplier, poep07_groupt(group_member, group_size));
	float field = mix(wind_attraction_field_size.x, wind_attraction_field_size.y, h.y);
	field = attraction_field_lock ? field * (abs(emitter_scale.x) + abs(emitter_scale.y) + abs(emitter_scale.z)) / 3.0 : field;
	float zone = max(poe_curvetex(attraction_zone_shape, len / max(field, 1e-4)), 0.0);
	vec3 v = d * strength * zone;
	v = wind_velocity_lock ? poep07_lockscale(v, emitter_rot, abs(emitter_scale)) : v;
	bool on = poep07_groupon(group_member, group_size, group_behavior) && poep07_cond(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	ph_wind = on ? ph_wind + v : ph_wind;
}

// ---------------------------------------------------------------- customwindlocalxyz
// @graph gpuparticles/update/physics/wind/customwindlocalxyz.fxgraph
// @stage ParticlesPhysic
// @slot in p_phase ParticlePhase
// @slot in p_duration ParticleDuration
// @slot in e_phase EmitterPhase
// @slot in p_custom CustomData
// @slot in p_seed ParticleSeed
// @slot in p_phase_index ParticlePhaseIndex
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
// @engine group_index GroupIndex
// @engine group_member GroupMember
// @engine group_size GroupSize
// Two NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @param x_axis_local curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "X Axis (Local)"
// @param x_axis_local_variance float 0.0 "X Axis (Local) (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param y_axis_local curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Y Axis (Local)"
// @param y_axis_local_variance float 0.0 "Y Axis (Local) (variance)"
// @param z_axis_local curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Z Axis (Local)"
// @param z_axis_local_variance float 0.0 "Z Axis (Local) (variance)"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// false = Unlocked, true = Locked to Object Scale:
// @param wind_velocity_lock bool false "Wind Velocity Lock"
// false = Enable on Condition, true = Disable on Condition:
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @param group_behavior int{First_Index,Full_Group,Last_Index} First_Index "Group Behavior"
// @status unverified
void poeg_customwindlocalxyz(float p_phase, float p_duration, float e_phase, float p_custom, float p_seed, uint p_phase_index, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, inout vec3 ph_wind, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, uint group_index, uint group_member, uint group_size, float node_id_hash0, float node_id_hash1, vec4 emitter_rot, vec3 emitter_scale, sampler2D x_axis_local, float x_axis_local_variance, int lifetime_type, int randomness_type, sampler2D y_axis_local, float y_axis_local_variance, sampler2D z_axis_local, float z_axis_local_variance, sampler2D over_group_multiplier, bool wind_velocity_lock, bool condition_behavior, int condition, int group_behavior) {
	float life = poep01_lifetime(poep01_lt(lifetime_type),
		vec4(p_phase, em_phase, e_phase, poe_divide(p_phase * p_duration, emitter_particle_duration)),
		vec4(p_custom, clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0),
		vec4(0.0));
	float sel_a = randomness_type == 2 ? float(group_index) : (randomness_type == 1 ? node_id_hash1 : p_seed);
	float sel_b = randomness_type == 2 ? node_id_hash0 + poe_hashuint11(p_phase_index) : node_id_hash0;
	vec3 h = poe_hs(vec3(sel_a, sel_b, em_seed));
	vec3 v = vec3(poe_samplespline5(x_axis_local, x_axis_local_variance, life, h.y),
		poe_samplespline5(y_axis_local, y_axis_local_variance, life, h.z),
		poe_samplespline5(z_axis_local, z_axis_local_variance, life, h.x)) * poe_curvetex(over_group_multiplier, poep07_groupt(group_member, group_size));
	v = poe_transformfromdecomposed(v, vec3(0.0), emitter_rot, wind_velocity_lock ? emitter_scale : vec3(1.0));
	bool on = poep07_groupon(group_member, group_size, group_behavior) && poep07_cond(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	ph_wind = on ? ph_wind + v : ph_wind;
}

// ---------------------------------------------------------------- customwindomni
// @graph gpuparticles/update/physics/wind/customwindomni.fxgraph
// @stage ParticlesPhysic
// @slot in p_phase ParticlePhase
// @slot in p_duration ParticleDuration
// @slot in e_phase EmitterPhase
// @slot in p_custom CustomData
// @slot in p_seed ParticleSeed
// @slot in p_phase_index ParticlePhaseIndex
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
// @engine group_index GroupIndex
// @engine group_member GroupMember
// @engine group_size GroupSize
// Three NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash1 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @param omnidirectional_vector int{Particle_driven,Group_driven} Particle_driven "Omnidirectional Vector"
// @param wind_velocity curve 0.0,100.0,0.0,0.0;1.0,100.0,0.0,0.0 "Wind Velocity"
// @param wind_velocity_variance float 0.0 "Wind Velocity (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param randomness_type int{Per_Particle,Per_Emission,Per_Group} Per_Particle "Randomness Type"
// @param over_group_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over Group Multiplier"
// false = Unlocked, true = Locked to Object Scale:
// @param wind_velocity_lock bool false "Wind Velocity Lock"
// false = Enable on Condition, true = Disable on Condition:
// @param condition_behavior bool false "Condition Behavior"
// @param condition int{Custom_Flag_0,Custom_Flag_1,Custom_Flag_2,Custom_Flag_3,None} None "Condition"
// @param group_behavior int{First_Index,Full_Group,Last_Index} First_Index "Group Behavior"
// Second "Group Behavior" (ConstantBool): false = Lead Only, true = Full Group. It feeds an Or with
// GroupMember == 0 whose result reaches no root in the graph (kept below, unused):
// @param group_behavior_bool bool false "Group Behavior"
// @status unverified
void poeg_customwindomni(float p_phase, float p_duration, float e_phase, float p_custom, float p_seed, uint p_phase_index, bool p_flag0, bool p_flag1, bool p_flag2, bool p_flag3, inout vec3 ph_wind, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, uint group_index, uint group_member, uint group_size, float node_id_hash0, float node_id_hash1, float node_id_hash2, vec4 emitter_rot, vec3 emitter_scale, int omnidirectional_vector, sampler2D wind_velocity, float wind_velocity_variance, int lifetime_type, int randomness_type, sampler2D over_group_multiplier, bool wind_velocity_lock, bool condition_behavior, int condition, int group_behavior, bool group_behavior_bool) {
	bool lead_or_full = group_member == 0u || group_behavior_bool; // dead branch in PoE, kept
	float life = poep01_lifetime(poep01_lt(lifetime_type),
		vec4(p_phase, em_phase, e_phase, poe_divide(p_phase * p_duration, emitter_particle_duration)),
		vec4(p_custom, clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0),
		vec4(0.0));
	vec3 h0 = poe_hs(vec3(node_id_hash0 + poe_hashuint11(p_phase_index), em_seed, omnidirectional_vector == 1 ? float(group_index) : p_seed));
	float z = (h0.x - 0.5) * 2.0;
	float r = sqrt(clamp(1.0 - z * z, 0.0, 1.0));
	float a = h0.y * 6.28318531 /* PoE: TAU */;
	vec3 dir = vec3(z, r * cos(a), r * sin(a));
	float sel_b = randomness_type == 2 ? node_id_hash2 + poe_hashuint11(p_phase_index) : node_id_hash2;
	float sel_c = randomness_type == 2 ? float(group_index) : (randomness_type == 1 ? node_id_hash1 : p_seed);
	vec3 h1 = poe_hs(vec3(em_seed, sel_b, sel_c));
	vec3 v = dir * poe_samplespline5(wind_velocity, wind_velocity_variance, life, h1.y) * poe_curvetex(over_group_multiplier, poep07_groupt(group_member, group_size));
	v = wind_velocity_lock ? poep07_lockscale(v, emitter_rot, abs(emitter_scale)) : v;
	bool on = poep07_groupon(group_member, group_size, group_behavior) && poep07_cond(condition_behavior, p_flag0, p_flag1, p_flag2, p_flag3, condition);
	ph_wind = on ? ph_wind + v : ph_wind;
}

#endif
