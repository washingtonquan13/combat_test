// One generic particle process shader that mirrors a PoE2 legacy .pet emitter.
// Every value comes from uniforms filled by hydrosphere.gd from the .pet data tables.
//
// Curves: 5 curves (0 velocity_along, 1 up_acceleration, 2 scale, 3 stretch, 4 alpha),
// up to 8 keys each in ck[c*8 + i] = (t, value, smooth). A key's "Smooth" / "Linear" flag is read as the
// interpolation used to arrive at that key (assumption; eased = smoothstep between the two keys).
// Motion: speed along the emission direction is velocity_along(t); vertical velocity integrates
// up_acceleration(t) (negative = down). Positions integrate with DELTA, never per frame.
// Life is the particle's own: CUSTOM.w is age in seconds, USERDATA2.w is its life.
shader_type particles;
render_mode disable_force, disable_velocity;

uniform int shape = 0;            // 0 point, 1 sphere, 2 line, 3 circle
uniform float radius_m = 0.0;     // sphere / circle radius (metres)
uniform vec3 line_end = vec3(0.0, -1.0, 0.0); // line from emitter origin to this local point (metres)
uniform vec3 axis = vec3(0.0, 1.0, 0.0);      // point / line emission direction (local)
uniform float cone = 0.0;         // scatter_cone_size, half-angle in radians (pi = any direction)
uniform vec3 offset_min = vec3(0.0); // instance_position_offset (metres, local)
uniform vec3 offset_max = vec3(0.0);
uniform vec3 base_offset = vec3(0.0); // particle offset (metres, local)
uniform float unit_m = 0.01;      // metres per PoE unit, times the object's render scale
uniform float life = 1.0;
uniform float life_var = 0.0;
uniform float emit_scale = 1.0;
uniform float emit_alpha = 1.0;
uniform vec3 ck[40];
uniform int cn[5];
uniform vec4 var4 = vec4(0.0);    // variances: velocity_along, up_acceleration, scale, stretch
uniform int face = 0;             // 0 camera-facing quad, 2 local basis (flat sprites on a plane mesh, mesh particles)
uniform int rot_lock = 0;         // 0 random, 1 velocity, 2 fixed local
uniform int stretch_axis = 0;     // local basis: 0 stretch along mesh z, 1 along mesh y
uniform bool mesh_particle = false; // scale curve is a mesh multiplier, not a width in units
uniform float tilt_rad = 0.0;     // random instance tilt (x/z), radians
uniform bool random_yaw = true;
uniform float spin_var = 0.0;      // rotation_speed is 0 with this variance: random spin +- spin_var rad/s (unit assumed)

uint hash_u(uint x) {
	x = ((x >> 16u) ^ x) * 73244475u;
	x = ((x >> 16u) ^ x) * 73244475u;
	return (x >> 16u) ^ x;
}

float rnd(inout uint s) {
	s = hash_u(s + 1013904223u);
	return float(s & 16777215u) / 16777215.0;
}

float curve(int c, float t) {
	int n = cn[c];
	int b = c * 8;
	if (n <= 0) return 0.0;
	if (t <= ck[b].x) return ck[b].y;
	for (int i = 1; i < 8; i++) {
		if (i >= n) break;
		vec3 k1 = ck[b + i];
		if (t <= k1.x) {
			vec3 k0 = ck[b + i - 1];
			float w = clamp((t - k0.x) / max(k1.x - k0.x, 1e-5), 0.0, 1.0);
			if (k1.z > 0.5) w = w * w * (3.0 - 2.0 * w);
			return mix(k0.y, k1.y, w);
		}
	}
	return ck[b + n - 1].y;
}

vec3 cone_dir(vec3 d, float half_angle, inout uint s) {
	float u = rnd(s);
	float v = rnd(s);
	float ct = mix(1.0, cos(half_angle), u);
	float st = sqrt(max(0.0, 1.0 - ct * ct));
	float ph = 6.2831853 * v;
	vec3 t = abs(d.y) < 0.99 ? normalize(cross(d, vec3(0.0, 1.0, 0.0))) : vec3(1.0, 0.0, 0.0);
	vec3 b = cross(d, t);
	return normalize(d * ct + (t * cos(ph) + b * sin(ph)) * st);
}

mat3 rot_y(float a) {
	float c = cos(a);
	float s = sin(a);
	return mat3(vec3(c, 0.0, -s), vec3(0.0, 1.0, 0.0), vec3(s, 0.0, c));
}

mat3 tilt(float ax, float az) {
	float cx = cos(ax), sx = sin(ax), cz = cos(az), sz = sin(az);
	mat3 rx = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, cx, sx), vec3(0.0, -sx, cx));
	mat3 rz = mat3(vec3(cz, sz, 0.0), vec3(-sz, cz, 0.0), vec3(0.0, 0.0, 1.0));
	return rz * rx;
}

// Writes the particle's transform and colour for normalised age t (built-ins are passed in:
// particle functions cannot read USERDATA / CUSTOM / TRANSFORM directly).
void build(vec3 p, vec3 vel, float t, vec4 u3, vec4 u4, float yaw_in, out mat4 xf, out vec4 col) {
	float sc = max(curve(2, t) + var4.z * u3.z, 0.0) * emit_scale;
	float st = curve(3, t) + var4.w * u3.w;
	float a = clamp(curve(4, t), 0.0, 1.0) * emit_alpha;
	col = vec4(1.0, 1.0, 1.0, a);
	if (face == 0) {
		float w = sc * unit_m;
		vec3 d = vec3(0.0, 1.0, 0.0);
		if (rot_lock == 1 && length(vel) > 1e-4) d = normalize(vel);
		xf = mat4(vec4(w, 0.0, 0.0, 0.0), vec4(d * w * st, 0.0), vec4(0.0, 0.0, w, 0.0), vec4(p, 1.0));
	} else {
		float s = mesh_particle ? sc * unit_m * 100.0 : sc * unit_m;
		float yaw = yaw_in;
		if (rot_lock == 1 && length(vel.xz) > 1e-4) yaw = atan(vel.x, vel.z);
		mat3 r = rot_y(yaw) * tilt(u4.x, u4.y);
		vec3 sv = vec3(s);
		if (stretch_axis == 0) sv.z *= st; else sv.y *= st;
		xf = mat4(vec4(r[0] * sv.x, 0.0), vec4(r[1] * sv.y, 0.0), vec4(r[2] * sv.z, 0.0), vec4(p, 1.0));
	}
}

void start() {
	uint s = hash_u(NUMBER * 747796405u + RANDOM_SEED * 2891336453u + INDEX);
	vec3 pos = vec3(0.0);
	vec3 dir = normalize(axis);
	if (shape == 1) {
		vec3 n = cone_dir(vec3(0.0, 1.0, 0.0), 3.14159265, s);
		pos = n * radius_m;
		dir = n;
	} else if (shape == 2) {
		pos = line_end * rnd(s);
	} else if (shape == 3) {
		float a = 6.2831853 * rnd(s);
		dir = vec3(cos(a), 0.0, sin(a));
		pos = dir * radius_m;
	}
	if (cone > 1e-4) dir = cone_dir(dir, cone, s);
	pos += base_offset + mix(offset_min, offset_max, vec3(rnd(s), rnd(s), rnd(s)));
	vec3 pw = (EMISSION_TRANSFORM * vec4(pos, 1.0)).xyz;
	vec3 dw = normalize(mat3(EMISSION_TRANSFORM) * dir);
	float l = max(0.02, life + life_var * (rnd(s) * 2.0 - 1.0));
	USERDATA1 = vec4(pw, 0.0);
	USERDATA2 = vec4(dw, l);
	USERDATA3 = vec4(rnd(s), rnd(s), rnd(s), rnd(s)) * 2.0 - 1.0;
	USERDATA4 = vec4((rnd(s) * 2.0 - 1.0) * tilt_rad, (rnd(s) * 2.0 - 1.0) * tilt_rad, (rnd(s) * 2.0 - 1.0) * spin_var, 0.0);
	CUSTOM = vec4(rnd(s), 0.0, random_yaw ? 6.2831853 * rnd(s) : 0.0, 0.0);
	float spd = (curve(0, 0.0) + var4.x * USERDATA3.x) * unit_m;
	build(pw, dw * spd, 0.0, USERDATA3, USERDATA4, CUSTOM.z, TRANSFORM, COLOR);
	CUSTOM.y = 0.0;
}

void process() {
	float age = CUSTOM.w + DELTA;
	CUSTOM.w = age;
	CUSTOM.z += USERDATA4.z * DELTA;
	float L = USERDATA2.w;
	float t = age / L;
	if (t >= 1.0) {
		ACTIVE = false;
	} else {
		float spd = (curve(0, t) + var4.x * USERDATA3.x) * unit_m;
		float acc = (curve(1, t) + var4.y * USERDATA3.y) * unit_m;
		USERDATA1.w += acc * DELTA;
		vec3 vel = USERDATA2.xyz * spd + vec3(0.0, USERDATA1.w, 0.0);
		USERDATA1.xyz += vel * DELTA;
		build(USERDATA1.xyz, vel, t, USERDATA3, USERDATA4, CUSTOM.z, TRANSFORM, COLOR);
		CUSTOM.y = t;
	}
}
