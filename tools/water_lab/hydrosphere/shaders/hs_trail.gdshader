// water_trail.mat on the water_trl ribbon. UV.x runs along the trail, UV.y across; COLOR.a = segment colour
// alpha (1 -> 0.15 over the 1 s segment life).
// Graph instances in .mat order: 0 water_trail (local), 1 ForceAdditive, 2 DielectricSpecGloss (blood_clr srgb,
// blood_nmlao linear, UseRoughness true), 3 OmniLight, 4 VTX_V_Mask (scale 2, move -0.25), 5 Mask_LumaTex
// (cellnoise_01, tile (0.5, 4)), 6 AlphaFade_Bias (threshold 0.85, values over range (0.8, 0.2)),
// 7 AddGrittyness_Albedo (perlin03, final x3, tile (2, 1.5), scroll (0.2, 0), alpha power 0.2),
// 8 NormalDetail_Tex (blood_normal, scales (1, 1.5), tiling (2, 2)), 9 TWEAK_Gloss (0.75),
// 10 MuddleTex_ByAlpha (scroll (0.5, -0.1), freq 2, over range (0.15, 0), power 5), 11 Scroll_UVs (-0.5, -0.1),
// 12 UV_CTRLs (0.5, 0.25, 0, 0), 13 HueShift_Master (hue 0.525, sat -0.45), 14 AlbedoAdd_Tex.
// Stages run VertexInit -> UVSetup -> Texturing_Init -> Texturing -> Texturing_Final -> PreLighting ->
// PreLighting_Final; inside a stage, graphs run in .mat order and a later write replaces an earlier one.
shader_type spatial;
// PoE: ForceAdditive -> blend Additive, never premultiplied (SrcAlpha, One) = Godot blend_add; lit (SpecGloss).
// NOT IN SOURCE: depth_draw_never / cull_disabled / shadows_disabled are the lab's ribbon defaults, not decoded.
render_mode blend_add, depth_draw_never, cull_disabled, shadows_disabled;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"

uniform sampler2D clr_tex : source_color, filter_linear_mipmap, repeat_enable;   // PoE: blood_clr, srgb true
uniform sampler2D nrm_tex : filter_linear_mipmap, repeat_enable;                 // PoE: blood_nmlao (N.xy, AO, roughness), linear
uniform sampler2D detail_nrm : hint_normal, filter_linear_mipmap, repeat_enable; // PoE: blood_normal, linear (unbound = flat)
uniform sampler2D cells : filter_linear_mipmap, repeat_enable;                   // PoE: cellnoise_01, linear
uniform sampler2D grit : filter_linear_mipmap, repeat_enable;                    // PoE: noise_perlin03, srgb false
uniform sampler2D flow_tex : filter_linear_mipmap, repeat_enable;                // PoE: MuddleTex_ByAlpha default turbulent_flow
uniform sampler2D muddle : filter_linear_mipmap, repeat_enable;                  // PoE: muddle_Uncompressed, srgb false
uniform sampler2D caustic : filter_linear_mipmap, repeat_enable;                 // PoE: AlbedoAdd_Tex default noise_caustic_02, linear

varying float v_alpha;

void vertex() {
	v_alpha = COLOR.a;
}

void fragment() {
	float vca = v_alpha;   // PoE: vertex colour alpha
	vec2 uv0 = UV;         // PoE: raw vertex UV

	// ---- UVSetup (graphs 10, 11, 12)
	// PoE: MuddleTex_ByAlpha, Scroll XY & Frequency (0.5, -0.1, 2), Alpha Power Curve 5, Values Over Range (0.15, 0);
	// random UV per particle false.
	vec2 uv = uv0;
	poeg_muddletex_byalpha(uv, TIME, vca, flow_tex, vec3(0.5, -0.1, 2.0), 5.0, vec2(0.15, 0.0), vec2(1.0));
	poeg_scroll_uvs(uv, TIME, vec2(-0.5, -0.1));
	// PoE: UV_CTRLs (0.5, 0.25, 0, 0), pivot (0, 0).
	poeg_uv_ctrls(uv, vec4(0.5, 0.25, 0.0, 0.0), vec2(0.0));

	// ---- Texturing_Init (graphs 0, 2, 5)
	// PoE: water_trail.fxgraph writes albedo = vertex colour x albedo and spec 0.04; DielectricSpecGloss (graph 2)
	// replaces both in the same stage, so the vertex colour never reaches the albedo.
	vec4 albedo = texture(clr_tex, uv);                       // PoE: DSG albedo = AlbedoTransparency.rgba at the final UV
	vec4 nga = texture(nrm_tex, uv);                          // PoE: DSG NormalGlossAO
	vec3 tbn = poe_normal_tex_to_tbn(nga.x, nga.y, 1.0);          // PoE: NormalTexToTbn(x, y), Normal_G_Flip false, scale 1
	float gloss = 1.0 - nga.w;                                // PoE: UseRoughness true -> gloss = 1 - w
	float spec_f0 = 0.04;                                     // PoE: DSG SpecularColor 0.04
	float ao = nga.z;                                         // PoE: DSG IndirectColor.w = z
	// PoE: Mask_LumaTex: final UV x tile (0.5, 4) + Time x (0, 0); its MuddleTex intensity is the node default 0
	// and the random-seed offset intensity 0, so no muddle.
	poeg_mask_lumatex(albedo, uv, TIME, cells, vec2(0.5, 4.0), vec2(0.0, 0.0), muddle, vec4(1.0, 0.0, 0.0, 0.0), 0.0, 1.0);

	// ---- Texturing (graphs 4, 9)
	// PoE: VTX_V_Mask on the raw V: move -0.25, scale 2, Smoothstep (0, 0); Invert false.
	poeg_vtx_v_mask(albedo, uv0, vec2(0.0, 0.0), -0.25, 2.0, true);
	// PoE: TWEAK_Gloss: gloss = sat(gloss x 0.75); its min/max lerp is off (FitRange 0..1 -> 0..1 = identity).
	gloss = clamp(gloss * 0.75, 0.0, 1.0);

	// ---- Texturing_Final (graph 8)
	// PoE: NormalDetail_Tex samples InputUV@UVSetup. INFERRED: graph 8 runs before the UVSetup graphs 10-12, so it
	// sees the raw UV. Tiling (2, 2), scroll (0, -0.08); G flip false; Normal_Scales (1, 1.5).
	poeg_normaldetail_tex(tbn, uv0, TIME, vec2(2.0, 2.0), vec2(0.0, -0.08), detail_nrm, vec2(1.0, 1.5));

	// ---- PreLighting (graphs 7, 14)
	// PoE: AddGrittyness_Albedo: final UV, tile (2, 1.5), scroll (0.2, 0); not world space; Affect Albedo Power 0.35,
	// Final Multiplier 3; Affect Albedo Alpha power 0.2; grittyness-by-alpha false.
	poeg_addgrittyness_albedo(albedo, uv, vec2(0.0), TIME, vec2(0.0, 0.0), false, vec2(2.0, 1.5), vec2(0.2, 0.0), grit,
			0.2, true, 0.35, 3.0, true);
	// PoE: AlbedoAdd_Tex: Tile & Scroll (2, 3, 0, 0); muddle freq 1, intensity 1, scroll from texture scroll (= 0);
	// Alpha Mask true, Alpha Mask Smoothstep (0.4658, 0.5155); Texture Smoothstep (1, 0.5901);
	// Color Multi (1, 0.8509, 0.7888, 1.5) srgb (INFERRED: the srgb flag decodes rgb only, not w); Add Tex By Alpha false.
	poeg_albedoadd_tex(albedo, uv, TIME, vca, vec4(1.0, 0.8509, 0.7888, 1.5), vec2(1.0, 0.5901), caustic,
			vec4(2.0, 3.0, 0.0, 0.0), vec4(1.0, 1.0, 0.0, 0.0), true, muddle, 1.0, vec2(0.4658, 0.5155), true,
			1.0, vec2(0.0, 1.0), vec2(0.0, 1.0), false);

	// ---- PreLighting_Final (graphs 6, 13; different channels)
	// PoE: AlphaFade_Bias, Alpha Range (0, 1), Values Over Range (0.8, 0.2), Threshold 0.85.
	poeg_alphafade_bias(albedo, vca, vec2(0.0, 1.0), vec2(0.8, 0.2), 0.85);
	// PoE: HueShift_Master albedo, saturation -0.45, hue 0.525.
	poeg_hueshift_master(albedo, -0.45, 0.525);
	// PoE: OmniLight sets FORCE_OMNILIGHT (no maths in the graph). NOT IN SOURCE: no Godot equivalent applied.

	// ---- Output
	ALBEDO = albedo.rgb;
	ALPHA = albedo.a;                                         // PoE: Additive = SrcAlpha, One
	NORMAL_MAP = pet_tbn_to_normal_map(tbn);
	NORMAL_MAP_DEPTH = 1.0;
	ROUGHNESS = clamp(1.0 - gloss, 0.0, 1.0);                 // INFERRED: roughness = 1 - gloss
	SPECULAR = sqrt(spec_f0 / 0.16);                          // INFERRED: Godot F0 = 0.16 x SPECULAR^2
	AO = ao;                                                  // INFERRED: IndirectColor.w = ambient occlusion
}
