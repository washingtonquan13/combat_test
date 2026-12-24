shader_type spatial;
render_mode diffuse_lambert, specular_disabled, cull_disabled;
uniform sampler2D picture : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D strands : repeat_disable, filter_linear_mipmap_anisotropic;
uniform vec3 tint : source_color = vec3(1.0);
uniform float hair = 0.0;
uniform float eye = 0.0;
uniform sampler2D gi_diffuse : hint_default_black, filter_nearest, repeat_disable;
uniform float ember = 0.0;
uniform float gi_on = 0.0;
uniform float gi_gain = 1.0;
void fragment() {
	if (hair > 0.5) { vec4 h = texture(strands, UV); ALBEDO = tint * mix(1.0, h.r * 2.0, 0.8); ALPHA = h.a; ALPHA_SCISSOR_THRESHOLD = 0.35; NORMAL = FRONT_FACING ? NORMAL : -NORMAL; }
	else if (eye > 0.5) ALBEDO = mix(vec3(0.6), vec3(0.02), step(0.86, UV.x));
	else ALBEDO = texture(picture, UV).rgb * tint;
	if (ember > 0.5) { vec4 seen = texture(gi_diffuse, SCREEN_UV); bool cam = PROJECTION_MATRIX[3][3] == 0.0; EMISSION += cam ? seen.rgb * ALBEDO : vec3(0.0); AO = cam ? seen.a : 1.0; AO_LIGHT_AFFECT = 0.0; }
	IRRADIANCE = vec4(texture(gi_diffuse, SCREEN_UV).rgb * gi_gain, gi_on);
	RADIANCE = vec4(0.0, 0.0, 0.0, gi_on);
}
void light() { DIFFUSE_LIGHT += max(dot(NORMAL, LIGHT), 0.0) * ATTENUATION * LIGHT_COLOR / PI; }
