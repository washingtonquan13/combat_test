// One particles process shader for every Siren orb emitter. Each emitter
// gets its own ShaderMaterial with the PoE emitter's values in these
// uniforms (cm and cm/s converted to metres by the controller, except the
// physics size/mass which stay in PoE cm / g).
//
// Spawning follows the PoE GPU emitter: each of the `count` slots first
// spawns at a uniform time in [0, min(life_i, E) * (1 - burst)] (pool:
// [0, life_i]), and at the end of a life re-rolls a new particle while the
// emitter is continuous (pool_on) or the emitter time is still inside E.
//   CUSTOM    = (age s, life s, seed, birth fraction over the emitter span)
//   USERDATA1 = (emitter time s, -, -, -)
//   USERDATA2 = (spawn direction xyz, -) for rot_mode 4
//   COLOR.a   = the material's alpha-over-life curve
// Positions are world space (local_coords off); the engine adds
// VELOCITY * DELTA after process(), so everything follows the delta clock.
// Frames: Godot metres, +Y up. PoE is cm with -Z up: a Godot point p is
// PoE (p.x, p.z, -p.y) * 100 and a PoE vector w is Godot (w.x, -w.z, w.y).
shader_type particles;
render_mode disable_force;

#define POE_PARTICLES
#include "res://tools/water_lab/siren_orb/siren_common.gdshaderinc"

// --- where and when
uniform vec3 origin = vec3(0.0);          // emitter bone, world (m)
uniform vec3 axis_dir = vec3(0.0, 1.0, 0.0); // EmitVelocityAlong direction
uniform float fx_scale = 1.0;             // ActorVisual FX scale of the object
uniform float emit_span = 0.0;            // E (s), the emitter duration
uniform float burst = 0.0;                // emit_burst / 100
uniform bool emit_once = false;           // emit_once slots never re-roll (matches PoE source)
uniform bool pool = false;                // is_continuous
uniform bool pool_on = true;
uniform vec2 life = vec2(1.0, 1.0);       // particle_duration min, max (s)
uniform float count = 1.0;                // particle count (group falloff)
uniform float emitter_seed = 0.0;         // per emitter instance (curl offset)
uniform float clock = 0.0;                // kept for the controller; unused
uniform bool lock_to_origin = false;      // pet 'lock translation': rides the bone
uniform bool carry_origin = false; // pet lock_translation with own motion: moves by the bone's per-frame step
uniform vec3 origin_step = vec3(0.0);   // bone travel since last frame (m)

// --- emission shape
// 0 point, 1 sphere surface, 2 filled sphere, 3 filled circle (ground),
// 4 circle whose radius goes radius.x -> radius.y over the span
uniform int shape = 0;
uniform vec2 radius = vec2(0.0);          // start, end over span (m)
uniform float radius_var = 0.0;
uniform bool radius_from_bone = false;    // BoneSphereEmitter
uniform float bone_radius = 1.0;
uniform vec2 offset_y = vec2(0.0);        // OffsetLocal Z range (m), local up

// --- initial velocity
uniform vec2 speed_along = vec2(0.0);     // mean, var (m/s) along axis_dir
uniform float cone = 0.0;                 // full cone angle (rad); polar = rnd * cone
uniform vec2 speed_normal = vec2(0.0);    // along the emission normal
uniform vec2 world_up = vec2(0.0);        // EmitVelocityWorldXYZ up mean, var

// --- physics (PoE units: cm, g)
uniform float gravity = 0.0;              // m/s^2 down
uniform vec3 custom_gravity = vec3(0.0);  // m/s^2
uniform float phys_size = 0.0;            // ObjectPreset SpawnSize (cm); 0 = no Air behaviour
uniform float phys_mass = 0.0;            // SpawnMass (g); 0 = water sphere of phys_size
uniform float phys_scale = 1.0;           // UniformScale on the physics size (legacy Scale; FX scale not included)
uniform float mass_mult = 1.0;            // EmitMassMultiplier

// --- winds (m/s, Godot frame)
uniform vec2 wind_up = vec2(0.0);         // CustomWindWorldXYZ up, start/end of life
uniform vec2 wind_up_k = vec2(0.0);       // key types of the two keys (0 L, 1 F, 2 S)
uniform float wind_up_var = 0.0;
uniform vec2 wind_along = vec2(0.0);      // CustomWindAlong, start/end of life
uniform vec2 wind_along_k = vec2(0.0);
uniform float wind_along_var = 0.0;
uniform bool wind_along_spawn = false;    // AlongDirection = SpawnDirection (per particle) instead of axis_dir
uniform vec3 attract_target = vec3(0.0);  // world point
uniform float attract_speed = 0.0;        // CustomWindAttraction strength (m/s)
uniform float attract_var = 0.0;          // additive variance (m/s)
uniform float attract_falloff = 1.0;      // over-group multiplier at the last index
uniform float attract_field = 5.0;        // FieldSize (m); zone 1 -> 0 over it
uniform float turbulence = 0.0;           // CustomWindTurbulence amplitude (m/s)
uniform float turb_freq = 1.0;            // x 0.005 per cm
uniform vec3 turb_scroll = vec3(0.0, 0.0, 1.0); // PoE frame, per second
uniform vec2 curl_damp = vec2(0.0);       // CurlNoise_Wind Damp over life (start, end)
uniform float curl_amp = 6.5;             // CurlNoise_Wind 650 cm/s
uniform bool ground_kill = false;
uniform float ground_y = 0.0;

// --- size and orientation
uniform vec2 emit_scale = vec2(1.0);      // over the emitter span
uniform float emit_scale_var = 0.0;
uniform float size = 1.0;                 // mesh scale (m per unit)
uniform float size_var = 0.0;             // legacy: added to the curve; mult: S = size * (1 +- var)
uniform bool size_var_mult = false;       // Scale_OverLife (multiplicative) instead of legacy Scale
uniform vec4 scale_t = vec4(0.0, 0.33, 0.66, 1.0);
uniform vec4 scale_k = vec4(0.0);          // key types: 0 L, 1 F, 2 S, -1 unused
uniform vec4 scale_v = vec4(1.0);
uniform vec2 scale_x = vec2(1.0);         // axis scale over life
uniform vec2 scale_y = vec2(1.0);         // (Godot Y = PoE Z, the mesh up)
uniform vec2 scale_z = vec2(1.0);
uniform vec2 emit_scale_y = vec2(1.0);    // EmitScale Z over the span
uniform float scale_y_var = 0.0;
uniform vec4 alpha_t = vec4(0.0, 0.1, 0.9, 1.0);
uniform vec4 alpha_k = vec4(0.0);          // key types: 0 L, 1 F, 2 S, -1 unused
uniform vec4 alpha_v = vec4(0.0, 1.0, 1.0, 0.0);
uniform int rot_mode = 0;                 // 0 none, 1 random yaw, 2 random xyz, 3 Y along velocity, 4 Y along spawn direction
// Fixed mesh rotation (radians, Godot X/Y/Z) applied in the mesh's own frame
// before rot_mode. PoE legacy rotation_offset / rotation_offset_max (degrees);
// CpuParticles::EmitterRotationOffset GP:4736-4757 builds it from per-axis quats.
uniform vec3 rot_offset = vec3(0.0);
// VelocityScale_XYZ, Godot axes (PoE X -> X, PoE Y -> Z, PoE Z -> Y):
// factor = mix(min, max, f) * mix(rand.x, rand.y, hash),
// f = saturate((|v| - speed.y) / (speed.x - speed.y)).
uniform vec2 vel_scale_x = vec2(1.0);     // (at max speed, at min speed)
uniform vec2 vel_scale_y = vec2(1.0);
uniform vec2 vel_scale_z = vec2(1.0);
uniform vec2 vel_scale_speed = vec2(5.0, 0.0); // (max, min) m/s
uniform vec2 vel_rand_x = vec2(1.0);
uniform vec2 vel_rand_y = vec2(1.0);
uniform vec2 vel_rand_z = vec2(1.0);

// ---------------------------------------------------------------- noise
// PCG 3D hash (hash33UintPcg) and the float conversion.
uvec3 proc_pcg3(uvec3 v) {
	v = v * uvec3(1664525u) + uvec3(1013904223u);
	v.x += v.y * v.z;
	v.y += v.z * v.x;
	v.z += v.x * v.y;
	v = v ^ (v >> uvec3(16u));
	v.x += v.y * v.z;
	v.y += v.z * v.x;
	v.z += v.x * v.y;
	return v;
}

// HashUToF: (x >> 9) / 2^23, as siren_common.
vec3 proc_u2f(uvec3 h) {
	return vec3(h >> uvec3(9u)) * (1.0 / 8388608.0);
}

vec3 proc_hash33(vec3 c) {
	ivec3 i = ivec3(c);
	return proc_u2f(proc_pcg3(uvec3(uint(i.x), uint(i.y), uint(i.z))));
}

float proc_grad_dot(vec3 c, vec3 d) {
	vec3 g = normalize(proc_hash33(c) - 0.5 + vec3(1e-6));
	return dot(d, g);
}

// GetPerlinNoise3: gradient noise, cubic fade, remapped to 0..1.
float proc_perlin(vec3 p) {
	vec3 i = floor(p);
	vec3 f = p - i;
	vec3 w = f * f * (3.0 - 2.0 * f);
	float n000 = proc_grad_dot(i, f);
	float n100 = proc_grad_dot(i + vec3(1, 0, 0), f - vec3(1, 0, 0));
	float n010 = proc_grad_dot(i + vec3(0, 1, 0), f - vec3(0, 1, 0));
	float n110 = proc_grad_dot(i + vec3(1, 1, 0), f - vec3(1, 1, 0));
	float n001 = proc_grad_dot(i + vec3(0, 0, 1), f - vec3(0, 0, 1));
	float n101 = proc_grad_dot(i + vec3(1, 0, 1), f - vec3(1, 0, 1));
	float n011 = proc_grad_dot(i + vec3(0, 1, 1), f - vec3(0, 1, 1));
	float n111 = proc_grad_dot(i + vec3(1, 1, 1), f - vec3(1, 1, 1));
	float n = mix(mix(mix(n000, n100, w.x), mix(n010, n110, w.x), w.y),
			mix(mix(n001, n101, w.x), mix(n011, n111, w.x), w.y), w.z);
	return n / 0.8660254 * 0.5 + 0.5;
}

// vnoise31: value noise from the PCG hash, smoothstep fade.
// INFERRED: which hash component; .x used.
float proc_vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = p - i;
	vec3 w = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(proc_hash33(i).x, proc_hash33(i + vec3(1, 0, 0)).x, w.x),
			mix(proc_hash33(i + vec3(0, 1, 0)).x, proc_hash33(i + vec3(1, 1, 0)).x, w.x), w.y);
	float b = mix(mix(proc_hash33(i + vec3(0, 0, 1)).x, proc_hash33(i + vec3(1, 0, 1)).x, w.x),
			mix(proc_hash33(i + vec3(0, 1, 1)).x, proc_hash33(i + vec3(1, 1, 1)).x, w.x), w.y);
	return mix(a, b, w.z);
}

vec3 proc_to_poe_cm(vec3 p) {
	return vec3(p.x, p.z, -p.y) * 100.0;
}

vec3 proc_from_poe(vec3 w) {
	return vec3(w.x, -w.z, w.y);
}

// ---------------------------------------------------------------- helpers
float rnd(float seed, float k) {
	return siren_hash13(vec3(seed * 97.13, k * 13.7, seed * 3.1 + k));
}

vec3 rnd_dir(float seed, float k) {
	float z = rnd(seed, k) * 2.0 - 1.0;
	float a = rnd(seed, k + 1.0) * 6.2831853;
	float s = sqrt(1.0 - z * z);
	return vec3(s * cos(a), z, s * sin(a));
}

mat3 basis_from_y(vec3 y) {
	y = normalize(y);
	vec3 ref = abs(y.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
	vec3 x = normalize(cross(ref, y));
	vec3 z = cross(x, y);
	return mat3(x, y, z);
}

mat3 rot_y(float a) {
	float c = cos(a), s = sin(a);
	return mat3(vec3(c, 0.0, -s), vec3(0.0, 1.0, 0.0), vec3(s, 0.0, c));
}

mat3 rot_xyz(vec3 a) {
	float cx = cos(a.x), sx = sin(a.x), cy = cos(a.y), sy = sin(a.y), cz = cos(a.z), sz = sin(a.z);
	mat3 rx = mat3(vec3(1, 0, 0), vec3(0, cx, sx), vec3(0, -sx, cx));
	mat3 ry = mat3(vec3(cy, 0, -sy), vec3(0, 1, 0), vec3(sy, 0, cy));
	mat3 rz = mat3(vec3(cz, sz, 0), vec3(-sz, cz, 0), vec3(0, 0, 1));
	return rz * ry * rx;
}

float life_of(float seed) {
	return max(0.01, mix(life.x, life.y, rnd(seed, 1.0)));
}

// Spawn scale of this particle (EmitScale over the span, additive var).
float emit_scale_of(float seed, float frac) {
	return max(mix(emit_scale.x, emit_scale.y, frac) + (rnd(seed, 40.0) * 2.0 - 1.0) * emit_scale_var, 0.0);
}

// Birth: place the particle at the emitter as it is now and give it its
// starting velocity. Writes velocity, position and CUSTOM.
void birth(inout vec4 custom, inout vec3 vel, inout vec3 pos, out vec3 spawn_dir, float frac) {
	float seed = custom.z;
	custom.y = life_of(seed);
	custom.w = frac;
	float r_base = radius_from_bone ? bone_radius : mix(radius.x, radius.y, frac) * fx_scale;
	float r = max(r_base + (rnd(seed, 2.0) * 2.0 - 1.0) * radius_var * fx_scale, 0.0);
	vec3 n = vec3(0.0, 1.0, 0.0);
	vec3 p = vec3(0.0);
	if (shape == 1) {
		n = rnd_dir(seed, 3.0);
		p = n * r;
	} else if (shape == 2) {
		n = rnd_dir(seed, 3.0);
		p = n * r * pow(rnd(seed, 5.0), 1.0 / 3.0);
	} else if (shape == 3 || shape == 4) {
		float a = rnd(seed, 3.0) * 6.2831853;
		vec3 d = vec3(cos(a), 0.0, sin(a));
		p = d * r * sqrt(rnd(seed, 5.0));
		n = d;
	}
	p.y += mix(offset_y.x, offset_y.y, rnd(seed, 6.0)) * fx_scale;
	pos = origin + p;
	// Along: polar angle uniform in [0, cone] around axis_dir, azimuth uniform.
	vec3 dir = normalize(axis_dir);
	if (cone > 0.0) {
		float pa = rnd(seed, 7.0) * cone;
		float az = rnd(seed, 8.0) * 6.2831853;
		dir = basis_from_y(axis_dir) * vec3(sin(pa) * cos(az), cos(pa), sin(pa) * sin(az));
	}
	float sa = speed_along.x + (rnd(seed, 9.0) * 2.0 - 1.0) * speed_along.y;
	float sn = speed_normal.x + (rnd(seed, 10.0) * 2.0 - 1.0) * speed_normal.y;
	float su = world_up.x + (rnd(seed, 11.0) * 2.0 - 1.0) * world_up.y;
	vel = (dir * sa + n * sn + vec3(0.0, su, 0.0)) * fx_scale;
	// SpawnDirection = normalize(spawn position - emitter origin), captured at spawn.
	spawn_dir = wind_along_spawn && length(p) > 1e-6 ? normalize(p) : n;
}

void start() {
	float seed = siren_hash13(vec3(float(INDEX) * 1.618, float(RANDOM_SEED % 9973u) * 0.37, 7.7));
	CUSTOM = vec4(0.0, 0.0, seed, 0.0);
	USERDATA1 = vec4(0.0);
	USERDATA2 = vec4(0.0, 1.0, 0.0, 0.0);
	float li = life_of(seed);
	float delay = pool ? rnd(seed, 20.0) * li
			: rnd(seed, 20.0) * min(li, emit_span) * (1.0 - clamp(burst, 0.0, 1.0));
	CUSTOM.x = -delay;
	VELOCITY = vec3(0.0);
	COLOR = vec4(1.0, 1.0, 1.0, 0.0);
	TRANSFORM = mat4(vec4(0.0), vec4(0.0), vec4(0.0), vec4(origin, 1.0));
	if (delay <= 0.0) {
		vec3 v; vec3 p; vec3 sd;
		birth(CUSTOM, v, p, sd, 0.0);
		VELOCITY = v;
		TRANSFORM[3].xyz = p;
		USERDATA2.xyz = sd;
	}
}

void process() {
	USERDATA1.x += DELTA;
	float et = USERDATA1.x;
	float span_frac = emit_span > 0.0 ? clamp(et / emit_span, 0.0, 1.0) : 0.0;
	CUSTOM.x += DELTA;
	vec3 pos = TRANSFORM[3].xyz;
	if (CUSTOM.x < 0.0) {
		// Not spawned yet: park hidden at the emitter.
		VELOCITY = vec3(0.0);
		TRANSFORM = mat4(vec4(0.0), vec4(0.0), vec4(0.0), vec4(origin, 1.0));
		COLOR.a = 0.0;
	} else {
		if (CUSTOM.y <= 0.0) {
			vec3 v; vec3 sd;
			birth(CUSTOM, v, pos, sd, span_frac);
			VELOCITY = v;
			USERDATA2.xyz = sd;
		} else if (CUSTOM.x > CUSTOM.y) {
			bool again = pool ? pool_on : (!emit_once && et < emit_span);
			if (again) {
				CUSTOM.x -= CUSTOM.y;
				CUSTOM.z = fract(CUSTOM.z * 7.31 + 0.6180339);
				vec3 v; vec3 sd;
				birth(CUSTOM, v, pos, sd, span_frac);
				VELOCITY = v;
				USERDATA2.xyz = sd;
			} else {
				ACTIVE = false;
			}
		}
		float seed = CUSTOM.z;
		float t = clamp(CUSTOM.x / max(CUSTOM.y, 1e-4), 0.0, 1.0);
		float es = emit_scale_of(seed, CUSTOM.w);

		// Wind (m/s, Godot frame).
		vec3 wind = vec3(0.0);
		if (wind_up.x != 0.0 || wind_up.y != 0.0 || wind_up_var != 0.0) {
			// CustomWindWorldXYZ: curve + random x var on PoE -Z (Godot +Y), added to the wind.
			float wu = siren_curve4k(vec4(0.0, 1.0, 1.0, 1.0), vec4(wind_up.x, wind_up.y, wind_up.y, wind_up.y),
					vec4(wind_up_k, -1.0, -1.0), t);
			wind.y += wu + (rnd(seed, 30.0) * 2.0 - 1.0) * wind_up_var;
		}
		if (wind_along.x != 0.0 || wind_along.y != 0.0 || wind_along_var != 0.0) {
			// CustomWindAlong: curve + random x var along AlongDirection.
			float wa = siren_curve4k(vec4(0.0, 1.0, 1.0, 1.0), vec4(wind_along.x, wind_along.y, wind_along.y, wind_along.y),
					vec4(wind_along_k, -1.0, -1.0), t);
			vec3 adir = wind_along_spawn ? USERDATA2.xyz : normalize(axis_dir);
			wind += adir * (wa + (rnd(seed, 31.0) * 2.0 - 1.0) * wind_along_var);
		}
		if (attract_speed > 0.0) {
			vec3 to = attract_target - pos;
			float d = length(to);
			float group = mix(1.0, attract_falloff, count > 1.0 ? float(INDEX) / (count - 1.0) : 0.0);
			float zone = max(1.0 - d / max(attract_field, 1e-4), 0.0);
			float str = attract_speed + (rnd(seed, 32.0) * 2.0 - 1.0) * attract_var;
			wind += (d > 1e-4 ? to / d : vec3(0.0)) * str * group * zone;
		}
		if (turbulence > 0.0) {
			vec3 q = proc_to_poe_cm(pos) * 0.005 * turb_freq + turb_scroll * et;
			vec3 w = vec3(proc_perlin(q + vec3(9.0, -2.0, 0.7)),
					proc_perlin(q + vec3(-0.3, 7.0, -3.0)),
					proc_perlin(q + vec3(-4.0, 2.0, 8.0))) - 0.5;
			wind += proc_from_poe(w * 2.0 * turbulence);
		}
		float damp = clamp(mix(curl_damp.x, curl_damp.y, t), 0.0, 1.0);
		if (damp > 0.0) {
			// CurlNoise_Wind (legacy): a wind, not a force. Group "Lead Only" =
			// every particle here. Offset Hash33Stable(emitter seed, NodeIDHash, NodeIDHash) x 100,
			// float-bit hash, no -0.5. NOT IN SOURCE: the NodeIDHash values (17 / 29 stand in).
			vec3 so = poe_hs(vec3(emitter_seed, 17.0, 29.0)) * 100.0;
			vec3 q = proc_to_poe_cm(pos) * 0.02 + vec3(0.0, 0.0, 0.5) * et + so;
			vec3 w = vec3(proc_vnoise(q + vec3(290.0, 0.0, 0.0)),
					proc_vnoise(q + vec3(0.0, 100.0, 0.0)),
					proc_vnoise(q + vec3(0.0, 0.0, 1900.0))) - 0.5;
			wind += proc_from_poe(w * 2.0 * curl_amp * damp);
		}

		// Forces, then quadratic air drag toward the wind (PoE Air behaviour).
		VELOCITY += (vec3(0.0, -gravity, 0.0) + custom_gravity) * DELTA;
		if (phys_size > 0.0) {
			// UniformScale = emit scale x the legacy Scale; the FX scale is not in it.
			float s = es * phys_scale;
			float sz_cm = phys_size * s;
			float mass = phys_mass > 0.0 ? phys_mass * s * s * s
					: 4.18879 * pow(sz_cm * 0.5, 3.0) * 0.997;
			mass = max(mass * mass_mult, 1e-9);
			// 100: |w - v| in cm/s from m/s. 0.00129 air density (g/cm^3), 0.235 = 0.47 / 2.
			float c = 100.0 * 0.00129 * 3.14159265 * (sz_cm * 0.5) * (sz_cm * 0.5) * 0.235 / mass;
			vec3 rel = wind - VELOCITY;
			vec3 dv = clamp(c * length(rel) * DELTA, 0.0, 1.0) * rel;
			VELOCITY += dv;
			pos += dv * DELTA;
		}

		if (carry_origin) {
			pos += origin_step;
		}
		if (lock_to_origin) {
			pos = origin;
			VELOCITY = vec3(0.0);
		}
		if (ground_kill && pos.y < ground_y && CUSTOM.x > 0.05) {   // SpawnWithNoCollision: no kill right after spawn
			ACTIVE = false;
		}

		// Size: spawn scale x mesh size x curve over life.
		float curve = siren_curve4k(scale_t, scale_v, scale_k, t);
		float r41 = rnd(seed, 41.0) * 2.0 - 1.0;
		float k = size_var_mult ? (1.0 + r41 * size_var) * max(curve, 0.0) : max(curve + r41 * size_var, 0.0);
		float sz = size * k * es * fx_scale;
		vec3 ax = vec3(mix(scale_x.x, scale_x.y, t),
				(mix(scale_y.x, scale_y.y, t) + (rnd(seed, 42.0) * 2.0 - 1.0) * scale_y_var) * mix(emit_scale_y.x, emit_scale_y.y, CUSTOM.w),
				mix(scale_z.x, scale_z.y, t));
		float sp = length(VELOCITY);
		float vf = clamp((sp - vel_scale_speed.y) / max(vel_scale_speed.x - vel_scale_speed.y, 1e-4), 0.0, 1.0);
		ax *= vec3(mix(vel_scale_x.y, vel_scale_x.x, vf) * mix(vel_rand_x.x, vel_rand_x.y, rnd(seed, 46.0)),
				mix(vel_scale_y.y, vel_scale_y.x, vf) * mix(vel_rand_y.x, vel_rand_y.y, rnd(seed, 47.0)),
				mix(vel_scale_z.y, vel_scale_z.x, vf) * mix(vel_rand_z.x, vel_rand_z.y, rnd(seed, 48.0)));
		mat3 b = mat3(1.0);
		if (rot_mode == 1) {
			b = rot_y(rnd(seed, 43.0) * 6.2831853);
		} else if (rot_mode == 2) {
			b = rot_xyz(vec3(rnd(seed, 43.0), rnd(seed, 44.0), rnd(seed, 45.0)) * 6.2831853);
		} else if (rot_mode == 3) {
			if (sp > 1e-4) b = basis_from_y(VELOCITY);
		} else if (rot_mode == 4) {
			// EmitRotateAlong.fxgraph: SpawnRotation = GetQuatFromTwoVecs(reference axis,
			// SpawnDirection) x SpawnRotation, written once in the ParticlesEmit stage, so
			// the orientation is the spawn direction (the shell normal for SphereEmitter),
			// not the particle's current offset from a moving origin.
			b = basis_from_y(USERDATA2.xyz);
		}
		b = b * rot_xyz(rot_offset);
		b = mat3(b[0] * ax.x, b[1] * ax.y, b[2] * ax.z) * sz;
		TRANSFORM = mat4(vec4(b[0], 0.0), vec4(b[1], 0.0), vec4(b[2], 0.0), vec4(pos, 1.0));
		COLOR = vec4(1.0, 1.0, 1.0, siren_curve4k(alpha_t, alpha_v, alpha_k, t));
	}
}
