shader_type spatial;
// Hydrosphere construct: the rings its drips throw up in the real Water
// puddle under the globe (the puddle itself is the Water surface; this
// draws only the rings, on the decal-free layer just over its sheen).
// The ring loop is the old hc_puddle.gdshader's: 7 drips cycling, each
// landing somewhere within drip_r and spreading a 5 cm ring to 0.45 m as
// it fades. A ring is the pool's own dark glossy water tilted, so it
// catches the sky on one side; between rings the quad is clear.
// `rain` fades the rings out (after the collapse), `cover` the lot.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx, shadows_disabled;

#include "res://systems/surface_system/ground_outline.gdshaderinc"

uniform vec3 center = vec3(0.0);
uniform float drip_r = 0.66;     // where drips land
uniform float cover = 1.0;
uniform float rain = 1.0;
uniform float time = 0.0;
uniform float seed = 0.0;
uniform vec3 water_color : source_color = vec3(0.015, 0.03, 0.04);
uniform vec3 sky_tint : source_color = vec3(0.55, 0.64, 0.74);
uniform float ring_alpha = 1.6;
uniform float ring_glint = 0.6;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 rel = wpos.xz - center.xz;
	vec2 grad = vec2(0.0);
	for (int i = 0; i < 7; i++) {
		float per = 0.7 + 0.3 * fract(float(i) * 0.618);
		float tc = time / per + float(i) * 0.37 + seed;
		float cyc = floor(tc);
		float aa = fract(tc);
		float hx = fract(sin(cyc * 12.9898 + float(i) * 78.233) * 43758.545);
		float hz = fract(sin(cyc * 39.346 + float(i) * 11.135) * 24634.633);
		float rr = sqrt(hx) * drip_r;
		vec2 c = vec2(cos(hz * TAU), sin(hz * TAU)) * rr;
		vec2 v = rel - c;
		float dd = length(v);
		float x = (dd - aa * 0.45) / 0.05;
		float amp = (1.0 - aa) * (1.0 - aa) * exp(-x * x);
		grad += normalize(v + vec2(1e-4)) * cos(x * 2.4) * amp;
	}
	grad *= rain;
	float g = length(grad);
	vec3 nw = normalize(vec3(-grad.x * 0.35, 1.0, -grad.y * 0.35));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = 0.04 + 0.96 * pow(1.0 - ndv, 5.0);
	ALBEDO = water_color;
	ROUGHNESS = 0.12;
	SPECULAR = 0.5;
	EMISSION = sky_tint * (fres * 0.12 + g * ring_glint) * cover;
	ALPHA = clamp(g * ring_alpha, 0.0, 0.9) * cover * ground_outline(wpos.xz);
}
