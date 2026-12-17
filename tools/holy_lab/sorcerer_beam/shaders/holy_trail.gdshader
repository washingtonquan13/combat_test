// PoE holy_trail.mat (holy_firebeam.trl): 0 forcealpha, 1 disablelighting, 2 basiccolour,
// 3 trail_uvselect (UV Selection 3, tile [.6, 2.5]), 4 luminancealpha, 5 col_rgb_mult,
// 6 alpha_trailwidth_mask, 7 muddletex_byalpha, 8 alpha_multiply.
// Lab mesh: ImmediateMesh in world space (top_level), UV = (u along the edge, age), COLOR.a = alpha.
// INFERRED: InputTrailUVStandingNormalized = the mesh UV.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;     // PoE noise_caustic_01, srgb
uniform sampler2D tex_muddle : filter_linear_mipmap, repeat_enable;   // PoE supercaustics_seamless, not srgb
uniform float time_override = -1.0;
#define HT_T (time_override >= 0.0 ? time_override : TIME)
varying vec4 v_vc;

float ht_luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }
vec3 ht_srgb(vec3 c) { return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c)); }
// PoE SmoothStep (copy of poe_ss; this shader skips sb_common's particle placement).
float ht_ss(float c, float s, float x) {
	float p = clamp(2.0 / max(1e-3, 1.0 - s) - 1.0, -1e5, 1e5);
	float hi_d = 1.0 - c;
	float hi = abs(hi_d) > 1e-6 ? clamp((1.0 - max(c, x)) / hi_d, 0.0, 1.0) : 0.0;
	float lo = abs(c) > 1e-6 ? clamp(min(c, x) / c, 0.0, 1.0) : 0.0;
	return 1.0 - c + (-pow(hi, p) * hi_d + pow(lo, p) * c);
}

void vertex() {
	v_vc = COLOR;
}

void fragment() {
	// @UVSetup 3: ((UV + (0, -.5)) + (skew 0, 0)) tile + offset 0, rotate 0; scrolling None.
	vec2 tuv = UV;
	vec2 uv = ((tuv + vec2(0.0, -0.5)) + vec2(0.0)) * vec2(0.6000000238418579, 2.5);
	// 7: MuddleTex(supercaustics; None; 1.2; None; -.15), FadeIn 1, Reverse 2 (as authored:
	// lerp(e, 1 - e, 2) = 2 - 3e). INFERRED: trail variance 0.
	vec2 muv = uv * 1.2 + HT_T * vec2(0.0) + 0.0;
	vec2 mud = uv + (texture(tex_muddle, muv).rg - 0.5) * -0.15000000596046448;
	float e = pow(max(v_vc.w, 0.0), 1.0);
	uv = mix(mud, uv, mix(e, 1.0 - e, 2.0));
	// @Texturing_Init 2.
	vec4 t = texture(tex_base, uv);
	vec4 alb = vec4(ht_srgb(t.rgb), t.a) * v_vc;
	// @Texturing 4: centre .077, steepness None.
	alb.a = clamp(ht_ss(0.07699999958276749, 0.0, alb.a * ht_luma(alb.rgb)), 0.0, 1.0);
	// 5: (1, .6554894, .2945737) x 5.
	alb.rgb = vec3(1.0, 0.655489444732666, 0.2945736646652222) * alb.rgb * 5.0;
	// 6: x = trail v; SS [1, 0](4 x (1 - x) + 0); erosion 0.
	float x = 1.0 * tuv.y;
	float m = clamp(ht_ss(1.0, 0.0, 4.0 * ((1.0 - x) * x) + 0.0), 0.0, 1.0);
	alb.a = clamp(mix(alb.a * m, alb.a - (1.0 - m), 0.0), 0.0, 1.0);
	// @Texturing_Final 8: x .5.
	alb.a = clamp(alb.a * 0.5, 0.0, 1.0);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
