// PoE particle graph port, batch particles_01 (GPU particle update + particle draw graphs).
// One function per .fxgraph. PoE space (cm, Z up), no conversion inside. See tools/poe_lib/REGISTRY.md.
// Particle update graphs with spawn and update stages are split into _emit / _update; draw graphs
// with vertex and pixel stages into _vs / _ps.
// Every _update function runs its PoE stages in PoE order in one call
// (Lifetime, UpdateInit, Update, Physic, [engine integration], PostIntegrate, Collision).
// The engine integration step between Physic and PostIntegrate is not done here.
#ifndef POEG_PARTICLES_01_INC
#define POEG_PARTICLES_01_INC

// ================================================================ new nodes (shared, guarded)

#ifndef POE_NODE_DIVIDE
#define POE_NODE_DIVIDE
// PoE Divide: b == 0 -> 0.
float poe_divide(float a, float b) { return abs(b) > 0.0 ? a / b : 0.0; }
#endif

#ifndef POE_NODE_DIVIDE3
#define POE_NODE_DIVIDE3
// PoE Divide3: per component, b == 0 -> 0.
vec3 poe_divide3(vec3 a, vec3 b) {
	return vec3(abs(b.x) > 0.0 ? a.x / b.x : 0.0, abs(b.y) > 0.0 ? a.y / b.y : 0.0, abs(b.z) > 0.0 ? a.z / b.z : 0.0);
}
#endif

#ifndef POE_NODE_NORMALIZE3
#define POE_NODE_NORMALIZE3
vec3 poe_normalize3(vec3 v) { return v / (length(v) + 1e-7); }
#endif

#ifndef POE_NODE_POWER
#define POE_NODE_POWER
float poe_power(float b, float e) { return pow(max(abs(b), 1e-7), e); }
#endif

#ifndef POE_NODE_SIGMOIDCURVE
#define POE_NODE_SIGMOIDCURVE
float poe_sigmoidcurve(float x, float center, float steepness) { return 1.0 / (1.0 + exp((center - x) * steepness)); }
#endif

#ifndef POE_NODE_SELECTCHANNEL
#define POE_NODE_SELECTCHANNEL
// PoE SelectChannel: index 0..3 -> xyzw, anything else -> 0.
float poe_selectchannel(vec4 v, uint i) {
	return i == 0u ? v.x : (i == 1u ? v.y : (i == 2u ? v.z : (i == 3u ? v.w : 0.0)));
}
#endif

#ifndef POE_NODE_SUBTRACTUINT
#define POE_NODE_SUBTRACTUINT
// PoE SubtractUInt: clamped at 0.
uint poe_subtractuint(uint a, uint b) { return a > b ? a - b : 0u; }
#endif

#ifndef POE_NODE_HASHUINT11
#define POE_NODE_HASHUINT11
// PoE HashUInt11 = HashUToF(HashU11(x)). Constants 0xed5ad4bb, 0xac4c1b51, 0x31848bab are built from
// 16-bit halves (literals above 2^31 are avoided); 1065353216 = 0x3f800000.
float poe_hashuint11(uint x) {
	x ^= x >> 17u;
	x *= (60762u << 16u) | 54459u;
	x ^= x >> 11u;
	x *= (44108u << 16u) | 6993u;
	x ^= x >> 15u;
	x *= (12676u << 16u) | 35755u;
	x ^= x >> 14u;
	return clamp(uintBitsToFloat((x >> 9u) | 1065353216u) - 1.0, 0.0, 1.0);
}
#endif

#ifndef POE_NODE_MAKEQUAT
#define POE_NODE_MAKEQUAT
// PoE MakeQuat(axis, angle): axis need not be normalised; |axis| < 1e-4 -> identity.
vec4 poe_makequat(vec3 axis, float angle) {
	float l = length(axis);
	return l < 1e-4 ? vec4(0.0, 0.0, 0.0, 1.0) : vec4(axis * sin(angle * 0.5) / l, cos(angle * 0.5));
}
#endif

#ifndef POE_NODE_INVERSEQUAT
#define POE_NODE_INVERSEQUAT
vec4 poe_inversequat(vec4 q) { return vec4(-q.xyz, q.w); }
#endif

#ifndef POE_NODE_ROTATEVECBYQUAT
#define POE_NODE_ROTATEVECBYQUAT
// PoE RotateVec: QuatMul(QuatMul(q, (v, 0)), conj(q)).xyz (exact, also for non-unit q).
vec3 poe_rotatevecbyquat(vec3 v, vec4 q) {
	return poe_qmul(poe_qmul(q, vec4(v, 0.0)), vec4(-q.xyz, q.w)).xyz;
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

#ifndef POE_NODE_RANDOMDIRECTIONINCONE
#define POE_NODE_RANDOMDIRECTIONINCONE
vec3 poe_randomdirectionincone(vec3 dir, float cone_size, vec2 seed) {
	float cone = clamp(cone_size, 0.0, 6.28318530718);
	float sigma = clamp(seed.x, 0.0, 1.0) * 6.28318530718;
	float alpha = clamp(seed.y, 0.0, 1.0) * cone;
	vec3 sigma_axis = normalize(dir);
	vec3 alpha_axis = vec3(1.0, 0.0, 0.0);
	if (abs(dot(alpha_axis, sigma_axis)) + 1e-3 > 1.0) {
		alpha_axis = vec3(0.0, 1.0, 0.0);
	}
	alpha_axis = cross(sigma_axis, cross(alpha_axis, sigma_axis));
	vec4 total = poe_qmul(poe_makequat(sigma_axis, sigma), poe_makequat(alpha_axis, alpha));
	return length(dir) < 1e-4 ? vec3(0.0) : poe_rotatevecbyquat(dir, total);
}
#endif

#ifndef POE_NODE_TRANSFORMFROMDECOMPOSED
#define POE_NODE_TRANSFORMFROMDECOMPOSED
vec3 poe_transformfromdecomposed(vec3 v, vec3 translation, vec4 rotation, vec3 scale) {
	return poe_rotatevecbyquat(v * scale, rotation) + translation;
}
#endif

#ifndef POE_NODE_TRANSFORMFROMDECOMPOSEDINVERSE
#define POE_NODE_TRANSFORMFROMDECOMPOSEDINVERSE
// PoE applies the given (already inverted) parts in reverse order: rotate(v + t) * s.
vec3 poe_transformfromdecomposedinverse(vec3 v, vec3 translation, vec4 rotation, vec3 scale) {
	return poe_rotatevecbyquat(v + translation, rotation) * scale;
}
#endif

#ifndef POE_NODE_MAKEPLANE
#define POE_NODE_MAKEPLANE
vec4 poe_makeplane(vec3 surface_normal, vec3 position) {
	vec3 n = normalize(surface_normal);
	return vec4(n, -dot(position, n));
}
#endif

#ifndef POE_NODE_HERMITESPLINE
#define POE_NODE_HERMITESPLINE
// PoE hermite_spline include. HLSL float4x4 rows R0..R3 are stored as GLSL columns m[0..3], so
// mul(params_row, coeff) = m * params_row.
mat4 poe_hermitesplinecoefficients(float dt0, float dt1, float dt2, float prec) {
	if (dt1 < prec) {
		return mat4(vec4(0.0, 0.0, 0.0, 1.0), vec4(0.0), vec4(0.0), vec4(0.0));
	}
	if (dt0 < prec) {
		if (dt2 < prec) {
			return mat4(vec4(0.0, 0.0, -1.0, 1.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0), vec4(0.0));
		}
		return mat4(vec4(0.0, 1.0, -2.0, 1.0), vec4(0.0, -1.0, 2.0, 0.0), vec4(0.0), vec4(0.0, 1.0, -1.0, 0.0));
	}
	if (dt2 < prec) {
		return mat4(vec4(0.0, -1.0, 0.0, 1.0), vec4(0.0, 1.0, 0.0, 0.0), vec4(0.0, -1.0, 1.0, 0.0), vec4(0.0));
	}
	return mat4(vec4(2.0, -3.0, 0.0, 1.0), vec4(-2.0, 3.0, 0.0, 0.0), vec4(1.0, -2.0, 1.0, 0.0), vec4(1.0, -1.0, 0.0, 0.0));
}
// PoE MakeHermiteSpline node: knot times from cumulative segment lengths, strength saturated,
// precision 5e-2. The float3x4 spline is returned as three rows sx, sy, sz.
void poe_makehermitespline(vec3 p0, vec3 p1, vec3 p2, vec3 p3, float spline_strength, out vec4 sx, out vec4 sy, out vec4 sz) {
	float prec = 5e-2;
	float dt0 = length(p1 - p0);
	float dt1 = length(p2 - p1);
	float dt2 = length(p3 - p2);
	float s = clamp(spline_strength, 0.0, 1.0);
	mat4 lin = poe_hermitesplinecoefficients(0.0, dt1, 0.0, prec);
	mat4 full = poe_hermitesplinecoefficients(dt0, dt1, dt2, prec);
	mat4 coeff = mat4(mix(lin[0], full[0], s), mix(lin[1], full[1], s), mix(lin[2], full[2], s), mix(lin[3], full[3], s));
	vec3 dp0 = p1 - p0;
	vec3 dp1 = p2 - p1;
	vec3 dp2 = p3 - p2;
	vec3 m1 = (dt0 < prec || dt1 < prec) ? vec3(0.0) : mix(dp0 * dt1 / dt0, dp1, dt0 / (dt0 + dt1));
	vec3 m2 = (dt1 < prec || dt2 < prec) ? vec3(0.0) : mix(dp1, dp2 * dt1 / dt2, dt1 / (dt1 + dt2));
	sx = coeff * vec4(p1.x, p2.x, m1.x, m2.x);
	sy = coeff * vec4(p1.y, p2.y, m1.y, m2.y);
	sz = coeff * vec4(p1.z, p2.z, m1.z, m2.z);
}
vec3 poe_samplehermitespline(vec4 sx, vec4 sy, vec4 sz, float time) {
	float t = clamp(time, 0.0, 1.0);
	vec4 f = vec4(t * t * t, t * t, t, 1.0);
	return vec3(dot(sx, f), dot(sy, f), dot(sz, f));
}
vec3 poe_samplehermitesplinederivative(vec4 sx, vec4 sy, vec4 sz, float time) {
	float t = clamp(time, 0.0, 1.0);
	vec4 f = vec4(3.0 * t * t, 2.0 * t, 1.0, 0.0);
	return vec3(dot(sx, f), dot(sy, f), dot(sz, f));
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

#ifndef POE_NODE_SAMPLEMOTIONVECFLIPBOOKONCE2
#define POE_NODE_SAMPLEMOTIONVECFLIPBOOKONCE2
// PoE SampleMotionVecFlipbookOnce2 (play-once flipbook, two colour textures, motion-vector blend).
// Derivatives are taken of uv / size, as PoE does. Particle shaders get a mip-0 fallback.
void poe_samplemotionvecflipbookonce2(sampler2D color1_tex, sampler2D color2_tex, sampler2D motion_vec_tex, vec2 uv, float frame, vec2 size, float motion_vec_scale, out vec4 color1, out vec4 color2) {
	float fc = size.x * size.y;
	float f0 = clamp(frame * (fc - 1.0), 0.0, fc - 1.0);
	float f1 = clamp(frame * (fc - 1.0) + 1.0, 0.0, fc - 1.0);
	float bx = floor(f0);
	float by = floor(f1);
	float bz = f0 - bx;
#ifndef POE_PARTICLES
	vec2 gx = dFdx(uv / size);
	vec2 gy = dFdy(uv / size);
	vec2 mv = (textureGrad(motion_vec_tex, poe_fb_uv(uv, bx, size), gx, gy).xy - 0.5) * 2.0 * motion_vec_scale;
	vec2 ua = poe_fb_uv(uv - mv * bz, bx, size);
	vec2 ub = poe_fb_uv(uv + mv * (1.0 - bz), by, size);
	color1 = mix(textureGrad(color1_tex, ua, gx, gy), textureGrad(color1_tex, ub, gx, gy), bz);
	color2 = mix(textureGrad(color2_tex, ua, gx, gy), textureGrad(color2_tex, ub, gx, gy), bz);
#else
	vec2 mv = (textureLod(motion_vec_tex, poe_fb_uv(uv, bx, size), 0.0).xy - 0.5) * 2.0 * motion_vec_scale;
	vec2 ua = poe_fb_uv(uv - mv * bz, bx, size);
	vec2 ub = poe_fb_uv(uv + mv * (1.0 - bz), by, size);
	color1 = mix(textureLod(color1_tex, ua, 0.0), textureLod(color1_tex, ub, 0.0), bz);
	color2 = mix(textureLod(color2_tex, ua, 0.0), textureLod(color2_tex, ub, 0.0), bz);
#endif
}
#endif

// ================================================================ batch-local helpers

// The PoE "Lifetime" group: out = SelectChannel(sel / 4) over
//   (SelectChannel(sel) over x, SelectChannel(sel % 4) over y, SelectChannel(sel % 4) over z, 0).
// x is always (ParticlePhase, emitter phase, EmitterPhase slot, ParticlePhase * Duration / emitter
// particle duration); y and z vary per graph (built at the call site).
float poep01_lifetime(uint sel, vec4 x, vec4 y, vec4 z) {
	return poe_selectchannel(vec4(poe_selectchannel(x, sel), poe_selectchannel(y, sel % 4u), poe_selectchannel(z, sel % 4u), 0.0), sel / 4u);
}
// Lifetime Type dropdown index -> PoE value. The dropdown lists the PoE options in .fxgraph order:
// Particle Duration 0, Emitter Duration 1, Emitter Duration (Once) 5, At Spawn Time 2, Particle Age 3,
// Custom Data 4, Timeline Float 01..06 = 6..11. Works for the 5-, 6- and 12-option variants; the
// 5-option list without "Emitter Duration (Once)" maps 1:1 and uses poep01_lt5 instead.
uint poep01_lt(int i) {
	if (i == 2) {
		return 5u;
	}
	if (i >= 3 && i <= 5) {
		return uint(i - 1);
	}
	return uint(max(i, 0));
}
uint poep01_lt5(int i) { return uint(max(i, 0)); }

// ================================================================ graphs

// ---------------------------------------------------------------- liquid_drip
// @graph general/fields/liquid/particles/update/liquid_drip.fxgraph
// @stage ParticlesEmit
// @slot in p_respawned IsRespawned
// @slot inout p_custom CustomData
// @slot inout p_flag0 CustomFlag0
// @slot inout s_color SpawnColor
// @engine delta_time DeltaTime
// ParticleEmitterShapeTransform #1 (current and last frame position of the emit shape). Its inputs:
// bone_emitter = Speed Reference == Override ? true : (== Bone Emitter ? SpawnBoneEmitter : false),
// bone_frac = Override ? Bone Lerp.x : (Bone Emitter ? SpawnBoneFrac : 0),
// bone_index = Override ? Override Index : (Bone Emitter ? SpawnBoneIndex : 0),
// mesh_emitter = Bone Emitter ? SpawnMeshEmitter : false.
// @engine shape_emit_pos EmitterShapeTranslation
// @engine shape_emit_last_pos EmitterShapeLastTranslation
// @param speed_reference int{Object,Bone_Emitter,Override} Object "Speed Reference"
// @param override_index int 0 "Override Index"
// @param bone_lerp vec2 0.0,0.0 "Bone Lerp"
// @param maximum_movement_speed float 0.0 "Maximum Movement Speed"
// @status unverified-partial
void poeg_liquid_drip_emit(bool p_respawned, inout float p_custom, inout bool p_flag0, inout vec4 s_color, float delta_time, vec3 shape_emit_pos, vec3 shape_emit_last_pos, int speed_reference, int override_index, vec2 bone_lerp, float maximum_movement_speed) {
	// TODO(port): ParticleEmitterShapeTransform (bone / mesh emit shape) has no Godot source; the
	// shape positions come in as params. speed_reference, override_index, bone_lerp only choose them.
	p_custom = p_respawned ? 0.0 : p_custom;
	p_flag0 = p_respawned ? false : p_flag0;
	float speed = poe_divide(length(shape_emit_pos - shape_emit_last_pos), max(delta_time, 1e-4));
	s_color.z = maximum_movement_speed > 0.0 ? poe_divide(speed, max(maximum_movement_speed, 1e-4)) : 0.0;
}

// @graph general/fields/liquid/particles/update/liquid_drip.fxgraph
// @stage ParticlesLifetime ParticlesUpdateInit ParticlesUpdate ParticlesPhysic ParticlesPostIntegrate ParticlesCollision
// @slot in p_culled IsCulled
// @slot in p_dyn_culled IsDynamicCulled
// @slot in p_phase ParticlePhase
// @slot inout p_phase_delta ParticlePhaseDelta
// @slot in p_duration ParticleDuration
// @slot in e_phase EmitterPhase
// @slot in frame_frac FrameFrac
// @slot in p_respawned IsRespawned
// @slot in s_vel SpawnVelocity
// @slot inout s_color SpawnColor
// @slot inout p_custom CustomData
// @slot inout p_color Color
// @slot inout p_flag0 CustomFlag0
// @slot inout p_flag1 CustomFlag1
// @slot inout p_pos Position
// @slot inout p_vel Velocity
// @slot inout p_accel Acceleration
// @slot in p_size Size
// @slot in p_seed ParticleSeed
// RecordCollision (id 32654876, enabled by CustomFlag0, bounce 0, friction 0) cannot map: its
// plane, contact position and enable come out here for a driver.
// @slot out collision_plane RecordCollisionPlane
// @slot out collision_pos RecordCollisionPosition
// @slot out collision_enable RecordCollisionEnable
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine emitter_scale EmitterScale
// @engine delta_time DeltaTime
// @engine particle_delta_time ParticleDeltaTime
// @engine node_id_hash NodeIDHash
// @engine group_member GroupMember
// @engine group_size GroupSize
// ParticleEmitterShapeTransform #0 (from ParticleBoneEmitter / MeshEmitter / BoneIndex / BoneFrac):
// @engine shape_pos EmitterShapeTranslation
// @engine shape_rot EmitterShapeRotation
// @engine shape_scale EmitterShapeScale
// @engine shape_last_pos EmitterShapeLastTranslation
// @engine shape_last_rot EmitterShapeLastRotation
// @engine shape_last_scale EmitterShapeLastScale
// Sum of the segment lengths of this particle's group (BroadcastParticleGroup):
// @engine group_length ParticleGroupLength
// TerrainHeightMap position and TerrainUpDir at the particle:
// @engine terrain_pos TerrainPosition
// @engine terrain_up TerrainUpDir
// Next particle of the group (ReadParticleGroupAtOffset +1): position and rotation:
// @engine group_next_pos ParticleGroupNextPosition
// @engine group_next_rot ParticleGroupNextRotation
// IsColliderID(Animation Trigger ID): hit this frame:
// @engine trig_hit ColliderIDHit
// @param lifetime_freeze_threshold float 0.55 "Lifetime Freeze Threshold"
// @param resume_lifetme_condition int{Always,Ground_Collision} Ground_Collision "Resume Lifetme Condition"
// @param inertia float 0.55 "Inertia"
// @param surface_tension_resistance float 500.0 "Surface Tension Resistance"
// @param surface_tension_resistance_over_life curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Surface Tension Resistance Over Life"
// @param surface_tension_resistance_lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age} Particle_Duration "Surface Tension Resistance Lifetime Type"
// @param surface_tension_resistance_lock bool false "Surface Tension Resistance Lock"
// The PoE label has a zero-width space after "Surfa" and the typo "Tenstion":
// @param surface_tenstion_resistance_delay curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Surface Tenstion Resistance Delay"
// @param ground_threshold_fix bool true "Ground Threshold Fix"
// @param respect_emitter_shape bool false "Respect Emitter Shape"
// @param animation_trigger_id int 777 "Animation Trigger ID"
// ReadParticleEmitterFlags:
// @param is_alive bool true "Emitter Is Alive"
// @param is_persistent bool false "Emitter Is Persistent"
// @param is_teleported bool false "Emitter Is Teleported"
// @status unverified-partial
void poeg_liquid_drip_update(bool p_culled, bool p_dyn_culled, float p_phase, inout float p_phase_delta, float p_duration, float e_phase, float frame_frac, bool p_respawned, vec3 s_vel, inout vec4 s_color, inout float p_custom, inout vec4 p_color, inout bool p_flag0, inout bool p_flag1, inout vec3 p_pos, inout vec3 p_vel, inout vec3 p_accel, float p_size, float p_seed, out vec4 collision_plane, out vec3 collision_pos, out bool collision_enable, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, vec3 emitter_scale, float delta_time, float particle_delta_time, float node_id_hash, uint group_member, uint group_size, vec3 shape_pos, vec4 shape_rot, vec3 shape_scale, vec3 shape_last_pos, vec4 shape_last_rot, vec3 shape_last_scale, float group_length, vec3 terrain_pos, vec3 terrain_up, vec3 group_next_pos, vec4 group_next_rot, bool trig_hit, float lifetime_freeze_threshold, int resume_lifetme_condition, float inertia, float surface_tension_resistance, sampler2D surface_tension_resistance_over_life, int surface_tension_resistance_lifetime_type, bool surface_tension_resistance_lock, sampler2D surface_tenstion_resistance_delay, bool ground_threshold_fix, bool respect_emitter_shape, int animation_trigger_id, bool is_alive, bool is_persistent, bool is_teleported) {
	// TODO(port): emit-shape transforms, group length, terrain, next group particle and collider-by-id
	// (animation_trigger_id) have no Godot source; they arrive as params. RecordCollision is output only.
	float freeze = lifetime_freeze_threshold;
	// ---- ParticlesLifetime
	bool resume_cond = !(p_culled || p_dyn_culled) && (is_alive || is_persistent) && !p_flag0 && resume_lifetme_condition == 1;
	// (dead root in PoE: a second EqualsUInt(condition, 2) feeds nothing)
	float frozen_delta = resume_cond ? min(freeze - p_phase, p_phase_delta) : p_phase_delta;
	p_phase_delta = freeze < 1e-4 ? p_phase_delta : frozen_delta;
	s_color.y = freeze;
	float dur_life = p_duration;
	// ---- ParticlesUpdateInit (values captured before the update)
	vec3 pos0 = p_pos;
	vec4 color0 = p_color;
	float frame_frac0 = frame_frac;
	bool respawned0 = p_respawned;
	bool flag0_init = p_flag0;
	// ---- ParticlesUpdate
	p_custom = p_flag0 ? ((!flag0_init ? 0.0 : p_custom) + particle_delta_time) : p_custom;
	vec3 shape_vel = delta_time > 1e-4 ? poe_divide3(shape_pos - shape_last_pos, vec3(max(delta_time, 1e-4))) : vec3(0.0);
	vec3 inertia_v = shape_vel * inertia;
	p_color.z = p_respawned ? mix(1.0, 2.0, poe_divide(length(inertia_v), 1000.0)) : p_color.z;
	// Delay curve is read at the captured Color.z, which runs 1..2 after respawn; poe_curvetex
	// clamps to 0..1, so a Delay curve over 0..2 needs a remap (PoE reads it unclamped).
	float dly = poe_curvetex(surface_tenstion_resistance_delay, color0.z);
	float delay_step = clamp(dly > 1e-4 ? poe_divide(delta_time, max(dly, 1e-4)) : 1.0, 0.0, 1.0);
	uint lsel = poep01_lt(surface_tension_resistance_lifetime_type);
	float life = poep01_lifetime(lsel,
		vec4(p_phase, em_phase, e_phase, poe_divide(p_phase * p_duration, emitter_particle_duration)),
		vec4(0.0, clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0),
		vec4(0.0));
	float resist = surface_tension_resistance * poe_curvetex(surface_tension_resistance_over_life, life);
	float lock_scale = poe_power(abs(emitter_scale.x) * abs(emitter_scale.y) * abs(emitter_scale.z), poe_divide(1.0, 3.0));
	float denom = surface_tension_resistance_lock ? resist * lock_scale : resist;
	float stretch = p_flag0 ? 0.0 : poe_divide(group_length, denom);
	float ground = ground_threshold_fix ? clamp(poe_divide(dot(p_pos - terrain_pos, terrain_up), 25.0), 0.0, 1.0) : 1.0;
	p_color.x = p_respawned ? mix(0.8, stretch, ground) : mix(p_color.x, max(p_color.x, stretch), delay_step);
	// ---- ParticlesPhysic
	bool held = p_respawned ? false : p_flag1;
	float release_span = freeze * dur_life * (1.0 - poe_sigmoidcurve(poe_divide(length(inertia_v), max(100.0, 1e-4)), 0.0, 1.0) * (1.0 - 0.3));
	float release_ref = float(group_member) * poe_divide(release_span, float(max(poe_subtractuint(group_size, 1u), 1u)));
	bool teleport = (false /* PoE: ConstantBool false */ && false /* PoE: IsTool */) || is_teleported;
	bool released = held || !(p_phase * p_duration < release_ref) || teleport;
	bool zero_motion = !released || p_respawned;
	p_vel = zero_motion ? vec3(0.0) : p_vel;
	p_accel = zero_motion ? vec3(0.0) : p_accel;
	p_flag1 = released;
	// ---- ParticlesPostIntegrate
	bool pinned = !p_flag1;
	vec3 inv_scale = poe_divide3(vec3(1.0), max(abs(shape_last_scale), vec3(1e-4))) * sign(shape_last_scale);
	vec3 shape_local = respect_emitter_shape ? poe_transformfromdecomposedinverse(pos0, -shape_last_pos, poe_inversequat(shape_last_rot), inv_scale) : vec3(0.0);
	float sub_alpha = teleport ? 1.0 : (respawned0 ? frame_frac0 : 0.0);
	vec3 pinned_pos = mix(poe_transformfromdecomposed(shape_local, shape_pos, shape_rot, shape_scale), poe_transformfromdecomposed(shape_local, shape_last_pos, shape_last_rot, shape_last_scale), sub_alpha);
	p_pos = pinned ? pinned_pos : p_pos;
	vec3 v2 = pinned ? vec3(0.0) : p_vel;
	p_vel = (pinned || p_respawned) ? v2 + (s_vel + inertia_v) : v2;
	p_accel = pinned ? vec3(0.0) : p_accel;
	p_flag0 = p_flag0 || trig_hit;
	// ---- ParticlesCollision
	vec3 centre = poe_transformfromdecomposed(poe_hs(vec3(node_id_hash, em_seed, p_seed)), group_next_pos, group_next_rot, vec3(1.0));
	vec3 off = p_pos - centre;
	float off_len = length(off);
	vec3 n = off_len > 1e-4 ? poe_divide3(off, vec3(max(off_len, 1e-4))) : vec3(0.0, 0.0, -1.0);
	collision_plane = poe_makeplane(n, centre + n * 10.0);
	collision_pos = p_pos - n * (p_size * 0.5);
	collision_enable = p_flag0;
	// TODO(port): RecordCollision (contact solve, bounce 0, friction 0) is not applied here.
}

// ---------------------------------------------------------------- liquid_splash
// @graph general/fields/liquid/particles/update/liquid_splash.fxgraph
// @stage ParticlesEmit
// @slot in p_respawned IsRespawned
// @slot inout p_custom CustomData
// @slot inout p_flag0 CustomFlag0
// @slot inout p_flag1 CustomFlag1
// @slot inout ph_collide_on EnableCollision
// @status unverified
void poeg_liquid_splash_emit(bool p_respawned, inout float p_custom, inout bool p_flag0, inout bool p_flag1, inout bool ph_collide_on) {
	p_custom = p_respawned ? 0.0 : p_custom;
	p_flag0 = p_respawned ? false : p_flag0;
	p_flag1 = p_respawned ? false : p_flag1;
	ph_collide_on = p_respawned ? false : ph_collide_on;
}

// @graph general/fields/liquid/particles/update/liquid_splash.fxgraph
// @stage ParticlesLifetime ParticlesUpdateInit ParticlesUpdate ParticlesPostIntegrate ParticlesCollision
// @slot in p_dyn_culled IsDynamicCulled
// @slot in p_phase ParticlePhase
// @slot inout p_phase_delta ParticlePhaseDelta
// @slot in p_duration ParticleDuration
// @slot in e_phase EmitterPhase
// @slot in p_respawned IsRespawned
// @slot inout p_culled IsCulled
// @slot inout s_color SpawnColor
// @slot inout p_custom CustomData
// @slot inout p_color Color
// @slot inout p_flag0 CustomFlag0
// @slot inout p_flag1 CustomFlag1
// @slot inout ph_collide_on EnableCollision
// @slot in ph_hit Collision
// @slot in p_pos Position
// @slot in p_vel Velocity
// @slot in p_size Size
// @slot in p_seed ParticleSeed
// RecordCollision (enabled by CustomFlag0) cannot map: plane, contact position and enable come out.
// @slot out collision_plane RecordCollisionPlane
// @slot out collision_pos RecordCollisionPosition
// @slot out collision_enable RecordCollisionEnable
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine emitter_scale EmitterScale
// @engine particle_delta_time ParticleDeltaTime
// @engine node_id_hash NodeIDHash
// Sum of the segment lengths of this particle's group (BroadcastParticleGroup):
// @engine group_length ParticleGroupLength
// Next particle of the group (ReadParticleGroupAtOffset +1): position and rotation:
// @engine group_next_pos ParticleGroupNextPosition
// @engine group_next_rot ParticleGroupNextRotation
// Collider with id Animation Trigger ID: hit, distance to it, its plane:
// @engine trig_hit ColliderIDHit
// @engine trig_distance ColliderIDDistance
// @engine trig_plane ColliderIDPlane
// @param lifetime_freeze_threshold float 0.1 "Lifetime Freeze Threshold"
// @param resume_lifetime_condition int{Always,Ground_Collision} Ground_Collision "Resume Lifetime Condition"
// @param surface_tension_resistance float 500.0 "Surface Tension Resistance"
// @param surface_tension_resistance_over_life curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Surface Tension Resistance Over Life"
// @param surface_tension_resistance_lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age} Particle_Duration "Surface Tension Resistance Lifetime Type"
// @param surface_tension_resistance_lock bool false "Surface Tension Resistance Lock"
// @param animation_trigger_id int 777 "Animation Trigger ID"
// Only feeds a dead root in PoE (IsCulledThisFrame && !(Color.x > 1 && kill)), unused:
// @param surface_tension_distance_kill_trigger bool false "Surface Tension Distance Kill-trigger"
// ReadParticleEmitterFlags:
// @param is_alive bool true "Emitter Is Alive"
// @param is_persistent bool false "Emitter Is Persistent"
// @status unverified-partial
void poeg_liquid_splash_update(bool p_dyn_culled, float p_phase, inout float p_phase_delta, float p_duration, float e_phase, bool p_respawned, inout bool p_culled, inout vec4 s_color, inout float p_custom, inout vec4 p_color, inout bool p_flag0, inout bool p_flag1, inout bool ph_collide_on, bool ph_hit, vec3 p_pos, vec3 p_vel, float p_size, float p_seed, out vec4 collision_plane, out vec3 collision_pos, out bool collision_enable, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, vec3 emitter_scale, float particle_delta_time, float node_id_hash, float group_length, vec3 group_next_pos, vec4 group_next_rot, bool trig_hit, float trig_distance, vec4 trig_plane, float lifetime_freeze_threshold, int resume_lifetime_condition, float surface_tension_resistance, sampler2D surface_tension_resistance_over_life, int surface_tension_resistance_lifetime_type, bool surface_tension_resistance_lock, int animation_trigger_id, bool surface_tension_distance_kill_trigger, bool is_alive, bool is_persistent) {
	// TODO(port): group length, next group particle and collider-by-id (animation_trigger_id) have no
	// Godot source; they arrive as params. RecordCollision is output only.
	float freeze = lifetime_freeze_threshold;
	// ---- ParticlesLifetime
	bool resume_cond = !(p_culled || p_dyn_culled) && (is_alive || is_persistent)
		&& ((!p_flag0 && resume_lifetime_condition == 1) || (resume_lifetime_condition == 2 && !(0.0 /* PoE: 0 */ > 0.0)));
	p_phase_delta = resume_cond ? min(freeze - p_phase, p_phase_delta) : p_phase_delta;
	s_color.y = resume_lifetime_condition == 0 ? -1.0 : freeze;
	// ---- ParticlesUpdateInit
	bool flag0_init = p_flag0;
	ph_collide_on = (p_culled || p_flag1) && ph_collide_on;
	// ---- ParticlesUpdate
	p_custom = p_flag0 ? ((!flag0_init ? 0.0 : p_custom) + particle_delta_time) : p_custom;
	uint lsel = poep01_lt(surface_tension_resistance_lifetime_type);
	float life = poep01_lifetime(lsel,
		vec4(p_phase, em_phase, e_phase, poe_divide(p_phase * p_duration, emitter_particle_duration)),
		vec4(0.0, clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0),
		vec4(0.0));
	float resist = surface_tension_resistance * poe_curvetex(surface_tension_resistance_over_life, life);
	float lock_scale = poe_power(abs(emitter_scale.x) * abs(emitter_scale.y) * abs(emitter_scale.z), poe_divide(1.0, 3.0));
	float denom = surface_tension_resistance_lock ? resist * lock_scale : resist;
	p_color.x = p_respawned ? 0.0 : max(p_color.x, p_flag0 ? 0.0 : poe_divide(group_length, denom));
	// ---- ParticlesPostIntegrate
	p_culled = p_culled || (trig_hit && (trig_distance > 5.0 || dot(p_vel, trig_plane.xyz) < 1e-4) && !p_flag1);
	bool free_fall = !ph_hit || p_flag1;
	p_flag0 = p_flag0 || (free_fall && trig_hit);
	p_flag1 = free_fall;
	// ---- ParticlesCollision
	vec3 jitter = (poe_hs(vec3(node_id_hash, em_seed, p_seed)) * 2.0 - 1.0) * 5.0;
	vec3 centre = poe_transformfromdecomposed(jitter, group_next_pos, group_next_rot, vec3(1.0));
	vec3 off = p_pos - centre;
	float off_len = length(off);
	vec3 n = off_len > 1e-4 ? poe_divide3(off, vec3(max(off_len, 1e-4))) : vec3(0.0, 0.0, -1.0);
	collision_plane = poe_makeplane(n, centre + n * 5.0);
	collision_pos = p_pos - n * (p_size * 0.5);
	collision_enable = p_flag0;
	// TODO(port): RecordCollision (contact solve) is not applied here.
}

// ---------------------------------------------------------------- liquid_velocity
// @graph general/fields/liquid/particles/update/liquid_velocity.fxgraph
// @stage ParticlesEmit
// @slot in s_dir SpawnDirection
// @slot in frame_frac FrameFrac
// @slot in s_scale SpawnScale
// @slot inout s_vel SpawnVelocity
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_pos EmitterTranslation
// @engine emitter_rot EmitterRotation
// @engine emitter_scale EmitterScale
// @engine emitter_prev_pos EmitterLastTranslation
// @engine emitter_prev_rot EmitterLastRotation
// @engine emitter_prev_scale EmitterLastScale
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// Three NodeIDHash nodes; PoE gives each its own hash:
// @engine node_id_hash0 NodeIDHash
// @engine node_id_hash2 NodeIDHash
// @engine node_id_hash3 NodeIDHash
// GetEmitterBonePosition / Prev at bone index (Bone Along: SpawnBoneIndex; Bone Along Override:
// Bone Along Target Bone) and at index + 1, local to the emitter:
// @engine bone_pos EmitterBonePosition
// @engine bone_prev_pos EmitterBonePrevPosition
// @engine bone_next_pos EmitterNextBonePosition
// @engine bone_next_prev_pos EmitterNextBonePrevPosition
// @param direction_override vec3 0.0,-1.0,0.0 "Direction Override ( XYZ )"
// @param bone_along_target_bone int 0 "Bone Along Target Bone"
// @param velocity_direction int{Emitter_Along,Local_Override_XYZ,World_Override_XYZ,Bone_Along,Bone_Along_Override} Emitter_Along "Velocity Direction"
// Curve y is 500: the Curve resource needs max_value >= 500.
// @param emit_gushing_velocity curve 0.0,500.0,0.0,0.0;1.0,500.0,0.0,0.0 "Emit Gushing Velocity"
// @param velocity_multiplier vec2 0.5,1.0 "Velocity Multiplier"
// @param overgroup_velocity_multiplier curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Over-group Velocity Multiplier"
// @param velocity_lock bool false "Velocity Lock"
// Spline5; curve y is 3.142: the Curve resource needs max_value >= 3.142.
// @param cone_size curve 0.0,3.142,0.0,0.0;1.0,3.142,0.0,0.0 "Cone Size"
// @param cone_size_variance float 0.0 "Cone Size (variance)"
// @param turbulence_amplitude vec2 -0.4363323,0.4363323 "Turbulence Amplitude"
// @param overgroup_turbulence_amplitude curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-group Turbulence Amplitude"
// @param turbulence_frequency vec2 0.0,3.0 "Turbulence Frequency"
// @status unverified-partial
void poeg_liquid_velocity(vec3 s_dir, float frame_frac, vec3 s_scale, inout vec3 s_vel, float em_seed, float em_phase, vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_prev_pos, vec4 emitter_prev_rot, vec3 emitter_prev_scale, uint group_member, uint group_index, uint group_size, float node_id_hash0, float node_id_hash2, float node_id_hash3, vec3 bone_pos, vec3 bone_prev_pos, vec3 bone_next_pos, vec3 bone_next_prev_pos, vec3 direction_override, int bone_along_target_bone, int velocity_direction, sampler2D emit_gushing_velocity, vec2 velocity_multiplier, sampler2D overgroup_velocity_multiplier, bool velocity_lock, sampler2D cone_size, float cone_size_variance, vec2 turbulence_amplitude, sampler2D overgroup_turbulence_amplitude, vec2 turbulence_frequency) {
	// TODO(port): emitter bones have no Godot source; bone positions arrive as params (the driver picks
	// the bone with bone_along_target_bone / SpawnBoneIndex and the ReverseBones emitter flag).
	int vd = velocity_direction;
	bool use_bone = vd == 3 || vd == 4;
	vec3 in_now = use_bone ? bone_pos : direction_override;
	vec3 in_prev = use_bone ? bone_prev_pos : direction_override;
	vec3 tr_now = use_bone ? emitter_pos : vec3(0.0);
	vec3 tr_prev = use_bone ? emitter_prev_pos : vec3(0.0);
	vec3 l1 = mix(poe_transformfromdecomposed(in_now, tr_now, emitter_rot, emitter_scale), poe_transformfromdecomposed(in_prev, tr_prev, emitter_prev_rot, emitter_prev_scale), frame_frac);
	vec3 sel0 = vd == 1 ? l1 : s_dir;
	vec3 sel1 = vd == 2 ? direction_override : sel0;
	vec3 l2 = mix(poe_transformfromdecomposed(bone_next_pos, emitter_pos, emitter_rot, emitter_scale), poe_transformfromdecomposed(bone_next_prev_pos, emitter_prev_pos, emitter_prev_rot, emitter_prev_scale), frame_frac);
	vec3 sel2 = use_bone ? l2 - l1 : sel1;
	vec3 dirn = poe_divide3(sel2, vec3(max(length(sel2), 1e-4)));
	float hgi = poe_hashuint11(group_index);
	vec3 h0 = poe_hs(vec3(hgi, node_id_hash0, em_seed));
	vec3 h1 = poe_hs(vec3(hgi, em_seed, node_id_hash2));
	vec3 h3 = poe_hs(vec3(em_seed, hgi, node_id_hash3));
	float gtime = poe_divide(float(group_member), float(max(poe_subtractuint(group_size, 1u), 1u)));
	vec3 sc = mix(emitter_scale, emitter_prev_scale, frame_frac);
	float lock = velocity_lock ? poe_power(abs(sc.x) * abs(sc.y) * abs(sc.z), poe_divide(1.0, 3.0)) : 1.0;
	float speed = poe_curvetex(emit_gushing_velocity, em_phase) * mix(velocity_multiplier.x, velocity_multiplier.y, h0.z)
		* max(poe_curvetex(overgroup_velocity_multiplier, gtime), 0.0) * clamp(abs(s_scale.x), 0.0, 1.0) * lock;
	float cone = poe_samplespline5(cone_size, cone_size_variance, em_phase, em_seed);
	vec3 v0 = poe_randomdirectionincone(dirn * speed, cone, h0.xy);
	float amp = mix(turbulence_amplitude.x, turbulence_amplitude.y, h1.y) * max(poe_curvetex(overgroup_turbulence_amplitude, gtime), 0.0);
	float wave = poe_divide(float(group_member) * mix(turbulence_frequency.x, turbulence_frequency.y, h1.x), max(float(group_size) - 1.0, 1.0));
	float angle = amp * cos(wave * 3.14159265359) - amp * 0.5;
	vec3 axis = poe_randomdirectionincone(vec3(0.0, 0.0, 1.0), 6.28318530718, h3.xz);
	vec3 rv = poe_rotatevecbyquat(v0, poe_makequat(axis, angle));
	// (dead root in PoE: RotateVecByQuat(rv, MakeQuat(cross(rv, axis), cone)) feeds nothing)
	s_vel += rv;
}

// ---------------------------------------------------------------- 6ptflattening
// @graph gpuparticles/render/6pointlighting/6ptflattening.fxgraph
// @stage PixelInit Texturing_Init
// @slot in particle_phase ParticlePhase
// @slot in particle_custom CustomData
// @slot in render_emitter_phase EmitterPhase
// @slot in particle_duration ParticleDuration
// @slot inout pixel_tmp1 PixelTmp1
// @slot inout pixel_tmp2 PixelTmp2
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @param average_color float 0.5 "Average color"
// @param lifetime_control curve 0.0,0.0,0.0,0.0;1.0,1.0,0.0,0.0 "Lifetime Control"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @status unverified
void poeg_6ptflattening(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec4 pixel_tmp1, inout vec4 pixel_tmp2, float em_phase, float emitter_particle_duration, float average_color, sampler2D lifetime_control, int lifetime_type) {
	// This graph's Lifetime group passes CustomData raw (no multiplier, no emitter-time channel).
	float life = poep01_lifetime(poep01_lt5(lifetime_type),
		vec4(particle_phase, em_phase, render_emitter_phase, poe_divide(particle_phase * particle_duration, emitter_particle_duration)),
		vec4(particle_custom, 0.0, 0.0, 0.0),
		vec4(0.0));
	float t = poe_curvetex(lifetime_control, life);
	pixel_tmp1.xyz = mix(pixel_tmp1.xyz, vec3(average_color), t);
	pixel_tmp2.xyz = mix(pixel_tmp2.xyz, vec3(average_color), t);
}

// ---------------------------------------------------------------- 6ptinputs_flipbook
// @graph gpuparticles/render/6pointlighting/6ptinputs_flipbook.fxgraph
// @stage PixelInit Texturing_Init
// @slot in particle_phase ParticlePhase
// @slot in particle_custom CustomData
// @slot in render_emitter_phase EmitterPhase
// @slot in particle_duration ParticleDuration
// @slot in uv UV
// @slot inout albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @slot inout pixel_tmp1 PixelTmp1
// @slot inout pixel_tmp2 PixelTmp2
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @texture color1_tex filter_linear_mipmap,repeat_disable "6pt MDC1 + Albedo"
// @texture color2_tex filter_linear_mipmap,repeat_disable "6pt MDC1 + Emissive"
// @texture motion_vec_tex filter_linear_mipmap,repeat_disable "MotionVector"
// @param lifetime_control curve 0.0,0.0,0.0,0.0;1.0,1.0,0.0,0.0 "Lifetime Control"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param flipbook_size vec2 6.0,6.0 "FlipbookSize(X,Y)"
// @param albedo_color color3 1.0,1.0,1.0 "Albedo Color"
// @param read_emissive bool true "Read Emissive"
// @param unpremultiply bool true "Unpremultiply"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified
void poeg_6ptinputs_flipbook(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, vec2 uv, inout vec4 albedo, inout vec3 emissive, inout vec4 pixel_tmp1, inout vec4 pixel_tmp2, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D color1_tex, sampler2D color2_tex, sampler2D motion_vec_tex, sampler2D lifetime_control, int lifetime_type, vec2 flipbook_size, vec3 albedo_color, bool read_emissive, bool unpremultiply, float customdata_multiplier) {
	float life = poep01_lifetime(poep01_lt5(lifetime_type),
		vec4(particle_phase, em_phase, render_emitter_phase, poe_divide(particle_phase * particle_duration, emitter_particle_duration)),
		vec4(poe_divide(particle_custom, max(customdata_multiplier, 1e-4)), clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0),
		vec4(0.0));
	float frame = poe_curvetex(lifetime_control, life);
	vec4 c1;
	vec4 c2;
	poe_samplemotionvecflipbookonce2(color1_tex, color2_tex, motion_vec_tex, uv, frame, flipbook_size, poe_divide(1.0, flipbook_size.x * flipbook_size.y), c1, c2);
	// PixelInit writes AlbedoColor = (1, 1, 1, a); Texturing_Init then sets rgb to Albedo Color.
	albedo = vec4(albedo_color, albedo.w * c1.w);
	emissive = read_emissive ? vec3(c2.w) : emissive;
	pixel_tmp1.xyz = unpremultiply ? poe_divide3(c1.xyz, vec3(c1.w)) : c1.xyz;
	// PoE unpremultiplies the emissive set by the albedo set's alpha (c1.w), not c2.w.
	pixel_tmp2.xyz = unpremultiply ? poe_divide3(c2.xyz, vec3(c1.w)) : c2.xyz;
}

// ---------------------------------------------------------------- alpha_fadebyscenecolliders (gameplay)
// @graph gpuparticles/render/gameplay/alpha_fadebyscenecolliders.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// SceneColliders sampled at WorldPosition: walkability and projectile-collision values:
// @engine walkability SceneColliderWalkability
// @engine projectile SceneColliderProjectile
// @param fade_curve curve 0.0,0.0,0.0,0.0;1.0,1.0,0.0,0.0 "Fade Curve"
// @param min_max_walkability vec2 0.0,1.0 "Min & Max Walkability"
// @param fade_by_walkability bool false "Fade by Walkability"
// @param min_max_projectile_collision vec2 0.0,1.0 "Min & Max Projectile Collision"
// @param fade_by_projectile_collision bool false "Fade by Projectile Collision"
// @status unverified-partial
void poeg_alpha_fadebyscenecolliders_gameplay(inout vec4 albedo, float walkability, float projectile, sampler2D fade_curve, vec2 min_max_walkability, bool fade_by_walkability, vec2 min_max_projectile_collision, bool fade_by_projectile_collision) {
	// TODO(port): SceneColliders (walkability / projectile grids) have no Godot source; values arrive as params.
	float w = fade_by_walkability ? poe_fit(walkability, min_max_walkability.x, min_max_walkability.y, 0.0, 1.0) : 1.0;
	float p = fade_by_projectile_collision ? poe_fit(projectile, min_max_projectile_collision.x, min_max_projectile_collision.y, 0.0, 1.0) : 1.0;
	albedo.w *= poe_curvetex(fade_curve, min(w, p));
}

// ---------------------------------------------------------------- chaintotrail
// @graph gpuparticles/render/groups/chaintotrail.fxgraph
// @stage VertexInit LocalTransform_Final WorldTransform VertexOutput
// @slot in particle_phase VertexParticlePhase
// @slot in particle_custom VertexCustomData
// @slot in render_emitter_phase VertexEmitterPhase
// @slot in particle_duration VertexParticleDuration
// LocalTransform_Final zeroes VertexParticlePosition and WorldTransform restores it: net read-only.
// @slot in particle_pos VertexParticlePosition
// @slot inout particle_rot VertexParticleRotation
// @slot inout particle_scale VertexParticleScale
// @slot inout vtx_uv VertexUV
// @slot out vtx_pos VertexPosition
// @slot out vtx_normal VertexNormal
// @slot out vtx_tangent VertexTangent
// @slot out vtx_binormal VertexBinormal
// @slot out vtx_trail_phase VertexTrailPhase
// @slot out vtx_trail_gradient VertexTrailGradient
// @slot out vtx_trail_width VertexTrailWidth
// @slot out vtx_trail_uv_ss VertexTrailUVStandingSquare
// @slot out vtx_trail_pivot VertexTrailPivot
// @engine camera_pos CameraPosition
// @engine em_seed EmitterSeed
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine node_id_hash NodeIDHash
// @engine group_member GroupMember
// @engine group_index GroupIndex
// @engine group_size GroupSize
// Neighbouring chain particles (ReadParticleGroupAtOffset -1 clamped, +1, +2):
// @engine group_prev_pos ParticleGroupPrevPosition
// @engine group_next_pos ParticleGroupNextPosition
// @engine group_next2_pos ParticleGroupNext2Position
// @engine group_next_scale ParticleGroupNextScale
// @engine group_next_rot ParticleGroupNextRotation
// @engine group_next_custom ParticleGroupNextCustomData
// @param spline_strength float 0.0 "Spline Strength"
// @param trail_width vec2 10.0,10.0 "Trail Width"
// @param trail_shape curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Trail Shape"
// @param size_over_life curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Size Over Life"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data,Timeline_Float_01,Timeline_Float_02,Timeline_Float_03,Timeline_Float_04,Timeline_Float_05,Timeline_Float_06} Particle_Duration "Lifetime Type"
// @param face_to_camera bool false "Face to Camera"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// TimelineFloat nodes (set by the effect timeline):
// @param timeline_01 float 0.0 "Timeline Float 01"
// @param timeline_02 float 0.0 "Timeline Float 02"
// @param timeline_03 float 0.0 "Timeline Float 03"
// @param timeline_04 float 0.0 "Timeline Float 04"
// @param timeline_05 float 0.0 "Timeline Float 05"
// @param timeline_06 float 0.0 "Timeline Float 06"
// @status unverified-partial
void poeg_chaintotrail_vs(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, vec3 particle_pos, inout vec4 particle_rot, inout vec3 particle_scale, inout vec2 vtx_uv, out vec3 vtx_pos, out vec3 vtx_normal, out vec4 vtx_tangent, out vec3 vtx_binormal, out float vtx_trail_phase, out float vtx_trail_gradient, out float vtx_trail_width, out vec2 vtx_trail_uv_ss, out vec3 vtx_trail_pivot, vec3 camera_pos, float em_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, float node_id_hash, uint group_member, uint group_index, uint group_size, vec3 group_prev_pos, vec3 group_next_pos, vec3 group_next2_pos, vec3 group_next_scale, vec4 group_next_rot, float group_next_custom, float spline_strength, vec2 trail_width, sampler2D trail_shape, sampler2D size_over_life, int lifetime_type, bool face_to_camera, float customdata_multiplier, float timeline_01, float timeline_02, float timeline_03, float timeline_04, float timeline_05, float timeline_06) {
	// TODO(port): neighbouring chain particles have no Godot source; they arrive as params.
	// ---- VertexInit
	vec2 uvs = clamp(vtx_uv, vec2(0.0), vec2(1.0));
	float phase = poe_divide(float(group_member) + uvs.y, max(1.0, float(group_size) - 1.0));
	vtx_uv = vec2(phase, uvs.x);
	vtx_trail_phase = phase;
	vtx_trail_gradient = phase;
	vec4 sx;
	vec4 sy;
	vec4 sz;
	poe_makehermitespline(group_prev_pos, particle_pos, group_next_pos, group_next2_pos, 1.0, sx, sy, sz);
	vec3 pivot = mix(mix(poe_samplehermitespline(sx, sy, sz, 0.0), poe_samplehermitespline(sx, sy, sz, 1.0), uvs.y), poe_samplehermitespline(sx, sy, sz, uvs.y), spline_strength);
	vtx_trail_pivot = pivot;
	float life = poep01_lifetime(poep01_lt(lifetime_type),
		vec4(particle_phase, em_phase, render_emitter_phase, poe_divide(particle_phase * particle_duration, emitter_particle_duration)),
		vec4(poe_divide(particle_custom, max(customdata_multiplier, 1e-4)), clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), timeline_01, timeline_02),
		vec4(timeline_03, timeline_04, timeline_05, timeline_06));
	float width_rand = mix(trail_width.x, trail_width.y, poe_hs(vec3(em_seed, node_id_hash, float(group_index))).y);
	float half_w = mix(particle_scale, group_next_scale, uvs.y).x * (width_rand * poe_curvetex(trail_shape, phase) * poe_curvetex(size_over_life, life)) * (uvs.x * 2.0 - 1.0);
	vtx_trail_width = half_w * 2.0;
	vtx_trail_uv_ss = vec2(poe_divide(mix(particle_custom, group_next_custom, uvs.y), 100.0), uvs.x);
	// ---- LocalTransform_Final (identity particle transform; the trail is built in world space)
	vec4 q0 = particle_rot;
	particle_rot = vec4(0.0, 0.0, 0.0, 1.0);
	particle_scale = vec3(1.0);
	// ---- WorldTransform
	vec4 qu = poe_quatslerp(q0, group_next_rot, uvs.y);
	vec3 d0 = poe_samplehermitesplinederivative(sx, sy, sz, 0.0);
	vec3 d1 = poe_samplehermitesplinederivative(sx, sy, sz, 1.0);
	vec3 du = poe_samplehermitesplinederivative(sx, sy, sz, uvs.y);
	vec3 t0 = poe_divide3(d0, vec3(max(length(d0), 1e-4)));
	vec3 t1 = poe_divide3(d1, vec3(max(length(d1), 1e-4)));
	vec3 tu = poe_divide3(du, vec3(max(length(du), 1e-4)));
	vec3 cam_dir = poe_divide3(camera_pos - pivot, vec3(max(length(camera_pos - pivot), 1e-4)));
	vec3 down0 = poe_rotatevecbyquat(vec3(0.0, 0.0, -1.0), q0);
	vec3 down1 = poe_rotatevecbyquat(vec3(0.0, 0.0, -1.0), group_next_rot);
	vec3 downu = poe_rotatevecbyquat(vec3(0.0, 0.0, -1.0), qu);
	vec3 b0 = abs(dot(down0, t0)) < 0.99 ? down0 : cross(t0, poe_rotatevecbyquat(vec3(1.0, 0.0, 0.0), q0));
	vec3 b1 = abs(dot(down1, t1)) < 0.99 ? down1 : cross(t1, poe_rotatevecbyquat(vec3(1.0, 0.0, 0.0), group_next_rot));
	vec3 bu = abs(dot(downu, tu)) < 0.99 ? downu : cross(tu, poe_rotatevecbyquat(vec3(1.0, 0.0, 0.0), qu));
	b0 = face_to_camera ? cam_dir : b0;
	b1 = face_to_camera ? cam_dir : b1;
	bu = face_to_camera ? cam_dir : bu;
	// "Binormal" / "Tangent" / "Normal" are PoE labels on these Lerp3 / SelectFloat3 nodes, not params.
	vec3 binormal = mix(mix(cross(b0, t0), cross(b1, t1), uvs.y), cross(bu, tu), spline_strength);
	vtx_pos = pivot - binormal * half_w;
	vec3 tangent = mix(mix(t0, t1, uvs.y), tu, spline_strength);
	vec3 nc = cross(tangent, binormal);
	vec3 n = poe_divide3(nc, vec3(max(length(nc), 1e-4)));
	// ---- VertexOutput
	vtx_normal = dot(camera_pos - vtx_pos, n) < 0.0 ? -n : n;
	vtx_tangent = vec4(tangent, 1.0);
	vtx_binormal = binormal;
}

// @graph gpuparticles/render/groups/chaintotrail.fxgraph
// @stage PixelInit
// @slot in vtx_trail_phase VertexTrailPhase
// @slot in vtx_trail_gradient VertexTrailGradient
// @slot in vtx_trail_width VertexTrailWidth
// @slot in vtx_trail_uv_ss VertexTrailUVStandingSquare
// @slot in vtx_trail_pivot VertexTrailPivot
// @slot out trail_phase TrailPhase
// @slot out trail_gradient TrailGradient
// @slot out trail_width TrailWidth
// @slot out trail_uv_ss TrailUVStandingSquare
// @slot out trail_pivot TrailPivot
// @status unverified-partial
void poeg_chaintotrail_ps(float vtx_trail_phase, float vtx_trail_gradient, float vtx_trail_width, vec2 vtx_trail_uv_ss, vec3 vtx_trail_pivot, out float trail_phase, out float trail_gradient, out float trail_width, out vec2 trail_uv_ss, out vec3 trail_pivot) {
	trail_phase = vtx_trail_phase;
	trail_gradient = vtx_trail_gradient;
	trail_width = vtx_trail_width;
	trail_uv_ss = vtx_trail_uv_ss;
	trail_pivot = vtx_trail_pivot;
	// PoE also ORs EnableNonOrthonormalTBN (engine macro NONORTHONORMAL_TBN, 0 here) into
	// ConnectionPixel; Godot has no such connection flag.
}

// ---------------------------------------------------------------- groupseed
// @graph gpuparticles/render/groups/groupseed.fxgraph
// @stage VertexInit
// @slot out random_seed RandomSeed
// Seed of the group's first particle (ReadParticleGroupAtIndex(0).seed):
// @engine group_leader_seed ParticleGroupLeaderSeed
// @status unverified-partial
void poeg_groupseed_vs(out float random_seed, float group_leader_seed) {
	// TODO(port): reading another particle has no Godot source; the leader's seed arrives as a param.
	random_seed = group_leader_seed;
}

// @graph gpuparticles/render/groups/groupseed.fxgraph
// @stage PixelInit
// @slot out random_seed RandomSeed
// @engine group_leader_seed ParticleGroupLeaderSeed
// @status unverified-partial
void poeg_groupseed_ps(out float random_seed, float group_leader_seed) {
	random_seed = group_leader_seed;
}

// ---------------------------------------------------------------- alpha_lifetime_contactfade
// @graph gpuparticles/render/lifetime/alpha_lifetime_contactfade.fxgraph
// @stage PixelInit PreLighting_Final
// @slot in particle_phase ParticlePhase
// @slot in particle_custom CustomData
// @slot in render_emitter_phase EmitterPhase
// @slot in particle_duration ParticleDuration
// @slot in world_pos WorldPosition
// @slot in view_pos ViewPosition
// @slot inout albedo AlbedoColor
// @engine em_phase EmitterPhase
// @engine emitter_particle_duration EmitterParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine camera_pos CameraPosition
// @engine camera_up CameraUp
// @engine depth_texture SceneDepth
// @engine screen_uv ScreenUV
// @engine inv_proj InvProjection
// @param distance_center_steepness vec2 0.0,0.0 "Distance Center & Steepness"
// Spline5 read without variance; curve y is 20: the Curve resource needs max_value >= 20.
// @param distance_over_lifetime curve 0.0,20.0,0.0,0.0;1.0,20.0,0.0,0.0 "Distance Over Lifetime"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param value_type bool false "Value Type"
// @param perspective_weighting vec2 1.0,1.0 "Perspective Weighting"
// Second "Lifetime Type" constant in the .fxgraph, connected to nothing:
// @param lifetime_type_2 int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified-partial
void poeg_alpha_lifetime_contactfade(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, vec3 world_pos, vec3 view_pos, inout vec4 albedo, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, vec3 camera_pos, vec3 camera_up, sampler2D depth_texture, vec2 screen_uv, mat4 inv_proj, vec2 distance_center_steepness, sampler2D distance_over_lifetime, int lifetime_type, bool value_type, vec2 perspective_weighting, int lifetime_type_2, float customdata_multiplier) {
	float life = poep01_lifetime(poep01_lt(lifetime_type),
		vec4(particle_phase, em_phase, render_emitter_phase, poe_divide(particle_phase * particle_duration, emitter_particle_duration)),
		vec4(poe_divide(particle_custom, max(customdata_multiplier, 1e-4)), clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0),
		vec4(0.0));
	// TODO(port): PoE DepthDistance discards the pixel when the gbuffer depth is negative (no scene
	// depth); Godot always has a depth value, so that path is not ported.
	float dd = poe_depth_distance_cm(depth_texture, screen_uv, inv_proj, view_pos);
	float d = poe_divide(dd, max(poe_curvetex(distance_over_lifetime, clamp(life, 0.0, 1.0)), 1e-4));
	float v = value_type ? 1.0 - d : d;
	float s = poe_ss(distance_center_steepness.x, distance_center_steepness.y, v);
	float w = poe_fit(dot(poe_normalize3(world_pos - camera_pos), camera_up), -1.0, 1.0, perspective_weighting.x, perspective_weighting.y);
	albedo.w *= clamp(s * w, 0.0, 1.0);
}

// ---------------------------------------------------------------- alpha_lifetime_mask (+ _prelight, _texturing)
// Shared body of the three alpha mask graphs (same nodes, different stage).
void poep01_alpha_lifetime_mask(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec4 albedo, float random_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D alpha_mask_curve, float alpha_mask_curve_variance, int lifetime_type, float erosion_intensity, float customdata_multiplier) {
	float life = poep01_lifetime(poep01_lt(lifetime_type),
		vec4(particle_phase, em_phase, render_emitter_phase, poe_divide(particle_phase * particle_duration, emitter_particle_duration)),
		vec4(poe_divide(particle_custom, max(customdata_multiplier, 1e-4)), clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0),
		vec4(0.0));
	float m = max(poe_samplespline5(alpha_mask_curve, alpha_mask_curve_variance, life, random_seed), 0.0);
	albedo.w = clamp(poe_erode(albedo.w, m, erosion_intensity), 0.0, 1.0);
}

// @graph gpuparticles/render/lifetime/alpha_lifetime_mask.fxgraph
// @stage PixelInit Texturing_Init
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
// @param alpha_mask_curve curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Alpha Mask Curve"
// @param alpha_mask_curve_variance float 0.0 "Alpha Mask Curve (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param erosion_intensity float 0.0 "Erosion Intensity"
// Second "Lifetime Type" constant in the .fxgraph, connected to nothing:
// @param lifetime_type_2 int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified
void poeg_alpha_lifetime_mask(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec4 albedo, float random_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D alpha_mask_curve, float alpha_mask_curve_variance, int lifetime_type, float erosion_intensity, int lifetime_type_2, float customdata_multiplier) {
	poep01_alpha_lifetime_mask(particle_phase, particle_custom, render_emitter_phase, particle_duration, albedo, random_seed, em_phase, emitter_particle_duration, emitter_time, emitter_duration, alpha_mask_curve, alpha_mask_curve_variance, lifetime_type, erosion_intensity, customdata_multiplier);
}

// @graph gpuparticles/render/lifetime/alpha_lifetime_mask_prelight.fxgraph
// @stage PixelInit PreLighting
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
// @param alpha_mask_curve curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Alpha Mask Curve"
// @param alpha_mask_curve_variance float 0.0 "Alpha Mask Curve (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param erosion_intensity float 0.0 "Erosion Intensity"
// Second "Lifetime Type" constant in the .fxgraph, connected to nothing:
// @param lifetime_type_2 int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified
void poeg_alpha_lifetime_mask_prelight(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec4 albedo, float random_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D alpha_mask_curve, float alpha_mask_curve_variance, int lifetime_type, float erosion_intensity, int lifetime_type_2, float customdata_multiplier) {
	poep01_alpha_lifetime_mask(particle_phase, particle_custom, render_emitter_phase, particle_duration, albedo, random_seed, em_phase, emitter_particle_duration, emitter_time, emitter_duration, alpha_mask_curve, alpha_mask_curve_variance, lifetime_type, erosion_intensity, customdata_multiplier);
}

// @graph gpuparticles/render/lifetime/alpha_lifetime_mask_texturing.fxgraph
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
// @param alpha_mask_curve curve 0.0,1.0,0.0,0.0;1.0,0.0,0.0,0.0 "Alpha Mask Curve"
// @param alpha_mask_curve_variance float 0.0 "Alpha Mask Curve (variance)"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param erosion_intensity float 0.0 "Erosion Intensity"
// Second "Lifetime Type" constant in the .fxgraph, connected to nothing:
// @param lifetime_type_2 int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified
void poeg_alpha_lifetime_mask_texturing(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec4 albedo, float random_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D alpha_mask_curve, float alpha_mask_curve_variance, int lifetime_type, float erosion_intensity, int lifetime_type_2, float customdata_multiplier) {
	poep01_alpha_lifetime_mask(particle_phase, particle_custom, render_emitter_phase, particle_duration, albedo, random_seed, em_phase, emitter_particle_duration, emitter_time, emitter_duration, alpha_mask_curve, alpha_mask_curve_variance, lifetime_type, erosion_intensity, customdata_multiplier);
}

// ---------------------------------------------------------------- color_lifetime_albedomulti_prelighting
// @graph gpuparticles/render/lifetime/color_lifetime_albedomulti_prelighting.fxgraph
// @stage PixelInit PreLighting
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
void poeg_color_lifetime_albedomulti_prelighting(float particle_phase, float particle_custom, float render_emitter_phase, float particle_duration, inout vec4 albedo, float random_seed, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration, sampler2D albedo_multiplier_curve, float albedo_multiplier_curve_variance, int lifetime_type, float erosion_intensity, int lifetime_type_2, float customdata_multiplier) {
	float life = poep01_lifetime(poep01_lt(lifetime_type),
		vec4(particle_phase, em_phase, render_emitter_phase, poe_divide(particle_phase * particle_duration, emitter_particle_duration)),
		vec4(poe_divide(particle_custom, max(customdata_multiplier, 1e-4)), clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0),
		vec4(0.0));
	float m = max(poe_samplespline5(albedo_multiplier_curve, albedo_multiplier_curve_variance, life, random_seed), 0.0);
	albedo.xyz = mix(albedo.xyz * m, clamp(albedo.xyz - vec3(1.0 - m), vec3(0.0), vec3(1.0)), erosion_intensity);
}

#endif // POEG_PARTICLES_01_INC
