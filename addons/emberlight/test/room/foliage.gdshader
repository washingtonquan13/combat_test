shader_type spatial;
render_mode diffuse_lambert, cull_disabled;
uniform vec3 albedo : source_color = vec3(0.3, 0.5, 0.2);
uniform sampler2D leaves : filter_linear_mipmap, repeat_disable;
uniform float wind_t = 0.0;
uniform sampler2D gi_diffuse : hint_default_black, filter_nearest, repeat_disable;
uniform float ember = 0.0;
uniform float gi_on = 0.0;
uniform float gi_gain = 1.0;
void vertex() { // UV2.x: how freely this corner swings
	VERTEX.x += UV2.x * 0.10 * sin(wind_t * 2.6 + VERTEX.z * 2.0 * step(0.001, wind_t)) * step(0.001, wind_t);
	VERTEX.z += UV2.x * 0.05 * sin(wind_t * 4.1 + VERTEX.x * 3.0) * step(0.001, wind_t);
}
void fragment() {
	ALBEDO = albedo; ALPHA = texture(leaves, UV).r; ALPHA_SCISSOR_THRESHOLD = 0.5; SPECULAR = 0.0; ROUGHNESS = 0.8;
	if (ember > 0.5) { // Emberlight: what the picture shows, plus Godot's own bounced light for the share it does not show
		vec4 seen = texture(gi_diffuse, SCREEN_UV); bool cam = PROJECTION_MATRIX[3][3] == 0.0; // SDFGI reads materials through a flat camera
		EMISSION += cam ? seen.rgb * ALBEDO * (1.0 - METALLIC) : vec3(0.0); AO = cam ? seen.a : 1.0; AO_LIGHT_AFFECT = 0.0;
	}
	IRRADIANCE = vec4(texture(gi_diffuse, SCREEN_UV).rgb * gi_gain, gi_on);
}
void light() { DIFFUSE_LIGHT += max(dot(NORMAL, LIGHT), 0.0) * ATTENUATION * LIGHT_COLOR / PI; }
