// Screen-space distortion layers of the Siren orb. They draw no colour: each
// layer adds its screen offset into a float buffer (siren_post.gd), and the
// post pass shifts and blurs the finished frame once, as PoE does (PP:326-343).
// fx_mode 0: zoom_distort camera quad (end buildup, AoE G0) - Shimmer, zoom_distort_2
//         1: sphere_distortion on mid_sphere_TD (AoE G1) - Shimmer, warp_circle_3d
//         2: mblur_sphere on mp_sphere (AoE G7) - BLUR_WorldNormals -50
// Modes 0/1 render on SirenPost.LAYER_SHIM, mode 2 on SirenPost.LAYER_BLUR.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;

#include "res://tools/water_lab/siren_orb/siren_common.gdshaderinc"
#include "res://tools/water_lab/siren_orb/siren_billboard.gdshaderinc"

uniform int fx_mode = 0;
// BasicColour slot is declared srgb (V); the engine linearising it is I.
uniform sampler2D tex_a : source_color, filter_linear_mipmap, repeat_disable;
uniform float z_bias = 0.0;      // metres toward the camera
uniform float blur_cm = 50.0;    // BLUR_WorldNormals intensity (cm, applied along -N)
// PoE culls back faces by default: mid_sphere_TD carries both windings (seen
// from inside too), mp_sphere_LOD0_FF and the camera quads are single-sided.
uniform bool front_only = true;

varying vec4 v_col;

void vertex() {
	v_col = COLOR;
	SIREN_BILLBOARD
	if (z_bias > 0.0) {
		vec4 vp = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
		vp.xyz += normalize(-vp.xyz) * z_bias;
		VERTEX = (inverse(MODELVIEW_MATRIX) * vp).xyz;
	}
}

void fragment() {
	if (front_only && !FRONT_FACING) discard;
	ALPHA = 1.0;
	if (fx_mode == 0 || fx_mode == 1) {
		// BasicColour: albedo = tex x vc; AddVertexColour: albedo x= vc.
		// Shimmer: v = (2 albedo.xy - 1) x albedo.a. Post scales by 0.05.
		vec4 albedo = texture(tex_a, UV) * v_col * v_col;
		ALBEDO = vec3((albedo.rg * 2.0 - 1.0) * albedo.a, 0.0);
	} else {
		// BLUR_WorldNormals: k = N x -50 cm x vc.w x albedo.a, albedo.a =
		// life x Spline[0:0 Flat, 1:1](|N.V|) (Flat read as linear, as
		// siren_curve4). Writes the screen delta Project(p) - Project(p + k).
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
