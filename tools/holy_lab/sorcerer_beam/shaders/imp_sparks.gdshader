// PoE imp_sparks_render.mat: 0 forcealphatest, 1 disablelighting, 2 colour (white),
// 3 rotateuv, 4-6 scale / scalexyz_velocity (emitter), 7 luminancealphasmoothstep2,
// 8 vibrance_albedo_prelight, 9 indirectlightmult (lighting only, ignored),
// 10 alpha_smoothstep_prelight.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // PoE glow_caustic_1_1, not srgb

void vertex() {
	SB_BEGIN
	SB_END
}

void fragment() {
	// @UVSetup 3: RotateUV(3.142 + T 0).
	vec2 uv = poe_rotate_uv(UV, 3.1419999599 + POE_T * 0.0);
	// @Texturing_Init 7: FadeCenter .5, FadeSteepness None (0), lod 0.
	vec4 t = textureLod(tex_base, uv, 0.0);
	float l = poe_luma(t.rgb);
	float c = poe_sat(1.0 - l * l * 0.5);
	float f = poe_ss(c, 0.0, v_vc.w);
	vec4 alb = vec4(t.rgb * v_vc.rgb, l) * f;
	// @PreLighting 8: Vibrance(Hue, luma 1.05) * boost * 20.
	alb.rgb = poe_vibrance(poe_luma(alb.rgb) * 1.0499999523, vec3(1.0, 0.584186, 0.4))
			* vec3(1.0, 0.55, 0.251) * 20.0;
	// 10: SS(.062, .247)(a), saturated.
	alb.a = poe_sat(poe_ss(0.062, 0.247, alb.a));
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
	// PoE forcealphatest. INFERRED: threshold .502 (no value in source).
	ALPHA_SCISSOR_THRESHOLD = 0.502;
}
