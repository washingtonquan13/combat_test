shader_type spatial;
render_mode blend_premul_alpha, cull_disabled, depth_draw_never;
// Vitruvian's material "Tearline": clear water of 1.406, roughness 0, under a quarter of a coat of 1.5, all at 0.231 of its strength.
// Not here: the bending of what is behind it, and the coat's roughness of 0.03.
#include "res://systems/unit_system/portrait.gdshaderinc"
#include "eye_mirror.gdshaderinc"
uniform vec3 eye_at; // the ball's middle and radius, in the strip's own space
uniform float eye_radius = 1.0;
uniform mat3 eye_turned = mat3(1.0); // from the strip's space to the eye's own, which looks about
const float SHINE = 0.236;
const float LOST = 0.08; // what goes astray in its bent ways, as measured in Blender with and without
varying vec3 on_ball;

float shines(float facing) {
	return 0.231 * (grows(0.0285, facing) + 0.25 * grows(0.04, facing));
}

void vertex() {
	on_ball = eye_turned * (VERTEX - eye_at) / eye_radius;
	POSITION = portrait_clip((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

void fragment() {
	float facing = dot(NORMAL, VIEW);
	ALBEDO = vec3(0.0);
	float shine = shines(facing);
	ALPHA = 1.0 - (1.0 - shine) * (1.0 - LOST);
	ROUGHNESS = 0.0;
	SPECULAR = SHINE;
	mat3 to_own = eye_turned * transpose(mat3(MODEL_MATRIX)) * mat3(INV_VIEW_MATRIX);
	open_sky = face_in_way(on_ball, normalize(to_own * reflect(-VIEW, NORMAL))) ? 0.0 : 1.0;
	RADIANCE = vec4(0.0, 0.0, 0.0, mix(1.0, too_much(shine, SHINE, 0.0, facing), open_sky));
}

void light() {
	SPECULAR_LIGHT += lamp_in_mirror(NORMAL, VIEW, LIGHT) * shines(dot(NORMAL, VIEW)) * open_sky * ATTENUATION * LIGHT_COLOR;
}
