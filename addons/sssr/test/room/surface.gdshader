shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
#include "res://addons/sssr/sssr.gdshaderinc"
uniform vec3 albedo : source_color = vec3(0.7);
uniform vec3 emission = vec3(0.0);
uniform float spec = 0.5;
uniform float rough = 0.8;
uniform float metal = 0.0;
uniform int kind = 0;        // 1 floor with puddles, 2 brushed metal
uniform float sky_refl = 0.0; // 1: Godot's own reflection where no other is given
uniform float via_emission = 0.0;
uniform float irr_on = 0.0;  // trial: the texture is bounced light
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float wet_at(vec2 p) { return smoothstep(0.2, 0.7, sin(p.x * 1.7 + 0.4) + sin(p.y * 2.1 + p.x * 0.6 + 1.3) + 0.6 * sin(p.x * 3.9 - p.y * 2.7)); }
void fragment() {
	vec3 a = albedo; float r = rough;
	if (kind == 1) { float w = wet_at(wp.xz); r = mix(0.72, 0.04, w); a *= mix(1.0, 0.45, w); }
	if (kind == 2) r += 0.06 * sin(wp.y * 60.0);
	vec4 s = sssr_radiance(SCREEN_UV, PROJECTION_MATRIX, VIEWPORT_SIZE);
	ROUGHNESS = r; EMISSION = emission; ALBEDO = a; METALLIC = metal; SPECULAR = spec;
	if (via_emission > 0.5) {
		vec3 f0 = mix(vec3(0.16 * spec * spec), a, metal);
		EMISSION += sssr_emission(SCREEN_UV, PROJECTION_MATRIX, VIEWPORT_SIZE, f0, metal, r, dot(NORMAL, VIEW));
		METALLIC = metal * (1.0 - s.a); SPECULAR = spec * sqrt(1.0 - s.a); ALBEDO = a * (1.0 - metal) / max(1.0 - METALLIC, 1e-3); // what is left for Godot's own reflection
		if (s.a <= 0.0) ALBEDO = a;
	}
	RADIANCE = irr_on > 0.5 ? vec4(0, 0, 0, 1) : via_emission > 0.5 ? vec4(0) : vec4(s.rgb, max(s.a, 1.0 - sky_refl));
	IRRADIANCE = vec4(s.rgb, irr_on * s.a);
}
void light() {
	float nl = max(dot(NORMAL, LIGHT), 0.0);
	DIFFUSE_LIGHT += nl * ATTENUATION * LIGHT_COLOR / PI;
	vec3 h = normalize(VIEW + LIGHT); float al = max(ROUGHNESS * ROUGHNESS, 0.002), a2 = al * al, nh = max(dot(NORMAL, h), 0.0), nv = max(dot(NORMAL, VIEW), 1e-4);
	float d = nh * nh * (a2 - 1.0) + 1.0; float vis = 0.5 / max(nl * sqrt(nv * nv * (1.0 - a2) + a2) + nv * sqrt(nl * nl * (1.0 - a2) + a2), 1e-5);
	vec3 f0 = via_emission > 0.5 ? mix(vec3(0.16 * spec * spec), albedo, metal) : mix(vec3(0.16 * spec * spec), ALBEDO, METALLIC); vec3 f = f0 + (1.0 - f0) * pow(1.0 - max(dot(LIGHT, h), 0.0), 5.0);
	SPECULAR_LIGHT += f * a2 / (PI * d * d) * vis * nl * ATTENUATION * LIGHT_COLOR * SPECULAR_AMOUNT;
}
