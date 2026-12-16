// water_trail.mat on the water_trl ribbon (ForceAdditive, lit). UV.x runs along the trail, UV.y across.
// COLOR.a = segment colour alpha (1 -> 0.15 over the 1 s segment life).
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, shadows_disabled;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"

uniform sampler2D clr_tex : source_color, filter_linear_mipmap, repeat_enable;   // my blood-like colour map
uniform sampler2D nrm_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D cells : filter_linear_mipmap, repeat_enable;
uniform sampler2D grit : filter_linear_mipmap, repeat_enable;
uniform sampler2D flow_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D muddle : filter_linear_mipmap, repeat_enable;

varying float v_alpha;

vec3 hue_shift(vec3 c, float shift, float sat) {
	// Rotate hue by `shift` turns, then scale saturation by (1 + sat).
	const vec3 k = vec3(0.57735);
	float a = shift * 6.2831853;
	vec3 r = c * cos(a) + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - cos(a));
	float l = luma(r);
	return max(mix(vec3(l), r, 1.0 + sat), vec3(0.0));
}

void vertex() {
	v_alpha = COLOR.a;
}

void fragment() {
	float a = v_alpha;
	vec2 uv = (UV - 0.5) / vec2(1.5, 1.25) + 0.5;   // UV_CTRLs (0.5, 0.25), read as 1 + value
	uv += vec2(-0.5, -0.1) * TIME;
	float ma = pow(clamp(fit_range(a, 0.0, 1.0, 0.15, 0.0), 0.0, 1.0), 5.0);
	uv += (texture(flow_tex, uv * 2.0 + vec2(0.5, -0.1) * TIME).rg - 0.5) * ma;
	vec4 c = texture(clr_tex, uv);
	vec3 col = hue_shift(c.rgb, 0.525, -0.45);
	float g = texture(grit, uv * vec2(2.0, 1.5) + vec2(0.2, 0.0) * TIME).a;
	col *= g * 3.0;
	float alpha = c.a * pow(g, 0.2);
	vec2 auv = uv * vec2(2.0, 3.0);
	auv += (texture(muddle, auv + 0.5 * TIME).rg - 0.5) * 0.1;
	float add = poe_ss(1.0, 0.5901, texture(cells, auv).r);
	col += vec3(1.0, 0.8509, 0.7888) * 1.5 * add * smoothstep(0.4658, 0.5155, alpha);
	float lm = texture(cells, UV * vec2(0.5, 4.0)).r;
	float thr = mix(0.8, 0.2, a);
	alpha *= smoothstep(thr, thr + (1.0 - 0.85), lm + 0.85 - 0.5);
	float vm = clamp(4.0 * UV.y * (1.0 - UV.y) * 2.0 - 0.25, 0.0, 1.0);
	alpha *= vm * a;
	vec3 nm = texture(nrm_tex, uv).rgb;
	vec3 nd = texture(nrm_tex, uv * 2.0).rgb;
	NORMAL_MAP = normalize(mix(nm, nd, 0.5));
	NORMAL_MAP_DEPTH = 1.5;
	ALBEDO = col * alpha;
	ROUGHNESS = 1.0 - 0.75 * 0.6;
	ALPHA = 1.0;
}
