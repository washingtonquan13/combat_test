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
	// ZBias: pos += DepthChange x 100 cm x normalize(cam - pos); depth from the
	// moved point (view space, camera at 0). The step is capped short of the
	// camera so the point stays in front of it (PoE does not cap; the quad
	// would be in front of the near plane either way).
	float vlen = length(VERTEX);
	vec3 zp = VERTEX - VERTEX / max(vlen, 1e-6) * min(z_bias, max(vlen - 0.01, 0.0));
	vec4 zc = PROJECTION_MATRIX * vec4(zp, 1.0);
	DEPTH = clamp(zc.z / zc.w, 0.0, 1.0);
	ALPHA = 1.0;
	if (fx_mode == 0 || fx_mode == 1) {
		// BasicColour (Texturing_Init): albedo = tex x vc; AddVertexColour
		// (Texturing, before Shimmer in mat order): albedo x= vc. vc.rgb = 1 and
		// vc.a = the Colour A curve, so the alpha is squared.
		// Shimmer (Texturing): v = RGBToTbn(albedo.xy) x albedo.w = (2 xy - 1) x w.
		// Post: screen_pos += v x 0.05.
		vec4 albedo = texture(tex_a, UV) * v_col * v_col;
		ALBEDO = vec3((albedo.rg * 2.0 - 1.0) * albedo.a, 0.0);
	} else {
		// BLUR_WorldNormals (PreLighting), channel 3: k = (N + rot x DirOffset(0)) x
		// Intensity(-50 cm) x vc.w x albedo.w; albedo.w = ALPHA_Lifetime_Mask x
		// MASK_FresnelStatic (Multiply, shape [0:0 Flat, 1:1 Linear] read as
		// linear on |N.V|). BlurOffset = (Project(p) - Project(p + k)) / 0.05;
		// the post multiplies by 0.05 again, so we store the screen delta.
		float aa = v_col.a * abs(dot(NORMAL, VIEW));
		vec4 c0 = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
		vec4 c1 = PROJECTION_MATRIX * vec4(VERTEX + NORMAL * (-blur_cm * 0.01) * aa, 1.0);
		vec2 p0 = c0.xy / c0.w * 0.5 + 0.5;
		vec2 v = p0 - (c1.xy / c1.w * 0.5 + 0.5);
		// Match SCREEN_UV's y direction whatever the projection's y flip.
		float ysg = sign(dFdy(p0.y) * dFdy(SCREEN_UV.y) + dFdx(p0.y) * dFdx(SCREEN_UV.y));
		v.y *= ysg == 0.0 ? 1.0 : ysg;
		ALBEDO = vec3(v, 0.0);
	}
}
