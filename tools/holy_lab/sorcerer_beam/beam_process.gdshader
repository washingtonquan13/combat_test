// One particles process shader for every emitter of the Twilight Order
// Sorcerer holy fire beam (PoE2 Act 4). Each emitter gets its own
// ShaderMaterial; sorcerer_beam.gd fills the uniforms from the .pet emitter
// and its *_update.mat / *_render.mat graphs
// (D:\poe2_study\notes\holy_beam_emitters.md).
//
// Output contract (read by the draw materials of materials.gd):
//   COLOR          rgb, a: the render material's Colour / LifetimeData curves
//                  at the particle's life phase (1 when the material has none)
//   CUSTOM (= INSTANCE_CUSTOM in the draw shader)
//                  x  sprite roll (rad): EmitRotateRandom, else 0
//                  y  normalized age 0..1 (PoE particle phase)
//                  z  random seed 0..1, per particle
//                  w  group member / (group size - 1) for grouped emitters
//                     (Loop_Ribbons, 32 per group: the ribbon's chain
//                     coordinate), else 0
//   TRANSFORM      world; basis columns are the particle's PoE axes in
//                  Godot world, each times its size in metres:
//                    col0 = PoE +X, col1 = PoE -Z (PoE up), col2 = PoE +Y.
//                  For face-velocity emitters col2 is the velocity direction
//                  (stretch axis) and col0/col1 are an arbitrary
//                  perpendicular pair; the material billboards around col2.
//                  Unborn / dead particles have a zero basis and COLOR.a 0.
//
// Internal state:
//   USERDATA1 = (birth time on the emitter clock s, age s, life s, alive)
//   USERDATA2 = (seed, cycle, emitter phase at birth, emit scale)
//   USERDATA3 = (OffsetLocal rot x, y, z rad, -)
//   USERDATA4 = (last velocity direction xyz, -)
//
// Frames: Godot metres, +Y up. PoE is cm with -Z up and -Y forward:
// a PoE vector w is Godot FROM_POE * w = (w.x, -w.z, w.y).
// Positions are world space (local_coords off); velocity integration is
// done here (disable_velocity), so all motion follows DELTA.
shader_type particles;
render_mode disable_force, disable_velocity;

#define POE_PARTICLES
#include "res://tools/water_lab/siren_orb/siren_common.gdshaderinc"

// PoE -> Godot axes (columns): (x, y, z) -> (x, -z, y).
const mat3 FROM_POE = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 0.0, 1.0), vec3(0.0, -1.0, 0.0));

// --- emitter frame (the .ast rig bones the pet is attached to)
uniform vec3 e_origin = vec3(0.0);        // bone 0 (root), world m
uniform vec3 e_bone1 = vec3(0.0, 1.0, 0.0); // bone 1 (aux_*), world m
uniform mat3 e_basis = mat3(1.0);         // rig rotation: Godot world <- Godot local
uniform float fx_scale = 1.0;             // NOT IN SOURCE: object FX scale; 1

// --- timing (PoE .pet spawn block)
uniform float clock = 0.0;                // controller clock (s)
uniform float e_start = 0.0;              // clock when the pet was created
uniform float stop_clock = 1e9;           // clock when the pet was stopped (1e9 = running)
uniform float start_delay = 0.0;          // interval min_start / max_start (s)
uniform float emit_span = 1.0;            // emitter_duration (s)
uniform float burst = 0.0;                // emit_burst / 100 (fixed-count emitters)
uniform bool pool = false;                // is_continuous
uniform vec2 life = vec2(1.0);            // particle_duration min, max (s)
uniform float pps = 0.0;                  // particles_per_second (0 = fixed count)
uniform float pps_var = 0.0;              // PPS variance (sampled once per instance, INFERRED)
uniform float slots = 1.0;                // particle slots per group (amount / group)
uniform int group = 1;                    // group size (particles per emission)
uniform bool infinite = false;            // InfiniteParticles: phase held at 0.5 while emitting
uniform float usod = 1.0;                 // UpdateSpeedOnDeath: age rate after stop
uniform float emitter_seed = 0.0;         // per emitter instance

// --- spawn shape (PoE cm)
// 0 BonePointEmitter, 1 SphereEmitter, 2 CircleEmitter, 3 BoneLineEmitter,
// 4 EmitDistributionBetweenBones (group members spread bone 0 -> bone 1)
uniform int shape = 0;
uniform float radius = 0.0;               // cm
uniform float filled = 0.0;               // Filled Emitter 0..1
// EmitterOffsetLocal (fixed values here)
uniform vec3 eo_offset = vec3(0.0);       // cm, emitter frame, not rotated by eo_rot
uniform vec3 eo_rot = vec3(0.0);          // rad
// OffsetLocal: per-axis uniform ranges
uniform bool ol_on = false;
uniform vec3 ol_off_min = vec3(0.0);      // cm
uniform vec3 ol_off_max = vec3(0.0);
uniform vec3 ol_rot_min = vec3(0.0);      // rad
uniform vec3 ol_rot_max = vec3(0.0);
uniform bool ol_rotate = false;           // "Rotate Offset"

// --- initial velocity (PoE cm/s). Curves are over the emitter phase at birth.
uniform bool vl_on = false;               // EmitVelocityLocalXYZ / VelocityLocal Y
uniform vec4 c_vl_t = vec4(0.0, 1.0, 0.0, 0.0);
uniform vec4 c_vl_v = vec4(0.0);
uniform vec4 c_vl_k = vec4(0.0, 0.0, -1.0, -1.0);
uniform float vl_var = 0.0;
uniform bool vw_on = false;               // EmitVelocityWorldXYZ Z
uniform vec4 c_vw_t = vec4(0.0, 1.0, 0.0, 0.0);
uniform vec4 c_vw_v = vec4(0.0);
uniform vec4 c_vw_k = vec4(0.0, 0.0, -1.0, -1.0);
uniform float vw_var = 0.0;
uniform vec2 vel_random = vec2(0.0);      // EmitVelocityRandom mean, var

// --- physics (PoE cm, g)
uniform float phys_mass = 0.0;            // g at scale 1 (EmitMassSize, else water sphere of 100 cm)
uniform bool air = false;                 // Air behaviour
uniform bool magnet = false;              // Magnetism (to bone 0)
uniform float mag_strength = 0.0;
uniform float mag_fd = 10.0;              // Falloff Distance (cm)
uniform float mag_falloff = 1.0;
uniform bool turb = false;                // CustomWindTurbulence (feeds Air only)
uniform vec2 turb_freq = vec2(1.0);
uniform vec3 turb_scroll = vec3(0.0);     // PoE frame, per s
uniform vec2 turb_vel = vec2(500.0);      // cm/s
uniform vec3 turb_axis = vec3(1.0);
uniform int turb_rand = 0;                // Randomness Type: 0 particle, 1 emitter, 2 group
uniform vec4 c_tg_t = vec4(0.0, 1.0, 0.0, 0.0); // Over Group Multiplier
uniform vec4 c_tg_v = vec4(1.0);
uniform vec4 c_tg_k = vec4(0.0, 0.0, -1.0, -1.0);

// --- size (scale 1 = mesh as built in metres; sprites are 1 m quads)
uniform vec4 c_es_t = vec4(0.0, 1.0, 0.0, 0.0); // EmitScale over the emitter phase
uniform vec4 c_es_v = vec4(1.0);
uniform vec4 c_es_k = vec4(0.0, 0.0, -1.0, -1.0);
uniform float es_var = 0.0;
uniform vec3 emit_xyz = vec3(1.0);        // EmitScaleXYZ (PoE axes)
uniform bool ls_on = false;               // render Scale / Scale_OverLife: range x curve(phase)
uniform vec2 ls_range = vec2(1.0);
uniform vec4 c_ls_t = vec4(0.0, 1.0, 0.0, 0.0);
uniform vec4 c_ls_v = vec4(1.0);
uniform vec4 c_ls_k = vec4(0.0, 0.0, -1.0, -1.0);
uniform bool xyz_on = false;              // render ScaleXYZ over life (PoE axes)
uniform vec4 c_sx_t = vec4(0.0, 1.0, 0.0, 0.0);
uniform vec4 c_sx_v = vec4(1.0);
uniform vec4 c_sx_k = vec4(0.0, 0.0, -1.0, -1.0);
uniform vec4 c_sy_t = vec4(0.0, 1.0, 0.0, 0.0);
uniform vec4 c_sy_v = vec4(1.0);
uniform vec4 c_sy_k = vec4(0.0, 0.0, -1.0, -1.0);
uniform vec4 c_sz_t = vec4(0.0, 1.0, 0.0, 0.0);
uniform vec4 c_sz_v = vec4(1.0);
uniform vec4 c_sz_k = vec4(0.0, 0.0, -1.0, -1.0);
uniform vec3 xyz_var = vec3(0.0);
uniform bool vs_on = false;               // render ScaleXYZ_Velocity (legacy)
uniform vec2 vs_x = vec2(1.0);            // Scale X (value pair)
uniform vec2 vs_y = vec2(1.0);
uniform vec2 vs_z = vec2(1.0);
uniform vec2 vs_vel = vec2(0.0);          // Velocity (Max & Min), cm/s
uniform vec4 c_vd_t = vec4(0.0, 1.0, 0.0, 0.0); // Dampen Curve over life
uniform vec4 c_vd_v = vec4(1.0);
uniform vec4 c_vd_k = vec4(0.0, 0.0, -1.0, -1.0);
uniform float vd_var = 0.0;
uniform vec3 flip = vec3(0.0);            // Flip X/Y/Z (1 = may flip)

// --- orientation
uniform bool face_vel = false;            // RotationFaceVelocity / Old_Camera_Velocity
uniform bool rot_random = false;          // EmitRotateRandom -> CUSTOM.x
uniform vec3 ro_mask = vec3(0.0);         // MeshParticle_RandomOrientation axes
uniform vec3 rot_axis = vec3(0.0, -1.0, 0.0); // RotationOverTime_Override axis (PoE)
uniform float rot_speed = 0.0;            // rad/s (0 = off)

// --- colour over life
uniform bool rgb_on = false;
uniform vec4 c_rgb_t = vec4(0.0, 1.0, 0.0, 0.0);
uniform vec4 c_rgb_v = vec4(1.0);
uniform vec4 c_rgb_k = vec4(0.0, 0.0, -1.0, -1.0);
uniform vec4 c_a_t = vec4(0.0, 1.0, 0.0, 0.0);
uniform vec4 c_a_v = vec4(1.0);
uniform vec4 c_a_k = vec4(0.0, 0.0, -1.0, -1.0);

// ---------------------------------------------------------------- helpers
// Per-particle random numbers (lab hash, as the Siren port; not PoE's).
float rnd(float seed, float k) {
	return siren_hash13(vec3(seed * 97.13, k * 13.7, seed * 3.1 + k));
}

float var_pm(float seed, float k) {
	return rnd(seed, k) * 2.0 - 1.0;
}

vec3 rnd_dir(float seed, float k) {
	float z = rnd(seed, k) * 2.0 - 1.0;
	float a = rnd(seed, k + 1.0) * 6.2831853;
	float s = sqrt(max(1.0 - z * z, 0.0));
	return vec3(s * cos(a), s * sin(a), z);
}

// Right-handed rotation about a unit axis (PoE frame).
mat3 rot_axis_angle(vec3 axis, float a) {
	vec3 n = normalize(axis);
	float c = cos(a), s = sin(a), t = 1.0 - c;
	return mat3(
		vec3(t * n.x * n.x + c, t * n.x * n.y + s * n.z, t * n.x * n.z - s * n.y),
		vec3(t * n.x * n.y - s * n.z, t * n.y * n.y + c, t * n.y * n.z + s * n.x),
		vec3(t * n.x * n.z + s * n.y, t * n.y * n.z - s * n.x, t * n.z * n.z + c));
}

// PoE: OffsetLocal / EmitterOffsetLocal rotation q = Qy(ry) * Qx(rx) * Q(-Z)(rz).
mat3 offset_rot(vec3 r) {
	return rot_axis_angle(vec3(0.0, 1.0, 0.0), r.y) * rot_axis_angle(vec3(1.0, 0.0, 0.0), r.x)
			* rot_axis_angle(vec3(0.0, 0.0, -1.0), r.z);
}

float curve(vec4 t, vec4 v, vec4 k, float x) {
	return siren_curve4k(t, v, k, x);
}

float emitter_time() {
	return clock - e_start;
}

// PPS of this emitter instance.
float pps_inst() {
	return max(pps + pps_var * (siren_hash13(vec3(emitter_seed * 71.3, 3.3, 9.1)) * 2.0 - 1.0), 1e-3);
}

// Seed of slot `slot`'s cycle `k` (shared by a group's members).
float cycle_seed(float slot, float k) {
	return siren_hash13(vec3(slot * 1.618 + emitter_seed * 31.7, k * 0.7311 + 0.5, 7.7 + emitter_seed));
}

float life_of(float gseed) {
	return max(mix(life.x, life.y, rnd(gseed, 1.0)), 1e-3);
}

// Birth time (emitter clock) of cycle k, given the previous birth and life.
float birth_time(float slot, float k, float prev_birth, float prev_life) {
	if (pps > 0.0) {
		// PPS: slot i is born at start + i / pps, then every slots / pps.
		return start_delay + (slot + k * slots) / pps_inst();
	}
	if (k < 0.5) {
		// Fixed count: first birth uniform in [0, min(life, E) * (1 - burst)];
		// continuous: [0, life * (1 - burst)] (burst on pools INFERRED).
		float gs = cycle_seed(slot, 0.0);
		float li = life_of(gs);
		float w = pool ? li : min(li, emit_span);
		return start_delay + rnd(gs, 2.0) * w * (1.0 - burst);
	}
	// Re-roll at death.
	return prev_birth + prev_life;
}

bool birth_allowed(float tb) {
	if (tb >= stop_clock - e_start) {
		return false;
	}
	return pool || (tb - start_delay) < emit_span;
}

float emitter_phase(float tb) {
	float x = (tb - start_delay) / max(emit_span, 1e-4);
	// INFERRED: continuous emitters wrap their phase, others clamp.
	return pool ? fract(x) : clamp(x, 0.0, 1.0);
}

vec3 to_poe_cm(vec3 p) {
	return vec3(p.x, p.z, -p.y) * 100.0;
}

// ---------------------------------------------------------------- birth
void birth(uint idx, float tb, float gseed, inout vec4 u1, inout vec4 u2, inout vec4 u3,
		inout vec4 u4, out vec3 pos, out vec3 vel) {
	float member = float(idx % uint(group));
	float s = group > 1 ? siren_hash13(vec3(gseed * 53.1, member * 1.37 + 0.25, 4.4)) : gseed;
	float li = life_of(gseed);
	float ph = emitter_phase(tb);
	u1 = vec4(tb, emitter_time() - tb, li, 1.0);
	// PoE: EmitScale over the emitter phase, legacy +-var (uniform, INFERRED).
	float es = max(curve(c_es_t, c_es_v, c_es_k, ph) + es_var * var_pm(s, 40.0), 0.0);
	u2 = vec4(s, u2.y, ph, es);
	// Emitter frame: rig * EmitterOffsetLocal rotation.
	mat3 rg = e_basis * FROM_POE;
	mat3 rf = rg * offset_rot(eo_rot);
	vec3 base = e_origin + rg * (eo_offset * 0.01 * fx_scale);
	// Shape, PoE cm in the emitter frame.
	vec3 p = vec3(0.0);
	if (shape == 1) {
		// SphereEmitter; filled fraction INFERRED: r = R * mix(1, cbrt(h), filled).
		p = rnd_dir(s, 3.0) * radius * mix(1.0, pow(rnd(s, 5.0), 1.0 / 3.0), filled);
	} else if (shape == 2) {
		// CircleEmitter in the emitter XY plane; filled INFERRED as sphere.
		float a = rnd(s, 3.0) * 6.2831853;
		p = vec3(cos(a), sin(a), 0.0) * radius * mix(1.0, sqrt(rnd(s, 5.0)), filled);
	}
	vec3 world = base + rf * (p * 0.01 * fx_scale);
	if (shape == 3) {
		// BoneLineEmitter: uniform point on bone 0 -> bone 1 (INFERRED).
		world = mix(e_origin, e_bone1, rnd(s, 6.0));
	} else if (shape == 4) {
		// EmitDistributionBetweenBones: member i of n at i / (n - 1).
		world = mix(e_origin, e_bone1, member / max(float(group) - 1.0, 1.0));
	}
	// OffsetLocal: per-axis ranges; the offset is rotated by q only with
	// Rotate Offset; the spawn rotation is always multiplied by q (PoE).
	vec3 r = vec3(0.0);
	if (ol_on) {
		vec3 o = mix(ol_off_min, ol_off_max, vec3(rnd(s, 11.0), rnd(s, 12.0), rnd(s, 13.0)));
		r = mix(ol_rot_min, ol_rot_max, vec3(rnd(s, 14.0), rnd(s, 15.0), rnd(s, 16.0)));
		if (ol_rotate) {
			o = offset_rot(r) * o;
		}
		world += rf * (o * 0.01 * fx_scale);
	}
	u3 = vec4(r, 0.0);
	pos = world;
	// Velocity, PoE cm/s.
	vec3 v = vec3(0.0);
	if (vl_on) {
		// EmitVelocityLocalXYZ: rotated by the emitter rotation.
		float vy = curve(c_vl_t, c_vl_v, c_vl_k, ph) + vl_var * var_pm(s, 20.0);
		v += rf * vec3(0.0, vy, 0.0);
	}
	if (vw_on) {
		// EmitVelocityWorldXYZ: world frame, not rotated.
		float vz = curve(c_vw_t, c_vw_v, c_vw_k, ph) + vw_var * var_pm(s, 21.0);
		v += FROM_POE * vec3(0.0, 0.0, vz);
	}
	if (vel_random.x != 0.0 || vel_random.y != 0.0) {
		v += FROM_POE * (rnd_dir(s, 22.0) * (vel_random.x + vel_random.y * var_pm(s, 24.0)));
	}
	vel = v * 0.01 * fx_scale;
	u4 = vec4(length(vel) > 1e-6 ? normalize(vel) : rf * vec3(0.0, -1.0, 0.0), 0.0);
}

// ---------------------------------------------------------------- stages
void start() {
	USERDATA1 = vec4(0.0, 0.0, 1.0, 0.0);
	USERDATA2 = vec4(0.0, 0.0, 0.0, 0.0);
	USERDATA3 = vec4(0.0);
	USERDATA4 = vec4(0.0, 1.0, 0.0, 0.0);
	VELOCITY = vec3(0.0);
	TRANSFORM = mat4(vec4(0.0), vec4(0.0), vec4(0.0), vec4(e_origin, 1.0));
	COLOR = vec4(0.0);
	CUSTOM = vec4(0.0);
}

void process() {
	vec4 u1 = USERDATA1;
	vec4 u2 = USERDATA2;
	vec4 u3 = USERDATA3;
	vec4 u4 = USERDATA4;
	vec3 pos = TRANSFORM[3].xyz;
	vec3 vel = VELOCITY;
	float slot = float(INDEX / uint(group));
	float member = float(INDEX % uint(group));
	float et = emitter_time();
	bool stopped = clock >= stop_clock;
	// Age: UpdateSpeedOnDeath speeds it up once the pet stops;
	// InfiniteParticles holds the phase at 0.5 while the pet emits.
	if (u1.w > 0.5) {
		if (infinite && !stopped) {
			u1.y = 0.5 * u1.z;
		} else {
			u1.y += DELTA * (stopped ? usod : 1.0);
		}
		if (u1.y >= u1.z) {
			u1.w = 0.0;
			u2.y += 1.0;
		}
	}
	if (u1.w < 0.5) {
		float k = u2.y;
		float prev_life = u1.z;
		float tb = birth_time(slot, k, u1.x, prev_life);
		if (birth_allowed(tb) && et >= tb) {
			birth(INDEX, tb, cycle_seed(slot, k), u1, u2, u3, u4, pos, vel);
		} else if (!birth_allowed(tb)) {
			u1.w = -1.0;   // finished for good
		}
	}
	if (u1.w < 0.5) {
		USERDATA1 = u1;
		USERDATA2 = u2;
		TRANSFORM = mat4(vec4(0.0), vec4(0.0), vec4(0.0), vec4(pos, 1.0));
		COLOR = vec4(0.0);
	} else {   // Godot bans early exit in process()
	float s = u2.x;
	float ph = clamp(u1.y / u1.z, 0.0, 1.0);
	float es = u2.w * fx_scale;
	vec3 sc = vec3(es) * emit_xyz;
	// --- physics (integrate.fxgraph: Acceleration = Force * InverseMass)
	float inv_mass = phys_mass > 0.0 ? 1.0 / (phys_mass * max(u2.w * u2.w * u2.w * emit_xyz.x * emit_xyz.y * emit_xyz.z, 1e-9)) : 0.0;
	if (magnet) {
		// PoE Magnetism to bone 0 (Bone Lerp 0), always active:
		// F = dir * 100 * S * FD^2 / max(d^2 * 2 * tau * Falloff + FD^2, eps)
		vec3 to = e_origin - pos;
		float d = length(to) * 100.0;
		float f = 100.0 * mag_strength * mag_fd * mag_fd
				/ max(d * d * 2.0 * 6.2831853 * mag_falloff + mag_fd * mag_fd, 1e-6);
		vec3 dir = d > 1e-4 ? to / (d * 0.01) : vec3(0.0);
		vel += dir * f * inv_mass * 0.01 * DELTA;
	}
	if (air) {
		vec3 wind = vec3(0.0);
		if (turb) {
			// PoE CustomWindTurbulence (wind velocity, used by Air only).
			float hs = turb_rand == 1 ? emitter_seed : (turb_rand == 2 ? slot + emitter_seed : s);
			float fr = mix(turb_freq.x, turb_freq.y, rnd(hs, 70.0));
			vec3 off = poe_hs(vec3(0.0, emitter_seed, hs)) * 100.0;
			vec3 q = to_poe_cm(pos) * 0.005 * fr + turb_scroll * clock + off;
			vec3 w = vec3(siren_perlin3(q + vec3(9.0, -2.0, 0.7)),
					siren_perlin3(q + vec3(-0.3, 7.0, -3.0)),
					siren_perlin3(q + vec3(-4.0, 2.0, 8.0))) - 0.5;
			w *= 2.0 * mix(turb_vel.x, turb_vel.y, rnd(hs, 71.0)) * turb_axis;
			float gpos = member / max(float(group) - 1.0, 1.0);
			w *= curve(c_tg_t, c_tg_v, c_tg_k, gpos);
			wind = FROM_POE * w * 0.01;
		}
		// PoE Air: k = sat(|w - v| * rho * pi (size/2)^2 * 0.5 Cd * invMass * dt),
		// rho 0.00129 g/cm^3, Cd 0.47, size = ObjectPreset 100 cm * scale.
		vec3 rel = wind - vel;
		float sz_cm = 100.0 * u2.w;
		float k = clamp(length(rel) * 100.0 * 0.00129 * 3.14159265 * (sz_cm * 0.5) * (sz_cm * 0.5)
				* 0.235 * inv_mass * DELTA, 0.0, 1.0);
		vel += k * rel;
		pos += k * rel * DELTA;
	}
	pos += vel * DELTA;
	if (length(vel) > 1e-5) {
		u4.xyz = normalize(vel);
	}
	// --- size
	if (ls_on) {
		sc *= mix(ls_range.x, ls_range.y, rnd(s, 50.0)) * max(curve(c_ls_t, c_ls_v, c_ls_k, ph), 0.0);
	}
	if (xyz_on) {
		sc *= max(vec3(curve(c_sx_t, c_sx_v, c_sx_k, ph) + xyz_var.x * var_pm(s, 51.0),
				curve(c_sy_t, c_sy_v, c_sy_k, ph) + xyz_var.y * var_pm(s, 52.0),
				curve(c_sz_t, c_sz_v, c_sz_k, ph) + xyz_var.z * var_pm(s, 53.0)), vec3(0.0));
	}
	if (vs_on) {
		// PoE ScaleXYZ_Velocity: t = sat((|v| - min) / (max - min) * damp).
		float damp = curve(c_vd_t, c_vd_v, c_vd_k, ph) + vd_var * var_pm(s, 54.0);
		float span = vs_vel.x - vs_vel.y;
		float t = span < 1e-5 ? 0.0 : clamp((length(vel) * 100.0 - vs_vel.y) / span * damp, 0.0, 1.0);
		sc *= vec3(mix(vs_x.x, vs_x.y, t), mix(vs_y.x, vs_y.y, t), mix(vs_z.x, vs_z.y, t));
	}
	sc *= mix(vec3(1.0), vec3(-1.0), step(0.5, flip * vec3(rnd(s, 55.0), rnd(s, 56.0), rnd(s, 57.0))));
	// --- orientation
	mat3 basis;
	if (face_vel) {
		vec3 y = normalize(u4.xyz);
		vec3 ref = abs(y.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
		vec3 x = normalize(cross(y, ref));
		vec3 up = cross(y, x);
		basis = mat3(x * sc.x, up * sc.z, y * sc.y);
	} else {
		mat3 r = e_basis * FROM_POE * offset_rot(eo_rot) * offset_rot(u3.xyz);
		// RandomOrientation: mask * rand * 2 pi per PoE axis, Rz Ry Rx (order INFERRED).
		vec3 ra = ro_mask * vec3(rnd(s, 60.0), rnd(s, 61.0), rnd(s, 62.0)) * 6.2831853;
		r = r * rot_axis_angle(vec3(0.0, 0.0, 1.0), ra.z) * rot_axis_angle(vec3(0.0, 1.0, 0.0), ra.y)
				* rot_axis_angle(vec3(1.0, 0.0, 0.0), ra.x);
		if (rot_speed != 0.0) {
			r = r * rot_axis_angle(rot_axis, rot_speed * u1.y);
		}
		// Particle basis = R * diag(scale) * FROM_POE^T  (columns: X, -Z, Y).
		basis = r * mat3(vec3(sc.x, 0.0, 0.0), vec3(0.0, sc.y, 0.0), vec3(0.0, 0.0, sc.z)) * transpose(FROM_POE);
	}
	TRANSFORM = mat4(vec4(basis[0], 0.0), vec4(basis[1], 0.0), vec4(basis[2], 0.0), vec4(pos, 1.0));
	VELOCITY = vel;
	vec3 rgb = rgb_on ? vec3(curve(c_rgb_t, c_rgb_v, c_rgb_k, ph)) : vec3(1.0);
	COLOR = vec4(rgb, curve(c_a_t, c_a_v, c_a_k, ph));
	CUSTOM = vec4(rot_random ? rnd(s, 63.0) * 6.2831853 : 0.0, ph, s,
			group > 1 ? member / (float(group) - 1.0) : 0.0);
	USERDATA1 = u1;
	USERDATA2 = u2;
	USERDATA3 = u3;
	USERDATA4 = u4;
	}
}
