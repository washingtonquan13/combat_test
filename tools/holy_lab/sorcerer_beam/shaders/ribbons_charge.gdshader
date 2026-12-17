// PoE ribbons_charge_render.mat (slicehelix): 0 forcealpha, 1 disablelighting, 2 colour (emitter "a"),
// 3 basiccolour_clamp, 4 uv_ctrls (pivot fix [.5, 0]), 5 v_scale_byalpha, 6 luminancealpha,
// 7 disablezwrites, 8 col_rgb_mult, 9 offsetlocal, 10 mask_lumatex, 11 albedohueshift_fromalpha_prelight.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D tex_base : filter_linear_mipmap, repeat_disable;    // PoE gradient_radial_02, srgb, LinearClamp
uniform sampler2D tex_muddle : filter_linear_mipmap, repeat_enable;   // PoE supercaustics_seamless, srgb
uniform sampler2D tex_mask : filter_linear_mipmap, repeat_enable;     // PoE noise_caustic_014, not srgb

void vertex() {
	SB_BEGIN
	// @LocalTransform_Calc 9: Offset (93, 27, 57), Rotate Offset True, rotations None.
	sb_offsetlocal(p, n, INSTANCE_CUSTOM.z, vec2(93.0), vec2(27.0), vec2(57.0), true,
			vec2(0.0), vec2(0.0), vec2(0.0));
	SB_END
}

void fragment() {
	float seed = v_cus.z;
	// @UVSetup 4: scale (fit 1 -> 2, fit 0 -> 1), pivot fix [.5, 0], move 0.
	vec2 uv = sb_scale_uv_maya_p(UV, vec2(2.0, 1.0), vec2(0.5, 0.0)) + vec2(0.0);
	// 5: V [-1, 1], alpha range [1, 0].
	uv = sb_v_scale_byalpha(uv, v_vc.w, vec2(-1.0, 1.0), vec2(1.0, 0.0));
	// @Texturing_Init 3.
	vec4 t = texture(tex_base, uv);
	vec4 alb = vec4(poe_srgb(t.rgb), t.a) * v_vc;
	// 10 mask_lumatex: tile [.5, 1], scroll [.15, .15], MuddleTex(supercaustics srgb; None; None (1
	// INFERRED); [.1, .1]; 1) variance = RandomSeed, seed intensity 1, power 1.
	vec2 muv = poe_muddletex(tex_muddle, true, uv * vec2(0.5, 1.0) + POE_T * vec2(0.15), 1.0, vec2(0.1), 1.0,
			seed, POE_T);
	vec4 m = texture(tex_mask, muv + (seed - 0.5) * 2.0 * 1.0);
	alb.a = alb.a * poe_sat(pow(max(poe_luma(m.rgb), 0.0), 1.0));
	// @Texturing 6, 8.
	sb_lumalpha(alb, 0.0, 0.0);
	alb.rgb = vec3(1.0, 0.8440929651260376, 0.5809999704360962) * alb.rgb * 30.0;
	// @PreLighting 11.
	sb_hueshift_fromalpha(alb, -0.05999999865889549, 2.0, vec2(1.0, 0.7850000262260437));
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
