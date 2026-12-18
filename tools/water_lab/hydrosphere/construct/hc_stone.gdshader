shader_type spatial;
// LAB ONLY: procedural flagstones so refraction has something to bend.
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://tools/water_lab/hydrosphere/construct/hc_common.gdshaderinc"

uniform vec3 base_col : source_color = vec3(0.36, 0.33, 0.29);
uniform float tile = 0.9;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 an = abs(wnrm);
	vec2 p = an.y > 0.5 ? wpos.xz : (an.x > an.z ? wpos.zy : wpos.xy);
	vec2 g = p / tile;
	g.x += floor(g.y) * 0.5;
	vec2 cell = floor(g);
	vec2 f = fract(g);
	float edge = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y));
	float mortar = 1.0 - smoothstep(0.015, 0.045, edge);
	float tv = wb_hash(vec3(cell, 3.0));
	float grit = wb_fbm(vec3(p * 6.0, 1.0));
	vec3 col = base_col * (0.75 + 0.5 * tv) * (0.8 + 0.35 * grit);
	col = mix(col, base_col * 0.35, mortar);
	ALBEDO = col;
	ROUGHNESS = 0.85;
	SPECULAR = 0.4;
}
