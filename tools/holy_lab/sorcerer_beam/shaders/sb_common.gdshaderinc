// LAB ONLY. Shared node maths for the PoE2 Twilight Order Sorcerer (Act 4) holy
// fire beam materials (metadata/effects/spells/monsters_effects/act4_four/
// twilightordersorceror/holy_firebeam/mat/*.mat and the art/ render mats).
// Node functions come from tools/poe_lib/poe_nodes.gdshaderinc (shared with all
// PoE-port labs). Notes: D:\poe2_study\notes\holy_beam_materials.md.
#ifndef SB_COMMON_INC
#define SB_COMMON_INC
#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "res://tools/poe_lib/lab_graphs/sorcerer_beam_graphs.gdshaderinc"



// ---------------------------------------------------------------- vertex nodes (PoE local cm)
// PoE OffsetLocal (legacy 28_09_2024 graph, @LocalTransform_Calc):
//   h = Hash33Stable(seed, 2, frac(seed 2)); off = lerp(Offset.xy, h)
//   h4 = Hash33Stable(1, seed, 2); q = (Q(rotY h4.y, Y) Q(rotX h4.x, X)) Q(rotZ h4.z, -Z)
//   pos = R pos + (rotate ? q off : off); normal = R n (rotation: inverse transpose = R).
void sb_offsetlocal(inout vec3 p, inout vec3 n, float seed, vec2 ox, vec2 oy, vec2 oz, bool rot_off,
		vec2 rx, vec2 ry, vec2 rz) {
	vec3 h = poe_hs(vec3(seed, 2.0, fract(seed * 2.0)));
	vec3 off = vec3(mix(ox.x, ox.y, h.x), mix(oy.x, oy.y, h.y), mix(oz.x, oz.y, h.z));
	vec3 h4 = poe_hs(vec3(1.0, seed, 2.0));
	vec4 q = poe_qmul(poe_qmul(poe_quat(mix(ry.x, ry.y, h4.y), vec3(0.0, 1.0, 0.0)),
			poe_quat(mix(rx.x, rx.y, h4.x), vec3(1.0, 0.0, 0.0))),
			poe_quat(mix(rz.x, rz.y, h4.z), vec3(0.0, 0.0, -1.0)));
	p = poe_qrot(q, p) + (rot_off ? poe_qrot(q, off) : off);
	n = poe_qrot(q, n);
}

// ---------------------------------------------------------------- placement
// Contract with beam_process.gdshader (other agent; read-only for us):
//   TRANSFORM basis = R * diag(scale_poe) * FROM_POE^T (columns: PoE X, -Z, Y), 1 m mesh/quad
//   (= 100 cm x PoE scale); dead particles have a zero basis.
//   face_vel emitters: columns (x sc.x, up sc.z, y sc.y), y = velocity dir.
//   COLOR = (rgb curve or 1, alpha curve); INSTANCE_CUSTOM = (roll, phase, seed, member / (group - 1)).
// bb_mode (materials.gd sets it per PoE render-pass face lock):
//   0 mesh, world basis (PoE lock None / Along)      1 camera sprite (quads)
//   2 axial sprite around col2 (velocity)           3 ribbon (chaintotrail, own vertex code)
//   4 camera-locked mesh (PoE lock Camera on a mesh)
uniform int bb_mode = 0;
// INFERRED: material-side Scale_XYZ (PoE axes), applied after the local vertex nodes.
uniform vec3 p_scale = vec3(1.0);

varying vec4 v_vc;    // PoE VertexColor @VertexInit
varying vec4 v_cus;   // INSTANCE_CUSTOM (roll, ParticlePhase, RandomSeed, group pos)
varying vec3 v_wp;    // world position, Godot m
varying vec3 v_wn;    // world normal
varying vec2 v_vuv;   // PoE VertexUV (original mesh UV, or the ribbon's chain UV)
varying vec3 v_ppos;  // ParticlesRender::ParticlePosition (world, Godot m)

const mat3 SB_FROM_POE = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 0.0, 1.0), vec3(0.0, -1.0, 0.0));

// p, n: PoE local (cm), after the material's local vertex nodes.
vec3 sb_place(int mode, mat4 M, mat4 iv, vec3 cam, float roll, vec3 p, vec3 n, out vec3 n_out) {
	vec3 o = M[3].xyz;
	if (mode == 1) {
		// INFERRED: PoE sprite = camera-facing quad, size (scale.x, scale.y) = (|col0|, |col2|),
		// roll = CUSTOM.x (sign INFERRED). Sprite local frame: x right, y up, z to camera.
		vec2 sz = vec2(length(M[0].xyz), length(M[2].xyz));
		vec3 lp = vec3(poe_rot2(roll, p.xy * sz), p.z * sz.x);
		vec3 ln = vec3(poe_rot2(roll, n.xy), n.z);
		vec3 rx = normalize(iv[0].xyz);
		vec3 uy = normalize(iv[1].xyz);
		vec3 fz = normalize(iv[2].xyz);
		n_out = normalize(rx * ln.x + uy * ln.y + fz * ln.z);
		return o + (rx * lp.x + uy * lp.y + fz * lp.z) * 0.01;
	} else if (mode == 2) {
		// INFERRED: Camera_Velocity style quad: y along col2 (velocity), x = y cross to-camera.
		float ly = length(M[2].xyz);
		vec3 y = ly > 1e-8 ? M[2].xyz / ly : vec3(0.0, 1.0, 0.0);
		vec3 x = cross(y, normalize(cam - o));
		x = length(x) > 1e-6 ? normalize(x) : normalize(cross(y, abs(y.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
		vec3 z = cross(x, y);
		n_out = normalize(x * n.x + y * n.y + z * n.z);
		return o + (x * (p.x * length(M[0].xyz)) + y * (p.y * ly) + z * p.z) * 0.01;
	} else if (mode == 4) {
		// INFERRED: PoE Camera lock on a mesh: the particle's PoE-local frame is camera
		// space (x right, y down, z forward), emitter basis taken as identity.
		mat3 b = mat3(M);
		vec3 sc = vec3(length(b[0]), length(b[2]), length(b[1]));
		if (sc.x < 1e-8 || sc.y < 1e-8 || sc.z < 1e-8) { n_out = vec3(0.0, 0.0, 1.0); return o; }
		mat3 rg = mat3(b[0] / sc.x, b[1] / sc.z, b[2] / sc.y);
		mat3 rp = transpose(SB_FROM_POE) * rg * SB_FROM_POE;
		vec3 lp = rp * (p * sc);
		vec3 ln = rp * n;
		mat3 ivb = mat3(iv);
		n_out = normalize(ivb * vec3(ln.x, -ln.y, -ln.z));
		return o + ivb * vec3(lp.x, -lp.y, -lp.z) * 0.01;
	}
	// mode 0: the particle's own world basis (mesh path).
	mat3 b = mat3(M);
	mat3 cof = mat3(cross(b[1], b[2]), cross(b[2], b[0]), cross(b[0], b[1]));
	vec3 nn = cof * poe_p2g_dir(n) * sign(dot(b[0], cross(b[1], b[2])));
	n_out = length(nn) > 1e-12 ? normalize(nn) : vec3(0.0, 1.0, 0.0);
	return (M * vec4(poe_p2g(p), 1.0)).xyz;
}

// Vertex stage frame: SB_BEGIN gives p, n (PoE local cm); the shader runs its local
// vertex nodes on them; SB_END scales, places and writes VERTEX / NORMAL (view space).
#define SB_BEGIN v_vc = COLOR; v_cus = INSTANCE_CUSTOM; v_vuv = UV; vec3 p; vec3 n; \
	if (bb_mode == 1 || bb_mode == 2) { p = vec3(VERTEX.xy, 0.0) * 100.0; n = vec3(0.0, 0.0, 1.0); } \
	else { p = poe_g2p(VERTEX); n = poe_g2p_dir(NORMAL); }
#define SB_END p *= p_scale; vec3 wn; vec3 wp = sb_place(bb_mode, MODEL_MATRIX, INV_VIEW_MATRIX, CAMERA_POSITION_WORLD, INSTANCE_CUSTOM.x, p, n, wn); \
	v_ppos = MODEL_MATRIX[3].xyz; v_wp = wp; v_wn = wn; \
	VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz; NORMAL = normalize(mat3(VIEW_MATRIX) * wn);

// ---------------------------------------------------------------- ribbons (chaintotrail)
// NOT IN SOURCE (contract): the render pass cannot read neighbour particles. INFERRED stand-in:
// group members sit on the line chain_start -> chain_end (beam_process places member i at
// mix(origin, bone1, i / (n - 1))), so neighbour k = own position + k * step. Neighbour
// scale / rotation / custom = own. Lab defaults = sorcerer_beam_lab HAND / TARGET.
uniform vec3 chain_start = vec3(0.0, 1.3, 0.0);
uniform vec3 chain_end = vec3(0.0, 1.3, -10.0);
uniform float group_n = 32.0;          // PoE: Loop_Ribbons group 32
// NOT IN SOURCE: ReadParticleGroupAtIndex(0).seed (group member 0's seed) is not readable
// here; one constant per pass stands in (all members share it, as in PoE).
uniform float group_seed = 0.5;

// PoE MakeHermiteSpline3D(p0..p3, t0..t3, strength 1), precision 5e-2.
void sb_hermite(vec3 p0, vec3 p1, vec3 p2, vec3 p3, float dt0, float dt1, float dt2, float t,
		out vec3 pos, out vec3 der) {
	const float PREC = 5e-2;
	vec3 dp0 = p1 - p0;
	vec3 dp1 = p2 - p1;
	vec3 dp2 = p3 - p2;
	vec3 m1 = (dt0 < PREC || dt1 < PREC) ? vec3(0.0) : mix(dp0 * dt1 / dt0, dp1, dt0 / (dt0 + dt1));
	vec3 m2 = (dt1 < PREC || dt2 < PREC) ? vec3(0.0) : mix(dp1, dp2 * dt1 / dt2, dt1 / (dt1 + dt2));
	vec4 c1; vec4 c2; vec4 c3; vec4 c4;
	if (dt1 < PREC) {
		c1 = vec4(0.0, 0.0, 0.0, 1.0); c2 = vec4(0.0); c3 = vec4(0.0); c4 = vec4(0.0);
	} else if (dt0 < PREC && dt2 < PREC) {
		c1 = vec4(0.0, 0.0, -1.0, 1.0); c2 = vec4(0.0, 0.0, 1.0, 0.0); c3 = vec4(0.0); c4 = vec4(0.0);
	} else if (dt0 < PREC) {
		c1 = vec4(0.0, 1.0, -2.0, 1.0); c2 = vec4(0.0, -1.0, 2.0, 0.0); c3 = vec4(0.0); c4 = vec4(0.0, 1.0, -1.0, 0.0);
	} else if (dt2 < PREC) {
		c1 = vec4(0.0, -1.0, 0.0, 1.0); c2 = vec4(0.0, 1.0, 0.0, 0.0); c3 = vec4(0.0, -1.0, 1.0, 0.0); c4 = vec4(0.0);
	} else {
		c1 = vec4(2.0, -3.0, 0.0, 1.0); c2 = vec4(-2.0, 3.0, 0.0, 0.0); c3 = vec4(1.0, -2.0, 1.0, 0.0); c4 = vec4(1.0, -1.0, 0.0, 0.0);
	}
	vec4 tv = vec4(t * t * t, t * t, t, 1.0);
	vec4 dv = vec4(3.0 * t * t, 2.0 * t, 1.0, 0.0);
	pos = dot(c1, tv) * p1 + dot(c2, tv) * p2 + dot(c3, tv) * m1 + dot(c4, tv) * m2;
	der = dot(c1, dv) * p1 + dot(c2, dv) * p2 + dot(c3, dv) * m1 + dot(c4, dv) * m2;
}
// Neighbours p0 = index - 1, p1 = self, p2 = + 1, p3 = + 2 (clamped to the group); t_i = indices.
void sb_chain(vec3 own, float gi, float t, out vec3 pivot, out vec3 der) {
	float n = max(group_n, 1.0);
	vec3 st = (chain_end - chain_start) / max(n - 1.0, 1.0);
	float t0 = clamp(gi - 1.0, 0.0, n - 1.0);
	float t2 = clamp(gi + 1.0, 0.0, n - 1.0);
	float t3 = clamp(gi + 2.0, 0.0, n - 1.0);
	sb_hermite(own + (t0 - gi) * st, own, own + (t2 - gi) * st, own + (t3 - gi) * st,
			gi - t0, t2 - gi, t3 - t2, t, pivot, der);
}

// PoE chaintotrail body. width_cm = scale.x W Shape SOL (the shader computes it).
// face_cam: Binormal = cross(normalize(cam - Pivot), normalize(der)) (not renormalised).
// else:     f = rot(q, (0,0,-1)), xr = rot(q, (1,0,0)) (Godot: col1, col0 directions);
//           Binormal = cross(|dot(f, tn)| < .99 ? f : cross(tn, xr), tn).
// pos = Pivot - Binormal width (sat(uv).x 2 - 1); Normal = normalize(cross(T, B)), flipped
// to face the camera.
vec3 sb_ribbon_pos(mat4 M, vec3 cam, vec3 pivot, vec3 der, bool face_cam, float width_cm, float u,
		out vec3 n_out) {
	vec3 tn = poe_safe_norm(der);
	vec3 b;
	if (face_cam) {
		b = cross(normalize(cam - pivot), tn);
	} else {
		vec3 f = poe_safe_norm(M[1].xyz);
		vec3 xr = poe_safe_norm(M[0].xyz);
		b = cross(abs(dot(f, tn)) < 0.99 ? f : cross(tn, xr), tn);
	}
	vec3 pos = pivot - b * (width_cm * 0.01) * (poe_sat(u) * 2.0 - 1.0);
	vec3 nn = poe_safe_norm(cross(tn, b));
	if (dot(cam - pos, nn) < 0.0) nn = -nn;
	n_out = nn;
	return pos;
}


// PoE alpha_lifetime_mask: a = sat(lerp(a max(c, 0), a - (1 - max(c, 0)), er)).
float sb_alpha_lifetime(float a, float c, float er) {
	float m = max(c, 0.0);
	return poe_sat(mix(a * m, a - (1.0 - m), er));
}

// NOT IN SOURCE: PoE NodeIDHash (per graph node instance) is not available; one constant per
// material stands in.
uniform float node_hash = 0.37;
// PoE color_lifetime_emissivemulti_prelighting (Erosion None): EM = EM max(c, 0).
// INFERRED: EM is 0 in these unlit mats (no node writes it before), so this is a no-op kept for order.
vec3 sb_em_lifetime(vec3 em, float c) { return em * max(c, 0.0); }

#endif
