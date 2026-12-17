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
#include "res://tools/water_lab/hydrosphere/shaders/hs_collapse.gdshaderinc"

uniform sampler2D tex : filter_linear_mipmap, repeat_disable;                  // PoE: aoe_ring, srgb false
uniform sampler2D shock : filter_linear_mipmap, repeat_disable;                // PoE: shockwave, srgb false
uniform sampler2D cells : source_color, filter_linear_mipmap, repeat_enable;   // PoE: cellnoise_01, srgb true
uniform sampler2D muddle : filter_linear_mipmap, repeat_enable;                // PoE: muddle_Uncompressed, srgb false

varying float v_alpha;

void vertex() {
	v_alpha = COLOR.a;
	v_world = pet_vertex(VERTEX, NORMAL, TANGENT, BINORMAL, MODEL_MATRIX, VIEW_MATRIX, MODELVIEW_MATRIX, INSTANCE_CUSTOM.z);
}

// PoE AlbedoAdd_Tex (PreLighting), Use Vertex UV / Use World UV / Texture Random Offset / Alpha Mask off,
// Mip Level 0, Add to Emissive off:
//   tuv = MuddleTexHelper(uv x tile.xy + tile.zw x t, variance 0, freq, scroll, intensity)
//   sel = Texture Intensity x LumaTex.SampleLod(tuv, 0).x
//   A = SS(tex_ss)(sel) [x sat(FitRange(sat(pow(vc.a, 1)); Alpha Range -> (0, 1))) when Add Tex By Alpha]
//   rgb = lerp(rgb, (rgb + colour.xyz) x colour.w, A)
// INFERRED: the muddle variance input is unlinked (0).
vec3 albedo_add(vec3 rgb, float sel, vec2 tex_ss, float by_alpha, vec4 colour) {
	float am = poe_ss(tex_ss.x, tex_ss.y, sel) * by_alpha;
	return mix(rgb, (rgb + colour.xyz) * colour.w, am);
}

void fragment() {
	float a = v_alpha;
	// ---- UVSetup
	// PoE: Collapse_UVs (offset scale default 1).
	float field = collapse_field(UV);
	vec2 uv = collapse_uvs(UV, a, -2.5, 5.0, 1.0);

	// ---- Texturing_Init
	// PoE: BasicColour albedo = tex(uv) x vertex colour (1, 1, 1, alpha curve).
	vec4 albedo = texture(tex, uv) * vec4(1.0, 1.0, 1.0, a);
	// PoE: Collapse_UVs albedo part (offset 1 -> exponent 1).
	albedo.rgb = collapse_albedo(albedo.rgb, field, 1.0);
	// PoE: Mask_AlbedoLuminance, centre = FitRange(vc.a; 0..1 -> 0.15..0) (By Alpha),
	// a *= sat(Power(SS(centre, 0.1)(Luminance(rgb)), 0.5)). Add / Subtract off.
	float centre = poe_fit(a, 0.0, 1.0, 0.15, 0.0);
	albedo.a *= clamp(pet_pow(poe_ss(centre, 0.1, poe_luma(albedo.rgb)), 0.5), 0.0, 1.0);

	// ---- Texturing
	// PoE: RGBMult_Albedo_HDR.
	albedo.rgb = pet_rgbmult(albedo.rgb, vec3(1.0, 1.45, 2.0), 0.6);

	// ---- PreLighting
	// PoE: AlbedoAdd_Tex #1 shockwave. Tile & Scroll default (1, 1, 0, 0); muddle freq 2, intensity 0.025,
	// scroll (0.5, 0.5) (scroll-from-texture off).
	vec2 suv = poe_muddletex(muddle, false, uv * vec2(1.0) + vec2(0.0) * TIME, 2.0, vec2(0.5), 0.025, 0.0, TIME);
	float s_sel = 1.3 * textureLod(shock, suv, 0.0).x;
	float s_by_a = clamp(poe_fit(clamp(pet_pow(a, 1.0), 0.0, 1.0), 0.15, 1.0, 0.0, 1.0), 0.0, 1.0);
	albedo.rgb = albedo_add(albedo.rgb, s_sel, vec2(0.7, 0.4), s_by_a, vec4(poe_srgb(vec3(1.5)), 3.0));
	// PoE: AlbedoAdd_Tex #2 cellnoise. Tile & Scroll (2, 2, 1, 1); muddle freq 1, intensity 2, scroll = -tile.zw.
	vec2 cuv = poe_muddletex(muddle, false, uv * vec2(2.0) + vec2(1.0) * TIME, 1.0, -vec2(1.0), 2.0, 0.0, TIME);
	float c_sel = 1.0 * textureLod(cells, cuv, 0.0).x;
	albedo.rgb = albedo_add(albedo.rgb, c_sel, vec2(1.0, 0.6273), 1.0, vec4(poe_srgb(vec3(1.25, 1.5, 1.5)), 3.0));

	ALBEDO = albedo.rgb;
	ALPHA = albedo.a;
}
