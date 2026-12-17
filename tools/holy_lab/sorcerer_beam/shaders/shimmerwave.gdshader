// PoE shimmerwave_render.mat (ring_lod00_ff): 0 forcealpha, 1 colour (emitter "a"), 2 fx_ring_ctrls,
// 3-4 scale (emitter ls), 5 uv_polarcoordinates, 6 basic_colournovtxdata, 7 uv_ctrls, 8 zbias,
// 9-10 vtx_u_mask, 11 scroll_uvs (over alpha), 12 shimmer, 13 shimmermulti.
// Shimmer goes to PoE's distortion buffer. NOT IN SOURCE: no distortion post pass in the lab;
// drawn additively as ALBEDO = (x+ - x-, y+ - y-, 0), meta post_layer "shim" (siren precedent).
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;   // PoE tile_wind_01, not srgb
uniform float zbias = 0.1;                                          // PoE: DepthChange (x 100 cm)

void vertex() {
	SB_BEGIN
	// @LocalTransform 2: fx_ring_ctrls (Radius by Alpha, Alpha Power .4, CTRLs [0, 1, .8, -1]).
	sb_fx_ring(p, COLOR.a);
	SB_END
}

void fragment() {
	// @UVSetup 5, 7, 8, 11.
	vec2 uv = poe_polar(UV - 0.5);
	uv = sb_uv_ctrls(uv, vec4(1.0, 6.0, 0.0, 0.0));
	vec3 zp = poe_zbias_pos(VERTEX, zbias);
	DEPTH = poe_depth(PROJECTION_MATRIX, zp);
	uv = uv + pow(v_vc.w, 2.0) * vec2(1.0, 0.0);
	// @Texturing_Init 6: VTX Alpha Influence 1 -> a = tex.a VC.w; rgb = tex.rgb.
	vec4 t = texture(tex_base, uv);
	vec4 alb = vec4(t.rgb, mix(t.a, t.a * v_vc.w, 1.0));
	// @Texturing 9, 10 (RadiusToPolar Mask on VertexUV, scale 1, move 0).
	float r = poe_polar(v_vuv - 0.5).x;
	float m3 = 4.0 * (r * (1.0 - r));
	alb.a = alb.a * poe_ss(1.0, 0.25, m3);
	alb.a = alb.a * poe_ss(0.0, 0.971, 1.0 - m3);   // Invert Mask True
	// 12 shimmer. INFERRED: RGBToTbn(rgb) = rgb 2 - 1.
	vec2 tbn = alb.xy * 2.0 - 1.0;
	alb = vec4(max(tbn * alb.w, 0.0), max(-(tbn * alb.w), 0.0));
	// @Texturing_Final 13: x .75 x (1, 1, 0, 1).
	alb = alb * 0.75 * vec4(1.0, 1.0, 0.0, 1.0);
	ALBEDO = vec3(alb.xy - alb.zw, 0.0);
	ALPHA = 1.0;
}
