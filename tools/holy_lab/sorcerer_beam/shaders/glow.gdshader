// PoE glow_render.mat (metadata) and art/.../glow_render.mat: same node stack and values.
// 0 forceadditive, 1 disablelighting, 2 colour (emitter), 3 basiccolour, 4 luminancealpha,
// 5 col_rgb_mult, 6 albedohueshift_fromalpha_prelight, 7 softalphaparticle, 8 zbias.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // PoE glow_flare_01, srgb
uniform vec3 col = vec3(0.7099612, 0.4068524, 0.1436625);           // PoE: Col_RGB_Mult
uniform float col_mult = 1.0;                                        // PoE: Multiplier
uniform float hue_shift = -0.09;                                     // PoE: 00. Hue Shift
uniform float hue_sat = 1.0;                                         // PoE: 01. Saturation
uniform vec2 hue_ss = vec2(1.0, 0.7);                                // PoE: 02. Alpha Mask Smoothstep
uniform float soft_cm = 80.0;                                        // PoE: Distance
uniform float zbias = 0.4;                                           // PoE: DepthChange (x 100 cm)

void vertex() {
	SB_BEGIN
	SB_END
}

void fragment() {
	// PoE zbias @UVSetup: WorldPos moves toward the camera; later WorldPos reads use it.
	vec3 zp = VERTEX;
	float zd;
	poeg_zbias(zp, zd, PROJECTION_MATRIX, zbias);
	DEPTH = zd;
	// PoE basiccolour @Texturing_Init: tex * VC.
	vec4 alb;
	poeg_basiccolour(alb, UV, v_vc, tex_base, true);
	// @Texturing in node order: 4, 5, 7.
	poeg_luminancealpha(alb, 0.0, 0.0);
	poeg_col_rgb_mult(alb, col, col_mult);
	poeg_softalphaparticle(alb, zp, SCREEN_UV, INV_PROJECTION_MATRIX, depth_tex, soft_cm);
	// @PreLighting: 6.
	poeg_albedohueshift_fromalpha_prelight(alb, hue_shift, hue_sat, hue_ss);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
