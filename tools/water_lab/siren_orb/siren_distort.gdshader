// Screen-space distortion layers of the Siren orb. They draw no colour: each
// layer adds its screen offset into a float buffer (siren_post.gd), and the
// post pass shifts and blurs the finished frame once, as PoE does (PP:326-343).
// fx_mode 0: zoom_distort camera quad (end buildup, AoE G0) - Shimmer, zoom_distort_2
//         1: sphere_distortion on mid_sphere_TD (AoE G1) - Shimmer, warp_circle_3d
//         2: mblur_sphere on mp_sphere (AoE G7) - BLUR_WorldNormals -50
// Modes 0/1 render on SirenPost.LAYER_SHIM, mode 2 on SirenPost.LAYER_BLUR.
// Shimmer-route output (internalonly.ffx): the Shimmer node writes
// (max(v, 0), max(-v, 0)) and the buffer write subtracts zw from xy, so the
// buffer holds the signed v; we write v directly into an additive float target.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;

#include "res://tools/water_lab/siren_orb/siren_common.gdshaderinc"
#include "res://tools/poe_lib/lab_graphs/siren_graphs.gdshaderinc"
#include "res://tools/water_lab/siren_orb/siren_billboard.gdshaderinc"

uniform int fx_mode = 0;
// zoom_distort_2 / warp_cirlce_3d: every distortion mat overrides the
// BasicColour slot to srgb false, so the texels are used raw.
uniform sampler2D tex_a : filter_linear_mipmap, repeat_disable;
// ZBias "DepthChange" x 1 m (buildup zoom_distort_render: 2). Depth-only: the
// node moves WorldPos at UVSetup (a pixel stage) and writes OutCustomDepth,
// so the quad keeps its projected size and only its depth test moves.
uniform float z_bias = 0.0;
uniform float blur_cm = 50.0;    // BLUR_WorldNormals intensity (cm, applied along -N)
// PoE culls back faces by default: mid_sphere_TD carries both windings (seen
// from inside too), mp_sphere_LOD0_FF and the camera quads are single-sided.
uniform bool front_only = true;

varying vec4 v_col;

void vertex() {
	v_col = COLOR;
	SIREN_BILLBOARD
}

void fragment() {
	if (front_only && !FRONT_FACING) discard;
	// ---- UVSetup (+ PixelOutput_Calc): ZBias, depth-only (the moved point only
	// feeds the custom depth; the rest of the pass uses the unmoved VERTEX).
	vec3 zp = VERTEX;
	float zdepth;
	poeg_zbias(zp, zdepth, PROJECTION_MATRIX, z_bias);
	DEPTH = zdepth;
	ALPHA = 1.0;
	if (fx_mode == 0 || fx_mode == 1) {
		// ---- Texturing_Init: BasicColour (slot srgb false). vc.rgb = 1 and vc.a =
		// the Colour A curve.
		vec4 albedo = vec4(0.0);
		poeg_basiccolour(albedo, UV, v_col, tex_a, false);
		// ---- Texturing: AddVertexColour (before Shimmer in mat order): albedo x= vc,
		// so the alpha is squared. Then Shimmer; the post does screen_pos += v x 0.05.
		albedo *= v_col;
		poeg_shimmer(albedo);
		ALBEDO = albedo.rgb;
	} else {
		// ---- Texturing: albedo.w = ALPHA_Lifetime_Mask (vc.w) x MASK_FresnelStatic
		// (Multiply, linear on |N.V|).
		vec4 albedo = vec4(0.0, 0.0, 0.0, v_col.a);
		poeg_mask_fresnelstatic(albedo, VIEW, NORMAL, 0, 1.0);
		// ---- PreLighting: BLUR_WorldNormals, channel 3.
		vec2 v;
		vec2 p0;
		poeg_blur_worldnormals(v, p0, VERTEX, NORMAL, albedo.a, PROJECTION_MATRIX, blur_cm);
		// Lab glue: match SCREEN_UV's y direction whatever the projection's y flip.
		float ysg = sign(dFdy(p0.y) * dFdy(SCREEN_UV.y) + dFdx(p0.y) * dFdx(SCREEN_UV.y));
		v.y *= ysg == 0.0 ? 1.0 : ysg;
		ALBEDO = vec3(v, 0.0);
	}
}
