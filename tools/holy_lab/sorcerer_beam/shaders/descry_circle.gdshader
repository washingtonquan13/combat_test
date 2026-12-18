// PoE descry_circle_render.mat (metadata) and art/.../descry_circle_render.mat (identical up
// to float rounding of Rotate X). Stack: 0 forcealpha, 1 disablelighting, 2 colour (emitter),
// 3 basiccolour, 4 col_rgb_mult, 5 addgrittyness_albedo_tex, 6 disablezwrites,
// 7 offsetlocal (legacy 28_09_2024: offset not rotated).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // PoE descry_circle, srgb
uniform sampler2D tex_grit : filter_linear_mipmap, repeat_enable;   // PoE noise_caustic_01, srgb
uniform vec3 col = vec3(1.0, 0.5427, 0.15);                          // PoE: Col_RGB_Mult
uniform float col_mult = 20.0;                                       // PoE: Multiplier

void vertex() {
	SB_BEGIN
	// PoE offsetlocal: Offset Y [80, 80], Rotate X [-pi/2, -pi/2], others None.
	sb_offsetlocal(p, n, INSTANCE_CUSTOM.z, vec2(0.0), vec2(80.0), vec2(0.0), false,
			vec2(-1.5707963705), vec2(0.0), vec2(0.0));
	SB_END
}

void fragment() {
	vec4 alb;
	poeg_basiccolour(alb, UV, v_vc, tex_base, true);
	poeg_col_rgb_mult(alb, col, col_mult);
	// PoE gritty: tile .5, scroll .02, seed (seed - .5) 2 (no intensity const), SS None (0, 0),
	// alpha True pow 1, RGB pow .35 (graph default, always applied), Final 1.
	poeg_addgrittyness_albedo_tex(alb, UV, POE_T, v_cus.z, v_vc.w, vec2(0.0), vec2(0.5), vec2(0.02), 1.0,
			tex_grit, true, 1.0, vec2(1.0, 0.0), vec2(1.0, 0.0), false, true, 0.35, true, 1.0);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
