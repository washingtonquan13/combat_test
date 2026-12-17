// LAB ONLY. Vertex stage shared by the GPU-particle materials of
// light_proj_impact.pet (holy projectile impact). Needs holy_common first and
// render_mode skip_vertex_transform.
//
// Contract with proj_process.gdshader (other agent; read-only for us):
//   INSTANCE_CUSTOM = (roll rad, particle phase 0..1, seed 0..1, 0)
//   COLOR           = (1, 1, 1, vertex alpha curve)   (VertexColour / LifetimeData A)
//   QuadMesh 1x1; 1 unit = 1 cm is already folded into TRANSFORM.
//   TRANSFORM basis by face lock:
//     0 Camera                 : camera-space matrix (Rotate_Local, Scale_OverLife,
//                                RandomScale already applied). We billboard it.
//     1/2 Camera_Velocity /
//         Old_Camera_Velocity  : column 1 = world velocity dir * y scale. We build the
//                                camera-facing quad around it.
//     3 Along, 4 Z             : full world basis (mesh particles).
// So Scale_OverLife, VelocityScale_XYZ, Rotate_Local and MeshParticle_RandomScale
// nodes of the .mat stacks are NOT repeated here (PoE: they are vertex nodes;
// the process shader evaluates them).
#ifndef HOLY_SPRITE_INC
#define HOLY_SPRITE_INC

uniform int face_lock = 0;

varying vec4 v_vc;    // PoE VertexColor @VertexInit
varying vec4 v_cus;   // (roll, ParticlePhase, RandomSeed, 0)
varying vec3 v_wp;    // world position, Godot m (after every vertex node)
varying vec3 v_wn;    // world mesh normal (TBN z), not flipped for back faces

// Godot mesh vertex -> world, per face lock. n_out = world mesh normal.
vec3 holy_sprite_world(int face, mat4 M, mat4 inv_view, vec3 cam, vec3 v, vec3 n, out vec3 n_out) {
	vec3 o = M[3].xyz;
	if (face == 0) {
		// INFERRED: PoE Camera face lock = the local frame is camera space.
		mat3 b = mat3(inv_view) * mat3(M);
		n_out = normalize(mat3(inv_view) * (mat3(M) * n));
		return o + b * v;
	} else if (face == 1 || face == 2) {
		// INFERRED: Camera_Velocity quad: y along velocity, x = y cross to-camera
		// (siren_billboard mode 2 axial).
		float ly = length(M[1].xyz);
		vec3 y = ly > 1e-8 ? M[1].xyz / ly : vec3(0.0, 1.0, 0.0);
		vec3 tc = normalize(cam - o);
		vec3 x = cross(y, tc);
		x = length(x) > 1e-6 ? normalize(x) : normalize(cross(y, abs(y.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
		vec3 z = cross(x, y);
		n_out = z;
		return o + x * (v.x * length(M[0].xyz)) + y * (v.y * ly) + z * (v.z * length(M[2].xyz));
	}
	n_out = normalize(mat3(M) * n);
	return (M * vec4(v, 1.0)).xyz;
}

// PoE CameraDepthBias (WorldTransform_Final): pos += normalize(cam - pos) * bias cm.
vec3 holy_cam_bias(vec3 wp, vec3 cam, float bias_cm) {
	return wp + normalize(cam - wp) * bias_cm * 0.01;
}

// PoE ModelTransformDecompose().scale in the PoE axis order (x, y, z):
// PoE local y = Godot local z (P maps PoE (x,y,z) -> Godot (x,-z,y)).
vec3 holy_model_scale_poe(mat4 M) {
	return vec3(length(M[0].xyz), length(M[2].xyz), length(M[1].xyz));
}

#define HOLY_SPRITE_BEGIN v_vc = COLOR; v_cus = INSTANCE_CUSTOM; vec3 wn; vec3 wp = holy_sprite_world(face_lock, MODEL_MATRIX, INV_VIEW_MATRIX, CAMERA_POSITION_WORLD, VERTEX, NORMAL, wn);
#define HOLY_SPRITE_END v_wp = wp; v_wn = wn; VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz; NORMAL = normalize(mat3(VIEW_MATRIX) * wn);

#endif
