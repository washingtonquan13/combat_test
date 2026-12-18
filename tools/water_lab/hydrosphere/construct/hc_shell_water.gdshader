shader_type spatial;
// Hydrosphere construct: the water pulse's shockwave shell. A clear,
// refracting skin: the scene behind bends strongly at the rim, a faint
// blue tint, a thin bright edge, flecked with spray-white where noise peaks.
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx, shadows_disabled;

#include "res://tools/water_lab/hydrosphere/construct/hc_common.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float strength = 1.0;
uniform float time = 0.0;
uniform float seed = 0.0;
uniform float refract_strength = 0.05;
uniform vec3 tint : source_color = vec3(0.62, 0.85, 1.0);

varying vec3 obj_n;

void vertex() {
	obj_n = normalize(VERTEX);
}

void fragment() {
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - ndv, 2.0);
	float n = wb_fbm(obj_n * 5.0 + vec3(seed, -time * 3.0, time * 2.0));
	vec3 N = normalize(NORMAL + (VIEW_MATRIX * vec4(obj_n, 0.0)).xyz * (n - 0.5) * 0.6);
	vec2 off = vec2(N.x, -N.y) * refract_strength * (0.3 + 2.0 * rim) * strength;
	vec3 refr = wb_refract(screen_tex, depth_tex, SCREEN_UV, off, -VERTEX.z, INV_PROJECTION_MATRIX, 0.8);
	float fleck = smoothstep(0.68, 0.8, n) * rim;
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
	EMISSION = refr * mix(vec3(1.0), tint, 0.5 + 0.5 * rim) * 1.05 + vec3(0.7, 0.85, 1.0) * (fres * 0.6 + fleck * 0.6);
	ALBEDO = vec3(0.9, 0.95, 1.0) * fleck * 0.5;
	ROUGHNESS = 0.08;
	SPECULAR = 0.6;
	NORMAL = N;
	ALPHA = clamp((0.15 + rim * 0.85 + fleck) * strength, 0.0, 1.0);
}
