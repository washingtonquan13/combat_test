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
	vec3 em0 = vec3(0.0);   // unused emissive slot (no node writes it)
	// @Texturing 1: type None, op 2, scalar None (0).
	poeg_mask_animated_particle(alb, em0, v_vuv, phase, 1, c_ashape, 0, 1.0, c_anim, 2, 0.0);
	// 2: type 1, no muddle data.
	poeg_mask_uvs_static(alb, em0, v_vuv, vec2(-1.0), 1, c_m1, 0.0, 1, 1.0);
	// 3: type None.
	poeg_mask_uvs_static(alb, em0, v_vuv, vec2(-1.0), 1, c_m0, 0.0, 0, 1.0);
	// @PreLighting 4: axis = TBN (50, 0, 0) = Tangent 50 cm; I = .3; offset = axis I VC.w a;
	// blur = (Project(wp) - Project(wp + offset)).xy / .05.
	vec2 blur;
	poeg_blur_ribbonparticles(blur, alb, v_vc, v_rt, v_wp, PROJECTION_MATRIX, VIEW_MATRIX, 0.29999998211860657);
	ALBEDO = vec3(blur, 0.0);
	ALPHA = 1.0;
}
