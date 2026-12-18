// PoE2 graph port: batch texturing_03 (18 graphs). Lab/reference only.
// Requires poe_nodes.gdshaderinc to be included before this file.
#ifndef POEG_TEXTURING_03_INC
#define POEG_TEXTURING_03_INC
#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ---------------------------------------------------------------------------
// New nodes (ported from nodes/*.ffx HLSL)
// ---------------------------------------------------------------------------

// RemapHue helper alias is poe_remap_hue (in poe_nodes).

// ---------------------------------------------------------------------------
// forceopaque
// ---------------------------------------------------------------------------
// @graph general/forceopaque.fxgraph
// @stage LocalTransform WorldTransform UVSetup Texturing
// @slot inout vtx_uv VertexUV
// @slot inout vtx_pos VertexPosition
// @slot inout vtx_normal VertexNormal
// @slot inout uv UV
// @slot inout albedo AlbedoColor
// @slot inout tbn_normal TbnNormal
// @slot inout glossiness Glossiness
// @slot inout specular_power SpecularPower
// @slot inout specular_color SpecularColor
// @slot inout emissive Emissive
// @header blend=opaque
// @status unverified
void poeg_forceopaque(inout vec2 vtx_uv, inout vec3 vtx_pos, inout vec3 vtx_normal, inout vec2 uv, inout vec4 albedo, inout vec3 tbn_normal, inout float glossiness, inout float specular_power, inout vec3 specular_color, inout vec3 emissive) {
	// PoE: pure passthrough; the graph only overrides the blend mode (overriden_blend_mode "Opaque").
}

// ---------------------------------------------------------------------------
// forcealphatestshadowonly
// ---------------------------------------------------------------------------
// @graph general/forcealphatestshadowonly.fxgraph
// @stage LocalTransform Texturing
// @slot inout vtx_uv VertexUV
// @slot inout albedo AlbedoColor
// @slot inout tbn_normal TbnNormal
// @slot inout glossiness Glossiness
// @slot inout specular_power SpecularPower
// @slot inout specular_color SpecularColor
// @slot inout emissive Emissive
// @header blend=shadow_only_alphatest
// @status unverified
void poeg_forcealphatestshadowonly(inout vec2 vtx_uv, inout vec4 albedo, inout vec3 tbn_normal, inout float glossiness, inout float specular_power, inout vec3 specular_color, inout vec3 emissive) {
	// PoE: pure passthrough; overriden_blend_mode "ShadowOnlyAlphaTest".
}

// ---------------------------------------------------------------------------
// glow_sphere
// ---------------------------------------------------------------------------
// @graph general/glow_sphere.fxgraph
// @stage Texturing
// @slot in albedo AlbedoColor
// @slot inout emissive Emissive
// @slot in uv UV
// @engine local_pos VertexLocalPosition
// @engine time Time
// @param mask_feather vec2 0.5,0.95 "04.Mask_Feathering_SS"
// @param point_origin vec3 0,0,0 "01.Point_Origin"
// @param mask_radius float 500.0 "02.Mask_Radius"
// @param invert_mask bool false "03.InvertMask"
// @param noise_tiling vec2 1.0,1.0 "08.NoiseMask_UV_Tiling"
// @param noise_move vec2 0.0,0.0 "09.NoiseMask_UV_Move"
// @texture noise_mask source_color,filter_linear_mipmap,repeat_enable "07.NoiseMask"
// @param glow_color color3 1.0,0.12349891662597656,0.0 "10. Glow Color"
// @param glow_multi float 10.0 "11.Glow_Color_Multi"
// @status unverified
void poeg_glow_sphere(in vec4 albedo, inout vec3 emissive, in vec2 uv, in vec3 local_pos, in float time, vec2 mask_feather, vec3 point_origin, float mask_radius, bool invert_mask, vec2 noise_tiling, vec2 noise_move, sampler2D noise_mask, vec3 glow_color, float glow_multi) {
	// PoE: OutputVertexLocalPosition is a vertex-stage passthrough (local_pos comes from the mesh).
	float d = length(local_pos - point_origin) / mask_radius;
	float p = pow(clamp(1.0 - d, 0.0, 1.0), 2.0);
	float m = invert_mask ? 1.0 - p : p;
	float mask = 1.0 - clamp(poe_ss(mask_feather.x, mask_feather.y, m), 0.0, 1.0);
	float n = texture(noise_mask, uv * noise_tiling + time * noise_move).x;
	emissive += mask * n * glow_color * glow_multi;
}

// ---------------------------------------------------------------------------
// glow_sphere_2pt_texfinal_byanim
// ---------------------------------------------------------------------------
// @graph general/glow_sphere_2pt_texfinal_byanim.fxgraph
// @stage VertexInit Texturing_Final
// @slot in uv UV
// @slot in indirect IndirectColor
// @slot inout emissive Emissive
// @engine local_pos VertexLocalPosition
// @engine time Time
// @param debug_driver float 0.0 "DEBUG_DRIVER"
// @param debug bool false "DEBUG"
// @param fade_out bool false "14.FadeOut"
// @param use_anim_time bool false "13.Use_Anim_time"
// @param mask_feather vec2 0.5,0.95 "04.Mask_Feathering_SS"
// @param pt1_origin vec3 -60.0,0.0,-100.0 "01.Pt1_Origin"
// @param pt1_radius float 50.0 "02.Pt1_Mask_Radius"
// @param invert_mask bool false "03.InvertMask"
// @param pt2_origin vec3 60.0,0.0,-100.0 "01.Pt2_Origin"
// @param pt2_radius float 50.0 "02.Pt2_Mask_Radius"
// @texture noise_mask source_color,filter_linear_mipmap,repeat_enable "07.Noise_Mask"
// @param noise_tiling vec2 5.0,5.0 "08.NoiseMask_UV_Tiling"
// @param noise_move vec2 0.0,0.0 "09.NoiseMask_UV_Move"
// @param glow_color color3 1.0,0.35,0.1 "10. Glow Color"
// @param rgb_boost color3 1.0,0.4089526832103729,0.21951967477798462 "11.RGB Channel Boost"
// @param glow_multi float 2.0 "12.Glow_Color_Multi"
// @param glow_sphere_fade float 0.0 "Glow_Sphere_Fade"
// @header hdr=on
// @status unverified
void poeg_glow_sphere_2pt_texfinal_byanim(in vec2 uv, in vec4 indirect, inout vec3 emissive, in vec3 local_pos, in float time, float debug_driver, bool debug, bool fade_out, bool use_anim_time, vec2 mask_feather, vec3 pt1_origin, float pt1_radius, bool invert_mask, vec3 pt2_origin, float pt2_radius, sampler2D noise_mask, vec2 noise_tiling, vec2 noise_move, vec3 glow_color, vec3 rgb_boost, float glow_multi, float glow_sphere_fade) {
	// PoE: vertex position passes through in VertexInit; Glow_Sphere_Fade is a TimelineFloat (= its input).
	float x = debug ? debug_driver : glow_sphere_fade;
	float fade = clamp(use_anim_time ? (fade_out ? 1.0 - x : x) : 1.0, 0.0, 1.0);
	float p1 = pow(clamp(1.0 - length(local_pos - pt1_origin) / pt1_radius, 0.0, 1.0), 2.0);
	float p2 = pow(clamp(1.0 - length(local_pos - pt2_origin) / pt2_radius, 0.0, 1.0), 2.0);
	float m1 = invert_mask ? p1 : 1.0 - p1;
	float m2 = invert_mask ? p2 : 1.0 - p2;
	float mask1 = 1.0 - clamp(poe_ss(mask_feather.x, mask_feather.y, m1), 0.0, 1.0);
	float mask2 = 1.0 - clamp(poe_ss(mask_feather.x, mask_feather.y, m2), 0.0, 1.0);
	float n = texture(noise_mask, uv * noise_tiling + time * noise_move).x;
	float val = indirect.w * (mask1 + mask2) * n;
	vec3 emission = poe_vibrance(val, glow_color) * rgb_boost * glow_multi;
	emissive += fade * emission;
}

// ---------------------------------------------------------------------------
// glowalpha2
// ---------------------------------------------------------------------------
// @graph general/glowalpha2.fxgraph
// @stage Texturing
// @slot in albedo AlbedoColor
// @slot inout emissive Emissive
// @param invert_glow_alpha bool false "Invert_GlowAlpha"
// @param glow_falloff float 1.0 "GlowAlpha_falloff"
// @param glow_rgb color3 1.0,1.0,1.0 "GlowAlpha_RGB"
// @param glow_multi float 1.0 "GlowAlpha_RGB_Multi"
// @status unverified
void poeg_glowalpha2(in vec4 albedo, inout vec3 emissive, bool invert_glow_alpha, float glow_falloff, vec3 glow_rgb, float glow_multi) {
	float a = invert_glow_alpha ? 1.0 - albedo.w : albedo.w;
	emissive += pow(a, glow_falloff) * glow_rgb * glow_multi;
}

// ---------------------------------------------------------------------------
// heightfadews2
// ---------------------------------------------------------------------------
// @graph general/heightfadews2.fxgraph
// @stage Texturing
// @slot in world_pos WorldPos
// @slot inout albedo AlbedoColor
// @param min_height_fade float 0.0 "Min_Height_Fade"
// @param max_height_fade float -50.0 "Max_Height_Fade"
// @status unverified
void poeg_heightfadews2(in vec3 world_pos, inout vec4 albedo, float min_height_fade, float max_height_fade) {
	float d = max_height_fade - min_height_fade;
	float f = (world_pos.z - min_height_fade) / (abs(d) > 0.0 ? d : 1.0);
	albedo.w *= clamp(f, 0.0, 1.0);
}

// ---------------------------------------------------------------------------
// heightterrainproject (vertex + pixel halves)
// ---------------------------------------------------------------------------
// @graph general/heightterrainproject.fxgraph
// @stage WorldTransform
// @slot inout vtx_pos VertexPosition
// @engine terrain_height TerrainHeightAtVertex
// @engine walkability SceneWalkability
// @param offset float 0.0 "Offset"
// @param map_resolution float 0.0 "Map Resolution (Lower the Better)"
// @param walkability_fade curve 0,0,0,0;1,1,0,0 "Walkability Fade"
// @param walkability_fade_distance float 50.0 "Walkability Fade Distance"
// @status unverified-partial
void poeg_heightterrainproject_vs(inout vec3 vtx_pos, in float terrain_height, in float walkability, float offset, float map_resolution, sampler2D walkability_fade, float walkability_fade_distance) {
	// TODO(port): TerrainHeightMap / SceneColliders textures are engine data; terrain_height (height at vtx_pos, mip = map_resolution) and walkability are supplied as inputs.
	// TODO(port): FitRange{1,-1}(Offset) interpretation (out range 1..-1 over in 0..1) unverified.
	float off = poe_fit(offset, 0.0, 1.0, 1.0, -1.0);
	vec3 projected = vec3(vtx_pos.xy, off + terrain_height);
	float k = poe_curvetex(walkability_fade, clamp(1.0 - walkability / walkability_fade_distance, 0.0, 1.0));
	vtx_pos = mix(projected, vtx_pos, k);
}

// @graph general/heightterrainproject.fxgraph
// @stage Texturing_Calc
// @slot inout albedo AlbedoColor
// @engine walkability SceneWalkability
// @engine premultiplied_blend PremultipliedAlphaBlend
// @param walkability_fade curve 0,0,0,0;1,1,0,0 "Walkability Fade"
// @param walkability_fade_distance float 50.0 "Walkability Fade Distance"
// @status unverified-partial
void poeg_heightterrainproject_ps(inout vec4 albedo, in float walkability, in bool premultiplied_blend, sampler2D walkability_fade, float walkability_fade_distance) {
	// TODO(port): walkability is an engine collider-map sample (clamped to STATIC_COLLIDERS_MAX_DIST).
	float k = poe_curvetex(walkability_fade, clamp(walkability / walkability_fade_distance, 0.0, 1.0));
	albedo.w *= k;
	if (premultiplied_blend) { albedo.rgb *= k; }
}

// ---------------------------------------------------------------------------
// inherit_groundalbedo_texcalc
// ---------------------------------------------------------------------------
// @graph general/inherit_groundalbedo_texcalc.fxgraph
// @stage Texturing_Calc
// @slot in uv UV
// @slot inout albedo AlbedoColor
// @engine tile_ground_albedo TileGroundAlbedoTexture
// @status unverified
void poeg_inherit_groundalbedo_texcalc(in vec2 uv, inout vec4 albedo, sampler2D tile_ground_albedo) {
	// TODO(port): MaterialOverrideAlbedoSpecular opaque/metal modes are not applied (raw rgb sample).
	albedo.rgb = texture(tile_ground_albedo, uv).rgb * albedo.rgb;
}

// ---------------------------------------------------------------------------
// inherit_groundnormal_texcalc
// ---------------------------------------------------------------------------
// @graph general/inherit_groundnormal_texcalc.fxgraph
// @stage Texturing_Calc
// @slot in uv UV
// @slot inout tbn_normal TbnNormal
// @engine tile_ground_normal TileGroundNormalTexture
// @engine tile_ground_normal_mode TileGroundNormalSwizzle
// @param normal_intensity vec2 1.0,1.0 "BaseNormal_vs_GrdNormal_Intensity"
// @status unverified
void poeg_inherit_groundnormal_texcalc(in vec2 uv, inout vec3 tbn_normal, sampler2D tile_ground_normal, int tile_ground_normal_mode, vec2 normal_intensity) {
	vec4 s = poe_materialoverridenormal(tile_ground_normal, uv, tile_ground_normal_mode);
	vec3 g = poe_normaltextotbn(s.x, s.y, 1.0); // PoE: NormalTexToTbn scale 1 (default)
	tbn_normal = poe_combinetbnnormals(tbn_normal, g, normal_intensity.x, normal_intensity.y);
}

// ---------------------------------------------------------------------------
// inherit_samplealbedo_tex
// ---------------------------------------------------------------------------
// @graph general/inherit_samplealbedo_tex.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @engine local_uv VertexLocalUV
// @engine override_albedo OverrideAlbedoTexture
// @status unverified
void poeg_inherit_samplealbedo_tex(inout vec4 albedo, in vec2 local_uv, sampler2D override_albedo) {
	// PoE: OutputVertexLocalUV is a vertex-stage passthrough (uv8.xy).
	albedo.rgb = texture(override_albedo, local_uv).rgb;
}

// ---------------------------------------------------------------------------
// inherit_samplenormal_texcalc
// ---------------------------------------------------------------------------
// @graph general/inherit_samplenormal_texcalc.fxgraph
// @stage Texturing_Calc
// @slot inout tbn_normal TbnNormal
// @slot inout glossiness Glossiness
// @slot inout indirect IndirectColor
// @engine local_uv VertexLocalUV
// @engine override_normal OverrideNormalTexture
// @engine override_normal_mode OverrideNormalSwizzle
// @param use_rough bool false "02.Use_Rough"
// @param inherit_glossiness bool false "01.Inherit_Glossiness"
// @param inherit_ao bool false "03.Inherit_AO"
// @status unverified
void poeg_inherit_samplenormal_texcalc(inout vec3 tbn_normal, inout float glossiness, inout vec4 indirect, in vec2 local_uv, sampler2D override_normal, int override_normal_mode, bool use_rough, bool inherit_glossiness, bool inherit_ao) {
	vec4 s = poe_materialoverridenormal(override_normal, local_uv, override_normal_mode);
	vec3 n = poe_normaltextotbn(s.x, s.y, 1.0); // PoE: NormalTexToTbn scale 1 (default)
	tbn_normal = poe_combinetbnnormals(tbn_normal, n, 1.0, 1.0);
	float g = inherit_glossiness ? (use_rough ? 1.0 - s.w : s.w) : glossiness;
	glossiness = clamp(g, 0.0, 1.0);
	indirect.w = inherit_ao ? s.z : indirect.w;
}

// ---------------------------------------------------------------------------
// luminancealpha
// ---------------------------------------------------------------------------
// @graph general/luminancealpha.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @param curve_steepness float 0.0 "Curve Steepness"
// @param curve_center float 0.5 "Curve Center"
// @param fit_to_alphatest_range float 0.0 "FitToAlphaTestRange"
// @status unverified
void poeg_luminancealpha(inout vec4 albedo, float curve_steepness, float curve_center, float fit_to_alphatest_range) {
	float a = albedo.w * poe_luma(albedo.rgb);
	// PoE: FitRange {in_max 1.0; out_min 0.5; out_max 1.0}, in_min default 0 (assumed uniform order).
	float fitted = a * (1.0 - 0.5) / 1.0 + 0.5;
	albedo.w = clamp(poe_ss(curve_center, curve_steepness, mix(a, fitted, fit_to_alphatest_range)), 0.0, 1.0);
}

// ---------------------------------------------------------------------------
// luminancealphasmoothstep2
// ---------------------------------------------------------------------------
// @graph general/luminancealphasmoothstep2.fxgraph
// @stage VertexInit Texturing_Init
// @slot in uv UV
// @slot out albedo AlbedoColor
// @slot out specular_power SpecularPower
// @slot out specular_color SpecularColor
// @engine vtx_color VertexColor
// @texture albedo_tex source_color,filter_linear_mipmap,repeat_enable "1.AlbedoTexture"
// @param lod float 0.0 "Lod"
// @param fade_center float 0.5 "2.FadeCenter"
// @param fade_steepness float 0.5 "3.FadeSteepness"
// @status unverified
void poeg_luminancealphasmoothstep2(in vec2 uv, out vec4 albedo, out float specular_power, out vec3 specular_color, in vec4 vtx_color, sampler2D albedo_tex, float lod, float fade_center, float fade_steepness) {
	// PoE: vertex colour passes through VertexInit.
	vec3 t = textureLod(albedo_tex, uv, lod).rgb;
	float lum = poe_luma(t);
	float center = clamp(1.0 - lum * lum * fade_center, 0.0, 1.0);
	float ss = poe_ss(center, fade_steepness, vtx_color.w);
	// PoE: Multiply4(a = (rgb: tex*vtx rgb, w: lum), b = (1,1,1,ss)) reading assumed from the link layout.
	albedo = vec4(t * vtx_color.rgb, lum * ss);
	specular_power = 5.0;
	specular_color = vec3(0.0);
}

// ---------------------------------------------------------------------------
// fieldsplash
// ---------------------------------------------------------------------------
// @graph general/fieldsplash.fxgraph
// @stage Texturing_Init
// @slot in uv UV
// @slot inout albedo AlbedoColor
// @slot out tbn_normal TbnNormal
// @slot out specular_color SpecularColor
// @slot out subsurface_color SubsurfaceColor
// @slot out subsurface_translucency SubsurfaceTranslucency3
// @slot out subsurface_front SubsurfaceFrontScattering
// @engine time Time
// @texture field_tex source_color,filter_linear_mipmap,repeat_enable "Field_Tex"
// @param field_uv_scale vec2 2.0,1.0 "Field_UV_Scale"
// @param field_uv_move vec2 0.0,-0.02 "Field_UV_Move"
// @param field_alpha_multi float 0.75 "Field_Alpha_Multi"
// @texture addmask_static source_color,filter_linear_mipmap,repeat_enable "AddMask_Static"
// @param field_height float 1.0 "FIELD HEIGHT"
// @param water_density float 1.2 "WATER DENSITY"
// @param sss_color color3 0.013,0.008148149587213993,0.000299 "SSS COLOR"
// @param sss_translucency float 100.0 "SSS TRANSLUCENCY"
// @param sss_front float 0.4 "SSS_FRONT_SCATTERING"
// @status unverified
void poeg_fieldsplash(in vec2 uv, inout vec4 albedo, out vec3 tbn_normal, out vec3 specular_color, out vec3 subsurface_color, out float subsurface_translucency, out float subsurface_front, in float time, sampler2D field_tex, vec2 field_uv_scale, vec2 field_uv_move, float field_alpha_multi, sampler2D addmask_static, float field_height, float water_density, vec3 sss_color, float sss_translucency, float sss_front) {
	// uvField from float2, then scale/move (the move scrolls with Time).
	vec3 u0 = vec3(uv.x, 1.0, 0.0) * field_uv_scale.x + vec3(field_uv_move.x * time, 0.0, 0.0);
	vec3 u1 = vec3(uv.y, 0.0, 1.0) * field_uv_scale.y + vec3(field_uv_move.y * time, 0.0, 0.0);
	vec3 fa = poe_fieldsample(field_tex, u0, u1, 0);
	vec3 fb = poe_fieldsample(addmask_static, vec3(uv.x, 1.0, 0.0), vec3(uv.y, 0.0, 1.0), 0);
	vec3 alpha_field = poe_fielddissolve(vec3(field_alpha_multi, 0.0, 0.0), fb);
	vec3 res = poe_fielddissolve(fa, alpha_field);
	vec3 sphere = poe_fieldlineartospherical(res);
	tbn_normal = poe_gradtonormalyfix(sphere.yz * field_height);
	albedo.w = clamp(water_density * sphere.x, 0.0, 1.0);
	specular_color = vec3(0.04);
	subsurface_color = sss_color;
	subsurface_translucency = (1.0 - sphere.x) * sss_translucency;
	subsurface_front = sss_front;
}

// ---------------------------------------------------------------------------
// flipbookrandompick_dielectricspecglossbn
// ---------------------------------------------------------------------------
// @graph general/flipbookrandompick_dielectricspecglossbn.fxgraph
// @stage Texturing_Init
// @slot in uv UV
// @slot out albedo AlbedoColor
// @slot out tbn_normal TbnNormal
// @slot out glossiness Glossiness
// @slot out specular_color SpecularColor
// @slot inout indirect IndirectColor
// @slot out bent_normal BentNormal
// @slot out bent_sharpness BentNormalShadowSharpness
// @engine random_seed RandomSeed
// @engine tbn_basis TbnBasis
// @param sharpness float 2.0 "Sharpness"
// @texture normal_gloss_ao source_color,filter_linear_mipmap,repeat_enable "NormalGlossAO_TEX"
// @param flipbook_size float 2.0 "Flipbook_Size(XY)"
// @param occlusion_power float 2.0 "OcclusionPower"
// @texture albedo_transparency source_color,filter_linear_mipmap,repeat_enable "AlbedoTransparency_TEX"
// @param use_roughness bool false "UseRoughness"
// @status unverified-partial
void poeg_flipbookrandompick_dielectricspecglossbn(in vec2 uv, out vec4 albedo, out vec3 tbn_normal, out float glossiness, out vec3 specular_color, inout vec4 indirect, out vec3 bent_normal, out float bent_sharpness, in float random_seed, in mat3 tbn_basis, float sharpness, sampler2D normal_gloss_ao, float flipbook_size, float occlusion_power, sampler2D albedo_transparency, bool use_roughness) {
	vec2 size = vec2(flipbook_size);
	float cnt = size.x * size.y;
	float frame = trunc(random_seed * cnt);
	// SampleFlipbookOnce2 with a single frame index: frame i, blend 0 (fract-uv, frame offset).
	vec2 fuv = fract(uv) / size + vec2(fract((frame + 0.5) / size.x) - 0.5 / size.x, floor((frame + 0.5) / size.x) / size.y);
	// TODO(port): PoE blends two adjacent frames with textureGrad using un-fractioned uv derivatives; sampled with plain texture() here.
	vec4 a = texture(albedo_transparency, fuv);
	vec4 n = texture(normal_gloss_ao, fuv);
	albedo = a;
	tbn_normal = poe_normaltextotbn(n.x, n.y, 1.0); // PoE: NormalTexToTbn scale 1 (default)
	glossiness = mix(n.w, 1.0 - n.w, use_roughness ? 1.0 : 0.0);
	specular_color = vec3(0.04);
	indirect = vec4(indirect.xyz, n.z);
	// PoE: UseBentNormalContactShadows constant 3.0 enables the bent-normal connection outputs.
	bent_normal = normalize(tbn_basis * tbn_normal) * pow(n.z, occlusion_power);
	bent_sharpness = sharpness;
}

// ---------------------------------------------------------------------------
// masks/mask_animated_particle
// ---------------------------------------------------------------------------
// @graph general/masks/mask_animated_particle.fxgraph
// @stage VertexInit PixelInit UVSetup Texturing VertexOutput
// @slot in vtx_uv VertexUV
// @slot in world_pos WorldPos
// @slot in tbn_normal TbnNormal
// @slot inout albedo AlbedoColor
// @slot inout emissive Emissive
// @slot inout subsurface_color SubsurfaceColor
// @slot inout specular_color SpecularColor
// @engine particle_phase ParticlePhase
// @engine emitter_phase EmitterPhase
// @engine rd_emitter_phase ReadEmitterPhase
// @engine particle_duration ParticleDuration
// @engine rd_particle_duration ReadParticleDuration
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @engine particle_custom CustomData
// @engine random_seed RandomSeed
// @engine synced_seed_in SyncedRandomSeed
// @engine tile_ground_normal TileGroundNormalTexture
// @engine tile_ground_normal_mode TileGroundNormalSwizzle
// @engine tile_ground_tiling TileGroundTiling
// @engine ground_scalemove_uv GroundScaleMoveUV
// @param channel int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param mask_shape curve 0,1,0,0;1,0,0,0 "Mask Shape"
// @param ground_normals_influence vec2 0.0,0.0 "Ground Normals Influence"
// @param randomness_synced bool false "Randomness Type"
// @param material_normals_influence vec2 0.0,0.0 "Material Normals Influence"
// @param mask_type int{U,V,Radial} U "Mask Type"
// @param offset_adjustment vec2 0.0,0.0 "Offset Adjustment"
// @param scale_adjustment vec2 1.0,1.0 "Scale Adjustment"
// @param mask_ramp float 1.0 "Mask Ramp"
// @param animation_control curve 0,1,0,0;1,0,0,0 "Animation Control"
// @param particle_lifetime int{ParticleDuration,EmitterDuration,AtSpawnTime,ParticleAge,CustomData,EmitterDurationOnce,TimelineFloat01,TimelineFloat02,TimelineFloat03,TimelineFloat04,TimelineFloat05,TimelineFloat06} ParticleDuration "Particle Lifetime"
// @param normals_erosion vec2 0.0,0.0 "Normals Erosion"
// @param mask_unbound bool false "Mask Values"
// @param operation int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,ColorSaturation,ColorHue} Override "Operation on Channel"
// @param operations_scalar float 0.0 "Operations Scalar"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @param timeline_01 float 0.0 "fx_animation_01"
// @param timeline_02 float 0.0 "fx_animation_02"
// @param timeline_03 float 0.0 "fx_animation_03"
// @param timeline_04 float 0.0 "fx_animation_04"
// @param timeline_05 float 0.0 "fx_animation_05"
// @param timeline_06 float 0.0 "fx_animation_06"
// @status unverified-partial
void poeg_mask_animated_particle(in vec2 vtx_uv, in vec3 world_pos, in vec3 tbn_normal, inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface_color, inout vec3 specular_color, in float particle_phase, in float emitter_phase, in float rd_emitter_phase, in float particle_duration, in float rd_particle_duration, in float emitter_time, in float emitter_duration, in float particle_custom, in float random_seed, in float synced_seed_in, sampler2D tile_ground_normal, int tile_ground_normal_mode, vec2 tile_ground_tiling, vec4 ground_scalemove_uv, int channel, sampler2D mask_shape, vec2 ground_normals_influence, bool randomness_synced, vec2 material_normals_influence, int mask_type, vec2 offset_adjustment, vec2 scale_adjustment, float mask_ramp, sampler2D animation_control, int particle_lifetime, vec2 normals_erosion, bool mask_unbound, int operation, float operations_scalar, float customdata_multiplier, float timeline_01, float timeline_02, float timeline_03, float timeline_04, float timeline_05, float timeline_06) {
	// Lifetime selector (value order follows the dropdown; group assignment inferred from value-set consistency).
	float life = particle_phase;
	if (particle_lifetime == 1) { life = emitter_phase; }
	else if (particle_lifetime == 2) { life = rd_emitter_phase; }
	else if (particle_lifetime == 3) { life = (particle_phase * particle_duration) / rd_particle_duration; }
	else if (particle_lifetime == 4) { life = particle_custom / max(customdata_multiplier, 1e-4); }
	else if (particle_lifetime == 5) { life = clamp(emitter_time / emitter_duration, 0.0, 1.0); }
	else if (particle_lifetime == 6) { life = timeline_01; }
	else if (particle_lifetime == 7) { life = timeline_02; }
	else if (particle_lifetime == 8) { life = timeline_03; }
	else if (particle_lifetime == 9) { life = timeline_04; }
	else if (particle_lifetime == 10) { life = timeline_05; }
	else if (particle_lifetime == 11) { life = timeline_06; }

	float seed_sel = randomness_synced ? synced_seed_in : random_seed;
	vec3 h = poe_hs(vec3(seed_sel, poe_nid(1.0), poe_nid(0.0)));

	// Ground normal (tile ground normal texture at the world position).
	vec2 guv = poe_tilegrounduvs(world_pos, false, tile_ground_tiling, ground_scalemove_uv);
	vec2 g = poe_materialoverridenormal(tile_ground_normal, guv, tile_ground_normal_mode).xy;
	vec2 m1 = (g - 0.5) * 2.0 * mix(ground_normals_influence.x, ground_normals_influence.y, h.x);
	vec2 m2 = tbn_normal.xy * mix(material_normals_influence.x, material_normals_influence.y, h.y);

	vec2 base = vtx_uv + m1 + m2;
	float comp = (mask_type == 1) ? base.y : base.x;
	float radial = length((((vtx_uv - 0.5) * 2.0 + m1 + m2) + offset_adjustment) * scale_adjustment);
	float xv = (mask_type == 2) ? radial : comp;
	// TODO(port): the exact Add/offset placement of Offset/Scale for U/V types is read from the dump summary, not the HLSL.
	float t = pow(xv, mask_ramp) + (poe_curvetex(animation_control, clamp(life, 0.0, 1.0)) - 0.5) * 2.0;
	// Curve input t is not confined to 0..1: clamped by poe_curvetex (PoE spline extrapolates).
	float shape = poe_curvetex(mask_shape, clamp(t, 0.0, 1.0));
	float erosion = clamp(-((poe_luma(vec3(tbn_normal.xy, 0.0)) - 0.5) * 2.0 * mix(normals_erosion.x, normals_erosion.y, h.z)), 0.0, 1.0);
	float s2 = shape - erosion;
	float v = mask_unbound ? max(s2, 0.0) : clamp(s2, 0.0, 1.0);

	vec3 c = channel == 0 ? albedo.rgb : (channel == 1 ? vec3(albedo.w) : (channel == 2 ? emissive : (channel == 3 ? subsurface_color : specular_color)));
	vec3 r = c;
	float sc = operations_scalar;
	if (operation == 0) { r = c + v; }
	else if (operation == 1) { r = clamp(c - v, vec3(0.0), vec3(1.0)); }
	else if (operation == 2) { r = c * v; }
	else if (operation == 3) { r = vec3(v); }
	else if (operation == 4) { r = max(c, vec3(v)); }
	else if (operation == 5) { r = min(c, vec3(v)); }
	else if (operation == 6) { r = mix(c * v, clamp(c - (1.0 - v), vec3(0.0), vec3(1.0)), clamp(sc, 0.0, 1.0)); }
	else if (operation == 7) { float cc = clamp(sc, 0.0, 1.0); r = vec3(poe_ss(v, cc, c.x), poe_ss(v, cc, c.y), poe_ss(v, cc, c.z)); }
	else if (operation == 8) { r = mix(c, poe_remap_hue(c, 0.0, sc, 0.5), v); }
	else if (operation == 9) { r = mix(c, poe_remap_hue(c, sc * 360.0, 0.5, 0.5), v); }

	if (channel == 0) { albedo.rgb = r; }
	albedo.w = clamp(channel == 1 ? r.x : albedo.w, 0.0, 1.0);
	if (channel == 2) { emissive = r; }
	if (channel == 3) { subsurface_color = r; }
	if (channel == 4) { specular_color = r; }
}

// ---------------------------------------------------------------------------
// fields/liquid/particles/render/field_groundsplat_radial
// ---------------------------------------------------------------------------
// @graph general/fields/liquid/particles/render/field_groundsplat_radial.fxgraph
// @stage PixelInit UVSetup Texturing_Init
// @slot in uv UV
// @slot in world_pos WorldPos
// @slot in tbn_basis TbnBasis
// @slot inout albedo AlbedoColor
// @slot out tbn_normal TbnNormal
// @slot out glossiness Glossiness
// @slot out emissive Emissive
// @slot out subsurface_color SubsurfaceColor
// @slot out subsurface_translucency SubsurfaceTranslucency3
// @slot out subsurface_front SubsurfaceFrontScattering
// @engine random_seed RandomSeed
// @engine synced_seed_in SyncedRandomSeed
// @engine emitter_seed_in EmitterSeed
// @engine fade_time FadeTime
// @engine time Time
// @param base_height vec2 0.05,0.1 "Base Height"
// @param final_ramp vec2 0.25,0.35 "Final Ramp"
// @param splash_collapse vec2 -0.77,-0.77 "Splash Collapse / Expand"
// @param splash_uv_tile_random vec2 1.0,2.0 "Splash UV Tile Randomness"
// @param splash_density vec2 0.05,0.2 "Splash Density"
// @param droplets_overfade vec2 0.25,0.8 "Droplets Over-Fade"
// @param droplets_influence vec2 0.05,0.3 "Droplets Influence"
// @param fade_erosion_size float 1.0 "Fade Erosion Size"
// @param fade_erosion vec2 0.15,0.25 "Fade Erosion"
// @param droplets_frequency vec2 2.0,4.0 "Droplets Frenquency"
// @param droplets_random_offset float 2.0 "Droplets Random Offset"
// @param splash_uv_type bool false "Splash UV Type"
// @param splash_uv_layout bool false "Splash UV Layout"
// @param splash_uv_tiling vec2 1.0,1.0 "Splsh UV Tiling"
// @param splash_uv_random_offset float 2.0 "Splash UV Random Offset"
// @param random_rotation vec2 -3.14159,3.14159 "Misc Randomize UV Rotation"
// @param mask_ramp vec2 0.45,0.7 "Mask Ramp"
// @param mask_deformation vec2 0.15,0.35 "Mask Deformation"
// @param splash_texture_curve curve 0,0,0,0;1,1,0,0 "Splash Texture Curve"
// @param fade_lifetime_curve curve 0,0,0,0;0.055,1,0,0;1,0,0,0 "Fade Lifetime Curve"
// @param mask_shape curve 0,0,0,0;0.49,0.415,0,0;1,0,0,0 "Mask Shape"
// @texture splash_fields source_color,filter_linear_mipmap,repeat_enable "Splash Fields Texture"
// @param field_epsilon float 0.0001 "Field Epsilon"
// @param fade_lifetime_type int{ParticleDuration,EmitterDuration,AtSpawnTime,ParticleAge,CustomData,EmitterDurationOnce,TimelineFloat01,TimelineFloat02,TimelineFloat03,TimelineFloat04,TimelineFloat05,TimelineFloat06} ParticleDuration "Fade Lifetime Type"
// @status unverified-partial
void poeg_field_groundsplat_radial(in vec2 uv, in vec3 world_pos, in mat3 tbn_basis, inout vec4 albedo, out vec3 tbn_normal, out float glossiness, out vec3 emissive, out vec3 subsurface_color, out float subsurface_translucency, out float subsurface_front, in float random_seed, in float synced_seed_in, in float emitter_seed_in, in float fade_time, in float time, vec2 base_height, vec2 final_ramp, vec2 splash_collapse, vec2 splash_uv_tile_random, vec2 splash_density, vec2 droplets_overfade, vec2 droplets_influence, float fade_erosion_size, vec2 fade_erosion, vec2 droplets_frequency, float droplets_random_offset, bool splash_uv_type, bool splash_uv_layout, vec2 splash_uv_tiling, float splash_uv_random_offset, vec2 random_rotation, vec2 mask_ramp, vec2 mask_deformation, sampler2D splash_texture_curve, sampler2D fade_lifetime_curve, sampler2D mask_shape, sampler2D splash_fields, float field_epsilon, int fade_lifetime_type) {
	// TODO(port): the FieldGroup inner graph (splash / droplets field with Perlin warp, radial/UV layouts,
	// grad-uv splash texture samples, Droplets/Fade/Mask spline chain) is only partly transcribed. The
	// field value below uses the ramped radial mask with the splash texture; out_field derivatives are
	// finite differences of that scalar. Hash seeds: Hash33Stable(emitter_seed, synced_seed, random_seed).
	vec3 hs = poe_hs(vec3(emitter_seed_in, synced_seed_in, random_seed));
	vec3 hr = poe_hs(vec3(synced_seed_in, poe_nid(5.0), random_seed));
	float rot = mix(random_rotation.x, random_rotation.y, hs.y);
	vec2 p = poe_rot2(rot, (uv - 0.5) * 2.0);
	vec2 sp = poe_polar(p);
	float radial = length(p);
	float warp = poe_perlinnoise31(vec3(world_pos.xy * 0.015, 0.0)) - 0.5;
	float mask = poe_curvetex(mask_shape, clamp(radial + warp * mix(mask_deformation.x, mask_deformation.y, hs.z), 0.0, 1.0));
	vec2 suv = (splash_uv_layout ? sp : (p * 0.5 + 0.5)) * splash_uv_tiling;
	float splash = poe_curvetex(splash_texture_curve, textureLod(splash_fields, suv, 0.0).x);
	float fade = poe_curvetex(fade_lifetime_curve, clamp(fade_time, 0.0, 1.0));
	float uv_height = poe_rampnorm(clamp(mask * splash * fade, 0.0, 1.0), mix(mask_ramp.x, mask_ramp.y, hs.x));
	// finite-difference gradient of uv_height w.r.t. the uv (stand-in for the PoE field derivatives)
	vec3 field = vec3(uv_height, 0.0, 0.0);
#ifndef POE_PARTICLES
	field.yz = vec2(dFdx(uv_height), dFdy(uv_height)) / max(fwidth(uv.x) + fwidth(uv.y), 1e-5);
#endif
	vec3 sph = poe_fieldlineartospherical(field);
	float bh = mix(base_height.x, base_height.y, hr.z);
	tbn_normal = poe_gradtonormalyfix(sph.yz * bh);
	albedo = vec4(albedo.rgb, clamp(sph.x * bh, 0.0, 1.0));
	glossiness = 0.0;
	emissive = vec3(0.0);
	subsurface_color = vec3(0.0);
	subsurface_translucency = 0.0;
	subsurface_front = 0.0;
}

// ---------------------------------------------------------------------------
// fields/liquid/particles/render/field_liquid_particlesinit
// ---------------------------------------------------------------------------
// Neighbour particle data (ReadParticleGroupAtOffset) cannot be read inside a Godot shader:
// the ribbon spline inputs arrive as `in` parameters. Only the pixel half (Texturing_Init) and a
// minimal vertex half are ported; the Hermite spline ribbon builder is a TODO.
// @graph general/fields/liquid/particles/render/field_liquid_particlesinit.fxgraph
// @stage VertexInit WorldTransform WorldTransform_Calc
// @slot inout vtx_pos VertexPosition
// @slot in prev_pos ParticlePrevPosition
// @slot in next_pos ParticleNextPosition
// @engine particle_hidden ParticleHidden
// @param field_epsilon float 0.0001 "Field Epsilon"
// @status unverified-partial
void poeg_field_liquid_particlesinit_vs(inout vec3 vtx_pos, in vec3 prev_pos, in vec3 next_pos, in float particle_hidden, float field_epsilon) {
	// TODO(port): MakeHermiteSpline / SampleHermiteSpline(+Derivative) over ReadParticleGroupAtOffset(-1,+1,+2),
	// camera-facing binormal, QuatSLerp of rotations, TerrainHeightMap ground projection, hidden-particle
	// collapse (103-node VertexPosition tree). Not transcribed.
	if (particle_hidden > 0.5) { vtx_pos = prev_pos; }
}

// @graph general/fields/liquid/particles/render/field_liquid_particlesinit.fxgraph
// @stage PixelInit UVSetup Texturing_Init
// @slot in uv UV
// @slot in world_pos WorldPos
// @slot inout albedo AlbedoColor
// @slot out tbn_normal TbnNormal
// @engine random_seed RandomSeed
// @engine emitter_seed_in EmitterSeed
// @engine synced_seed_in SyncedRandomSeed
// @engine particle_phase ParticlePhase
// @engine particle_custom CustomData
// @param base_field_height vec2 0.5,0.5 "Base Field Height"
// @param field_height_on_ground float 0.1 "Field Height On Ground"
// @param field_ramp float 0.35 "Field Ramp"
// @param fade_influence vec2 1.0,1.0 "Fade Influence"
// @param droplets_amount vec2 1.0,1.0 "Droplets Amount"
// @texture liquid_fields source_color,filter_linear_mipmap,repeat_enable "Liquid Fields Texture"
// @param field_epsilon float 0.0001 "Field Epsilon"
// @param fade_over_life curve 0,0,0,0;1,1,0,0 "Fade Over Life"
// @param mask_edges curve 0,0,0,0;0.2,1,0,0;0.8,1,0,0;1,0,0,0 "Mask Edges"
// @param alpha_adjustment curve 0,0,0,0;0.7,1,0,0;1,1,0,0 "Alpha Adjustment"
// @status unverified-partial
void poeg_field_liquid_particlesinit_ps(in vec2 uv, in vec3 world_pos, inout vec4 albedo, out vec3 tbn_normal, in float random_seed, in float emitter_seed_in, in float synced_seed_in, in float particle_phase, in float particle_custom, vec2 base_field_height, float field_height_on_ground, float field_ramp, vec2 fade_influence, vec2 droplets_amount, sampler2D liquid_fields, float field_epsilon, sampler2D fade_over_life, sampler2D mask_edges, sampler2D alpha_adjustment) {
	// TODO(port): the FieldGroup (ribbon-uv field with droplets, collision mask, viscosity curve, velocity uv
	// multiplier, RibbonLength) is reduced to one sampled liquid field + RampNorm; 3 further splines unused.
	vec3 h = poe_hs(vec3(emitter_seed_in, random_seed, synced_seed_in));
	float fade = poe_curvetex(fade_over_life, clamp(particle_phase, 0.0, 1.0));
	float edge = poe_curvetex(mask_edges, clamp(uv.x, 0.0, 1.0));
	float f = textureLod(liquid_fields, uv, 0.0).x * edge * fade;
	vec3 field = vec3(poe_rampnorm(clamp(f, 0.0, 1.0), field_ramp), 0.0, 0.0);
#ifndef POE_PARTICLES
	field.yz = vec2(dFdx(field.x), dFdy(field.x)) / max(fwidth(uv.x) + fwidth(uv.y), 1e-5);
#endif
	vec3 sph = poe_fieldlineartospherical(field);
	float hm = mix(mix(base_field_height.x, base_field_height.y, h.y), field_height_on_ground, 0.0);
	tbn_normal = poe_gradtonormalyfix(sph.yz * hm);
	albedo.w = clamp(poe_curvetex(alpha_adjustment, clamp(sph.x * hm, 0.0, 1.0)), 0.0, 1.0);
}

// ---------------------------------------------------------------------------
// fieldsplash note: fieldsplash and the two field_* graphs share poe_field_* helpers above.
// ---------------------------------------------------------------------------

#endif
