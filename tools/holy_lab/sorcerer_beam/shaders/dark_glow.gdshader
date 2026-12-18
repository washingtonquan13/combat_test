// PoE dark_glow_render.mat: forcealpha, disablelighting, colour (emitter), basiccolour,
// luminancealpha, col_rgb_mult, softalphaparticle 100, zbias -1, disablezwrites,
// offsetlocal (all offsets / rotations None -> identity, omitted).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // PoE gradient_radial_01, srgb
uniform vec3 col = vec3(0.065116, 0.05, 0.1);                        // PoE: Col_RGB_Mult
uniform float col_mult = 1.0;                                        // PoE: Multiplier
uniform float soft_cm = 100.0;                                       // PoE: Distance
uniform float zbias = -1.0;                                          // PoE: DepthChange

void vertex() {
	SB_BEGIN
	SB_END
}

void fragment() {
	vec3 zp = VERTEX;
	float zd;
	poeg_zbias(zp, zd, PROJECTION_MATRIX, zbias);
	DEPTH = zd;
	vec4 alb;
	poeg_basiccolour(alb, UV, v_vc, tex_base, true);
	poeg_luminancealpha(alb, 0.0, 0.0);
	poeg_col_rgb_mult(alb, col, col_mult);
	poeg_softalphaparticle(alb, zp, SCREEN_UV, INV_PROJECTION_MATRIX, depth_tex, soft_cm);
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
