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
	vec3 zp = poe_zbias_pos(VERTEX, zbias);
	DEPTH = poe_depth(PROJECTION_MATRIX, zp);
	// PoE basiccolour @Texturing_Init: tex * VC.
	vec4 t = texture(tex_base, UV);
	vec4 alb = vec4(poe_srgb(t.rgb), t.a) * v_vc;
	// @Texturing in node order: 4, 5, 7.
	sb_lumalpha(alb, 0.0, 0.0);
	alb.rgb = col * alb.rgb * col_mult;
	alb.a = poe_soft(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX, zp, soft_cm) * alb.a;
	// @PreLighting: 6.
	sb_hueshift_fromalpha(alb, hue_shift, hue_sat, hue_ss);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
