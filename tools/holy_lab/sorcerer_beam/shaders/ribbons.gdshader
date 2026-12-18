// PoE ribbons_render.mat (slicehelix): 0 forcealpha, 1 disablelighting, 2 lifetimedata_to_vertexcolor
// (emitter "a" [0:1 1:0]), 3 basiccolour_clamp, 4 uv_ctrls (all None = identity), 5 v_scale_byalpha,
// 6 luminancealpha, 7 disablezwrites, 8 col_rgb_mult, 9 offsetlocal, 10 scalexyz (emitter xyz),
// 11 muddletex, 12 albedohueshift_fromalpha_prelight.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D tex_base : filter_linear_mipmap, repeat_disable;    // PoE gradient_radial_02, srgb, LinearClamp
uniform sampler2D tex_muddle : filter_linear_mipmap, repeat_enable;   // PoE supercaustics_seamless, srgb

void vertex() {
	SB_BEGIN
	// @LocalTransform_Calc 9: Offset Y -84, RX -pi/2, RY [-pi, pi], Rotate Offset None.
	sb_offsetlocal(p, n, INSTANCE_CUSTOM.z, vec2(0.0), vec2(-84.0), vec2(0.0), false,
			vec2(-1.5707963705062866), vec2(-3.1415927410125732, 3.1415927410125732), vec2(0.0));
	SB_END
}

void fragment() {
	// @UVSetup 4 (identity), 5, 11.
	vec2 uv = UV;
	poeg_uv_ctrls(uv, vec4(0.0), vec2(0.0));
	poeg_v_scale_byalpha(uv, v_vc.w, vec2(1.0, 0.0), vec2(-1.0, 2.0));
	// INFERRED: MuddleTex freq None -> 1; no variance input -> 0.
	poeg_muddletex(uv, POE_T, 0.0, tex_muddle, true, 1.0, vec2(0.1), 1.0);
	// @Texturing_Init 3.
	vec4 alb;
	poeg_basiccolour_clamp(alb, uv, v_vc, tex_base, true);
	// @Texturing 6, 8.
	poeg_luminancealpha(alb, 0.0, 0.0);
	poeg_col_rgb_mult(alb, vec3(1.0, 0.734130859375, 0.3362267315387726), 10.0);
	// @PreLighting 12: hue -.06, saturation 2, alpha mask SS [1, .785].
	poeg_albedohueshift_fromalpha_prelight(alb, -0.05999999865889549, 2.0, vec2(1.0, 0.7850000262260437));
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
