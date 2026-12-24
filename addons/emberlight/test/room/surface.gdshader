shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
uniform vec3 albedo : source_color = vec3(0.7);
uniform vec3 emission = vec3(0.0);
uniform float spec = 0.0;
uniform float rough = 0.8;
uniform sampler2D gi_diffuse : hint_default_black, filter_nearest, repeat_disable;
uniform sampler2D gi_specular : hint_default_black, filter_nearest, repeat_disable;
uniform float ember = 0.0;
uniform float gi_on = 0.0; // 1: bounced light comes from gi_diffuse instead of Godot
uniform float gi_gain = 1.0;
uniform float gi_spec_gain = 0.0;
uniform float gi_only = 0.0; // 1: show the bounced light alone
void fragment() {
	ALBEDO = mix(albedo, vec3(1.0), gi_only);
	EMISSION = emission;
	SPECULAR = spec;
	ROUGHNESS = rough;
	if (ember > 0.5) { // Emberlight: what the picture shows, plus Godot's own bounced light for the share it does not show
		vec4 seen = texture(gi_diffuse, SCREEN_UV); bool cam = PROJECTION_MATRIX[3][3] == 0.0; // SDFGI reads materials through a flat camera
		EMISSION += cam ? seen.rgb * ALBEDO * (1.0 - METALLIC) : vec3(0.0); AO = cam ? seen.a : 1.0; AO_LIGHT_AFFECT = 0.0;
	}
	IRRADIANCE = vec4(texture(gi_diffuse, SCREEN_UV).rgb * gi_gain, gi_on);
	RADIANCE = vec4(texture(gi_specular, SCREEN_UV).rgb * gi_spec_gain, gi_on);
}
void light() {
	if (gi_only < 0.5) {
		DIFFUSE_LIGHT += max(dot(NORMAL, LIGHT), 0.0) * ATTENUATION * LIGHT_COLOR / PI;
		vec3 h = normalize(VIEW + LIGHT);
		float a = max(ROUGHNESS * ROUGHNESS, 0.002);
		float d = dot(NORMAL, h) * dot(NORMAL, h) * (a * a - 1.0) + 1.0;
		SPECULAR_LIGHT += spec * 0.08 * a * a / (4.0 * PI * d * d) * max(dot(NORMAL, LIGHT), 0.0) * ATTENUATION * LIGHT_COLOR;
	}
}
