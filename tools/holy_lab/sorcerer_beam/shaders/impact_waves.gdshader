// PoE art/.../impact_waves_render.mat: 0 forceadditive, 1 disablelighting, 2 colour (emitter),
// 3 basiccolour, 4 disablezwrites, 5 col_rgb_mult, 6 addgrittyness_albedo_tex (RGB only).
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // PoE gradient_radial_inverted_border, srgb
uniform sampler2D tex_grit : filter_linear_mipmap, repeat_enable;   // PoE noise_cell_01, srgb
uniform vec3 col = vec3(1.0, 0.4666977, 0.118);                      // PoE: Col_RGB_Mult
uniform float col_mult = 10.0;                                       // PoE: Multiplier

void vertex() {
	SB_BEGIN
	SB_END
}

void fragment() {
	vec4 alb;
	poeg_basiccolour(alb, UV, v_vc, tex_base, true);
	poeg_col_rgb_mult(alb, col, col_mult);
	// PoE gritty: tile .3, scroll None (0), seed intensity 2, SS None (0, 0),
	// Affect Albedo Alpha None (off), RGB True pow 2, Final 1.
	poeg_addgrittyness_albedo_tex(alb, UV, POE_T, v_cus.z, v_vc.w, vec2(0.0), vec2(0.3), vec2(0.0), 2.0,
			tex_grit, true, 0.9, vec2(1.0, 0.0), vec2(1.0, 0.0), false, false, 2.0, true, 1.0);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
