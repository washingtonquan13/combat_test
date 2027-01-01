shader_type spatial;
// Vitruvian's material "Sclera_Cornea": glass where its picture is clear, the white where it is solid, mixed by the picture's alpha.
// This is its mirror, over black.
#include "eye_white_body.gdshaderinc"
#include "eye_mirror.gdshaderinc"
varying vec3 plain; // the surface without the white's relief, which would break a soft highlight into dots
void fragment() {
	vec3 smooth_normal = NORMAL;
	plain = NORMAL;
	float fresnel = 0.025 + 0.975 * pow(1.0 - clamp(dot(smooth_normal, VIEW), 0.0, 1.0), 5.0);
	ALBEDO = vec3(0.0); // the white itself: eye_within.gdshader; what is behind the glass: eye_seen.gdshader
	NORMAL_MAP = texture(white_relief, UV).xyz;
	ROUGHNESS = 0.0;
	SPECULAR = SHINE;
	mat3 to_socket = eye_turned * transpose(mat3(MODEL_MATRIX)) * mat3(INV_VIEW_MATRIX);
	open_sky = face_in_way(eye_turned * on_ball, normalize(to_socket * reflect(-VIEW, smooth_normal))) ? 0.0 : 1.0;
	RADIANCE = vec4(0.0, 0.0, 0.0, mix(1.0, too_much(fresnel, SHINE, 0.0, dot(smooth_normal, VIEW)), open_sky));
}

void light() {
	float lamp = lamp_soft > 0.0 ? lamp_spread(normalize(plain), VIEW, LIGHT, lamp_soft) : lamp_in_mirror(NORMAL, VIEW, LIGHT);
	SPECULAR_LIGHT += lamp * grows(0.025, dot(NORMAL, VIEW)) * open_sky * ATTENUATION * LIGHT_COLOR;
}
