// energy_waveup.mat on the fx_spherewave03 dome (water_drips.pet, Additive, upright).
// Graph instances in .mat order: DisableLighting, BasicColour energy (srgb FALSE), Mask_AlbedoLuminance (By Alpha,
// ranges 0..1 -> 1..0, Luminance Smoothstep (0, 0.8), power 1), UV_CTRLs (0.5, 0.5, 0, 0), Scroll_UVs (-0.15, -1),
// VTX_V_Mask (scale 1.354, move -0.05, Mask Smoothstep (2, 0.25)), AddGrittyness_Albedo (Affect Albedo Power 0.5),
// RGBMult_Albedo_HDR ((0.75, 1.25, 1.5) srgb x3).
// Stages: UVSetup (UV_CTRLs, Scroll_UVs) -> Texturing_Init (BasicColour, Mask_AlbedoLuminance) ->
// Texturing (VTX_V_Mask, RGBMult) -> PreLighting (AddGrittyness_Albedo).
shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"

uniform sampler2D tex : filter_linear_mipmap, repeat_enable;                   // PoE: energy_DXT5, srgb false
uniform sampler2D grit : source_color, filter_linear_mipmap, repeat_enable;    // PoE: noise_perlin03, srgb true

varying float v_alpha;

void vertex() {
	v_alpha = COLOR.a;
	v_world = pet_vertex(VERTEX, NORMAL, TANGENT, BINORMAL, MODEL_MATRIX, VIEW_MATRIX, MODELVIEW_MATRIX, INSTANCE_CUSTOM.z);
}

void fragment() {
	float a = v_alpha;
	// ---- UVSetup
	// PoE: UV_CTRLs (0.5, 0.5, 0, 0), "- Pivot Fix" default (0, 0) = (0, 1) in UV space.
	vec2 uv = UV;
	poeg_uv_ctrls(uv, vec4(0.5, 0.5, 0.0, 0.0), vec2(0.0));
	poeg_scroll_uvs(uv, TIME, vec2(-0.15, -1.0));

	// ---- Texturing_Init
	vec4 albedo;
	poeg_basiccolour(albedo, uv, vec4(1.0, 1.0, 1.0, a), tex);
	// PoE: Mask_AlbedoLuminance By Alpha, ranges 0..1 -> 1..0, Luminance Smoothstep (0, 0.8), power 1.
	poeg_mask_albedoluminance(albedo, a, vec2(0.0, 0.8), vec4(0.0, 1.0, 1.0, 0.0), 1.0);

	// ---- Texturing
	// PoE: VTX_V_Mask on the mesh's vertex UV.
	poeg_vtx_v_mask(albedo, UV, vec2(2.0, 0.25), -0.05, 1.354, false);
	poeg_rgbmult_albedo_hdr(albedo, vec3(0.75, 1.25, 1.5), 3.0);

	// ---- PreLighting
	// PoE: AddGrittyness_Albedo, defaults except Affect Albedo Power 0.5 (Affect Albedo Alpha off).
	poeg_addgrittyness_albedo(albedo, uv, vec2(0.0), TIME, vec2(0.0, 0.0), false, vec2(1.0), vec2(0.0), grit,
			0.0, false, 0.5, 1.0, false);

	ALBEDO = albedo.rgb;
	ALPHA = clamp(albedo.a, 0.0, 1.0);
}
