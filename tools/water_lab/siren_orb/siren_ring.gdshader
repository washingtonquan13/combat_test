// AoE L1 nova_aoe_water: ForegroundAlphaBlend, unlit, flat on the ground.
// Written from the siren nova_aoe_water.mat and the graph decodes
// (notes/water_orb_siren.md); no PoE code. Order as in the mat:
//   BasicColour aoe_ring.
//   Collapse_UVs (-2.5, 5): f = 1 - length(uv - 0.5) (radial);
//     k = -2.5 + 7.5 x alpha; uv' = lerp(uv, (uv - 0.5) k + 0.5, sat(SS(1, 0.725)(f)));
//     rgb = lum ^ 1 x sat(SS(0.625, 0.935)(f)) (exponent FitRange(1; 1, 1.25) = 1).
//   Mask_AlbedoLuminance: a = sat(SS(centre, 0.1)(lum) ^ 0.5) x a,
//     centre = FitRange(alpha, 0..1 -> 0.15..0).
//   RGBMult_Albedo_HDR (0.797, 0.899, 1) sRGB x 0.6.
//   AlbedoAdd_Tex shockwave: s = SS(0.7, 0.4)(luma(shock(muddle(uv))) x 1.3)
//     x sat(FitRange(alpha, 0.15..1 -> 0..1)); muddle freq 2, int 0.025,
//     scroll (0.5, 0.5); rgb = lerp(rgb, (rgb + c) x 1.504, s),
//     c = (0.797, 0.918, 1) sRGB. "09. Alpha Mask" is unset (default off).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

#include "res://tools/water_lab/siren_orb/siren_common.gdshaderinc"

uniform sampler2D tex_a : source_color, filter_linear_mipmap, repeat_disable;   // aoe_ring (BasicColour, srgb true)
uniform sampler2D tex_b : filter_linear_mipmap, repeat_enable;    // shockwave
uniform sampler2D tex_c : filter_linear_mipmap, repeat_enable;    // muddle
uniform float clock = 0.0;
uniform vec3 albedo_col = vec3(0.797, 0.899, 1.0);   // sRGB picker value
uniform float albedo_gain = 0.6;
uniform vec2 collapse = vec2(-2.5, 5.0);
uniform vec4 add_col = vec4(0.7969, 0.9182, 1.0, 1.5042);   // sRGB rgb, w multiplier
uniform float add_int = 1.3;
uniform vec2 add_ss = vec2(0.7, 0.4);
uniform vec4 add_muddle = vec4(2.0, 0.025, 0.5, 0.5);   // freq, intensity, scroll

varying float v_alpha;

void vertex() {
	v_alpha = COLOR.a;
}

float lum3(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

void fragment() {
	float va = v_alpha;
	float f = clamp(1.0 - length(UV - 0.5), 0.0, 1.0);
	float k = mix(collapse.x, collapse.y, va);
	vec2 uv = mix(UV, (UV - 0.5) * k + 0.5, clamp(siren_smoothstep(1.0, 0.725, f), 0.0, 1.0));
	vec4 ring = texture(tex_a, uv);
	float lum = lum3(ring.rgb) * clamp(siren_smoothstep(0.625, 0.935, f), 0.0, 1.0);
	vec3 alb = vec3(lum);
	float centre = mix(0.15, 0.0, va);
	float a = clamp(pow(max(siren_smoothstep(centre, 0.1, lum), 0.0), 0.5), 0.0, 1.0) * ring.a * va;   // running alpha = tex.a x vc.a
	alb *= pow(albedo_col, vec3(2.2)) * albedo_gain;
	vec2 muv = UV + (texture(tex_c, UV * add_muddle.x + add_muddle.zw * clock).rg - 0.5) * add_muddle.y;
	float s = clamp(siren_smoothstep(add_ss.x, add_ss.y, lum3(texture(tex_b, muv).rgb) * add_int), 0.0, 1.0);
	s *= clamp((va - 0.15) / 0.85, 0.0, 1.0);
	alb = mix(alb, (alb + pow(add_col.rgb, vec3(2.2))) * add_col.w, s);
	ALBEDO = alb;
	ALPHA = clamp(a, 0.0, 1.0);
}
