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
	// PoE: HeightTerrainProject (WorldTransform): pos = lerp(TerrainHeightMap(pos) + FitRange(Offset 1; 0..1 ->
	// 0..-1), pos, spline(1 - walkability / 50 cm)). The scalar -1 cm is added to every axis (float + float3).
	// INFERRED: the lab has no static colliders, so walkability is at its clamp, the lerp alpha is 0 and the
	// projected point is used. PoE z is height with negative up, so -1 cm on z = 1 cm up; PoE x, y -> Godot x, z.
	VERTEX = vec3(VERTEX.x, terrain_y, VERTEX.z) + vec3(-0.01, 0.01, -0.01);
	v_world = VERTEX;
}

void fragment() {
	// ---- WorldTransform (graph 5)
	// PoE: ProjectiveUVs: vertex UV = 0.007 x world position xy (cm). INFERRED: PoE world xy -> Godot xz.
	vec2 uv = 0.007 * (v_world.xz * 100.0);
	// ---- UVSetup (graphs 11, 12, 14)
	// PoE: MuddleTex: uv + (tex(uv x freq + t x scroll + variance).rg - 0.5) x intensity. INFERRED: unlinked variance 0.
	uv = poe_muddletex(bubbles, false, uv, 0.55, vec2(0.005, 0.005), 0.25, 0.0, TIME);
	uv = poe_muddletex(muddle, false, uv, 2.0, vec2(-0.005, -0.005), 0.7, 0.0, TIME);
	// PoE: ZBias: WorldPos += normalize(camera - WorldPos) x 100 x 0.25 (cm) = 0.25 m, written to depth.
	// NOT IN SOURCE: the step is capped short of the camera (as the Siren and splash ports do); lighting keeps the
	// unmoved fragment position.
	float vlen = length(VERTEX);
	vec3 zp = VERTEX - VERTEX / max(vlen, 1e-6) * min(0.25, max(vlen - 0.01, 0.0));
	vec4 zc = PROJECTION_MATRIX * vec4(zp, 1.0);
	DEPTH = clamp(zc.z / zc.w, 0.0, 1.0);

	// ---- Texturing_Init (graphs 6, 8)
	// PoE: DSG albedo = solid_mask.rgba (srgb). NOT IN SOURCE: solid_mask is not loaded in the lab; constant 1
	// (INFERRED: a solid white mask).
	vec4 albedo = vec4(1.0);
	vec4 nga = texture(water_normal, uv);
	vec3 tbn = pet_tex_to_tbn(nga.x, nga.y, 1.0);   // PoE: NormalTexToTbn(x, y), G flip false
	float gloss = nga.w;                             // PoE: UseRoughness false -> gloss = w
	float spec_f0 = 0.04;                            // PoE: DSG SpecularColor 0.04 (zeroed at PreLighting_Final)
	float ao = nga.z;                                // PoE: DSG IndirectColor.w = z
	// PoE: Mask_LumaTex, "Original UV" true -> InputVertexUV@VertexInit (the mesh UV, before ProjectiveUVs).
	// luv = UV x (1, 1) + t x (0, 0); MuddleTex(muddle, freq 1.5, scroll graph (-0.1, 0), intensity 0.25,
	// variance = RandomSeed); + seed offset x 0. INFERRED: RandomSeed 0 on a mesh. a *= sat(pow(poe_luma(grad.rgb), 1)).
	vec2 luv = UV * vec2(1.0, 1.0) + TIME * vec2(0.0, 0.0);
	luv = poe_muddletex(muddle, false, luv + 0.0, 1.5, vec2(-0.1, 0.0), 0.25, 0.0, TIME);
	albedo.a *= clamp(pet_pow(poe_luma(texture(grad, luv).rgb), 1.0), 0.0, 1.0);

	// ---- Texturing (graphs 3, 7, 10)
	// PoE: AddVertexColourAlpha: a *= vertex colour alpha. INFERRED: hydro_grd's fade drives that alpha.
	albedo.a *= fade;
	// PoE: RGBMult_Albedo_HDR: RemapHue(tint x rgb x 0.008, hue 1, saturation FitRange(clamp(1); 0..1 -> 0.5..1) = 1,
	// brightness 0.5).
	albedo.rgb = pet_rgbmult_sat(albedo.rgb, vec3(0.55, 0.75, 1.0), 0.008, 1.0);
	// PoE: TWEAK_Gloss: gloss = sat(gloss x 0.55).
	gloss = clamp(gloss * 0.55, 0.0, 1.0);

	// ---- Texturing_Final (graph 9)
	// PoE: Mask_InputChannel: a *= sat(pow(SmoothStep(-0.0035, 0.98)(poe_luma(albedo.rgb)), 1)); centre-by-alpha,
	// mask-from-AO, invert, add, subtract all false.
	albedo.a *= clamp(pet_pow(poe_ss(-0.0035, 0.98, poe_luma(albedo.rgb)), 1.0), 0.0, 1.0);

	// ---- PreLighting (graph 13)
	// PoE: AddGrittyness_Albedo, world space: guv = world xy (cm) x 0.001 x tile (1, 1) + t x (0, 0) + seed x 0.
	// INFERRED: world xy -> Godot xz. g = SmoothStep(0, 0)(poe_luma(perlin.rgb)) = sat.
	vec2 guv = (v_world.xz * 100.0) * 0.001 * vec2(1.0, 1.0) + TIME * vec2(0.0, 0.0);
	float g = clamp(poe_ss(0.0, 0.0, poe_luma(texture(grit, guv).rgb)), 0.0, 1.0);
	// PoE: Affect Albedo RGB (graph default true): rgb x sat(pow(g, 0.35)) x final multiplier 1.
	albedo.rgb = albedo.rgb * clamp(pet_pow(g, 0.35), 0.0, 1.0) * 1.0;
	// PoE: Affect Albedo Alpha: a *= sat(pow(g, 0.15)).
	albedo.a *= clamp(pet_pow(g, 0.15), 0.0, 1.0);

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
