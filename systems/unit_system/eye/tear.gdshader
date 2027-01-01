shader_type spatial;
render_mode blend_premul_alpha, cull_disabled, depth_draw_never;
// Vitruvian's material "Tearline": clear water of 1.406, roughness 0, under a quarter of a coat of 1.5, all at 0.231 of its strength.
// Not here: the bending of what is behind it, and the coat's roughness of 0.03.
#include "res://systems/unit_system/portrait.gdshaderinc"
#include "eye_look.gdshaderinc"
#include "eye_mirror.gdshaderinc"
uniform vec3 eye_at; // the ball's middle and radius, in the strip's own space
uniform float eye_radius = 1.0;
const float SHINE = 0.236;
const float LOST = 0.08; // what goes astray in its bent ways, as measured in Blender with and without
varying vec3 in_socket;

float shines(float facing) {
	return 0.231 * (grows(0.0285, facing) + 0.25 * grows(0.04, facing));
}

// A mirror that bends much within one pixel shows the lamp as loose specks: there the spread is widened by how much it bends.
float soft_here(vec3 normal, float rough) {
	vec3 over = dFdx(normal);
	vec3 down_by = dFdy(normal);
	float more = min(0.5 * (dot(over, over) + dot(down_by, down_by)), 0.18);
	return pow(pow(rough, 4.0) + more, 0.25);
}

void vertex() {
	in_socket = (VERTEX - eye_at) / eye_radius;
	POSITION = portrait_clip((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

void fragment() {
	float facing = dot(NORMAL, VIEW);
	ALBEDO = vec3(0.0);
	float shine = shines(facing);
	ALPHA = 1.0 - (1.0 - shine) * (1.0 - LOST);
	ROUGHNESS = 0.0;
	SPECULAR = SHINE;
	mat3 to_socket = transpose(mat3(normalize(MODEL_MATRIX[0].xyz), normalize(MODEL_MATRIX[1].xyz), normalize(MODEL_MATRIX[2].xyz))) * mat3(INV_VIEW_MATRIX);
	open_sky = face_in_way(in_socket, normalize(to_socket * reflect(-VIEW, NORMAL))) ? 0.0 : 1.0;
	RADIANCE = vec4(0.0, 0.0, 0.0, mix(1.0, too_much(shine, SHINE, 0.0, facing), open_sky));
}

void light() {
	float lamp = lamp_soft > 0.0 ? lamp_spread(NORMAL, VIEW, LIGHT, soft_here(NORMAL, lamp_soft)) : lamp_in_mirror(NORMAL, VIEW, LIGHT);
	SPECULAR_LIGHT += lamp * shines(dot(NORMAL, VIEW)) * open_sky * ATTENUATION * LIGHT_COLOR;
}
