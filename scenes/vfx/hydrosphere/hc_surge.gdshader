shader_type spatial;
// Hydrosphere construct: the water pulse's moving surge wall. A ring band
// mesh (UV.x = angle, UV.y = across the wave from the back foot, over the
// crest, down the steep front face) bent into a breaking-wave cross section.
// Clear water in the globe's language: refracts the ground behind it, tinted
// by absorption (deeper at the crest), thin bright fresnel rim, faint wisps,
// only a thin lace of white on the crest line.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx, shadows_disabled;

#include "res://scenes/vfx/hydrosphere/hc_common.gdshaderinc"
#include "res://systems/surface_system/ground_outline.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float front = 1.0;
uniform float height = 0.55;
uniform float back_len = 1.0;       // length of the trailing back slope
uniform float strength = 1.0;
uniform float time = 0.0;
uniform float seed = 0.0;
uniform float refract_strength = 0.07;
uniform vec3 absorb_coef = vec3(0.62, 0.34, 0.2);
uniform vec3 scatter_col : source_color = vec3(0.16, 0.3, 0.38);
uniform vec3 sky_col : source_color = vec3(0.76, 0.86, 0.95);
uniform vec3 rim_col : source_color = vec3(0.85, 0.95, 1.0);

varying float ang;
varying float sv;
varying float crest;
varying vec3 wv;

void vertex() {
	ang = UV.x * TAU;
	sv = UV.y;
	vec3 ring = vec3(cos(ang), 0.0, sin(ang));
	float hn = wb_fbm(vec3(ring.xz * 3.0, seed + time * 0.5));
	float h = height * (0.7 + 0.6 * hn) * sqrt(max(strength, 0.0));
	float fr = front + (hn - 0.5) * 0.35;
	float r;
	float y;
	if (sv < 0.72) {
		// long back slope rising to the crest
		float s = sv / 0.72;
		r = fr - back_len * (1.0 - s) - 0.08;
		y = h * pow(sin(s * PI * 0.5), 1.6);
	} else {
		// steep front face, curling slightly forward at the top
		float s = (sv - 0.72) / 0.28;
		r = fr - 0.08 + 0.12 * s + 0.08 * sin(s * PI);
		y = h * (1.0 - s * s);
	}
	float cd = (sv - 0.72) / 0.07;
	crest = exp(-cd * cd);   // not pow(): negative base is NaN
	VERTEX = ring * max(r, 0.05) + vec3(0.0, y, 0.0);
	wv = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 N = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
	if (dot(N, VIEW) < 0.0) {
		N = -N;
	}
	float rip = wb_fbm(vec3(wv.xz * 3.0, time * 1.5 + seed));
	N = normalize(N + (VIEW_MATRIX * vec4((rip - 0.5) * 0.5, 0.0, (wb_noise(vec3(wv.xz * 4.0, time + seed)) - 0.5) * 0.5, 0.0)).xyz);
	float ndv = clamp(dot(N, VIEW), 0.0, 1.0);
	float fres = 0.03 + 0.97 * pow(1.0 - ndv, 5.0);
	// thicker water toward the crest: stronger lens, deeper absorption
	float thick = 0.3 + 0.7 * crest * ndv;
	vec2 off = N.xy * vec2(1.0, -1.0) * refract_strength * (0.6 + 1.2 * crest);
	vec3 refr = wb_refract(screen_tex, depth_tex, SCREEN_UV, off, -VERTEX.z, INV_PROJECTION_MATRIX, 0.6);
	vec3 trans = exp(-absorb_coef * (0.4 + 1.6 * thick));
	// only a thin broken lace of white right on the crest line
	float fn = wb_fbm(vec3(cos(ang) * 14.0, sin(ang) * 14.0, sv * 6.0 - time * 3.0) + seed);
	float foam = smoothstep(0.62, 0.8, fn + crest * 0.3) * crest * 0.55;
	// wispy strands running along the wall
	float st = wb_fbm(vec3(cos(ang) * 9.0, sin(ang) * 9.0, sv * 3.0 - time * 1.6) + seed * 1.3);
	float wisp = pow(1.0 - clamp(abs(st - 0.5) * 14.0, 0.0, 1.0), 3.0) * 0.18;
	vec3 rim = rim_col * (pow(1.0 - ndv, 6.0) * 0.35 + crest * 0.12 + wisp);
	vec3 body = refr * trans + scatter_col * (1.0 - trans.g) * 0.3;
	EMISSION = mix(body * (1.0 - fres) + sky_col * fres * 0.5 + rim, vec3(0.0), foam);
	ALBEDO = vec3(0.9, 0.95, 1.0) * foam * 0.8;
	ROUGHNESS = mix(0.06, 0.6, foam);
	SPECULAR = 0.55;
	NORMAL = N;
	// feet fade into the wet ground; the whole wall fades with strength
	float feet = smoothstep(0.0, 0.25, sv) * (1.0 - smoothstep(0.93, 1.0, sv));
	ALPHA = clamp(0.92 * feet * min(strength * 1.5, 1.0), 0.0, 1.0) * ground_outline(wv.xz);
}
