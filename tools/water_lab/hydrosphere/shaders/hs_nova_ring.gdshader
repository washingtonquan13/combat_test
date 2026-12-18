// nova_aoe_water.mat (water_nova.pet, AlphaBlend, flat on the ground).
// Graph instances in .mat order: DisableLighting, BasicColour aoe_ring (srgb FALSE), Collapse_UVs (Values Over
// Alpha (-2.5, 5), Offset Scale default 1), Mask_AlbedoLuminance (Center Curve By Alpha, ranges 0..1 -> 0.15..0,
// Luminance Smoothstep (0, 0.1), power 0.5), RGBMult_Albedo_HDR ((1, 1.45, 2) srgb x0.6),
// AlbedoAdd_Tex #1 (shockwave srgb false, Color Multi (1.5, 1.5, 1.5, 3) srgb, Texture Intensity 1.3,
// Smoothstep (0.7, 0.4), muddle (2, 0.025, 0.5, 0.5), Add Tex By Alpha, Alpha Range (0.15, 1)),
// AlbedoAdd_Tex #2 (cellnoise srgb true, Tile & Scroll (2, 2, 1, 1), Color Multi (1.25, 1.5, 1.5, 3) srgb,
// Smoothstep (1, 0.6273), muddle (1, 2, 0, 0), Muddle Scroll from Texture Scroll).
// Stages: UVSetup (Collapse) -> Texturing_Init (BasicColour, Collapse albedo, Mask_AlbedoLuminance) ->
// Texturing (RGBMult) -> PreLighting (AlbedoAdd #1, AlbedoAdd #2).
shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"

uniform sampler2D tex : filter_linear_mipmap, repeat_disable;                  // PoE: aoe_ring, srgb false
uniform sampler2D shock : filter_linear_mipmap, repeat_disable;                // PoE: shockwave, srgb false
uniform sampler2D cells : source_color, filter_linear_mipmap, repeat_enable;   // PoE: cellnoise_01, srgb true
uniform sampler2D muddle : filter_linear_mipmap, repeat_enable;                // PoE: muddle_Uncompressed, srgb false

varying float v_alpha;

void vertex() {
	v_alpha = COLOR.a;
	v_world = pet_vertex(VERTEX, NORMAL, TANGENT, BINORMAL, MODEL_MATRIX, VIEW_MATRIX, MODELVIEW_MATRIX, INSTANCE_CUSTOM.z);
}

void fragment() {
	float a = v_alpha;
	// ---- UVSetup
	// PoE: Collapse_UVs (Values Over Alpha (-2.5, 5), offset scale default 1); the incoming UV is reused below.
	vec2 uv = UV;
	poeg_collapse_uvs_uvsetup(uv, a, vec2(-2.5, 5.0), 1.0);

	// ---- Texturing_Init
	vec4 albedo;
	poeg_basiccolour(albedo, uv, vec4(1.0, 1.0, 1.0, a), tex);
	poeg_collapse_uvs_texturing_init(albedo, UV, 1.0);
	// PoE: Mask_AlbedoLuminance By Alpha, ranges 0..1 -> 0.15..0, Luminance Smoothstep (0, 0.1), power 0.5.
	poeg_mask_albedoluminance(albedo, a, vec2(0.0, 0.1), vec4(0.0, 1.0, 0.15, 0.0), 0.5);

	// ---- Texturing
	poeg_rgbmult_albedo_hdr(albedo, vec3(1.0, 1.45, 2.0), 0.6);

	// ---- PreLighting
	// PoE: AlbedoAdd_Tex #1 shockwave. Tile & Scroll default (1, 1, 0, 0); muddle freq 2, intensity 0.025,
	// scroll (0.5, 0.5) (scroll-from-texture off); Add Tex By Alpha, Alpha Range (0.15, 1).
	// (split form: shock and cells carry different sampler hints, see poeg_albedoadd_tex_uv)
	vec2 tuv1 = poeg_albedoadd_tex_uv(uv, TIME, vec4(1.0, 1.0, 0.0, 0.0), vec4(2.0, 0.025, 0.5, 0.5), false, muddle);
	poeg_albedoadd_tex_apply(albedo, textureLod(shock, tuv1, 0.0).x, a, vec4(1.5, 1.5, 1.5, 3.0), vec2(0.7, 0.4), 1.3,
			vec2(0.0), false, 1.0, vec2(0.15, 1.0), vec2(0.0, 1.0), true);
	// PoE: AlbedoAdd_Tex #2 cellnoise. Tile & Scroll (2, 2, 1, 1); muddle freq 1, intensity 2, scroll = -tile.zw.
	vec2 tuv2 = poeg_albedoadd_tex_uv(uv, TIME, vec4(2.0, 2.0, 1.0, 1.0), vec4(1.0, 2.0, 0.0, 0.0), true, muddle);
	poeg_albedoadd_tex_apply(albedo, textureLod(cells, tuv2, 0.0).x, a, vec4(1.25, 1.5, 1.5, 3.0), vec2(1.0, 0.6273), 1.0,
			vec2(0.0), false, 1.0, vec2(0.0, 1.0), vec2(0.0, 1.0), false);

	ALBEDO = albedo.rgb;
	ALPHA = albedo.a;
}
