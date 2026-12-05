shader_type spatial;
// A cloud stand-in cube (vision_cones.gd): writes depth so an eye camera
// cannot see through fog or darkness. Only eye cameras may draw it. Cull
// masks keep it off the player's camera, but any other camera sharing the
// world (a cinematic shot, a terminal screen, a probe) would draw it, so
// the vertex stage throws it away unless the camera drawing it stands at
// one of the `eyes`, the way vision_cone_depth.gdshader guards its quad.
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled, ambient_light_disabled;

const int MAX_EYES = 8;
uniform vec3 eyes[MAX_EYES];
uniform int eye_count = 0;

void vertex() {
	vec3 camera = INV_VIEW_MATRIX[3].xyz;
	bool eye = false;
	for (int i = 0; i < eye_count; i++) {
		eye = eye || distance(camera, eyes[i]) <= 0.001;
	}
	if (eye) {
		POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	} else {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
}

void fragment() {
	ALBEDO = vec3(0.0);
}
