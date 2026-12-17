// PoE holy_ribbons_r2.mat: 0 chaintotrail (Face to Camera not set, W [40, 40]), 1 mask_animated_particle
// (a), 2-3 mask_uvs_static, 4 blur_ribbonparticles. No force-blend node, no groupseed.
// BlurOffset goes to PoE's blur post pass. NOT IN SOURCE: no blur pass in the lab; drawn additively
// as ALBEDO = (BlurOffset, 0), meta post_layer "shim" (siren / caster precedent).
// INFERRED: ALB init (1, 1, 1, 1); Face to Camera default False; pixel UV = chaintotrail VertexUV.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
#include "sb_common.gdshaderinc"
#include "sb_ribbon.gdshaderinc"
PCURVE_U(c_shape); PCURVE_U(c_sol); PCURVE_U(c_anim); PCURVE_U(c_ashape); PCURVE_U(c_m1); PCURVE_U(c_m0);

void vertex() {
	SB_RIBBON_VERTEX(40.0, 40.0, c_shape, c_sol, false)
}

void fragment() {
	float phase = v_cus.y;
	vec4 alb = vec4(1.0);
	// @Texturing 1: type None, op 2, scalar None (0).
	float m1 = SB_MASK_ANIM_X(c_anim, c_ashape, v_vuv.x, phase);
	alb.a = poe_sat(mix(alb.a * m1, poe_sat(alb.a - (1.0 - m1)), poe_sat(0.0)));
	// 2: type 1, no muddle data.
	alb.a = poe_sat(alb.a * SB_MASK_UVS(c_m1, sb_mask_uvs_x(v_vuv, 1, vec2(-1.0), 0.0)));
	// 3: type None.
	alb.a = poe_sat(alb.a * SB_MASK_UVS(c_m0, sb_mask_uvs_x(v_vuv, 0, vec2(-1.0), 0.0)));
	// @PreLighting 4: axis = TBN (50, 0, 0) = Tangent 50 cm; I = .3; offset = axis I VC.w a;
	// blur = (Project(wp) - Project(wp + offset)).xy / .05.
	vec3 ax = poe_safe_norm(v_rt) * 0.5;
	vec3 off = ax * 0.29999998211860657 * v_vc.w;
	vec3 wp2 = v_wp + off * alb.a;
	vec2 blur = (poe_project_world(PROJECTION_MATRIX, VIEW_MATRIX, v_wp)
			- poe_project_world(PROJECTION_MATRIX, VIEW_MATRIX, wp2)) / 0.05000000074505806;
	ALBEDO = vec3(blur, 0.0);
	ALPHA = 1.0;
}
