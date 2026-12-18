// water_grd.mat on the hydro_grd ground grid (geo_watergrdShape). `fade` = hydro_grd fadein/fadeout.
// Graph instances in .mat order: 0 water_grd (local), 1 ForceAlpha, 2 Decal_Alphablend, 3 AddVertexColourAlpha,
// 4 HeightTerrainProject (Offset 1), 5 ProjectiveUVs (0.007), 6 DielectricSpecGloss (solid_mask srgb,
// water_normal linear), 7 RGBMult_Albedo_HDR ((0.55, 0.75, 1) srgb, x0.008, saturation 1), 8 Mask_LumaTex
// (vertex UV, grad_radial3, muddle freq 1.5 x 0.25), 9 Mask_InputChannel (-0.0035, 0.98), 10 TWEAK_Gloss (0.55),
// 11 MuddleTex (bubbles 0.55, (0.005, 0.005), 0.25), 12 MuddleTex (muddle 2, (-0.005, -0.005), 0.7),
// 13 AddGrittyness_Albedo (perlin03, world space, alpha power 0.15), 14 ZBias (DepthChange 0.25).
// Stages: LocalTransform -> WorldTransform -> UVSetup -> Texturing_Init -> Texturing -> Texturing_Final ->
// PreLighting -> PreLighting_Final; inside a stage, .mat order. PoE units are cm; Godot metres (x 100).
shader_type spatial;
// PoE: ForceAlpha (AlphaBlend) then Decal_Alphablend (NoZWriteAlphaBlend) -> the later one wins: blend_mix, no
// depth write. Lit (AddVertexColourAlpha sets SpecGlossPbrMaterial).
// NOT IN SOURCE: cull_disabled / shadows_disabled are lab defaults. world_vertex_coords is a Godot convenience.
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, world_vertex_coords;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"

uniform sampler2D water_normal : filter_linear_mipmap, repeat_enable;   // PoE: water_normal NGA (N.xy, AO, gloss), linear
uniform sampler2D grad : filter_linear_mipmap, repeat_disable;         // PoE: grad_radial3, srgb false
uniform sampler2D muddle : filter_linear_mipmap, repeat_enable;        // PoE: muddle_BC7, srgb false
uniform sampler2D bubbles : filter_linear_mipmap, repeat_enable;       // PoE: bubbles_BC7, srgb false
uniform sampler2D grit : filter_linear_mipmap, repeat_enable;          // PoE: noise_perlin03, srgb false
uniform float fade = 1.0;
// NOT IN SOURCE: stand-in for TerrainHeightMap (the lab floor is flat at this world height, metres).
uniform float terrain_y = 0.0;

void vertex() {
	// PoE: water_grd.fxgraph LocalTransform scales the local position by (2.5, 2.5, 1); hydrosphere.gd already
	// builds the grid at that size (5 m), so it is not applied again here.
	// PoE: HeightTerrainProject (WorldTransform), Offset 1: the scalar -1 cm is added to every PoE axis.
	// INFERRED: the lab has no static colliders, so walkability is at its clamp, the lerp alpha is 0 and the
	// projected point is used. PoE z is height with negative up, so -1 cm on z = 1 cm up; PoE x, y -> Godot x, z.
	vec3 wp = VERTEX;
	poeg_heightterrainproject(wp, terrain_y, vec3(-0.01, 0.01, -0.01));
	VERTEX = wp;
	v_world = VERTEX;
}

void fragment() {
	// ---- WorldTransform (graph 5)
	// PoE: ProjectiveUVs, scale 0.007 (computed per pixel from the world position varying).
	vec2 uv;
	poeg_projectiveuvs(uv, v_world.xz * 100.0, 0.007);
	// ---- UVSetup (graphs 11, 12, 14)
	poeg_muddletex(uv, TIME, bubbles, vec4(0.55, 0.005, 0.005, 0.25));
	poeg_muddletex(uv, TIME, muddle, vec4(2.0, -0.005, -0.005, 0.7));
	// PoE: ZBias 0.25 m, written to depth; lighting keeps the unmoved fragment position.
	vec3 zp = VERTEX;
	float zdepth;
	poeg_zbias(zp, zdepth, PROJECTION_MATRIX, 0.25);
	DEPTH = zdepth;

	// ---- Texturing_Init (graphs 6, 8)
	// PoE: DSG albedo = solid_mask.rgba (srgb). NOT IN SOURCE: solid_mask is not loaded in the lab; constant 1
	// (INFERRED: a solid white mask).
	vec4 albedo = vec4(1.0);
	vec4 nga = texture(water_normal, uv);
	vec3 tbn = poe_normal_tex_to_tbn(nga.x, nga.y, 1.0);   // PoE: NormalTexToTbn(x, y), G flip false
	float gloss = nga.w;                             // PoE: UseRoughness false -> gloss = w
	float spec_f0 = 0.04;                            // PoE: DSG SpecularColor 0.04 (zeroed at PreLighting_Final)
	float ao = nga.z;                                // PoE: DSG IndirectColor.w = z
	// PoE: Mask_LumaTex, "Original UV" true -> InputVertexUV@VertexInit (the mesh UV, before ProjectiveUVs).
	// Muddle Tex (1.5, -0.1, 0, 0.25); seed offset x 0. INFERRED: RandomSeed 0 on a mesh.
	poeg_mask_lumatex(albedo, UV, TIME, grad, vec2(1.0, 1.0), vec2(0.0, 0.0), muddle, vec4(1.5, -0.1, 0.0, 0.25), 0.0, 1.0);

	// ---- Texturing (graphs 3, 7, 10)
	// PoE: AddVertexColourAlpha: a *= vertex colour alpha. INFERRED: hydro_grd's fade drives that alpha.
	albedo.a *= fade;
	// PoE: RGBMult_Albedo_HDR, Saturation 1, (0.55, 0.75, 1) srgb x0.008.
	poeg_rgbmult_albedo_hdr_sat(albedo, 1.0, vec3(0.55, 0.75, 1.0), 0.008);
	// PoE: TWEAK_Gloss: gloss = sat(gloss x 0.55).
	gloss = clamp(gloss * 0.55, 0.0, 1.0);

	// ---- Texturing_Final (graph 9)
	// PoE: Mask_InputChannel, Luminance Smoothstep (-0.0035, 0.98), power 1.
	poeg_mask_inputchannel(albedo, vec2(-0.0035, 0.98), 1.0);

	// ---- PreLighting (graph 13)
	// PoE: AddGrittyness_Albedo, Map in World Space (INFERRED: world xy -> Godot xz), Affect Albedo Power 0.35,
	// Affect Albedo Alpha with power 0.15.
	poeg_addgrittyness_albedo(albedo, uv, v_world.xz * 100.0, TIME, vec2(0.0, 0.0), true, vec2(1.0, 1.0), vec2(0.0, 0.0), grit,
			0.15, true, 0.35, 1.0, true);

	// ---- PreLighting_Final (graph 0)
	// PoE: water_grd.fxgraph: SpecularColor x MultiplyConst3 with no value set -> node default 0.
	spec_f0 *= 0.0;

	// ---- Output
	ALBEDO = albedo.rgb;
	ALPHA = clamp(albedo.a, 0.0, 1.0);
	NORMAL_MAP = pet_tbn_to_normal_map(tbn);
	NORMAL_MAP_DEPTH = 1.0;
	ROUGHNESS = clamp(1.0 - gloss, 0.0, 1.0);   // INFERRED: roughness = 1 - gloss
	SPECULAR = sqrt(spec_f0 / 0.16);            // INFERRED: Godot F0 = 0.16 x SPECULAR^2
	AO = ao;                                    // INFERRED: IndirectColor.w = ambient occlusion
}
