// AoE L1 nova_aoe_water: ForegroundAlphaBlend, unlit, flat on the ground.
// Re-expressed from textures/water_dump_01_aoe/nova_aoe_water.mat and the graph
// decodes (notes/siren_parity_ground_post.md); no PoE code. Mat order:
//   BasicColour aoe_ring (mat overrides the slot to srgb false).
//   Collapse_UVs (-2.5, 5).
//   Mask_AlbedoLuminance (centre by alpha, SS(., 0.1), power 0.5).
//   RGBMult_Albedo_HDR (0.7969, 0.8989, 1) x 0.6, 1 degree hue remap.
//   AlbedoAdd_Tex shockwave, by alpha.
//   HeightTerrainProject 0.1 (vertex lift: emitter side).
// ForegroundAlphaBlend's blend state is engine code (not on disk): read as a
// plain alpha blend drawn late, depth-tested, no depth write.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

#include "res://tools/water_lab/siren_orb/siren_common.gdshaderinc"

uniform sampler2D tex_a : filter_linear_mipmap, repeat_disable;   // aoe_ring (srgb false in the mat)
uniform sampler2D tex_b : filter_linear_mipmap, repeat_enable;    // shockwave (srgb false)
uniform sampler2D tex_c : filter_linear_mipmap, repeat_enable;    // muddle (srgb false)
uniform float clock = 0.0;
uniform vec3 albedo_col = vec3(0.7969165, 0.8989055, 1.0);   // srgb-flagged colour
uniform float albedo_gain = 0.6;
uniform vec2 collapse = vec2(-2.5, 5.0);
uniform vec4 add_col = vec4(0.7969165, 0.9181703, 1.0, 1.5042365);   // srgb-flagged rgb, w multiplier
uniform float add_int = 1.3;
uniform vec2 add_ss = vec2(0.7, 0.4);
uniform vec4 add_muddle = vec4(2.0, 0.025, 0.5, 0.5);   // freq, intensity, scroll

varying vec4 v_col;

void vertex() {
	v_col = COLOR;
}

// Luminance node: Rec.601 weights.
float lum3(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

// RemapHueHelper as RGBMult_Albedo_HDR drives it (hue 1 deg, saturation and
// brightness at identity): Rodrigues rotation about the grey axis.
vec3 poe_remap_hue(vec3 c, float hue_deg) {
	float ang = hue_deg / 180.0 * 3.1425;
	vec3 k = vec3(0.57735);
	float ca = cos(ang);
	return c * ca + cross(k, c) * sin(ang) + k * dot(k, c) * (1.0 - ca);
}

void fragment() {
	float va = v_col.a;
	// ---- UVSetup: Collapse_UVs: f = sat(1 - length(uv - 0.5));
	//   k = FitRange(vc.w; 0..1 -> -2.5..5); uv = lerp(uv, (uv - 0.5) k + 0.5, sat(SS(1, 0.725)(f))).
	float f = clamp(1.0 - length(UV - 0.5), 0.0, 1.0);
	float k = mix(collapse.x, collapse.y, va);
	vec2 uv = mix(UV, (UV - 0.5) * k + 0.5, clamp(siren_smoothstep(1.0, 0.725, f), 0.0, 1.0));
	// ---- Texturing_Init: BasicColour: albedo = tex x vc.
	vec4 alb4 = texture(tex_a, uv) * v_col;
	// Collapse_UVs: rgb = lum ^ 1 x sat(SS(0.625, 0.935)(f))
	//   (exponent clamp(FitRange(1; 0..1 -> 1.25..1), 1, 1.25) = 1).
	float lum = lum3(alb4.rgb) * clamp(siren_smoothstep(0.625, 0.935, f), 0.0, 1.0);
	vec3 alb = vec3(lum);
	// Mask_AlbedoLuminance: a = sat(SS(centre, 0.1)(lum(rgb)) ^ 0.5) x a,
	//   centre = FitRange(vc.w; 0..1 -> 0.15..0) = 0.15 (1 - vc.w) ("Center Curve Ranges" -;1;0.15;0).
	float centre = mix(0.15, 0.0, va);
	float a = clamp(pow(max(siren_smoothstep(centre, 0.1, lum), 0.0), 0.5), 0.0, 1.0) * alb4.a;
	// ---- Texturing: RGBMult_Albedo_HDR: RemapHue(1 deg, rgb x col x 0.6), HDR.
	alb = poe_remap_hue(alb * pow(albedo_col, vec3(2.2)) * albedo_gain, 1.0);
	// ---- PreLighting: AlbedoAdd_Tex: in_uv = the final (collapsed) uv x tile (1, 1);
	//   MuddleTexFromInput: uv' = in_uv + (muddle(in_uv x 2 + t x (0.5, 0.5)).rg - 0.5) x 0.025;
	//   value = 1.3 x shockwave.r at uv', LOD 0; s = SS(0.7, 0.4)(value)
	//   x sat(FitRange(sat(vc.w ^ 1); 0.15..1 -> 0..1)); rgb = lerp(rgb, (rgb + c) x 1.504, s).
	vec2 muv = uv + (texture(tex_c, uv * add_muddle.x + add_muddle.zw * clock).rg - 0.5) * add_muddle.y;
	float s = siren_smoothstep(add_ss.x, add_ss.y, textureLod(tex_b, muv, 0.0).r * add_int);
	s *= clamp((clamp(va, 0.0, 1.0) - 0.15) / 0.85, 0.0, 1.0);
	alb = mix(alb, (alb + pow(add_col.rgb, vec3(2.2))) * add_col.w, s);
	// HeightTerrainProject alpha x walkability: engine data, read as x 1.
	ALBEDO = alb;
	ALPHA = clamp(a, 0.0, 1.0);
}
