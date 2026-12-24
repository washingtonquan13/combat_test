shader_type spatial;
render_mode diffuse_lambert, cull_disabled;
uniform vec3 albedo : source_color = vec3(0.3, 0.5, 0.2);
uniform sampler2D leaves : filter_linear_mipmap, repeat_disable;
void fragment() {
	ALBEDO = albedo; ALPHA = texture(leaves, UV).r; ALPHA_SCISSOR_THRESHOLD = 0.5; SPECULAR = 0.0; ROUGHNESS = 0.9;
	RADIANCE = vec4(0, 0, 0, 1);
}
void light() { DIFFUSE_LIGHT += max(dot(NORMAL, LIGHT), 0.0) * ATTENUATION * LIGHT_COLOR / PI; }
