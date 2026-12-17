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
	vec4 t = texture(tex_base, UV);
	vec4 alb = vec4(poe_srgb(t.rgb), t.a) * v_vc;
	alb.rgb = col * alb.rgb * col_mult;
	// PoE gritty: tile .3, scroll None (0), seed intensity 2, SS None (0, 0),
	// Affect Albedo Alpha None (off), RGB True pow 2, Final 1.
	sb_gritty(alb, tex_grit, true, UV, vec2(0.3), vec2(0.0), 2.0, v_cus.z, vec2(0.0), false, 0.9,
			true, 2.0, 1.0, POE_T);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
