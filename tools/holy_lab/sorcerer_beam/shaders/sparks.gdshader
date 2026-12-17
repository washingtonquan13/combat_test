// PoE sparks_render.mat (metadata) and art/.../sparks_render.mat (shader-identical; the
// scalexyz_velocity values differ and live in the emitter "vs"). Stack: 0 forcealpha,
// 1 disablelighting, 2 colour (emitter), 3 basiccolour, 4 luminancealpha, 5 disablezwrites,
// 6 scalexyz_velocity (emitter), 7 col_rgb_mult, 8 rotationfacevelocity (emitter face_vel).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // PoE gradient_radial_08, srgb
uniform vec3 col = vec3(1.0, 0.4114757, 0.0671714);                  // PoE: Col_RGB_Mult
uniform float col_mult = 15.0;                                       // PoE: Multiplier

void vertex() {
	SB_BEGIN
	SB_END
}

void fragment() {
	vec4 t = texture(tex_base, UV);
	vec4 alb = vec4(poe_srgb(t.rgb), t.a) * v_vc;
	sb_lumalpha(alb, 0.0, 0.0);
	alb.rgb = col * alb.rgb * col_mult;
	ALBEDO = alb.rgb;
	ALPHA = alb.a;
}
