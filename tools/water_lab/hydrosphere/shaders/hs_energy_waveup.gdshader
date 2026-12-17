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
	// PoE: UV_CTRLs: ScaleUVMaya(uv, FitRange(param.xy; 0..1 -> 1..2), "- Pivot Fix" default (0, 0)) + param.zw.
	// The pivot (0, 0) in Maya space is (0, 1) in UV space.
	vec2 sc = vec2(poe_fit(0.5, 0.0, 1.0, 1.0, 2.0), poe_fit(0.5, 0.0, 1.0, 1.0, 2.0));
	vec2 uv = pet_scale_uv_maya(UV, sc, vec2(0.0)) + vec2(0.0, 0.0);
	// PoE: Scroll_UVs, Scroll Over Time (default): uv += t x speed.
	uv += TIME * vec2(-0.15, -1.0);

	// ---- Texturing_Init
	// PoE: BasicColour albedo = tex(uv) x vertex colour (1, 1, 1, alpha curve).
	vec4 albedo = texture(tex, uv) * vec4(1.0, 1.0, 1.0, a);
	// PoE: Mask_AlbedoLuminance: centre = FitRange(vc.a; 0..1 -> 1..0), a *= sat(Power(SS(centre, 0.8)(lum), 1)).
	float centre = poe_fit(a, 0.0, 1.0, 1.0, 0.0);
	albedo.a *= clamp(pet_pow(poe_ss(centre, 0.8, poe_luma(albedo.rgb)), 1.0), 0.0, 1.0);

	// ---- Texturing
	// PoE: VTX_V_Mask on the mesh's vertex UV (RadiusToPolar / Invert / Add / Subtract / Modulate off):
	// y = (Length3(V) + Move) x Scale; a *= SS(2, 0.25)(4 x y x (1 - y)).
	float y = (abs(UV.y) + -0.05) * 1.354;
	albedo.a *= poe_ss(2.0, 0.25, 4.0 * (y * (1.0 - y)));
	// PoE: RGBMult_Albedo_HDR.
	albedo.rgb = pet_rgbmult(albedo.rgb, vec3(0.75, 1.25, 1.5), 3.0);

	// ---- PreLighting
	// PoE: AddGrittyness_Albedo, defaults: Use Vertex UV off, Map in World Space off, Map Tile (1, 1), Map Scroll
	// (0, 0), Particle Random Seed Intensity 0, Invert off, Map SmoothStep (0, 0), Grittyness by Alpha off,
	// Affect Albedo Alpha off, Affect Albedo RGB on, Final Multiplier 1:
	// g = SS(0, 0)(Luminance(perlin(uv x tile + t x scroll + (seed - 0.5) x 2 x 0).rgb)); rgb *= sat(Power(g, 0.5)).
	float g = poe_ss(0.0, 0.0, poe_luma(texture(grit, uv * vec2(1.0) + TIME * vec2(0.0)).rgb));
	albedo.rgb = albedo.rgb * clamp(pet_pow(g, 0.5), 0.0, 1.0) * 1.0;

	ALBEDO = albedo.rgb;
	ALPHA = clamp(albedo.a, 0.0, 1.0);
}
