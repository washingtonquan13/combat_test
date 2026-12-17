// One generic particle process shader that mirrors a PoE2 legacy .pet emitter (CpuParticles / gpuparticles.ffx
// conversion graphs, decoded in D:/poe2_study/notes/hydro_conv/*.txt; parity table notes/hydro_parity_emitters.md).
// Every value comes from uniforms filled by hydrosphere.gd from the .pet data tables.
//
// Frames: the simulation runs in PoE world space and PoE units (x, y, z down). PoE -> Godot is
// C(x, y, z) = (x, -z, y) (a proper rotation, so cross products carry over) times unit_m metres per unit.
// Particles are not locked to their emitter (every emitter in scope has is_locked_to_bone 0), so they live
// in world space (local_coords off).
//
// Curves (6 x 8 keys, ck[c*8 + i] = (t, value, key type)): 0 velocity_along, 1 velocity_up, 2 up_acceleration,
// 3 scale, 4 stretch, 5 alpha. Key type 0 Linear, 1 Flat, 2 Smooth (PoE spline, see poe_curve).
// Particle data: USERDATA1 = (position in PoE units, accumulated up velocity AV), USERDATA2 = (spawn
// direction, life), USERDATA3 = variance seeds (velocity, velocity_up, up_acceleration, scale),
// USERDATA4 = (stretch seed, alpha seed, rotation-speed seed, 24-bit hash seed for the offsets/flips),
// CUSTOM = (random 0..1 for the draw shaders, age 0..1, rotation angle, age in seconds).
shader_type particles;
render_mode disable_force, disable_velocity;

uniform int shape = 0;            // 0 PointEmitter, 1 SphereEmitter, 2 LineEmitter, 3 CircleEmitter
uniform int bone_count = 1;       // bones in the emitter's bone group
uniform vec3 b0 = vec3(0.0);      // bone group positions, emitter-local Godot metres
uniform vec3 b1 = vec3(0.0, 1.0, 0.0);
uniform vec3 b2 = vec3(0.0);
uniform float cone = 0.0;         // scatter_cone_size (radians)
uniform float unit_m = 0.01;      // metres per PoE unit (x the object's render scale)
uniform float mesh_units = 100.0; // lab meshes are built at 0.01 m per PoE mesh unit
uniform float life = 1.0;
uniform float life_var = 0.0;
uniform float emit_scale = 1.0;
uniform vec4 emit_colour = vec4(1.0);
uniform vec4 colour_rgb = vec4(1.0);  // constant colour curve rgb (alpha comes from curve 5)
uniform vec3 ck[48];
uniform int cn[6];
uniform float cvar[6];            // variances of the 6 curves
uniform float rot_speed = 0.0;    // rotation_speed curve value (all in scope are 0) ...
uniform float rot_var = 0.0;      // ... and its variance (rad/s)
uniform int rot_dir = 0;          // rotation_direction: 0 none (index parity), +1 / -1 fixed
uniform int lock = 0;             // rotation lock: 0 Random, 1 Velocity, 2 FixedLocal
uniform int facing = 0;           // 0 FaceCamera, 1 FaceCamera+Velocity, 2 XYLock, 3 XZLock (sprites),
                                  // 4 mesh_xy / mesh_xz, 5 mesh_xy_velocity (meshes)
uniform bool flip_x = false;
uniform bool flip_y = false;
uniform int flip_mode = 0;        // 0 flip.txt (no flip_mode line), 1 Mirror_Old, 2 Rotate
uniform vec2 particle_offset = vec2(0.0);
uniform vec3 ero_min = vec3(0.0); // rotation_offset / rotation_offset_max (radians)
uniform vec3 ero_max = vec3(0.0);
uniform vec3 mro_min = vec3(0.0); // instance_rotation_offset_min / max (radians)
uniform vec3 mro_max = vec3(0.0);
uniform vec3 epo_min = vec3(0.0); // position_offset_min / max (PoE units)
uniform vec3 epo_max = vec3(0.0);
uniform vec3 mpo_min = vec3(0.0); // instance_position_offset_min / max (PoE units)
uniform vec3 mpo_max = vec3(0.0);
uniform vec3 cam_pos = vec3(0.0, 10.0, 10.0); // Godot world, set per frame by hydrosphere.gd
uniform vec3 cam_up = vec3(0.0, 1.0, 0.0);

const float TAU_F = 6.28318530718;
const float PI_F = 3.14159265359;
const vec3 UP_POE = vec3(0.0, 0.0, -1.0);

// PoE -> Godot axes and back.
vec3 to_g(vec3 p) { return vec3(p.x, -p.z, p.y); }
vec3 to_p(vec3 g) { return vec3(g.x, g.z, -g.y); }
const mat3 CM = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 0.0, 1.0), vec3(0.0, -1.0, 0.0));

uint hash_u(uint x) {
	x = ((x >> 16u) ^ x) * 73244475u;
	x = ((x >> 16u) ^ x) * 73244475u;
	return (x >> 16u) ^ x;
}

// INFERRED: PoE's Hash33Stable seeds are replaced by our own uniform hash (same distribution).
float rnd(inout uint s) {
	s = hash_u(s + 1013904223u);
	return float(s & 16777215u) / 16777215.0;
}

// PoE spline with key types (same rules as siren_curve4k, generalised to 8 keys).
// Flat: slope 0. Smooth: middle key (v_next - v_prev) / (t_next - t_prev), end key 0. Linear: unconstrained.
// No constrained end: line; one: quadratic; both: cubic Hermite.
float key_slope(int b, int i, int n, out bool fixed_slope) {
	float k = ck[b + i].z;
	fixed_slope = k > 0.5;
	if (k > 1.5 && i > 0 && i < n - 1) {
		return (ck[b + i + 1].y - ck[b + i - 1].y) / max(ck[b + i + 1].x - ck[b + i - 1].x, 1e-5);
	}
	return 0.0;
}

float poe_curve(int c, float x) {
	int n = cn[c];
	int b = c * 8;
	if (n <= 0) return 0.0;
	if (n == 1 || x <= ck[b].x) return ck[b].y;
	if (x >= ck[b + n - 1].x) return ck[b + n - 1].y;
	int i = 0;
	for (int j = 0; j < 7; j++) {
		if (j < n - 1 && x >= ck[b + j].x) i = j;
	}
	float h = max(ck[b + i + 1].x - ck[b + i].x, 1e-5);
	float u = clamp((x - ck[b + i].x) / h, 0.0, 1.0);
	float p0 = ck[b + i].y;
	float p1 = ck[b + i + 1].y;
	bool c0;
	bool c1;
	float d0 = key_slope(b, i, n, c0) * h;
	float d1 = key_slope(b, i + 1, n, c1) * h;
	if (!c0 && !c1) return mix(p0, p1, u);
	if (c0 && !c1) return p0 + d0 * u + (p1 - p0 - d0) * u * u;
	if (!c0 && c1) return p0 + (2.0 * (p1 - p0) - d1) * u + (d1 - (p1 - p0)) * u * u;
	float u2 = u * u;
	float u3 = u2 * u;
	return (2.0 * u3 - 3.0 * u2 + 1.0) * p0 + (u3 - 2.0 * u2 + u) * d0 + (-2.0 * u3 + 3.0 * u2) * p1 + (u3 - u2) * d1;
}

// PoE: sampled value = Spline(phase) + (seed - 0.5) * 2 * variance.
float sample_c(int c, float t, float seed) {
	return poe_curve(c, t) + (seed - 0.5) * 2.0 * cvar[c];
}

// quaternions.hlsl (Hamilton, xyz + w).
vec4 quat_mul(vec4 a, vec4 b) {
	return vec4(b.xyz * a.w + a.xyz * b.w + cross(a.xyz, b.xyz), a.w * b.w - dot(a.xyz, b.xyz));
}
vec4 make_quat(vec3 axis, float angle) {
	float l = length(axis);
	return l < 1e-4 ? vec4(0.0, 0.0, 0.0, 1.0) : vec4(axis * sin(angle * 0.5) / l, cos(angle * 0.5));
}
vec3 rotate_vec(vec3 v, vec4 q) {
	vec4 a = quat_mul(quat_mul(q, vec4(v, 0.0)), vec4(-q.xyz, q.w));
	return a.xyz;
}
// Column-vector rotation matrix of q (PoE Compose3x3 is its row-vector transpose: v . rm = R v).
mat3 quat_mat(vec4 q) {
	return mat3(rotate_vec(vec3(1.0, 0.0, 0.0), q), rotate_vec(vec3(0.0, 1.0, 0.0), q), rotate_vec(vec3(0.0, 0.0, 1.0), q));
}

// PoE: RandomDirectionInCone (gpuparticles.ffx).
vec3 random_dir_in_cone(vec3 d, float cone_size, vec2 seed) {
	float cs = clamp(cone_size, 0.0, TAU_F);
	float sigma = clamp(seed.x, 0.0, 1.0) * TAU_F;
	float alpha = clamp(seed.y, 0.0, 1.0) * cs;
	if (length(d) < 1e-4) return vec3(0.0);
	vec3 sa = normalize(d);
	vec3 aa = vec3(1.0, 0.0, 0.0);
	if (abs(dot(aa, sa)) + 1e-3 > 1.0) aa = vec3(0.0, 1.0, 0.0);
	aa = cross(sa, cross(aa, sa));
	vec4 q = quat_mul(make_quat(sa, sigma), make_quat(aa, alpha));
	return rotate_vec(d, q);
}

// PoE: CpuParticles::EmitterRotationOffset (flip_x/y/z false in these graphs).
vec4 emitter_rotation_offset(vec3 r) {
	vec4 qz = make_quat(vec3(0.0, -1.0, 0.0), r.z);
	vec4 qx = make_quat(vec3(-1.0, 0.0, 0.0), r.x);
	vec4 qy = make_quat(vec3(0.0, 0.0, 1.0), r.y);
	return quat_mul(qz, quat_mul(qx, qy));
}
// PoE: CpuParticles::MeshRotationOffset.
vec4 mesh_rotation_offset(vec3 r) {
	vec4 qz = make_quat(vec3(0.0, -1.0, 0.0), -r.y);
	vec4 qx = make_quat(vec3(-1.0, 0.0, 0.0), r.x);
	vec4 qy = make_quat(vec3(0.0, 0.0, 1.0), -r.z);
	return quat_mul(qz, quat_mul(qx, qy));
}

// HLSL fmod (sign of the dividend).
float hlsl_fmod(float x, float y) {
	return x - y * trunc(x / y);
}

// Builds the draw transform (Godot world) and colour from PoE-space state.
// p: render position (PoE units), v: render velocity (PoE units/s), t: phase, ang: rotation angle.
void build(vec3 p, vec3 v, float t, float ang, vec4 u3, vec4 u4, out mat4 xf, out vec4 col) {
	uint hs = uint(u4.w);
	float fseed = rnd(hs);
	vec3 r_ero = vec3(rnd(hs), rnd(hs), rnd(hs));
	vec3 r_mro = vec3(rnd(hs), rnd(hs), rnd(hs));
	vec3 r_epo = vec3(rnd(hs), rnd(hs), rnd(hs));
	vec3 r_mpo = vec3(rnd(hs), rnd(hs), rnd(hs));
	// PoE scale.txt: Scale = (ES*S, ES*S*Stretch, |ES*S|), no clamp.
	float s = emit_scale * sample_c(3, t, u3.w);
	vec3 sc = vec3(s, s * sample_c(4, t, u4.x), abs(s));
	// PoE flips: flip_x if seed < 0.5, flip_y if frac(seed * 2) < 0.5.
	float xf_ = (flip_x && fseed < 0.5) ? -sc.x : sc.x;
	float yf_ = (flip_y && fract(fseed * 2.0) < 0.5) ? -sc.y : sc.y;
	if (flip_mode == 1) sc = vec3(xf_, yf_, xf_);                       // flip_old.txt (Mirror_Old)
	else if (flip_mode == 2) sc = vec3(xf_ * sign(yf_), yf_, xf_);      // flip_rotate.txt (Rotate)
	else sc = vec3(xf_, yf_, abs(sc.x));                               // flip.txt
	float c = cos(ang);
	float sn = sin(ang);
	mat3 lin;
	vec3 tr;
	if (facing <= 3) {
		// PoE face_camera / face_camera_velocity / face_xy / face_xz: vertex =
		// (v + (particle_offset, 0)) . S . R . B + P (row vectors), VertexParticleRotation identity.
		vec3 xb;
		vec3 yb;
		vec3 nb;
		vec3 cdir = normalize(to_p(cam_pos) / unit_m - p);  // CameraFacingBasis: towards the camera
		vec3 cup = to_p(cam_up);
		vec3 cx = normalize(cross(cup, cdir));
		vec3 cy = -normalize(cross(cdir, cx));
		if (facing == 0) {
			xb = cx; yb = cy; nb = cdir;
		} else if (facing == 1) {
			// CameraFacingVelocityBasis.
			vec2 vs = vec2(dot(v, cx), dot(v, cy));
			if (length(vs) < 1e-6) vs = vec2(0.0, 1.0); // NOT IN SOURCE: guard for a zero velocity (PoE: NaN)
			vs = normalize(vs);
			xb = vs.y * cx - vs.x * cy;
			yb = vs.x * cx + vs.y * cy;
			nb = cdir;
		} else if (facing == 2) {
			xb = vec3(1.0, 0.0, 0.0); yb = vec3(0.0, 1.0, 0.0); nb = vec3(0.0, 0.0, -1.0);   // XYLockBasis
		} else {
			xb = vec3(1.0, 0.0, 0.0); yb = vec3(0.0, 0.0, -1.0); nb = vec3(0.0, 1.0, 0.0);   // XZLockBasis
		}
		// S rows (s.x,0,0), (0, s.y/|s.y/s.x|, 0), (0,0,s.z); R rows (c,sn,0), (sn,-c,0), (0,0,1);
		// B rows x_b, |s.y/s.x| y_b, n.
		if (abs(sc.x) < 1e-7) {
			lin = mat3(0.0); // NOT IN SOURCE: PoE divides 0/0 here (scale key 0); the particle is degenerate
		} else {
			float k = abs(sc.y / sc.x);
			float syp = sign(sc.y) * abs(sc.x);
			vec3 colx = sc.x * c * xb + sc.x * sn * k * yb;
			vec3 coly = syp * sn * xb - syp * c * k * yb;
			vec3 colz = sc.z * nb;
			lin = mat3(colx, coly, colz);
		}
		tr = lin * vec3(particle_offset, 0.0);
		// INFERRED: our QuadMesh is 1 x 1 (corners +-0.5), so a scale of N is N units wide.
		xf = mat4(vec4(CM * lin[0] * unit_m, 0.0), vec4(CM * lin[1] * unit_m, 0.0), vec4(CM * lin[2] * unit_m, 0.0),
				vec4(to_g(p + tr) * unit_m, 1.0));
	} else {
		// PoE mesh_xy (= mesh_xz) / mesh_xy_velocity, column form:
		// world = M2 (F Rero F (v + EPO) + PO) + F Rmro F MPO + P, M2 = F Rmro F . B . R . S (ET identity: unlocked).
		mat3 F = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0), vec3(0.0, 0.0, -1.0));
		mat3 ero = F * quat_mat(emitter_rotation_offset(mix(ero_min, ero_max, r_ero))) * F;
		mat3 mro = F * quat_mat(mesh_rotation_offset(mix(mro_min, mro_max, r_mro))) * F;
		mat3 S = mat3(vec3(sc.x, 0.0, 0.0), vec3(0.0, sc.z, 0.0), vec3(0.0, 0.0, sc.y));
		// Rc rows (c,0,sn), (0,1,0), (-sn,0,c), written as GLSL columns.
		mat3 R = mat3(vec3(c, 0.0, -sn), vec3(0.0, 1.0, 0.0), vec3(sn, 0.0, c));
		mat3 B = mat3(1.0);
		if (facing == 5) {
			// LockBasis(world_normal = normalize(-velocity)).
			vec3 n = length(v) > 1e-8 ? normalize(-v) : UP_POE; // NOT IN SOURCE: zero-velocity guard
			vec3 perp = vec3(0.0, 0.0, 1.0);
			if ((1.0 - abs(dot(n, perp))) < 1e-4) perp = vec3(0.0, 1.0, 0.0);
			vec3 xb = normalize(cross(n, perp));
			vec3 yb = cross(xb, n);
			B = mat3(xb, yb, n);
		}
		mat3 m2 = mro * B * R * S;
		lin = m2 * ero;
		vec3 epo = mix(epo_min, epo_max, r_epo);
		vec3 mpo = mix(mpo_min, mpo_max, r_mpo);
		tr = m2 * (ero * epo + vec3(particle_offset, 0.0)) + mro * mpo;
		mat3 g = CM * lin * transpose(CM) * (unit_m * mesh_units);
		xf = mat4(vec4(g[0], 0.0), vec4(g[1], 0.0), vec4(g[2], 0.0), vec4(to_g(p + tr) * unit_m, 1.0));
	}
	// PoE colour.txt: max(SplineColour + var, 0) * EmitColour.
	float a = max(sample_c(5, t, u4.y), 0.0);
	col = vec4(colour_rgb.rgb, a) * emit_colour;
}

void start() {
	uint s = hash_u(NUMBER * 747796405u + RANDOM_SEED * 2891336453u + INDEX);
	vec3 e0 = to_p((EMISSION_TRANSFORM * vec4(b0, 1.0)).xyz) / unit_m;
	vec3 e1 = to_p((EMISSION_TRANSFORM * vec4(b1, 1.0)).xyz) / unit_m;
	vec3 e2 = to_p((EMISSION_TRANSFORM * vec4(b2, 1.0)).xyz) / unit_m;
	vec3 sd = vec3(rnd(s), rnd(s), rnd(s));
	vec3 pos = e0;
	vec3 dir;
	if (shape == 0) {
		// emitter_point: bone 0; direction (0,0,-1) for one bone, else bone 0 -> 1; cone pi for one bone.
		bool multi = bone_count > 1;
		vec3 d = multi ? (e1 - e0) / max(length(e1 - e0), 1e-6) : UP_POE;
		dir = random_dir_in_cone(d, multi ? cone : PI_F, sd.xy);
	} else if (shape == 1) {
		// emitter_sphere: uniform on the sphere of radius |b1 - b0| round b0, cone about the normal.
		float z = (sd.x - 0.5) * 2.0;
		float r = sqrt(clamp(1.0 - z * z, 0.0, 1.0));
		vec3 nrm = vec3(cos(TAU_F * sd.y) * r, sin(TAU_F * sd.y) * r, z);
		pos = e0 + nrm * length(e1 - e0);
		dir = random_dir_in_cone(nrm, cone, vec2(rnd(s), rnd(s)));
	} else if (shape == 2) {
		// emitter_line (two bones): lerp b0 -> b1, direction b0 -> b1.
		pos = mix(e0, e1, sd.x);
		dir = random_dir_in_cone((e1 - e0) / max(length(e1 - e0), 1e-6), cone, sd.yz);
	} else {
		// emitter_circle: (b0 - b1) sin(tau h) + (b2 - b1) cos(tau h) + b1, direction = normalized offset.
		vec3 off = (e0 - e1) * sin(TAU_F * sd.z) + (e2 - e1) * cos(TAU_F * sd.z);
		pos = off + e1;
		dir = random_dir_in_cone(normalize(off), cone, sd.xy);
	}
	float l = life + (rnd(s) - 0.5) * 2.0 * life_var;
	USERDATA1 = vec4(pos, 0.0);
	USERDATA2 = vec4(dir, max(l, 1e-3));
	USERDATA3 = vec4(rnd(s), rnd(s), rnd(s), rnd(s));
	USERDATA4 = vec4(rnd(s), rnd(s), rnd(s), float(hash_u(s) & 16777215u));
	// rotate_random (Random lock): initial angle tau * hash; FixedLocal / Velocity: 0.
	float ang = lock == 0 ? TAU_F * rnd(s) : 0.0;
	CUSTOM = vec4(rnd(s), 0.0, ang, 0.0);
	float spd = sample_c(0, 0.0, USERDATA3.x);
	vec3 vel = dir * spd + UP_POE * sample_c(1, 0.0, USERDATA3.y);
	build(pos, vel, 0.0, ang, USERDATA3, USERDATA4, TRANSFORM, COLOR);
}

void process() {
	float age = CUSTOM.w + DELTA;
	CUSTOM.w = age;
	float L = USERDATA2.w;
	float t = age / L;
	if (t >= 1.0) {
		ACTIVE = false;
	} else {
		// velocity.txt: v = SpawnDir * VelocityAlong(t) + up * VelocityUp(t), set each frame.
		// update_speed (threshold 300): x max(1, |EmitterVelocity| / 300) = 1, the emitters in scope are static.
		vec3 v = USERDATA2.xyz * sample_c(0, t, USERDATA3.x) + UP_POE * sample_c(1, t, USERDATA3.y);
		USERDATA1.xyz += v * DELTA;
		// gravity.txt: AV.y += UpAcceleration(t) * dt (positive up).
		USERDATA1.w += sample_c(2, t, USERDATA3.z) * DELTA;
		// rotate.txt: angle = fmod(angle + pi + sign * RotationSpeed(t) * dt, tau) - pi.
		float sgn = rot_dir != 0 ? float(rot_dir) : ((INDEX & 1u) == 1u ? 1.0 : -1.0);
		float rs = rot_speed + (USERDATA4.z - 0.5) * 2.0 * rot_var;
		CUSTOM.z = hlsl_fmod(CUSTOM.z + PI_F + sgn * rs * DELTA, TAU_F) - PI_F;
		// render_gravity.txt: render position += up * age * AV * 0.5; render velocity += up * AV.
		vec3 rp = USERDATA1.xyz + UP_POE * (age * USERDATA1.w * 0.5);
		vec3 rv = v + UP_POE * USERDATA1.w;
		build(rp, rv, t, CUSTOM.z, USERDATA3, USERDATA4, TRANSFORM, COLOR);
		CUSTOM.y = t;
	}
}
