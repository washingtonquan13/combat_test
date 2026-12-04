shader_type spatial;
// One NPC's eye. A full-screen quad that only the eye's own camera draws:
// it reads that camera's depth buffer and writes how far each pixel is
// from the eye, as a fraction of `range`, into the eye's viewport. The
// cone tint (vision_cone_tint.gdshader) compares against it, the way a
// shadow map is read.
//
// Every camera sharing the world would draw this quad too, so the vertex
// stage throws it away unless the camera drawing it stands at `eye`.
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled, ambient_light_disabled;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 eye;
uniform float range = 18.0;

void vertex() {
	vec3 camera = INV_VIEW_MATRIX[3].xyz;
	if (distance(camera, eye) > 0.001) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	} else {
		POSITION = vec4(VERTEX.xy, 1.0, 1.0);
	}
}

void fragment() {
	float depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	float d = 1.0;
	if (depth > 0.0) {
		vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
		d = clamp(length(view.xyz / view.w) / range, 0.0, 1.0);
	}
	ALBEDO = vec3(d);
	ALPHA = 1.0;
}
