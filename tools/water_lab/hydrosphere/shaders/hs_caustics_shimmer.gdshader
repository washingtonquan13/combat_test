// Art/particles/distortion/caustics.mat: BasicColour caustics (srgb FALSE) + Shimmer. No AddVertexColour.
// PoE: BasicColour (Texturing_Init) albedo = tex(uv) x vertex colour (1, 1, 1, alpha curve).
// PoE: Shimmer (Texturing): v = RGBToTbn(albedo.xy) x albedo.w = (2 x albedo.xy - 1) x albedo.w, written to the
// shimmer buffer; the post pass then reads the frame at screen_pos + v x 0.05 (siren notes, PP:331).
// INFERRED: no separate shimmer buffer in this lab; the sprite redraws the screen copy at the shifted position
// with ALPHA 1, which matches the post shift wherever this sprite is the only distortion on the pixel.
shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled, fog_disabled;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"

uniform sampler2D tex : filter_linear_mipmap, repeat_enable;   // PoE: caustics.dds, srgb false
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;

varying float v_alpha;

void vertex() {
	v_alpha = COLOR.a;
	v_world = pet_vertex(VERTEX, NORMAL, TANGENT, BINORMAL, MODEL_MATRIX, VIEW_MATRIX, MODELVIEW_MATRIX, INSTANCE_CUSTOM.z);
}

void fragment() {
	// ---- Texturing_Init
	vec4 albedo;
	poeg_basiccolour(albedo, UV, vec4(1.0, 1.0, 1.0, v_alpha), tex);
	// ---- Texturing
	vec2 v;
	poeg_shimmer(albedo, v);
	// PoE: post: screen_pos += v x 0.05; LinearClamp LOD 0.
	ALBEDO = textureLod(screen_tex, SCREEN_UV + v * 0.05, 0.0).rgb;
	ALPHA = 1.0;
}
