// Particle facing for the Siren lab's quads (written for the lab).
// billboard 0: mesh as oriented by the particle transform
//           1: camera-facing, sized by the particle basis lengths
//           2: axial: keeps the particle's Y axis (velocity / emission
//              direction) and turns around it to face the camera
//           3: camera-facing, size from the basis lengths, fixed world-up roll
uniform int billboard = 0;

#define SIREN_BILLBOARD \
	if (billboard == 1 || billboard == 3) { \
		vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz)); \
		mat4 bb = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]); \
		MODELVIEW_MATRIX = VIEW_MATRIX * bb * mat4(vec4(sc.x, 0.0, 0.0, 0.0), vec4(0.0, sc.y, 0.0, 0.0), vec4(0.0, 0.0, sc.z, 0.0), vec4(0.0, 0.0, 0.0, 1.0)); \
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX); \
	} else if (billboard == 2) { \
		vec3 yax = MODEL_MATRIX[1].xyz; \
		float ly = length(yax); \
		float lx = length(MODEL_MATRIX[0].xyz); \
		vec3 y = ly > 1e-6 ? yax / ly : vec3(0.0, 1.0, 0.0); \
		vec3 to_cam = normalize(INV_VIEW_MATRIX[3].xyz - MODEL_MATRIX[3].xyz); \
		vec3 x = cross(y, to_cam); \
		x = length(x) > 1e-5 ? normalize(x) : vec3(1.0, 0.0, 0.0); \
		vec3 z = cross(x, y); \
		mat4 bb = mat4(vec4(x * lx, 0.0), vec4(y * ly, 0.0), vec4(z * lx, 0.0), MODEL_MATRIX[3]); \
		MODELVIEW_MATRIX = VIEW_MATRIX * bb; \
		MODELVIEW_NORMAL_MATRIX = mat3(VIEW_MATRIX) * mat3(x, y, z); \
	}
