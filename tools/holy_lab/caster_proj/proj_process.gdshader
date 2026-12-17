// LAB ONLY. One particles process shader for every emitter of the PoE2
// Twilight Order female caster's holy projectile IMPACT
// (light_proj_impact.pet, 7 GPU emitters). Written from the decoded *_U.mat
// update graphs and the vertex nodes of the *_R.mat render graphs. Notes:
// D:\poe2_study\notes\holy_proj_emitters.md.
//
// Every value is tagged:  PoE: (source)  INFERRED: (derived)  NOT IN SOURCE: (stand-in)
//
// Frames: Godot metres, +Y up. PoE cm, -Z up. A Godot point p is PoE
// (p.x, p.z, -p.y) * 100; a PoE vector w is Godot (w.x, -w.z, w.y).
// Positions are world space (local_coords off); the engine adds
// VELOCITY * DELTA after process().
//
// State (not the material contract):
//   USERDATA1 = (emitter time s, age s, life s, emitter phase at birth)
//   USERDATA2 = (SpawnDirection xyz Godot, particle seed)
// Output contract with the draw materials (CasterProjMaterials):
//   INSTANCE_CUSTOM (= CUSTOM) = (roll rad, particle phase 0..1, seed 0..1, 0)
//   COLOR = (1, 1, 1, vertex alpha curve)      (LifetimeData/VertexColour A)
//   TRANSFORM basis, by face_lock:
//     0 Camera              : camera-space local matrix (PoE local frame, quad in XY)
//                             x VertexParticleScale. Material billboards it.
//     1 Camera_Velocity,
//     2 Old_Camera_Velocity : col1 = world velocity dir * sy, col0/col2 = any
//                             perpendiculars * sx / sz. Material builds the
//                             camera-facing quad around col1.
//     3 Along, 4 Z          : full world basis (mesh particles).
shader_type particles;
render_mode disable_force;

#define POE_PARTICLES
#include "res://tools/water_lab/siren_orb/siren_common.gdshaderinc"

// --- emitter (set per emitter by caster_proj.gd)
uniform vec3 origin = vec3(0.0);            // emitter bone, world m
uniform float emit_span = 0.1;              // PoE: emitter_duration E (s)
uniform float burst = 1.0;                  // PoE: emit_burst / 100
uniform bool emit_once = true;              // PoE: emit_once
uniform vec2 life = vec2(0.25, 0.25);       // PoE: particle_duration min, max (s)
uniform float emitter_seed = 0.0;
uniform int live_count = 100000;           // PoE: particles_count, or this instance's Random pick

// --- SphereEmitter (PoE: gpuparticles/update/emitter/sphereemitter.fxgraph)
uniform int shape = 0;                      // 0 BonePointEmitter, 1 SphereEmitter
uniform float sphere_radius_cm = 0.0;       // PoE: Radius (cm)
uniform float sphere_filled = 0.0;          // PoE: Filled Emitter (0 = shell)

// --- physics (PoE: ObjectPreset + Collision + Gravity + Air behaviours)
uniform bool physics = false;
uniform float phys_size_cm = 0.0;           // PoE: ObjectPreset Size (cm), x SpawnScale
uniform float phys_density = 0.00129;       // INFERRED: ObjectPreset Material 4 = Air, g/cm^3
uniform float air_density = 1.29;           // INFERRED: AirDensity kg/m^3 (graph x 0.001 -> g/cm^3)
uniform float air_resistance = 0.47;        // INFERRED: AirResistance (sphere Cd); graph uses 0.5 x it
uniform float gravity_cm = 981.0;           // INFERRED: Gravity behaviour, cm/s^2
uniform bool collision = false;             // PoE: Collision behaviour present
uniform float ground_y = 0.0;               // NOT IN SOURCE: lab ground plane (m)

// --- CustomWindAlong (PoE: .../wind/customwindalong.fxgraph)
uniform bool along_on = false;
uniform float along_cone = 0.0;             // PoE: Cone Size (rad)
uniform vec4 along_t = vec4(0.0, 1.0, 1.0, 1.0);
uniform vec4 along_v = vec4(0.0);           // PoE: Wind Velocity (cm/s)
uniform vec4 along_k = vec4(0.0, 0.0, -1.0, -1.0);

// --- WindVelocityMultiplier #1 (after CustomWindAlong)
uniform bool wvm1_on = false;
uniform vec2 wvm1_vm = vec2(1.0);           // PoE: Velocity Multiplier
uniform vec4 wvm1_t = vec4(0.0, 1.0, 1.0, 1.0);
uniform vec4 wvm1_v = vec4(1.0);            // PoE: Over-Life Multiplier (A)
uniform vec4 wvm1_k = vec4(0.0, 0.0, -1.0, -1.0);

// --- CustomWindTurbulence A, B (PoE: .../wind/customwindturbulence.fxgraph)
uniform bool turb1_on = false;
uniform vec4 turb1_t = vec4(0.0, 1.0, 1.0, 1.0);
uniform vec4 turb1_v = vec4(1.0);           // PoE: Dampening Over Life
uniform vec4 turb1_k = vec4(0.0, 0.0, -1.0, -1.0);
uniform float turb1_var = 0.0;              // PoE: Dampening variance
uniform vec2 turb1_freq = vec2(1.0);        // PoE: Turbulence Frequency
uniform vec3 turb1_scroll = vec3(0.0);      // PoE: Turbulence Scrolling (PoE frame / s)
uniform vec2 turb1_vel = vec2(0.0);         // PoE: Turbulence Velocity (cm/s)
uniform bool turb2_on = false;
uniform vec4 turb2_t = vec4(0.0, 1.0, 1.0, 1.0);
uniform vec4 turb2_v = vec4(1.0);
uniform vec4 turb2_k = vec4(0.0, 0.0, -1.0, -1.0);
uniform float turb2_var = 0.0;
uniform vec2 turb2_freq = vec2(1.0);
uniform vec3 turb2_scroll = vec3(0.0);
uniform vec2 turb2_vel = vec2(0.0);

// --- WindVelocityMultiplier #2 (after the turbulences)
uniform bool wvm2_on = false;
uniform vec2 wvm2_vm = vec2(1.0);
uniform vec4 wvm2_t = vec4(0.0, 1.0, 1.0, 1.0);
uniform vec4 wvm2_v = vec4(1.0);
uniform vec4 wvm2_k = vec4(0.0, 0.0, -1.0, -1.0);

// --- EmitScale (PoE: gpuparticles/update/emitscale.fxgraph), over the EMITTER phase
uniform vec2 emit_scale = vec2(1.0);        // keys at t 0 and 1
uniform vec2 emit_scale_k = vec2(0.0);      // key types 0 L, 1 F, 2 S
uniform float emit_scale_var = 0.0;         // additive (r - 0.5) * 2 * var

// --- render-graph vertex nodes, evaluated here
// Scale_OverLife: VertexParticleScale *= lerp(range.x, range.y, h) * max(curve(phase), 0)
uniform vec4 scale_t = vec4(0.0, 1.0, 1.0, 1.0);
uniform vec4 scale_v = vec4(1.0);
uniform vec4 scale_k = vec4(0.0, 0.0, -1.0, -1.0);
uniform vec2 scale_range = vec2(1.0);
// VelocityScale_XYZ: f = saturate((|v| - min) / (max - min)), value = mix(at_min, at_max, f)
uniform bool vel_scale_on = false;
uniform vec2 vel_scale_x = vec2(1.0);       // (at max speed, at min speed)
uniform vec2 vel_scale_y = vec2(1.0);
uniform vec2 vel_scale_speed = vec2(1.0, 0.0); // (max, min) m/s
// Rotate_Local nodes, in graph order (PoE local frame, radians):
// quat = (RotY(lerp y, h.y) * RotX(lerp x, h.z)) * Rot about -Z(lerp z, h.x)
uniform bool rl1_on = false;
uniform vec3 rl1_min = vec3(0.0);
uniform vec3 rl1_max = vec3(0.0);
uniform bool rl2_on = false;
uniform vec3 rl2_min = vec3(0.0);
uniform vec3 rl2_max = vec3(0.0);
// MeshParticle_RandomScale: p' = lerp(p, p * lerp(range.x, range.y, n), axis)
uniform bool rs_on = false;
uniform vec3 rs_axis = vec3(0.0);
uniform vec2 rs_range = vec2(1.0);
// Vertex alpha over life (LifetimeData_to_VertexColor ch3 / VertexColour A)
uniform vec4 alpha_t = vec4(0.0, 1.0, 1.0, 1.0);
uniform vec4 alpha_v = vec4(1.0);
uniform vec4 alpha_k = vec4(0.0, 0.0, -1.0, -1.0);
uniform int face_lock = 0;                  // 0 Camera, 1 Camera_Velocity, 2 Old_Camera_Velocity, 3 Along, 4 Z
// Mesh unit -> metres. Meshes are built in metres at PoE size: 1.0.
// Quads: GenerateQuadVertex is +-0.5; INFERRED 1 cm per unit -> 0.01.
uniform float mesh_unit = 1.0;

// ---------------------------------------------------------------- noise
// PoE PerlinNoise31 (stable PCG hash gradients), siren_common's port.
float perlin31(vec3 p) {
	return siren_perlin3(p);
}

vec3 to_poe_cm(vec3 p) {
	return vec3(p.x, p.z, -p.y) * 100.0;
}

vec3 poe_dir_to_godot(vec3 w) {
	return vec3(w.x, -w.z, w.y);
}

vec3 godot_dir_to_poe(vec3 g) {
	return vec3(g.x, g.z, -g.y);
}

// PoE -> Godot change of basis: columns are the images of PoE x, y, z.
const mat3 P = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 0.0, 1.0), vec3(0.0, -1.0, 0.0));

// NOT IN SOURCE: NodeIDHash / Hash33Stable seeds; one independent stream per
// (particle seed, node key) instead.
float rnd(float seed, float k) {
	return siren_hash13(vec3(seed * 97.13 + emitter_seed * 31.7, k * 13.7, seed * 3.1 + k));
}

// ---------------------------------------------------------------- quaternions
// PoE include/quaternions.hlsl, verbatim maths.
vec4 quat_mul(vec4 q0, vec4 q1) {
	return vec4(q1.xyz * q0.w + q0.xyz * q1.w + cross(q0.xyz, q1.xyz), q0.w * q1.w - dot(q0.xyz, q1.xyz));
}
vec3 rotate_vec(vec3 v, vec4 q) {
	return quat_mul(quat_mul(q, vec4(v, 0.0)), vec4(-q.xyz, q.w)).xyz;
}
vec4 make_quat(vec3 axis, float angle) {
	float s = sin(angle * 0.5);
	float c = cos(angle * 0.5);
	float l = length(axis);
	return l < 1e-4 ? vec4(0.0, 0.0, 0.0, 1.0) : vec4(axis * s / l, c);
}
vec4 half_quat(vec4 dq) {
	dq.w += length(dq);
	float l = length(dq);
	return l > 1e-7 ? dq / l : vec4(1.0, 0.0, 0.0, 0.0);
}
vec4 quat_from_two_vecs(vec3 from, vec3 to) {
	return half_quat(vec4(cross(from, to), dot(from, to)));
}
mat3 quat_to_mat(vec4 q) {
	return mat3(rotate_vec(vec3(1.0, 0.0, 0.0), q), rotate_vec(vec3(0.0, 1.0, 0.0), q),
			rotate_vec(vec3(0.0, 0.0, 1.0), q));
}

// PoE gpuparticles.ffx:3129 RandomDirectionInCone (PoE frame).
vec3 random_direction_in_cone(vec3 direction, float cone_size, vec2 seed) {
	float cone = clamp(cone_size, 0.0, 6.28318530718);
	float sigma = clamp(seed.x, 0.0, 1.0) * 6.28318530718;
	float alpha = clamp(seed.y, 0.0, 1.0) * cone;
	vec3 sigma_axis = normalize(direction);
	vec3 alpha_axis = vec3(1.0, 0.0, 0.0);
	if (abs(dot(alpha_axis, sigma_axis)) + 1e-3 > 1.0) {
		alpha_axis = vec3(0.0, 1.0, 0.0);
	}
	alpha_axis = cross(sigma_axis, cross(alpha_axis, sigma_axis));
	vec4 total = quat_mul(make_quat(sigma_axis, sigma), make_quat(alpha_axis, alpha));
	return length(direction) < 1e-4 ? vec3(0.0) : rotate_vec(direction, total);
}

// Rotate_Local quaternion (folded graph), PoE local frame.
vec4 rotate_local_quat(vec3 mn, vec3 mx, float seed, float k) {
	vec3 h = vec3(rnd(seed, k), rnd(seed, k + 1.0), rnd(seed, k + 2.0));
	vec4 qy = make_quat(vec3(0.0, 1.0, 0.0), mix(mn.y, mx.y, h.y));
	vec4 qx = make_quat(vec3(1.0, 0.0, 0.0), mix(mn.x, mx.x, h.z));
	vec4 qz = make_quat(vec3(0.0, 0.0, -1.0), mix(mn.z, mx.z, h.x));
	return quat_mul(quat_mul(qy, qx), qz);
}

// SampleSpline5 variance: + (r - 0.5) * 2 * variance (utilitynodes.ffx).
float curve_var(vec4 t, vec4 v, vec4 k, float x, float r, float var) {
	return siren_curve4k(t, v, k, x) + (r - 0.5) * 2.0 * var;
}

float life_of(float seed) {
	return mix(life.x, life.y, rnd(seed, 1.0));   // PoE: lerp(min, max, seed)
}

// Spawn at emitter time `et`: position, SpawnDirection, life, emitter phase.
void birth(float seed, float et, out vec3 pos, out vec3 sdir, out float li, out float ephase) {
	ephase = emit_span > 0.0 ? clamp(et / emit_span, 0.0, 1.0) : 0.0;
	vec3 p_cm = vec3(0.0);
	if (shape == 1) {
		// PoE sphereemitter.fxgraph folded: azimuth tau*h (Cone 1), z = 2(h - 0.5),
		// ring radius sqrt(1 - z^2), radius R * cbrt(lerp((1 - filled)^3, 1, h)).
		float az = rnd(seed, 2.0);
		float z = 2.0 * (rnd(seed, 3.0) - 0.5);
		float s = sqrt(clamp(1.0 - z * z, 0.0, 1.0));
		float f = 1.0 - clamp(sphere_filled, 0.0, 1.0);
		float rf = pow(mix(f * f * f, 1.0, rnd(seed, 4.0)), 0.33333334);
		p_cm = vec3(cos(6.2831853 * az) * s, sin(6.2831853 * az) * s, z) * rf * max(sphere_radius_cm, 0.0);
	}
	vec3 p = poe_dir_to_godot(p_cm) * 0.01;
	pos = origin + p;
	// SpawnDirection = normalize(spawn - emitter translation) (sphere emitter;
	// EmitDirectionTarget_Local "Away" with zero offsets gives the same;
	// BonePointEmitter: 0). No EmitVelocity node in any of the 7 graphs: v0 = 0.
	sdir = length(p) > 1e-7 ? normalize(p) : vec3(0.0);
	li = max(life_of(seed), 1e-3);
}

void start() {
	// Godot forbids return in start(); inactive slots skip birth below.
	ACTIVE = int(INDEX) < live_count;
	float seed = siren_hash13(vec3(float(INDEX) * 1.618, float(RANDOM_SEED % 9973u) * 0.37, 7.7));
	float li = life_of(seed);
	// PoE GPU emitter: first spawn uniform in [0, min(life, E) * (1 - burst)].
	float delay = rnd(seed, 20.0) * min(li, emit_span) * (1.0 - clamp(burst, 0.0, 1.0));
	USERDATA1 = vec4(0.0, -delay, li, 0.0);
	USERDATA2 = vec4(0.0, 0.0, 0.0, seed);
	CUSTOM = vec4(0.0, 0.0, seed, 0.0);
	VELOCITY = vec3(0.0);
	COLOR = vec4(1.0, 1.0, 1.0, 0.0);
	TRANSFORM = mat4(vec4(0.0), vec4(0.0), vec4(0.0), vec4(origin, 1.0));
	if (ACTIVE && delay <= 0.0) {
		vec3 p = vec3(0.0); vec3 sd = vec3(0.0); float l = 0.0; float ep = 0.0;   // age stays 0
		birth(seed, 0.0, p, sd, l, ep);
		TRANSFORM[3].xyz = p;
		USERDATA1.zw = vec2(l, ep);
		USERDATA2.xyz = sd;
	}
}

void process() {
	USERDATA1.x += DELTA;
	float et = USERDATA1.x;
	float prev_age = USERDATA1.y;
	USERDATA1.y += DELTA;
	vec3 pos = TRANSFORM[3].xyz;
	float seed = USERDATA2.w;
	bool live = true;   // Godot bans early exit in process(); the tail runs only while live
	if (USERDATA1.y < 0.0) {
		VELOCITY = vec3(0.0);
		TRANSFORM = mat4(vec4(0.0), vec4(0.0), vec4(0.0), vec4(origin, 1.0));
		COLOR.a = 0.0;
		live = false;
	} else if (prev_age < 0.0) {
		// spawned inside this frame; age keeps the overshoot
		vec3 sd = vec3(0.0); float l = 0.0; float ep = 0.0;
		birth(seed, et - USERDATA1.y, pos, sd, l, ep);
		USERDATA1.zw = vec2(l, ep);
		USERDATA2.xyz = sd;
		VELOCITY = vec3(0.0);
	} else if (USERDATA1.y > USERDATA1.z) {
		// Slot respawns only while not emit_once and the emitter time is inside E.
		if (!emit_once && et < emit_span) {
			USERDATA1.y -= USERDATA1.z;
			seed = fract(seed * 7.31 + 0.6180339);
			vec3 sd = vec3(0.0); float l = 0.0; float ep = 0.0;
			birth(seed, et, pos, sd, l, ep);
			USERDATA1.zw = vec2(l, ep);
			USERDATA2.xyz = sd;
			VELOCITY = vec3(0.0);
		} else {
			ACTIVE = false;
			live = false;
		}
	}
	if (live) {
	float t = clamp(USERDATA1.y / USERDATA1.z, 0.0, 1.0);   // ParticlePhase
	vec3 sdir_g = USERDATA2.xyz;
	vec3 along_p = godot_dir_to_poe(sdir_g);                 // AlongDirection = SpawnDirection (spawn.fxgraph)

	// SpawnScale: EmitScale over the emitter phase at birth, additive variance.
	float spawn_scale = max(siren_curve4k(vec4(0.0, 1.0, 1.0, 1.0), vec4(emit_scale, emit_scale.y, emit_scale.y),
			vec4(emit_scale_k, -1.0, -1.0), USERDATA1.w) + (rnd(seed, 40.0) - 0.5) * 2.0 * emit_scale_var, 0.0);

	if (physics) {
		// ---- wind, PoE frame cm/s, nodes in graph order
		vec3 wind = vec3(0.0);
		if (along_on) {
			float wv = curve_var(along_t, along_v, along_k, t, rnd(seed, 50.0), 0.0);
			// Seed Hash33Stable(emitter seed, particle seed, NodeIDHash + HashUInt11(phase index)):
			// constant per particle life.
			vec2 cs = vec2(rnd(seed, 51.0), rnd(seed, 52.0));
			wind += random_direction_in_cone(along_p * wv, along_cone, cs);
		}
		if (wvm1_on) {
			wind *= mix(wvm1_vm.x, wvm1_vm.y, rnd(seed, 53.0)) * siren_curve4k(wvm1_t, wvm1_v, wvm1_k, t);
		}
		vec3 pos_cm = to_poe_cm(pos);
		if (turb1_on) {
			vec3 h = vec3(rnd(seed, 60.0), rnd(seed, 61.0), rnd(seed, 62.0));
			// Offset Method 2 = no offset. Time() is the global clock.
			vec3 q = pos_cm * 0.005 * mix(turb1_freq.x, turb1_freq.y, h.x) + turb1_scroll * TIME;
			vec3 n = vec3(perlin31(q + vec3(9.0, -2.0, 0.7)), perlin31(q + vec3(-0.3, 7.0, -3.0)),
					perlin31(q + vec3(-4.0, 2.0, 8.0))) - 0.5;
			float damp = clamp(curve_var(turb1_t, turb1_v, turb1_k, t, h.y, turb1_var), 0.0, 1.0);
			wind += n * 2.0 * mix(turb1_vel.x, turb1_vel.y, h.z) * damp;   // Axis 1, Over Group 1
		}
		if (turb2_on) {
			vec3 h = vec3(rnd(seed, 63.0), rnd(seed, 64.0), rnd(seed, 65.0));
			vec3 q = pos_cm * 0.005 * mix(turb2_freq.x, turb2_freq.y, h.x) + turb2_scroll * TIME;
			vec3 n = vec3(perlin31(q + vec3(9.0, -2.0, 0.7)), perlin31(q + vec3(-0.3, 7.0, -3.0)),
					perlin31(q + vec3(-4.0, 2.0, 8.0))) - 0.5;
			float damp = clamp(curve_var(turb2_t, turb2_v, turb2_k, t, h.y, turb2_var), 0.0, 1.0);
			wind += n * 2.0 * mix(turb2_vel.x, turb2_vel.y, h.z) * damp;
		}
		if (wvm2_on) {
			wind *= mix(wvm2_vm.x, wvm2_vm.y, rnd(seed, 54.0)) * siren_curve4k(wvm2_t, wvm2_v, wvm2_k, t);
		}

		// ---- Gravity behaviour with buoyancy: a = g * (1 - V * rho_air * 0.001 / m)
		float r_cm = phys_size_cm * spawn_scale * 0.5;          // Size = ObjectPreset Size x UniformScale
		float vol = 4.0 / 3.0 * 3.14159265 * r_cm * r_cm * r_cm;
		float inv_mass = 1.0 / max(vol * phys_density, 1e-12);
		float rho = air_density * 0.001;
		vec3 vel_cm = godot_dir_to_poe(VELOCITY) * 100.0;
		vel_cm += vec3(0.0, 0.0, gravity_cm) * (1.0 - vol * rho * inv_mass) * DELTA;   // PoE +Z is down
		// ---- Air: dv = saturate(|w - v| * rho * pi r^2 * 0.5 Cd / m * dt) * (w - v)
		vec3 rel = wind - vel_cm;
		float k = length(rel) * rho * (3.14159265 * r_cm * r_cm * 0.5 * air_resistance) * inv_mass;
		vec3 dv = clamp(k * DELTA, 0.0, 1.0) * rel;   // INFERRED: FrameFrac = 1
		vel_cm += dv;
		pos += poe_dir_to_godot(dv * DELTA) * 0.01;
		VELOCITY = poe_dir_to_godot(vel_cm) * 0.01;
		if (collision && pos.y < ground_y) {
			// NOT IN SOURCE: bounciness/friction; lab clamps to the ground plane.
			pos.y = ground_y;
			VELOCITY.y = max(VELOCITY.y, 0.0);
		}
	}

	// ---- render vertex nodes
	float vps = spawn_scale * mix(scale_range.x, scale_range.y, rnd(seed, 70.0))
			* max(siren_curve4k(scale_t, scale_v, scale_k, t), 0.0);
	vec2 vs = vec2(1.0);
	if (vel_scale_on) {
		float sp = length(VELOCITY);
		float f = clamp((sp - vel_scale_speed.y) / max(vel_scale_speed.x - vel_scale_speed.y, 1e-4), 0.0, 1.0);
		vs = vec2(mix(vel_scale_x.y, vel_scale_x.x, f), mix(vel_scale_y.y, vel_scale_y.x, f));
	}
	// Local vertex chain (PoE local frame): Rotate_Local #1, #2, then RandomScale.
	vec4 q = vec4(0.0, 0.0, 0.0, 1.0);
	float roll = 0.0;
	if (rl1_on) {
		q = rotate_local_quat(rl1_min, rl1_max, seed, 80.0);
		roll += mix(rl1_min.z, rl1_max.z, rnd(seed, 80.0));
	}
	if (rl2_on) {
		q = quat_mul(rotate_local_quat(rl2_min, rl2_max, seed, 83.0), q);
		roll += mix(rl2_min.z, rl2_max.z, rnd(seed, 83.0));
	}
	mat3 local = quat_to_mat(q);
	if (rs_on) {
		// MeshParticle_RandomScale: per-axis x lerp(1, lerp(min, max, n), axis).
		float n = rnd(seed, 90.0);
		vec3 s = mix(vec3(1.0), vec3(mix(rs_range.x, rs_range.y, n)), rs_axis);
		local = mat3(vec3(s.x, 0.0, 0.0), vec3(0.0, s.y, 0.0), vec3(0.0, 0.0, s.z)) * local;
	}
	local = local * mat3(vec3(vs.x, 0.0, 0.0), vec3(0.0, vs.y, 0.0), vec3(0.0, 0.0, 1.0));
	float sz = vps * mesh_unit;
	mat3 b;
	if (face_lock == 3 || face_lock == 4) {
		vec4 face = vec4(0.0, 0.0, 0.0, 1.0);
		if (face_lock == 3) {
			// face_along.fxgraph: QuatFromTwoVecs(rotate((0,0,-1), rot), AlongDir) * rot, rot = identity.
			if (length(along_p) > 1e-6) face = quat_from_two_vecs(vec3(0.0, 0.0, -1.0), along_p);
		} else {
			// face_z_along: QuatFromTwoVecs((1,0,0), cross((0,0,-1), along)), (1,0,0) when near zero.
			vec3 c = cross(vec3(0.0, 0.0, -1.0), along_p);
			face = quat_from_two_vecs(vec3(1.0, 0.0, 0.0), length(c) > 1e-4 ? c : vec3(1.0, 0.0, 0.0));
		}
		// Godot mesh vertex -> PoE local -> chain -> face -> Godot world.
		b = P * quat_to_mat(face) * local * transpose(P) * sz;
	} else if (face_lock == 1 || face_lock == 2) {
		vec3 vdir = length(VELOCITY) > 1e-6 ? normalize(VELOCITY) : vec3(0.0, 1.0, 0.0);
		vec3 ref = abs(vdir.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
		vec3 x = normalize(cross(ref, vdir));
		vec3 z = cross(x, vdir);
		b = mat3(x * length(local[0]), vdir * length(local[1]), z * length(local[2])) * sz;
	} else {
		b = local * sz;   // camera-space; material billboards
	}
	TRANSFORM = mat4(vec4(b[0], 0.0), vec4(b[1], 0.0), vec4(b[2], 0.0), vec4(pos, 1.0));
	COLOR = vec4(1.0, 1.0, 1.0, siren_curve4k(alpha_t, alpha_v, alpha_k, t));
	CUSTOM = vec4(roll, t, seed, 0.0);
	USERDATA2.w = seed;
	}
}
