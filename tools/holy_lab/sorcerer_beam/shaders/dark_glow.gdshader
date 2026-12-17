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
	vec3 zp = poe_zbias_pos(VERTEX, zbias);
	DEPTH = poe_depth(PROJECTION_MATRIX, zp);
	vec4 t = texture(tex_base, UV);
	vec4 alb = vec4(poe_srgb(t.rgb), t.a) * v_vc;
	sb_lumalpha(alb, 0.0, 0.0);
	alb.rgb = col * alb.rgb * col_mult;
	alb.a = poe_soft(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX, zp, soft_cm) * alb.a;
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
