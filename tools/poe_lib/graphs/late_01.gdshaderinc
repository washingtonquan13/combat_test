// PoE graph port, batch late_01 (33 graphs). Lab/reference only: PoE-derived shader code never ships.
// Include after poe_nodes.gdshaderinc. Spec: REGISTRY.md (header v1), PORT_BRIEF.md.
//
// Conventions used in this batch:
//  * mat3 tbn_basis has columns T, B, N, so tangent->world is `tbn_basis * v` and world->tangent is
//    `transpose(tbn_basis) * v` (HLSL mul(v, M) with rows T, B, N).
//  * mat3/mat4 engine inputs (model, env_rotation) are assumed already arranged for GLSL `M * v`.
//  * Screen projection uses poe_project3 (below): xy is the Godot SCREEN_UV convention (ndc * 0.5 + 0.5, no y
//    flip), which is what Godot's screen and depth textures expect. PoE's Project flips y for D3D, so the
//    screen-space offsets these graphs write (blur_offset, shimmer_offset) are in Godot screen-uv convention.
//  * Godot 4.4 Forward+ uses reversed-Z: ndc z is LARGER for closer points. Depth comparisons are flipped
//    against PoE where noted.
//  * view / proj / inv_proj map PoE-space world positions (cm, Z up) into Godot view space (meters): the caller
//    folds the unit/axis change into `view`, so view-space distances are meters and poe_depth_distance_cm
//    (x100) gives PoE centimetres. View-space directions are renormalised after mat3(view); view-space points
//    found by screen raycasts go back to PoE world with inverse(view).
//  * opaque_texture is the opaque scene colour (Godot hint_screen_texture), standing in for PoE's opaque
//    GBuffer colour; depth_texture is hint_depth_texture.
//  * Graphs with several stages are collapsed into one function that runs the stages in pipeline order.
//  * Pipeline values that are not in the REGISTRY slot table (pixel_color, indirect_color, direct_light,
//    subsurface_light, screenspace_shadow, translucency3, shimmer_offset, ...) are written as @slot with a
//    new PoE slot name and listed in the batch report.
#ifndef POEG_LATE_01_INC
#define POEG_LATE_01_INC
#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ================================================================ helpers (new nodes)

#ifndef POE_NODE_NODEIDHASH
#define POE_NODE_NODEIDHASH
// PoE NodeIDHash = HashUToF(HashU11(UNIQUE_NODE_ID)): a constant per node instance.
// We derive one per node from the material's node_id_hash and a per-graph node key k.
float poe_nodeidhash(float node_id_hash, float k) { return fract(node_id_hash + poe_nid(k)); }
#endif

#ifndef POE_NODE_BAYER16
#define POE_NODE_BAYER16
float poe_bayer16(uvec2 p) {
	const uint m[16] = uint[16](0u, 8u, 2u, 10u, 12u, 4u, 14u, 6u, 3u, 11u, 1u, 9u, 15u, 7u, 13u, 5u);
	return (float(m[(p.x % 4u) + (p.y % 4u) * 4u]) + 0.5) / 16.0;
}
#endif

// PoE Project(world_pos, view_projection) with the depth kept: xy = screen uv (Godot convention, see top),
// z = ndc depth (reversed-Z in Godot 4.4).
#ifndef POE_NODE_PROJECT3
#define POE_NODE_PROJECT3
vec3 poe_project3(mat4 proj, mat4 view, vec3 wp) {
	vec4 c = proj * (view * vec4(wp, 1.0));
	vec3 n = c.xyz / c.w;
	return vec3(n.xy * 0.5 + 0.5, n.z);
}
#endif

// PoE GetViewPoint(screen uv, depth) fed by the scene depth at that uv: the view-space point there.
// Same reconstruction as poe_depth_distance_cm.
#ifndef POE_NODE_GETVIEWPOINT
#define POE_NODE_GETVIEWPOINT
vec3 poe_getviewpoint(sampler2D depth_tex, vec2 suv, mat4 inv_proj) {
	float d = textureLod(depth_tex, suv, 0.0).r;
	vec4 v = inv_proj * vec4(suv * 2.0 - 1.0, d, 1.0);
	return v.xyz / v.w;
}
#endif

// PoE FixNormalTBN: negates the bitangent row (HLSL rows T, B, N = our columns).
#ifndef POE_NODE_FIXNORMALTBN
#define POE_NODE_FIXNORMALTBN
mat3 poe_fixnormaltbn(mat3 t) { return mat3(t[0], -t[1], t[2]); }
#endif

// PoE GetWorldTBN: rows (1,0,0) (0,1,0) (0,0,-1).
#ifndef POE_NODE_GETWORLDTBN
#define POE_NODE_GETWORLDTBN
mat3 poe_getworldtbn() { return mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0), vec3(0.0, 0.0, -1.0)); }
#endif

// PoE HUEtoRGB(h) = saturate(abs(h * 6 - (3,2,4)) * (1,-1,-1) + (-1,2,2)).
#ifndef POE_NODE_HUETORGB
#define POE_NODE_HUETORGB
vec3 poe_huetorgb(float h) {
	return clamp(abs(h * 6.0 - vec3(3.0, 2.0, 4.0)) * vec3(1.0, -1.0, -1.0) + vec3(-1.0, 2.0, 2.0), 0.0, 1.0);
}
#endif

// PoE lighting.ffx Fresnel(VdotH) = exp2((-5.55473 VdotH - 6.98316) VdotH).
#ifndef POE_NODE_FRESNELSCHLICKEXP
#define POE_NODE_FRESNELSCHLICKEXP
float poe_fresnelschlickexp(float vdoth) { return exp2((-5.55473 * vdoth - 6.98316) * vdoth); }
#endif

// PoE water.ffx GetReflectionCoefficient3(view, normal, n, r0) = r0 + (1 - r0) Fresnel(max(0, dot(nv, nn))).
// n is unused by the PoE code too.
#ifndef POE_NODE_GETREFLECTIONCOEFFICIENT3
#define POE_NODE_GETREFLECTIONCOEFFICIENT3
vec3 poe_getreflectioncoefficient3(vec3 v, vec3 n, float ior, float r0) {
	float ndv = max(0.0, dot(normalize(v), normalize(n)));
	return vec3(r0) + (vec3(1.0) - vec3(r0)) * poe_fresnelschlickexp(ndv);
}
#endif

// PoE water.ffx GetRefractedDir(ray_dir, normal, n1, n2).
#ifndef POE_NODE_GETREFRACTEDDIR
#define POE_NODE_GETREFRACTEDDIR
vec3 poe_getrefracteddir(vec3 ray_dir, vec3 normal, float n1, float n2) {
	vec3 refracted = ray_dir;
	float r = n1 / max(1.0, n2);
	float c = -dot(ray_dir, normal);
	float tmp = 1.0 - r * r * (1.0 - c * c);
	if (tmp > 0.0) {
		refracted = r * ray_dir + (r * c - sqrt(tmp)) * normal;
	}
	return refracted;
}
#endif

// PoE RefractionDir node: GetRefractedDir(in_ray_dir, surface_normal, 1, max(1e-3, refraction_index)).
#ifndef POE_NODE_REFRACTIONDIR
#define POE_NODE_REFRACTIONDIR
vec3 poe_refractiondir(vec3 in_ray_dir, vec3 surface_normal, float refraction_index) {
	return poe_getrefracteddir(in_ray_dir, surface_normal, 1.0, max(1e-3, refraction_index));
}
#endif

// ---------------------------------------------------------------- 6pt lighting (utilitynodes.ffx lighting_6pt)
#ifndef POE_NODE_GET6PTDIR
#define POE_NODE_GET6PTDIR
vec3 poe_get6ptdir(int i) {
	float diag = sqrt(2.0) / 2.0;
	return vec3(
		(i == 0 || i == 2) ? -diag : ((i == 1 || i == 3) ? diag : 0.0),
		i == 4 ? -1.0 : (i == 5 ? 1.0 : 0.0),
		(i == 0 || i == 1) ? -diag : ((i == 2 || i == 3) ? diag : 0.0));
}
#endif

// PoE GetDirIndex6ptWeight: weights[i / 3][i % 3] of the float2x3 (row0, row1).
#ifndef POE_NODE_GETDIRINDEX6PTWEIGHT
#define POE_NODE_GETDIRINDEX6PTWEIGHT
float poe_getdirindex6ptweight(int i, vec3 row0, vec3 row1) {
	vec3 r = (i / 3 == 0) ? row0 : row1;
	return r[i % 3];
}
#endif

#ifndef POE_NODE_GET6PTDIRIRRADIANCE
#define POE_NODE_GET6PTDIRIRRADIANCE
float poe_get6ptdirirradiance(vec3 local_dir, vec3 row0, vec3 row1) {
	float total_weight = 1e-5;
	float irradiance = 0.0;
	for (int i = 0; i < 6; i++) {
		float w = max(0.0, dot(poe_get6ptdir(i), local_dir));
		w *= w;
		total_weight += w;
		irradiance += poe_getdirindex6ptweight(i, row0, row1) * w;
	}
	return irradiance / total_weight;
}
#endif

// PoE Rgb2To6ptWeights.
#ifndef POE_NODE_RGB2TO6PTWEIGHTS
#define POE_NODE_RGB2TO6PTWEIGHTS
void poe_rgb2to6ptweights(vec3 rgb0, vec3 rgb1, out vec3 row0, out vec3 row1) {
	row0 = vec3(rgb1.z, rgb0.x, rgb0.y);
	row1 = vec3(rgb0.z, rgb1.x, rgb1.y);
}
#endif

// PoE Compute6ptIrradiance = dynamic lights + tiled point lights + env cube.
// light_dir/light_color: one engine light (unit direction from the surface toward the light, colour * intensity
// with shadowing already applied). env_rotation is PoE env_map_rotation, env_brightness is cube_brightness.x
// (+ .w under GI). The env cube is read only when the engine has one bound (diffuse_cube_enabled).
#ifndef POE_NODE_COMPUTE6PTIRRADIANCE
#define POE_NODE_COMPUTE6PTIRRADIANCE
vec3 poe_compute6ptirradiance(vec3 world_pos, mat3 fixed_tbn_basis, vec3 row0, vec3 row1,
		vec3 light_dir, vec3 light_color, samplerCube env_cube, mat3 env_rotation, float env_brightness) {
	mat3 world_to_uv = transpose(fixed_tbn_basis);
	vec3 irradiance = vec3(0.0);
	// ComputeDynamic6ptIrradiance
	// TODO(port): PoE loops its 4 dynamic lights (dynamic_light_indices) with shadow-map attenuation; Godot's
	// light loop is not reachable from a material function, so one engine light stands in.
	if (length(light_color) > 0.0) {
		irradiance += poe_get6ptdirirradiance(world_to_uv * light_dir, row0, row1) * light_color;
	}
	// ComputePointLights6ptIrradiance
	// TODO(port): tiled point lights (GetTileInfo / light_indices, screenspace_shadow channel) are engine-only.
	// ComputeEnv6ptIrradiance
	float dir_area = 4.0 / 6.0;
	for (int i = 0; i < 6; i++) {
		vec3 world_dir = fixed_tbn_basis * poe_get6ptdir(i);
		vec3 cube_dir = env_rotation * world_dir;
		irradiance += textureLod(env_cube, cube_dir, 0.0).rgb * env_brightness * poe_getdirindex6ptweight(i, row0, row1) * dir_area;
	}
	return irradiance;
}
#endif

// ================================================================ graphs

// @graph   metadata/effects/graphs/general/6ptlighting.fxgraph
// @stage   PixelInit PreLighting_Final PixelOutput
// @slot    inout albedo AlbedoColor
// @slot    in world_pos WorldPosition
// @slot    in emissive EmissiveColor
// @slot    in pixel_tmp1 PixelTmp1
// @slot    in pixel_tmp2 PixelTmp2
// @slot    out pixel_color PixelColor
// @engine  tbn_basis TbnBasis
// @engine  light_dir LightDirection
// @engine  light_color LightColor
// @engine  env_cube EnvironmentCube
// @engine  env_rotation EnvironmentRotation
// @engine  env_brightness EnvironmentBrightness
// @status  unverified-partial
void poeg_6ptlighting(inout vec4 albedo, vec3 world_pos, vec3 emissive, vec4 pixel_tmp1, vec4 pixel_tmp2,
		out vec4 pixel_color, mat3 tbn_basis, vec3 light_dir, vec3 light_color, samplerCube env_cube,
		mat3 env_rotation, float env_brightness) {
	// PixelInit: AlbedoColor = (One, a). In a material with Texturing graphs, run this line before them.
	albedo = vec4(vec3(1.0), albedo.a);
	// PreLighting_Final (WorldPos, EmissiveColor, TbnBasis, PixelTmp1/2 are written back unchanged).
	vec3 row0;
	vec3 row1;
	poe_rgb2to6ptweights(pixel_tmp1.xyz, pixel_tmp2.xyz, row0, row1);
	vec3 irr = poe_compute6ptirradiance(world_pos, poe_fixnormaltbn(tbn_basis), row0, row1,
			light_dir, light_color, env_cube, env_rotation, env_brightness); // partial, see helper
	pixel_color = vec4(irr * albedo.rgb + emissive, albedo.a); // OutPixelColor: (Add3, albedo.w)
	albedo = vec4(vec3(0.0), albedo.a); // AlbedoColor = (Zero, a)
	// PixelOutput: ConnectionPixel = OutPixelColor.connection (0) + incoming connection (plumbing only).
}

// @graph   metadata/effects/graphs/general/colorcorrection/rgbmult_albedo_hdr.fxgraph
// @stage   PixelOutput Texturing
// @slot    inout albedo AlbedoColor
// @param   saturation float 0.0 "02. Saturation"
// @param   albedo_multiplier vec3 1.0,1.0,1.0 "00. Albedo Multiplier ( R G B )"
// @param   final_intensity float 1.0 "01. Final Intensity"
// @header  hdr=on
// @status  unverified
void poeg_rgbmult_albedo_hdr(inout vec4 albedo, float saturation, vec3 albedo_multiplier, float final_intensity) {
	vec3 color_map = albedo_multiplier * albedo.rgb * final_intensity;
	float s = poe_fit(clamp(saturation, -1.0, 1.0), 0.0, 1.0, 0.5, 1.0); // PoE: Clamp {-1, 1}, FitRange {0; 1; 0.5; 1}
	albedo.rgb = poe_remap_hue(color_map, 1.0, s, 0.5); // PoE: hue One, brightness Half
	// PixelOutput: ConnectionPixel <- HDR (macro HDR_OUTPUT) -> @header hdr=on.
}

// @graph   metadata/effects/graphs/general/colorcorrection/rgbmult_albedo_hdr_prelight.fxgraph
// @stage   PreLighting PixelOutput
// @slot    inout albedo AlbedoColor
// @param   saturation float 0.0 "02. Saturation"
// @param   albedo_multiplier vec3 1.0,1.0,1.0 "00. Albedo Multiplier ( R G B )"
// @param   final_intensity float 1.0 "01. Final Intensity"
// @header  hdr=on
// @status  unverified
void poeg_rgbmult_albedo_hdr_prelight(inout vec4 albedo, float saturation, vec3 albedo_multiplier, float final_intensity) {
	vec3 color_map = albedo_multiplier * albedo.rgb * final_intensity;
	float s = poe_fit(clamp(saturation, -1.0, 1.0), 0.0, 1.0, 0.5, 1.0); // PoE: Clamp {-1, 1}, FitRange {0; 1; 0.5; 1}
	albedo.rgb = poe_remap_hue(color_map, 1.0, s, 0.5); // PoE: hue One, brightness Half
	// PixelOutput: ConnectionPixel <- HDR (macro HDR_OUTPUT) -> @header hdr=on.
}

// @graph   metadata/effects/graphs/general/colorcorrection/rgbmult_emissive_hdr.fxgraph
// @stage   PixelOutput Texturing
// @slot    inout emissive EmissiveColor
// @param   saturation float 0.0 "02. Saturation"
// @param   emissive_multiplier vec3 1.0,1.0,1.0 "00. Emissive Multiplier ( R G B )"
// @param   final_intensity float 1.0 "01. Final Intensity"
// @header  hdr=on
// @status  unverified
void poeg_rgbmult_emissive_hdr(inout vec3 emissive, float saturation, vec3 emissive_multiplier, float final_intensity) {
	vec3 color_map = emissive_multiplier * emissive * final_intensity;
	float s = poe_fit(clamp(saturation, -1.0, 1.0), 0.0, 1.0, 0.5, 1.0); // PoE: Clamp {-1, 1}, FitRange {0; 1; 0.5; 1}
	emissive = poe_remap_hue(color_map, 1.0, s, 0.5); // PoE: hue One, brightness Half
	// PixelOutput: ConnectionPixel <- HDR (macro HDR_OUTPUT) -> @header hdr=on.
}

// @graph   metadata/effects/graphs/general/colorcorrection/rgbmult_emissive_hdr_prelight.fxgraph
// @stage   PreLighting PixelOutput
// @slot    inout emissive EmissiveColor
// @param   saturation float 0.0 "02. Saturation"
// @param   emissive_multiplier vec3 1.0,1.0,1.0 "00. Emissive Multiplier ( R G B )"
// @param   final_intensity float 1.0 "01. Final Intensity"
// @header  hdr=on
// @status  unverified
void poeg_rgbmult_emissive_hdr_prelight(inout vec3 emissive, float saturation, vec3 emissive_multiplier, float final_intensity) {
	vec3 color_map = emissive_multiplier * emissive * final_intensity;
	float s = poe_fit(clamp(saturation, -1.0, 1.0), 0.0, 1.0, 0.5, 1.0); // PoE: Clamp {-1, 1}, FitRange {0; 1; 0.5; 1}
	emissive = poe_remap_hue(color_map, 1.0, s, 0.5); // PoE: hue One, brightness Half
	// PixelOutput: ConnectionPixel <- HDR (macro HDR_OUTPUT) -> @header hdr=on.
}

// @graph   metadata/effects/graphs/general/decals/decal_sampler_dieletric.fxgraph
// @stage   UVSetup UVSetup_Final WorldTransform Texturing_Init PixelOutput_Calc
// @slot    inout vtx_pos VertexPosition
// @slot    inout world_pos WorldPosition
// @slot    in uv UV
// @slot    out albedo AlbedoColor
// @slot    out tbn_normal Normal
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @slot    out ambient_occlusion Indirect.w
// @engine  terrain_h TerrainHeight
// @engine  camera_pos CameraPosition
// @param   terrain_offset float 0.0 "- Terrain Offset"
// @param   z_bias float 1.0 "- Z Bias"
// @texture albedo_texture source_color,filter_linear_mipmap,repeat_enable "00. Albedo Texture"
// @param   world_space_uv_tiling float 0.005 "- World Space UV Tiling"
// @param   world_space_uv bool false "- World Space UV"
// @texture normal_texture filter_linear_mipmap,repeat_enable "01. Normal Texture"
// @param   normal_intensity float 1.0 "02. Normal Intensity"
// @param   use_roughness bool false "03. Use Roughness"
// @param   glossiness_scale float 1.0 "04. Glossiness"
// @param   ao_power float 1.0 "05. Ambient Occlusion"
// @header  custom_depth=on
// @status  unverified
void poeg_decal_sampler_dieletric(inout vec3 vtx_pos, inout vec3 world_pos, vec2 uv, out vec4 albedo,
		out vec3 tbn_normal, out float glossiness, out vec3 specular_color, out float ambient_occlusion,
		float terrain_h, vec3 camera_pos, float terrain_offset, float z_bias, sampler2D albedo_texture,
		float world_space_uv_tiling, bool world_space_uv, sampler2D normal_texture, float normal_intensity,
		bool use_roughness, float glossiness_scale, float ao_power) {
	// WorldTransform: VertexPosition.xyz = TerrainHeightMap(world_pos, mip Zero) + Terrain Offset.
	// terrain_h = PoE GetHeightAtSubscenePos at the vertex's xy (mip 0), supplied by the engine.
	vtx_pos = vec3(vtx_pos.xy, terrain_h) + terrain_offset;
	// UVSetup_Final: WorldPos += Z Bias * normalize(cam - wp) * 100.
	vec3 wp_in = world_pos;
	world_pos = z_bias * (normalize(camera_pos - wp_in) * 100.0) + wp_in; // PoE: MultiplyConst3 100
	// Texturing_Init (the world-space uv reads the UVSetup_Final input position, before the bias).
	vec2 uv2 = mix(uv, wp_in.xy * world_space_uv_tiling, float(world_space_uv));
	albedo = texture(albedo_texture, uv2);
	vec4 nt = texture(normal_texture, uv2);
	tbn_normal = poe_normaltextotbn(nt.x, nt.y, normal_intensity);
	glossiness = mix(nt.w, 1.0 - nt.w, float(use_roughness)) * glossiness_scale;
	specular_color = vec3(0.04); // PoE: 0.04
	ambient_occlusion = poe_power(nt.z, ao_power); // IndirectColor = (indirect.xyz, pow(n.z, AO))
	// PixelOutput_Calc: WorldNormal slot <- OutCustomDepth.connection (macro CUSTOM_DEPTH_OUTPUT) -> @header custom_depth=on.
}

// ================================================================ helpers (subsurface / diffusive refraction)

// PoE SubsurfaceUV (FixNormalTBN applied inside; ray_scale output unused). Same block as texturing_07.
#ifndef POE_NODE_SUBSURFACEUV
#define POE_NODE_SUBSURFACEUV
vec2 poe_subsurfaceuv(vec2 in_uv, mat3 tbn_basis, vec3 view_dir, float dist) {
	mat3 fb = tbn_basis;
	fb[1] = -fb[1];
	float ray_scale = dist / max(1e-7, -dot(fb[2], view_dir));
	return in_uv + vec2(dot(view_dir, fb[0]), dot(view_dir, fb[1])) * ray_scale;
}
#endif

// PoE SubsurfaceDist.
#ifndef POE_NODE_SUBSURFACEDIST
#define POE_NODE_SUBSURFACEDIST
float poe_subsurfacedist(vec3 surface_normal, vec3 view_dir, float curvature_radius) {
	return 2.0 * curvature_radius * max(0.0, -dot(view_dir, surface_normal));
}
#endif

// PoE GetSingleScatteredLight node (single_scattering): returns intrinsic_color.
#ifndef POE_NODE_GETSINGLESCATTEREDLIGHT
#define POE_NODE_GETSINGLESCATTEREDLIGHT
vec3 poe_getsinglescatteredlight(float optical_path_length, float roundtrip_path_mult, vec3 albedo_color,
		vec3 absorb_coef, out vec3 absorb_mult, out vec3 translucency) {
	vec3 e = max(vec3(1e-8), absorb_coef * roundtrip_path_mult);
	absorb_mult = exp(-optical_path_length * absorb_coef);
	translucency = optical_path_length * (1.0 / absorb_coef);
	return albedo_color * absorb_coef * (1.0 - exp(-e * optical_path_length)) / e;
}
#endif

// PoE ViewDir: camera -> pixel direction. (Its Project/Unproject lines are dead code in PoE.)
#ifndef POE_NODE_VIEWDIR
#define POE_NODE_VIEWDIR
vec3 poe_viewdir(vec3 camera_pos, vec3 world_pos) { return -normalize(camera_pos - world_pos); }
#endif

// PoE DepthDistance (depth_sampler_type 1 assumed): scene distance minus pixel distance from the camera, in cm.
// The node also discards when the result is < 0; callers do that inside #ifndef POE_PARTICLES.
#ifndef POE_NODE_DEPTHDISTANCE
#define POE_NODE_DEPTHDISTANCE
float poe_depthdistance(sampler2D depth_tex, mat4 proj, mat4 view, mat4 inv_proj, vec3 world_pos) {
	vec2 suv = poe_project3(proj, view, world_pos).xy;
	return poe_depth_distance_cm(depth_tex, suv, inv_proj, (view * vec4(world_pos, 1.0)).xyz);
}
#endif

// PoE ReadDiffusedGBufferColor: jittered, wavelength-weighted opaque-colour taps along start -> dst.
// pixel_pos = PoE SV_POSITION.xy. (world_dir is an unused input of the PoE node.)
#ifndef POE_NODE_READDIFFUSEDGBUFFERCOLOR
#define POE_NODE_READDIFFUSEDGBUFFERCOLOR
vec3 poe_readdiffusedgbuffercolor(sampler2D opaque_tex, mat4 proj, mat4 view, vec2 pixel_pos, vec3 world_start_pos,
		vec3 world_dst_pos, float dispersion, float blur_radius, int samples_count) {
	float world_blur_radius = length(world_dst_pos - world_start_pos) * blur_radius;
	vec4 total_color = vec4(0.0);
	vec3 total_weight = vec3(0.0);
	for (int i = 0; i < samples_count; i++) {
		float ratio = (float(i) + 0.5) / float(samples_count);
		vec3 wavelength = poe_huetorgb(ratio * 0.8);
		vec3 h = poe_hs(vec3(pixel_pos, float(i)));
		float refraction_amount = mix(1.0 - dispersion, 1.0, ratio);
		vec3 p = mix(world_start_pos, world_dst_pos, refraction_amount) + (h - 0.5) * world_blur_radius;
		vec4 c = textureLod(opaque_tex, poe_project3(proj, view, p).xy, 0.0); // ReadOpaqueColor (point, lod 0)
		total_color += c * vec4(wavelength, 1.0);
		total_weight += wavelength;
	}
	return total_color.xyz / total_weight;
}
#endif

// PoE SampleDispersedTexture: three lod taps, r/g/b shifted by 0, 0.5, 1 x uv_dispersion.
#ifndef POE_NODE_SAMPLEDISPERSEDTEXTURE
#define POE_NODE_SAMPLEDISPERSEDTEXTURE
vec4 poe_sampledispersedtexture(sampler2D tex, vec2 uv, vec2 uv_dispersion, float mip_level) {
	vec4 c = textureLod(tex, uv, mip_level) * vec4(1.0, 0.0, 0.0, 1.0 / 3.0);
	c += textureLod(tex, uv + uv_dispersion * 0.5, mip_level) * vec4(0.0, 1.0, 0.0, 1.0 / 3.0);
	c += textureLod(tex, uv + uv_dispersion, mip_level) * vec4(0.0, 0.0, 1.0, 1.0 / 3.0);
	return c;
}
#endif

// PoE SampleMaterialOverrideAlbedoSpecularLod: poe_sample_matoverride at an explicit lod.
#ifndef POE_NODE_SAMPLE_MATOVERRIDE_LOD
#define POE_NODE_SAMPLE_MATOVERRIDE_LOD
void poe_sample_matoverride_lod(sampler2D tex_a, sampler2D tex_s, vec2 uv, float lod, int opaque_mode, out vec4 sa,
		out vec4 ss) {
	if (opaque_mode == 3) {
		uv.x = (uv.x + 1.0) - trunc(uv.x + 1.0); // PoE fmod(uv.x + 1, 1)
		sa = textureLod(tex_a, uv * vec2(0.5, 1.0), lod);
		ss = textureLod(tex_a, uv * vec2(0.5, 1.0) + vec2(0.5, 0.0), lod);
	} else {
		sa = textureLod(tex_a, uv, lod);
		ss = textureLod(tex_s, uv, lod);
	}
}
#endif

// ================================================================ 07
// @graph   metadata/effects/graphs/general/diffusiverefraction.fxgraph
// @stage   Texturing_Final PreLighting CustomLighting
// @slot    inout albedo AlbedoColor
// @slot    in world_pos WorldPosition
// @slot    in uv UV
// @slot    in tbn_normal Normal
// @slot    in glossiness Glossiness
// @slot    out subsurface SubsurfaceColor
// @slot    out translucency3 Translucency3
// @slot    inout front_scattering FrontScattering
// @slot    inout subsurface_light SubsurfaceLight
// @engine  tbn_basis TbnBasis
// @engine  camera_pos CameraPosition
// @engine  model_scale ModelScale
// @engine  depth_texture SceneDepth
// @engine  proj Projection
// @engine  view View
// @engine  inv_proj InvProjection
// @engine  opaque_texture OpaqueColor
// @engine  pixel_pos PixelPos
// @param   depth_from_thickness curve 0,0,1,1;1,1,1,1 "Depth from Thickness"
// @texture thickness_map filter_linear_mipmap,repeat_enable "Thickness map"
// @param   thickness_depth float 0.25999999046325684 "Thickness Depth"
// @param   thickness_from_front_scattering bool false "Thickness from FrontScattering"
// @param   diffusion_from_depth float 0.30000001192092896 "Diffusion from Depth"
// @param   intrinsic_color vec4 0.0044128745794296265,0.0044128745794296265,0.010308654978871346,1.0 "Intrinsic Color"
// @param   absorb_color vec4 2.5,0.9750000238418579,0.7250000238418579,1.7450000047683716 "Absorb Color"
// @param   refraction_dist float 20.0 "Refraction Dist"
// @param   dispersion float 0.0 "Dispersion"
// @param   diffusion_from_roughness curve 0,0,1,1;1,1,1,1 "Diffusion from Roughness"
// @param   diffusion_from_thickness curve 0,0,1,1;1,1,1,1 "Diffusion from Thickness"
// @param   diffusion_iterations int 10 "Diffusion Iterations"
// @status  unverified
void poeg_diffusiverefraction_general(inout vec4 albedo, vec3 world_pos, vec2 uv, vec3 tbn_normal, float glossiness,
		out vec3 subsurface, out vec3 translucency3, inout float front_scattering, inout vec3 subsurface_light,
		mat3 tbn_basis, vec3 camera_pos, vec3 model_scale, sampler2D depth_texture, mat4 proj, mat4 view,
		mat4 inv_proj, sampler2D opaque_texture, vec2 pixel_pos,
		sampler2D depth_from_thickness, sampler2D thickness_map, float thickness_depth,
		bool thickness_from_front_scattering, float diffusion_from_depth, vec4 intrinsic_color, vec4 absorb_color,
		float refraction_dist, float dispersion, sampler2D diffusion_from_roughness,
		sampler2D diffusion_from_thickness, int diffusion_iterations) {
	// Texturing_Final
	float a_in = albedo.w;
	albedo = vec4(albedo.xyz, 1.0); // PoE: ConstantFloat 1.0
	// PreLighting
	vec3 rdir = poe_refractiondir(poe_viewdir(camera_pos, world_pos), tbn_basis * tbn_normal, 1.2999999523162842);
	vec2 suv = poe_subsurfaceuv(uv, tbn_basis, rdir, thickness_depth * 0.10000000149011612);
	float thick = mix(texture(thickness_map, suv).x, front_scattering, float(thickness_from_front_scattering));
	float depth_c = poe_curvetex(depth_from_thickness, poe_sat(thick));
	float dd = poe_depthdistance(depth_texture, proj, view, inv_proj, world_pos);
#ifndef POE_PARTICLES
	if (dd < 0.0) discard; // PoE DepthDistance discards pixels behind the scene
#endif
	float scale_x = abs(model_scale.x); // ModelTransformDecompose.scale.x -> Abs
	float depth_sat = poe_sat((dd * diffusion_from_depth * 0.10000000149011612) / scale_x);
	vec3 absorb_mult;
	vec3 transl;
	vec3 intrinsic = poe_getsinglescatteredlight(depth_c * depth_sat, 2.0, intrinsic_color.xyz * intrinsic_color.w,
			absorb_color.xyz * absorb_color.w, absorb_mult, transl);
	subsurface = (1.0 - a_in) * intrinsic;
	translucency3 = transl;
	front_scattering = 1.0; // One
	// CustomLighting: ReadSubsurfaceLight + ... -> WriteSubsurfaceLight
	float blur = poe_sat((poe_curvetex(diffusion_from_roughness, poe_sat(1.0 - glossiness))
			+ poe_curvetex(diffusion_from_thickness, poe_sat(thick))) * depth_sat);
	vec3 dst = world_pos + depth_c * (scale_x * (refraction_dist * rdir));
	vec3 dc = poe_readdiffusedgbuffercolor(opaque_texture, proj, view, pixel_pos, world_pos, dst, dispersion, blur,
			diffusion_iterations);
	subsurface_light += (1.0 - a_in) * dc * absorb_mult;
}

// ================================================================ 08
// @graph   metadata/effects/graphs/general/disablereprojectedlight.fxgraph
// @stage   Lighting
// @slot    out indirect_color IndirectColor
// @slot    out ambient_occlusion Indirect.w
// @status  unverified-partial
void poeg_disablereprojectedlight(out vec3 indirect_color, out float ambient_occlusion) {
	// TODO(port): IndirectColor.rgb is PoE's reprojected (screen-space) indirect light; Godot exposes no such
	// per-material term, so the generator has nothing to wire this output to yet.
	indirect_color = vec3(0.0); // Zero
	ambient_occlusion = 1.0;    // One
}

// ================================================================ 09
// @graph   metadata/effects/graphs/general/disablescreenspaceshadows.fxgraph
// @stage   Lighting
// @slot    out screenspace_shadow ScreenspaceShadow
// @status  unverified-partial
void poeg_disablescreenspaceshadows(out vec4 screenspace_shadow) {
	// TODO(port): SurfaceData.screenspace_shadow_value has no Godot equivalent (contact shadows are a
	// renderer setting, not a per-material value). The node's connection output (+1.0807 AddConst into
	// ConnectionPixel) is only an ordering link and carries no value.
	screenspace_shadow = vec4(1.0); // WriteScreenspaceShadows(ConstantFloat 1.0)
}

// ================================================================ 10
// @graph   metadata/effects/graphs/general/fields/liquid/material/material_diffusiverefraction.fxgraph
// @stage   Texturing_Final PreLighting CustomLighting
// @slot    in albedo AlbedoColor
// @slot    in world_pos WorldPosition
// @slot    in tbn_normal Normal
// @slot    in pixel_tmp1 PixelTmp1
// @slot    out subsurface SubsurfaceColor
// @slot    out translucency3 Translucency3
// @slot    out front_scattering FrontScattering
// @slot    inout subsurface_light SubsurfaceLight
// @engine  tbn_basis TbnBasis
// @engine  camera_pos CameraPosition
// @engine  model_scale ModelScale
// @engine  depth_texture SceneDepth
// @engine  proj Projection
// @engine  view View
// @engine  inv_proj InvProjection
// @engine  opaque_texture OpaqueColor
// @engine  pixel_pos PixelPos
// @param   depth_from_thickness curve 0,0,3,3;1,1.5,0,0 "Depth from Thickness"
// @param   diffusion_from_depth float 0.5 "Diffusion from Depth"
// @param   intrinsic_color vec4 0.0,0.0,0.0,1.0 "Intrinsic Color"
// @param   absorb_color vec4 2.5,1.0,0.6000000238418579,0.015000001527369022 "Absorb Color"
// @param   refraction_distance float 35.0 "Refraction Distance"
// @param   dispersion float 0.0 "Dispersion"
// @param   diffusion_from_thickness curve 0,0,1.7629210501909256,1.7629210501909256;1,1,0.2370789498090744,0 "Diffusion from Thickness"
// @param   diffusion_iterations int 20 "Diffusion Iterations"
// @status  unverified
// "Depth from Thickness" ends at 1.5 (Linear 0:0, Smooth 1:1.5): its Curve needs max_value >= 1.5.
// The unexposed SplineGrayscale (0:0 Smooth, 1:1 Linear) is u^2, evaluated with poe_curve8.
void poeg_material_diffusiverefraction(vec4 albedo, vec3 world_pos, vec3 tbn_normal, vec4 pixel_tmp1,
		out vec3 subsurface, out vec3 translucency3, out float front_scattering, inout vec3 subsurface_light,
		mat3 tbn_basis, vec3 camera_pos, vec3 model_scale, sampler2D depth_texture, mat4 proj, mat4 view,
		mat4 inv_proj, sampler2D opaque_texture, vec2 pixel_pos,
		sampler2D depth_from_thickness, float diffusion_from_depth, vec4 intrinsic_color, vec4 absorb_color,
		float refraction_distance, float dispersion, sampler2D diffusion_from_thickness,
		int diffusion_iterations) {
	// Texturing_Final: AlbedoColor, PixelTmp1 pass through. OneMinus(albedo.w) is a dangling root in PoE.
	float unused_one_minus_a = 1.0 - albedo.w;
	// PreLighting
	float g = poe_curve8(vec4(0.0, 1.0, 0.0, 0.0), vec4(0.0), vec4(0.0, 1.0, 0.0, 0.0), vec4(0.0),
			vec4(2.0, 0.0, -1.0, -1.0), vec4(-1.0), vec4(0.0), vec4(0.0), vec4(0.0), vec4(0.0), pixel_tmp1.x);
	float depth_c = poe_curvetex(depth_from_thickness, poe_sat(g));
	float dd = poe_depthdistance(depth_texture, proj, view, inv_proj, world_pos);
#ifndef POE_PARTICLES
	if (dd < 0.0) discard; // PoE DepthDistance discards pixels behind the scene
#endif
	float depth_sat = poe_sat((dd * diffusion_from_depth * 0.10000000149011612) / model_scale.x);
	vec3 absorb_mult;
	vec3 transl;
	subsurface = poe_getsinglescatteredlight(depth_c * depth_sat, 2.0, intrinsic_color.xyz * intrinsic_color.w,
			absorb_color.xyz * absorb_color.w, absorb_mult, transl);
	translucency3 = transl;
	front_scattering = 1.0; // One
	// CustomLighting
	vec3 rdir = poe_refractiondir(poe_viewdir(camera_pos, world_pos), tbn_basis * tbn_normal, 1.2999999523162842);
	float blur = poe_sat(poe_curvetex(diffusion_from_thickness, poe_sat(g)) * depth_sat);
	vec3 dst = world_pos + depth_c * (model_scale.x * (refraction_distance * rdir * (1.0 - g)));
	vec3 dc = poe_readdiffusedgbuffercolor(opaque_texture, proj, view, pixel_pos, world_pos, dst, dispersion, blur,
			diffusion_iterations);
	subsurface_light += dc * absorb_mult;
}

// ================================================================ 11
// @graph   metadata/effects/graphs/general/fields/liquid/material/material_ssrefraction.fxgraph
// @stage   Texturing PreLighting
// @slot    in world_pos WorldPosition
// @slot    in uv UV
// @slot    in pixel_tmp1 PixelTmp1
// @slot    out subsurface SubsurfaceColor
// @slot    out translucency3 Translucency3
// @slot    out front_scattering FrontScattering
// @engine  world_normal WorldNormal
// @engine  tbn_basis TbnBasis
// @engine  camera_pos CameraPosition
// @texture refracted_texture source_color,filter_linear_mipmap,repeat_enable "Refracted Texture"
// @param   refraction_index float 1.3329999446868896 "Refraction Index"
// @param   subsurface_depth float 0.20000000298023224 "Subsurface Depth"
// @param   thickness_remap curve 0,0,1,1;1,1,1,1 "Thickness Remap"
// @param   subsurface_texture_tile vec2 2.0,2.0 "Subsurface Texture Tile"
// @param   color_dispersion float 0.0 "Color Dispersion"
// @param   thickness_diffusion curve 0,0,1,1;1,1,1,1 "Thickness Diffusion"
// @param   absorbed_color vec3 0.11671948432922363,0.4211805462837219,0.0026574707590043545 "Absorbed Color"
// @param   color_depth float 1.0 "Color Depth"
// @param   base_color vec3 1.0,1.0,1.0 "Base Color"
// @param   subsurface_translucency_rgb vec3 1.0,1.0,1.0 "Subsurface Translucency RGB"
// @param   translucency_intensity float 1.0 "Translucency Intensity"
// @status  unverified
// Texturing-stage fibre slots (TbnFiberDir, WorldFiberDir, FiberRoughness, TangentRoughness) only pass through.
// "Thickness Diffusion" is read at SubsurfaceDist / 2, which can exceed 1 (clamped by the curve).
void poeg_material_ssrefraction(vec3 world_pos, vec2 uv, vec4 pixel_tmp1, out vec3 subsurface,
		out vec3 translucency3, out float front_scattering, vec3 world_normal, mat3 tbn_basis, vec3 camera_pos,
		sampler2D refracted_texture, float refraction_index, float subsurface_depth, sampler2D thickness_remap,
		vec2 subsurface_texture_tile, float color_dispersion, sampler2D thickness_diffusion, vec3 absorbed_color,
		float color_depth, vec3 base_color, vec3 subsurface_translucency_rgb, float translucency_intensity) {
	vec3 rdir = poe_refractiondir(normalize(world_pos - camera_pos), world_normal, refraction_index);
	float tr = poe_curvetex(thickness_remap, pixel_tmp1.x);
	float half_dist = poe_subsurfacedist(world_normal, rdir, 1.0 * tr) / 2.0; // One * remap, Divide by Two
	vec2 suv = poe_subsurfaceuv(uv, tbn_basis, rdir, subsurface_depth * tr);
	float tile = mix(subsurface_texture_tile.x, subsurface_texture_tile.y, 0.0); // Lerp alpha unconnected = 0
	float mip = poe_curvetex(thickness_diffusion, half_dist) * 5.0;
	vec3 disp = poe_sampledispersedtexture(refracted_texture, suv * tile, (uv - suv) * color_dispersion, mip).xyz;
	float e = color_depth * half_dist;
	vec3 absorbed = vec3(poe_power(absorbed_color.x, e), poe_power(absorbed_color.y, e), poe_power(absorbed_color.z, e));
	vec3 base_abs = base_color * absorbed;
	subsurface = (disp * absorbed) * base_abs;
	translucency3 = mix(subsurface_translucency_rgb * translucency_intensity, vec3(0.0), base_abs);
	front_scattering = 1.0; // One
}

// ================================================================ 12
// @graph   metadata/effects/graphs/general/fields/liquid/material/material_ssrefraction_groundcolor.fxgraph
// @stage   Texturing PreLighting
// @slot    in world_pos WorldPosition
// @slot    in pixel_tmp1 PixelTmp1
// @slot    out subsurface SubsurfaceColor
// @slot    out translucency3 Translucency3
// @slot    out front_scattering FrontScattering
// @engine  world_normal WorldNormal
// @engine  tbn_basis TbnBasis
// @engine  camera_pos CameraPosition
// @engine  tile_ground_texture TileGroundTexture
// @engine  tile_ground_specular TileGroundSpecular
// @engine  tile_ground_tiling TileGroundTiling
// @engine  ground_scalemove_uv GroundScaleMoveUV
// @engine  ground_opaque_mode TileGroundAlbedoOpaque
// @engine  ground_metal_mode TileGroundSpecularMetal
// @param   refraction_index float 1.3329999446868896 "Refraction Index"
// @param   subsurface_depth float 0.20000000298023224 "Subsurface Depth"
// @param   thickness_remap curve 0,0,1,1;1,1,1,1 "Thickness Remap"
// @param   thickness_diffusion curve 0,0,1,1;1,1,1,1 "Thickness Diffusion"
// @param   absorbed_color vec3 1.0,0.769409716129303,0.21763762831687927 "Absorbed Color"
// @param   color_depth float 1.0 "Color Depth"
// @param   base_color vec3 1.0,1.0,1.0 "Base Color"
// @param   subsurface_translucency_rgb vec3 1.0,1.0,1.0 "Subsurface Translucency RGB"
// @param   translucency_intensity float 1.0 "Translucency Intensity"
// @status  unverified
// Texturing-stage fibre slots only pass through. TileGroundUVs scroll input is unconnected (false).
void poeg_material_ssrefraction_groundcolor(vec3 world_pos, vec4 pixel_tmp1, out vec3 subsurface,
		out vec3 translucency3, out float front_scattering, vec3 world_normal, mat3 tbn_basis, vec3 camera_pos,
		sampler2D tile_ground_texture, sampler2D tile_ground_specular, float tile_ground_tiling,
		vec4 ground_scalemove_uv, int ground_opaque_mode, int ground_metal_mode,
		float refraction_index, float subsurface_depth, sampler2D thickness_remap, sampler2D thickness_diffusion,
		vec3 absorbed_color, float color_depth, vec3 base_color, vec3 subsurface_translucency_rgb,
		float translucency_intensity) {
	vec3 rdir = poe_refractiondir(normalize(world_pos - camera_pos), world_normal, refraction_index);
	float tr = max(poe_curvetex(thickness_remap, pixel_tmp1.x), 0.0);
	float half_dist = poe_subsurfacedist(world_normal, rdir, 1.0 * tr) / 2.0;
	vec2 guv = poe_tilegrounduvs(world_pos, false, vec2(tile_ground_tiling), ground_scalemove_uv);
	vec2 suv = poe_subsurfaceuv(guv, tbn_basis, rdir, subsurface_depth * tr);
	float lod = 5.0 * max(poe_curvetex(thickness_diffusion, half_dist), 0.0);
	vec4 sa;
	vec4 ss;
	poe_sample_matoverride_lod(tile_ground_texture, tile_ground_specular, suv, lod, ground_opaque_mode, sa, ss);
	vec4 g_albedo;
	vec3 g_spec;
	float g_metal;
	poe_matoverride_albedospec(sa, ss, ground_opaque_mode, ground_metal_mode, g_albedo, g_spec, g_metal);
	vec3 ground = mix(mix(g_albedo.xyz, vec3(0.0), g_metal), mix(vec3(0.03999999910593033), g_spec, g_metal), g_metal);
	float e = color_depth * half_dist;
	vec3 absorbed = vec3(poe_power(absorbed_color.x, e), poe_power(absorbed_color.y, e), poe_power(absorbed_color.z, e));
	vec3 base_abs = base_color * absorbed;
	subsurface = (ground * absorbed) * base_abs;
	translucency3 = mix(subsurface_translucency_rgb * translucency_intensity, vec3(0.0), base_abs);
	front_scattering = 1.0; // One
}

// ================================================================ 13
// @graph   metadata/effects/graphs/general/indirectlightmult.fxgraph
// @stage   FogStage_Calc
// @slot    inout direct_light DirectLight
// @param   mult float 1.0 "Mult"
// @status  unverified-partial
void poeg_indirectlightmult(inout vec3 direct_light, float mult) {
	// TODO(port): EmissionData.direct_light (PoE's accumulated light before fog) has no Godot fragment()
	// equivalent; a generator would have to scale DIFFUSE_LIGHT/SPECULAR_LIGHT in light().
	direct_light *= mult; // MultiplyIndirectLight; AlbedoColor passes through
}

// ================================================================ 14
// @graph   metadata/effects/graphs/general/pbr_utility/fxlit_init.fxgraph
// @stage   Texturing_Init FogStage_Calc
// @slot    inout albedo AlbedoColor
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @slot    out emissive EmissiveColor
// @slot    out subsurface SubsurfaceColor
// @slot    out translucency3 Translucency3
// @slot    out front_scattering FrontScattering
// @slot    inout direct_light DirectLight
// @param   albedo_color_override vec3 0.12800000607967377,0.12800000607967377,0.12800000607967377 "Albedo Color Override"
// @param   base_glossiness float 0.0 "Base Glossiness"
// @param   emissive_color_override vec3 0.0,0.0,0.0 "Emissive Color Override"
// @param   subsurface_color_override vec3 1.0,1.0,1.0 "Subsurface Color Override"
// @param   subsurface_rgb_translucency vec3 1.0,1.0,1.0 "Subsurface RGB Translucency"
// @param   subsurface_translucency float 20.0 "Subsurface Translucency"
// @param   indirect_light_multiplier_rgb vec3 1.0,1.0,1.0 "Indirect Light Multiplier ( RGB )"
// @param   indirect_light_multiplier float 1.0 "Indirect Light Multiplier"
// @status  unverified-partial
void poeg_fxlit_init(inout vec4 albedo, out float glossiness, out vec3 specular_color, out vec3 emissive,
		out vec3 subsurface, out vec3 translucency3, out float front_scattering, inout vec3 direct_light,
		vec3 albedo_color_override, float base_glossiness, vec3 emissive_color_override,
		vec3 subsurface_color_override, vec3 subsurface_rgb_translucency, float subsurface_translucency,
		vec3 indirect_light_multiplier_rgb, float indirect_light_multiplier) {
	// Texturing_Init
	albedo = vec4(albedo_color_override, albedo.w);
	glossiness = base_glossiness;
	specular_color = vec3(0.0); // PoE: unlisted ConstantFloat, 0
	emissive = emissive_color_override;
	subsurface = subsurface_color_override;
	translucency3 = subsurface_rgb_translucency * subsurface_translucency;
	front_scattering = 1.0; // One
	// FogStage_Calc
	// TODO(port): EmissionData.direct_light has no Godot fragment() equivalent (see poeg_indirectlightmult).
	direct_light *= indirect_light_multiplier_rgb; // MultiplyIndirectLight3
	direct_light *= indirect_light_multiplier;     // MultiplyIndirectLight; albedo passes through
}

// ================================================================ 15
// @graph   metadata/effects/graphs/general/pbr_utility/indirectlight_multiplier.fxgraph
// @stage   FogStage_Calc
// @slot    inout direct_light DirectLight
// @param   indirect_light_multiplier_rgb vec3 1.0,1.0,1.0 "Indirect Light Multiplier ( RGB )"
// @param   indirect_light_multiplier float 1.0 "Indirect Light Multiplier"
// @status  unverified-partial
void poeg_indirectlight_multiplier(inout vec3 direct_light, vec3 indirect_light_multiplier_rgb,
		float indirect_light_multiplier) {
	// TODO(port): EmissionData.direct_light has no Godot fragment() equivalent (see poeg_indirectlightmult).
	direct_light *= indirect_light_multiplier_rgb; // MultiplyIndirectLight3
	direct_light *= indirect_light_multiplier;     // MultiplyIndirectLight; albedo passes through
}

// ================================================================ helpers (post-fx blur / shimmer)

// PoE WorldspaceMotionBlur (utilitynodes.ffx): weighted opaque-colour taps along world_blur_vec, Bayer-jittered.
// pixel_pos = the fragment's pixel (PoE recomputes it as Project(world_pos) * resolution).
#ifndef POE_NODE_GETBAYERNOISE16
#define POE_NODE_GETBAYERNOISE16
// PoE GetBayerNoise16(float2 pixel_pos) (util.hlsl): 4x4 Bayer matrix value at a float pixel position.
float poe_getbayernoise16(vec2 pixel_pos) {
	const int m[16] = int[16](0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);
	uint idx = uint(fract(pixel_pos.x / 4.0) * 4.0 - 0.5 + (fract(pixel_pos.y / 4.0) * 4.0 - 0.5) * 4.0 + 0.5);
	return (float(m[clamp(idx, 0u, 15u)]) + 0.5) / 16.0;
}
#endif

#ifndef POE_NODE_WORLDSPACEMOTIONBLUR
#define POE_NODE_WORLDSPACEMOTIONBLUR
// PoE WorldspaceMotionBlur: averages the opaque colour buffer along world_blur_vec with linearly falling weights,
// Bayer-jittered per pixel. Project(.., ViewProjection) -> poe_project_world; ReadOpaqueColor -> screen_tex;
// GetDownscaledDynamicResolution() -> viewport_size.
vec3 poe_worldspacemotionblur(sampler2D screen_tex, mat4 view, mat4 proj, vec2 viewport_size, vec3 camera_pos,
		vec3 world_pos, vec3 world_blur_vec, int iterations_count) {
	vec2 pixel_pos = poe_project_world(proj, view, world_pos) * viewport_size;
	vec3 point_hash = vec3(poe_getbayernoise16(pixel_pos));
	vec3 world_dir = normalize(world_pos - camera_pos); // PoE: computed and unused in the node
	vec3 blur_color = vec3(0.0);
	float total_weight = 1e-5;
	for (int i = 0; i < iterations_count; i++) {
		vec3 offset_world_pos = world_pos + world_blur_vec * (float(i) + point_hash.x) / float(iterations_count);
		vec2 screen_point = poe_project_world(proj, view, offset_world_pos);
		vec3 sample_color = texture(screen_tex, screen_point).rgb;
		float weight = 1.0 - (float(i) + 0.5) / float(iterations_count);
		total_weight += weight;
		blur_color += sample_color * weight;
	}
	return blur_color / total_weight;
}
#endif

// PoE ModelTransformDecompose (non-GPU-particle path): rotation columns = normalised basis axes.
#ifndef POE_NODE_MODELTRANSFORMDECOMPOSE
#define POE_NODE_MODELTRANSFORMDECOMPOSE
void poe_modeltransformdecompose(mat4 model, out mat3 rotation, out vec3 translation, out vec3 scale) {
	scale = vec3(length(model[0].xyz), length(model[1].xyz), length(model[2].xyz));
	rotation = mat3(model[0].xyz / (scale.x + 1e-7), model[1].xyz / (scale.y + 1e-7), model[2].xyz / (scale.z + 1e-7));
	translation = model[3].xyz;
}
#endif

// The "Channel to Affect" SelectFloat3 chain shared by the blur/shimmer graphs:
// 1 = x alpha, 2 = x vertex colour w, 3 = x both; otherwise `nothing` (what the graph wires into the first select).
#ifndef POE_NODE_AFFECTCHANNEL3
#define POE_NODE_AFFECTCHANNEL3
vec3 poe_affectchannel3(vec3 nothing, vec3 v, int channel, float alpha, float vtx_w) {
	vec3 s0 = channel == 1 ? v * alpha : nothing;
	vec3 s1 = channel == 2 ? v * vtx_w : s0;
	return channel == 3 ? (v * alpha) * vtx_w : s1;
}
#endif

// ================================================================ 16
// @graph   metadata/effects/graphs/general/postfx/blur_centerimpact.fxgraph
// @stage   VertexInit PixelInit UVSetup PreLighting PixelOutput
// @slot    inout albedo AlbedoColor
// @slot    in vtx_color VertexColor
// @slot    in particle_pos VertexParticlePosition
// @slot    in world_pos WorldPosition
// @slot    in uv UV
// @slot    out pixel_color PixelColor
// @engine  node_id_hash NodeIDHash
// @engine  random_seed RandomSeed
// @engine  proj Projection
// @engine  view View
// @engine  opaque_texture OpaqueColor
// @engine  pixel_pos PixelPos
// @param   mask_modulation_frequency float 50.0 "Mask Modulation Frequency"
// @param   mask_modulation_amplitude float 0.0 "Mask Modulation Amplitude"
// @param   blur_intensity float 10.0 "Blur Intensity"
// @param   blur_curve curve 0,1,0,0;1,0,0,0 "Blur Curve"
// @param   channel_to_affect_blur int{Nothing,Alpha Channel,Vertex Color W,Alpha + Vertex Color W} Vertex Color W "Channel to Affect Blur"
// @param   iteration_count int 3 "Iteration Count"
// @status  unverified-partial
void poeg_blur_centerimpact(inout vec4 albedo, vec4 vtx_color, vec3 particle_pos, vec3 world_pos, vec2 uv,
		out vec4 pixel_color, float node_id_hash, float random_seed, mat4 proj, mat4 view,
		sampler2D opaque_texture, vec2 pixel_pos, float mask_modulation_frequency,
		float mask_modulation_amplitude, float blur_intensity, sampler2D blur_curve, int channel_to_affect_blur,
		int iteration_count) {
	// TODO(port): ConnectionPixel/OutPixelColor writes the blurred opaque colour as this pixel's final colour,
	// and DisableGINormalOutput turns off the GI-normal target; both are pipeline outputs the generator
	// must map (ALBEDO/EMISSION on an unshaded pass); Godot's screen texture stands in for PoE's opaque buffer.
	float a_in = albedo.w;
	vec3 h = poe_hs(vec3(poe_nodeidhash(node_id_hash, 0.0), poe_nodeidhash(node_id_hash, 1.0), random_seed));
	vec2 p2 = poe_polar(uv - 0.5) * vec2(1.0, mask_modulation_frequency) + h.xy;
	float n = poe_noise31(vec3(p2, h.z));
	float r = length(vec3(uv - 0.5, 0.0)) + (n - 0.5) * 2.0 * mask_modulation_amplitude;
	float m0 = ((1.0 - (r + mask_modulation_amplitude * 1.0)) - 0.5) * 2.0;
	float m = poe_sat(m0);
	albedo = vec4(albedo.xyz, m);
	vec3 d = world_pos - particle_pos;
	d = d / max(length(d), 1e-7); // PoE Epsilon
	vec3 v = ((d * blur_intensity) * poe_sat(poe_curvetex(blur_curve, 1.0 - m0))) * 100.0 * m;
	vec3 bv = poe_affectchannel3(vec3(0.0), v, channel_to_affect_blur, a_in, vtx_color.w);
	pixel_color = vec4(poe_worldspacemotionblur(opaque_texture, view, proj, vec2(textureSize(opaque_texture, 0)), inverse(view)[3].xyz, world_pos, bv,
			iteration_count), 1.0);
}

// ================================================================ 17
// @graph   metadata/effects/graphs/general/postfx/blur_centerobject.fxgraph
// @stage   VertexInit PreLighting
// @slot    in vtx_color VertexColor
// @slot    in world_pos WorldPosition
// @slot    in albedo AlbedoColor
// @slot    inout blur_offset BlurOffset
// @engine  model Model
// @engine  proj Projection
// @engine  view View
// @param   direction_offset vec3 0.0,0.0,0.0 "Direction Offset"
// @param   blur_intensity float 100.0 "Blur Intensity"
// @param   channel_to_affect_blur int{Nothing,Alpha Channel,Vertex Color W,Alpha + Vertex Color W} Nothing "Channel to Affect Blur"
// @status  unverified
void poeg_blur_centerobject(vec4 vtx_color, vec3 world_pos, vec4 albedo, inout vec2 blur_offset, mat4 model,
		mat4 proj, mat4 view, vec3 direction_offset, float blur_intensity, int channel_to_affect_blur) {
	mat3 rot;
	vec3 tr;
	vec3 sc;
	poe_modeltransformdecompose(model, rot, tr, sc);
	vec3 v = normalize((rot * (direction_offset * sc) + tr) - world_pos) * blur_intensity;
	vec3 bv = poe_affectchannel3(v, v, channel_to_affect_blur, albedo.w, vtx_color.w);
	blur_offset += (poe_project3(proj, view, world_pos) - poe_project3(proj, view, world_pos + bv)).xy
			/ 0.05000000074505806;
}

// ================================================================ 18
// @graph   metadata/effects/graphs/general/postfx/blur_ribbonparticles.fxgraph
// @stage   VertexInit UVSetup PreLighting
// @slot    in vtx_color VertexColor
// @slot    in world_pos WorldPosition
// @slot    in albedo AlbedoColor
// @slot    inout blur_offset BlurOffset
// @engine  tbn_basis TbnBasis
// @engine  emit_seed ParticleEmitterSeed
// @engine  group_index ParticleGroupIndex
// @engine  node_id_hash NodeIDHash
// @engine  proj Projection
// @engine  view View
// @param   blur_axis vec3 50.0,0.0,0.0 "Blur Axis"
// @param   blur_intensity vec2 1.0,1.0 "Blur Intensity"
// @param   channel_to_affect_blur int{Nothing,Alpha Channel,Vertex Color W,Alpha + Vertex Color W} Nothing "Channel to Affect Blur"
// @status  unverified
void poeg_blur_ribbonparticles(vec4 vtx_color, vec3 world_pos, vec4 albedo, inout vec2 blur_offset,
		mat3 tbn_basis, float emit_seed, uint group_index, float node_id_hash, mat4 proj, mat4 view,
		vec3 blur_axis, vec2 blur_intensity, int channel_to_affect_blur) {
	vec3 h = poe_hs(vec3(emit_seed, float(group_index), poe_nodeidhash(node_id_hash, 0.0)));
	vec3 v = (tbn_basis * blur_axis) * mix(blur_intensity.x, blur_intensity.y, h.z);
	vec3 bv = poe_affectchannel3(v, v, channel_to_affect_blur, albedo.w, vtx_color.w);
	blur_offset += (poe_project3(proj, view, world_pos) - poe_project3(proj, view, world_pos + bv)).xy
			/ 0.05000000074505806;
}

// ================================================================ 19
// @graph   metadata/effects/graphs/general/postfx/blur_sphere.fxgraph
// @stage   VertexInit UVSetup PreLighting PixelOutput
// @slot    in vtx_color VertexColor
// @slot    in world_pos WorldPosition
// @slot    in albedo AlbedoColor
// @slot    out pixel_color PixelColor
// @engine  world_normal WorldNormal
// @engine  model Model
// @engine  proj Projection
// @engine  view View
// @engine  opaque_texture OpaqueColor
// @engine  pixel_pos PixelPos
// @param   direction_offset vec3 0.0,0.0,0.0 "Direction Offset"
// @param   blur_intensity float 100.0 "Blur Intensity"
// @param   channel_to_affect_blur int{Nothing,Alpha Channel,Vertex Color W,Alpha + Vertex Color W} Nothing "Channel to Affect Blur"
// @param   iteration_count int 3 "Iteration Count"
// @status  unverified-partial
void poeg_blur_sphere(vec4 vtx_color, vec3 world_pos, vec4 albedo, out vec4 pixel_color, vec3 world_normal,
		mat4 model, mat4 proj, mat4 view, sampler2D opaque_texture, vec2 pixel_pos, vec3 direction_offset,
		float blur_intensity, int channel_to_affect_blur, int iteration_count) {
	// TODO(port): OutPixelColor final colour and DisableGINormalOutput need generator mapping (see 16).
	mat3 rot;
	vec3 tr;
	vec3 sc;
	poe_modeltransformdecompose(model, rot, tr, sc);
	vec3 v = (world_normal + rot * direction_offset) * blur_intensity;
	vec3 bv = poe_affectchannel3(v, v, channel_to_affect_blur, albedo.w, vtx_color.w);
	pixel_color = vec4(poe_worldspacemotionblur(opaque_texture, view, proj, vec2(textureSize(opaque_texture, 0)), inverse(view)[3].xyz, world_pos, bv,
			iteration_count), 1.0);
}

// ================================================================ 20
// @graph   metadata/effects/graphs/general/postfx/blur_sphere2.fxgraph
// @stage   PreLighting
// @slot    in world_pos WorldPosition
// @slot    in albedo AlbedoColor
// @slot    in particle_pos VertexParticlePosition
// @slot    out blur_offset BlurOffset
// @engine  world_normal WorldNormal
// @engine  camera_pos CameraPosition
// @engine  model Model
// @engine  depth_texture SceneDepth
// @engine  proj Projection
// @engine  view View
// @engine  inv_proj InvProjection
// @param   blur_point_offset vec3 0.0,0.0,0.0 "Blur_Point_Offset"
// @param   non_particle bool false "Non_particle"
// @param   blur_intensity float 2.0 "Blur_intensity"
// @status  unverified
// BlurOffset is overwritten (InputBlurOffset is a dangling root). The unexposed Spline5
// (0:0 Linear, 0.1309:0.6402 Smooth, 1:1 Linear) is evaluated with poe_curve8.
void poeg_blur_sphere2(vec3 world_pos, vec4 albedo, vec3 particle_pos, out vec2 blur_offset, vec3 world_normal,
		vec3 camera_pos, mat4 model, sampler2D depth_texture, mat4 proj, mat4 view, mat4 inv_proj,
		vec3 blur_point_offset, bool non_particle, float blur_intensity) {
	float dd = poe_depthdistance(depth_texture, proj, view, inv_proj, world_pos);
#ifndef POE_PARTICLES
	if (dd < 0.0) discard; // PoE DepthDistance discards pixels behind the scene
#endif
	float t = poe_sat(1.0 - (-dot(poe_viewdir(camera_pos, world_pos), world_normal)));
	float c = poe_curve8(vec4(0.0, 0.1309194713830948, 1.0, 0.0), vec4(0.0),
			vec4(0.0, 0.6401869654655457, 1.0, 0.0), vec4(0.0), vec4(0.0, 2.0, 0.0, -1.0), vec4(-1.0),
			vec4(0.0), vec4(0.0), vec4(0.0), vec4(0.0), t);
	mat3 rot;
	vec3 tr;
	vec3 sc;
	poe_modeltransformdecompose(model, rot, tr, sc);
	vec3 target = non_particle ? tr + rot * (sc * blur_point_offset) : particle_pos;
	vec2 dir = (poe_project3(proj, view, world_pos) - poe_project3(proj, view, target)).xy * blur_intensity;
	blur_offset = (poe_sat(dd * 0.0020000000949949026) * ((1.0 - c) * 0.8799999952316284 * albedo.w)) * dir;
}

// ================================================================ 21
// @graph   metadata/effects/graphs/general/postfx/blur_worldnormals.fxgraph
// @stage   VertexInit PreLighting
// @slot    in vtx_color VertexColor
// @slot    in world_pos WorldPosition
// @slot    in albedo AlbedoColor
// @slot    inout blur_offset BlurOffset
// @engine  world_normal WorldNormal
// @engine  model Model
// @engine  proj Projection
// @engine  view View
// @param   direction_offset vec3 0.0,0.0,0.0 "Direction Offset"
// @param   blur_intensity float 100.0 "Blur Intensity"
// @param   channel_to_affect_blur int{Nothing,Alpha Channel,Vertex Color W,Alpha + Vertex Color W} Nothing "Channel to Affect Blur"
// @status  unverified
void poeg_blur_worldnormals(vec4 vtx_color, vec3 world_pos, vec4 albedo, inout vec2 blur_offset,
		vec3 world_normal, mat4 model, mat4 proj, mat4 view, vec3 direction_offset, float blur_intensity,
		int channel_to_affect_blur) {
	mat3 rot;
	vec3 tr;
	vec3 sc;
	poe_modeltransformdecompose(model, rot, tr, sc);
	vec3 v = (world_normal + rot * (direction_offset * sc)) * blur_intensity;
	vec3 bv = poe_affectchannel3(v, v, channel_to_affect_blur, albedo.w, vtx_color.w);
	blur_offset += (poe_project3(proj, view, world_pos) - poe_project3(proj, view, world_pos + bv)).xy
			/ 0.05000000074505806;
}

// ================================================================ 22
// @graph   metadata/effects/graphs/general/postfx/shimmer_centerobject.fxgraph
// @stage   VertexInit PreLighting
// @slot    in vtx_color VertexColor
// @slot    in world_pos WorldPosition
// @slot    in albedo AlbedoColor
// @slot    inout shimmer_offset ShimmerOffset
// @engine  model Model
// @engine  proj Projection
// @engine  view View
// @param   direction_offset vec3 0.0,0.0,0.0 "Direction Offset"
// @param   shimmer_intensity float 100.0 "Shimmer Intensity"
// @param   channel_to_affect_shimmer int{Nothing,Alpha Channel,Vertex Color W,Alpha + Vertex Color W} Nothing "Channel to Affect Shimmer"
// @status  unverified
void poeg_shimmer_centerobject(vec4 vtx_color, vec3 world_pos, vec4 albedo, inout vec2 shimmer_offset,
		mat4 model, mat4 proj, mat4 view, vec3 direction_offset, float shimmer_intensity,
		int channel_to_affect_shimmer) {
	mat3 rot;
	vec3 tr;
	vec3 sc;
	poe_modeltransformdecompose(model, rot, tr, sc);
	vec3 v = normalize((rot * (direction_offset * sc) + tr) - world_pos) * shimmer_intensity;
	vec3 bv = poe_affectchannel3(v, v, channel_to_affect_shimmer, albedo.w, vtx_color.w);
	shimmer_offset += (poe_project3(proj, view, world_pos) - poe_project3(proj, view, world_pos + bv)).xy
			/ 0.05000000074505806;
}

// ================================================================ 23
// @graph   metadata/effects/graphs/general/postfx/shimmer_ribbonparticles.fxgraph
// @stage   VertexInit UVSetup PreLighting
// @slot    in vtx_color VertexColor
// @slot    in world_pos WorldPosition
// @slot    in albedo AlbedoColor
// @slot    inout shimmer_offset ShimmerOffset
// @engine  tbn_basis TbnBasis
// @engine  emit_seed ParticleEmitterSeed
// @engine  group_index ParticleGroupIndex
// @engine  node_id_hash NodeIDHash
// @engine  proj Projection
// @engine  view View
// @param   shimmer_axis vec3 50.0,0.0,0.0 "Shimmer Axis"
// @param   shimmer_intensity vec2 1.0,1.0 "Shimmer Intensity"
// @param   channel_to_affect_blur int{Nothing,Alpha Channel,Vertex Color W,Alpha + Vertex Color W} Nothing "Channel to Affect Blur"
// @status  unverified
void poeg_shimmer_ribbonparticles(vec4 vtx_color, vec3 world_pos, vec4 albedo, inout vec2 shimmer_offset,
		mat3 tbn_basis, float emit_seed, uint group_index, float node_id_hash, mat4 proj, mat4 view,
		vec3 shimmer_axis, vec2 shimmer_intensity, int channel_to_affect_blur) {
	vec3 h = poe_hs(vec3(emit_seed, float(group_index), poe_nodeidhash(node_id_hash, 0.0)));
	vec3 v = (tbn_basis * shimmer_axis) * mix(shimmer_intensity.x, shimmer_intensity.y, h.z);
	vec3 bv = poe_affectchannel3(v, v, channel_to_affect_blur, albedo.w, vtx_color.w);
	shimmer_offset += (poe_project3(proj, view, world_pos) - poe_project3(proj, view, world_pos + bv)).xy
			/ 0.05000000074505806;
}

// ================================================================ helpers (refraction alpha / trails)

// PoE SampleSpline5(track, saturate(time), random_seed): curve(t) + (seed - 0.5) * 2 * variance.
#ifndef POE_NODE_SAMPLESPLINE5
#define POE_NODE_SAMPLESPLINE5
float poe_samplespline5(sampler2D track, float variance, float t, float random_seed) {
	return poe_curvetex(track, clamp(t, 0.0, 1.0)) + (random_seed - 0.5) * 2.0 * variance;
}
#endif

// PoE water.ffx ComputeDispersedColor, world-space form: chromatic shift between the ray's start and end
// screen points, capped at 0.003 of the screen. TODO(port): PoE drops a shifted R/G tap that lands in
// front of the ray start (ReadNonlinearDepth view-point test); here every tap is kept.
#ifndef POE_NODE_COMPUTEDISPERSEDCOLOR
#define POE_NODE_COMPUTEDISPERSEDCOLOR
vec3 poe_computedispersedcolor(sampler2D opaque_tex, mat4 proj, mat4 view, vec3 ray_start, vec3 ray_end,
		float water_dispersion) {
	vec2 end_sp = poe_project3(proj, view, ray_end).xy;
	vec2 start_sp = poe_project3(proj, view, ray_start).xy;
	vec2 shift = (start_sp - end_sp) * water_dispersion;
	float l = length(shift);
	shift *= min(l, 0.003) / (l + 1e-7);
	float r = textureLod(opaque_tex, end_sp + shift * 2.0, 0.0).r;
	float g = textureLod(opaque_tex, end_sp + shift * 1.0, 0.0).g;
	float b = textureLod(opaque_tex, end_sp, 0.0).b;
	return vec3(r, g, b);
}
#endif

// ================================================================ 24
// @graph   metadata/effects/graphs/general/refractionalpha.fxgraph
// @stage   Texturing LightingEnd
// @slot    out glossiness Glossiness
// @slot    out specular_power SpecularPower
// @slot    out specular_color SpecularColor
// @slot    out fresnel_color FresnelColor
// @slot    out emissive EmissiveColor
// @slot    in world_pos WorldPosition
// @slot    in albedo AlbedoColor
// @slot    out pixel_color PixelColor
// @engine  world_normal WorldNormal
// @engine  camera_pos CameraPosition
// @engine  light_color LightColor
// @engine  depth_texture SceneDepth
// @engine  opaque_texture OpaqueColor
// @engine  proj Projection
// @engine  view View
// @engine  inv_proj InvProjection
// @param   medium_color vec4 0.1,0.19,0.22,0.01 "R G B Density"
// @param   refraction_index float 1.33 "RefractionIndex"
// @param   dispersion float 0.1 "Dispersion"
// @param   reflectiveness float 1.0 "Reflection"
// @param   normal_fade float 0.0 "NormalFade"
// @param   alpha_test float 1.0 "AlphaTest"
// @param   clarity float 0.0 "Clarity"
// @status  unverified-partial
// RefractionAlpha (legacy.ffx) uniforms are node props (all None in the graph -> the node's defaults).
// AlbedoColor passes through (out_albedo = albedo_color); the node's side effect writes the pixel colour.
void poeg_refractionalpha(out float glossiness, out float specular_power, out vec3 specular_color,
		out vec3 fresnel_color, out vec3 emissive, vec3 world_pos, vec4 albedo, out vec4 pixel_color,
		vec3 world_normal, vec3 camera_pos, vec3 light_color, sampler2D depth_texture,
		sampler2D opaque_texture, mat4 proj, mat4 view, mat4 inv_proj, vec4 medium_color,
		float refraction_index, float dispersion, float reflectiveness, float normal_fade, float alpha_test,
		float clarity) {
	// Texturing: RefractionAlphaInit
	specular_color = vec3(1.0);
	emissive = vec3(0.0);
	fresnel_color = vec3(1.0);
	glossiness = 0.8;
	specular_power = 100.0;
	// LightingEnd: RefractionAlpha
	vec3 to_cam = -normalize(world_pos - camera_pos);
	float fresnel = poe_getreflectioncoefficient3(to_cam, world_normal, refraction_index, 0.04).r * reflectiveness;
	float cos_ang = dot(world_normal, to_cam);
	float a = pow(poe_sat(albedo.a), 1.0 + poe_sat(1.0 - cos_ang) * normal_fade);
	a = (alpha_test > 0.5) ? (a > 0.5 ? 1.0 : 0.0) : a;
#ifndef POE_PARTICLES
	if (alpha_test > 0.5 && a < 1e-3) discard;
#endif
	// GetRefractedColor (water.ffx). TODO(port): PoE ray-marches the refracted ray through its depth
	// buffer (GetRaytracedLightAdaptiveStepping2) and lights the medium with GetTotalLightIntensity(world_pos);
	// here the ray ends at the scene depth behind the pixel and light_color stands in for the light total.
	vec3 n = normalize(world_normal);
	vec3 refr = poe_refractiondir(-to_cam, n, refraction_index);
	float travel_dist = max(poe_depthdistance(depth_texture, proj, view, inv_proj, world_pos), 0.0);
	vec3 ray_end = world_pos + refr * travel_dist;
	vec3 ray_color = poe_computedispersedcolor(opaque_texture, proj, view, world_pos, ray_end, dispersion);
	float medium_ratio = exp(-travel_dist * medium_color.a);
	vec3 absorb_diffuse = medium_color.rgb * light_color;
	vec3 mult_diffuse = medium_color.rgb * ray_color * 2.0;
	vec3 diffuse = mix(absorb_diffuse, mult_diffuse, clarity);
	vec3 refracted = ray_color * medium_ratio + diffuse * (1.0 - medium_ratio);
	// TODO(port): reflected colour is PoE's lit EmissionData.specular (x specular_mult 1); Godot computes
	// specular inside its light pass, so it is 0 here and EmissionData.emission is the emissive output.
	vec3 reflected = vec3(0.0);
	pixel_color = vec4(mix(refracted, reflected, poe_sat(fresnel)) + emissive, a);
}

// ================================================================ 25
// @graph   metadata/effects/graphs/general/trails/colorv_albedo.fxgraph
// @stage   PixelInit Texturing_Calc PixelOutput
// @slot    in trail_phase TrailPhase
// @slot    inout albedo AlbedoColor
// @param   range_curve curve 0,1,-1,-1;1,0,-1,-1 "01. Range Curve"
// @param   global_range float 1.0 "02. Global Range"
// @param   color vec3 0.020259102806448936,0.032248906791210175,0.04943346232175827 "00. Color"
// @header  hdr=on
// @status  unverified
void poeg_colorv_albedo(float trail_phase, inout vec4 albedo, sampler2D range_curve, float global_range,
		vec3 color) {
	float omin = poe_curvetex(range_curve, poe_sat(trail_phase)); // SampleSpline5NoVariance
	float f = poe_fit(poe_sat(albedo.w), 0.0, 1.0, omin, 1.0); // FitRangeFromInput
	float v = poe_sat(poe_sat(f) * global_range);
	albedo = vec4(poe_vibrance(v, color) * (color * 100.0), albedo.w); // PoE: MultiplyConst3 100
	// PixelOutput: ConnectionPixel <- HDR (macro HDR_OUTPUT) -> @header hdr=on.
}

// ================================================================ 26
// @graph   metadata/effects/graphs/general/trails/postfx_trailphase_blur.fxgraph
// @stage   PixelInit UVSetup PreLighting
// @slot    in trail_phase TrailPhase
// @slot    in world_pos WorldPosition
// @slot    in albedo AlbedoColor
// @slot    inout blur_offset BlurOffset
// @engine  tbn_basis TbnBasis
// @engine  node_id_hash NodeIDHash
// @engine  random_seed RandomSeed
// @engine  proj Projection
// @engine  view View
// @param   blur_intensity_xyz vec3 50.0,0.0,0.0 "Blur Intensity ( XYZ )"
// @param   blur_phase curve 0,1,0,0;1,0,0,0 "Blur Phase"
// @param   affects_blur int{None,Alpha Channel} None "Affects Blur"
// @status  unverified
void poeg_postfx_trailphase_blur_trails(float trail_phase, vec3 world_pos, vec4 albedo, inout vec2 blur_offset,
		mat3 tbn_basis, float node_id_hash, float random_seed, mat4 proj, mat4 view, vec3 blur_intensity_xyz,
		sampler2D blur_phase, int affects_blur) {
	vec3 h = poe_hs(vec3(poe_nodeidhash(node_id_hash, 1.0), poe_nodeidhash(node_id_hash, 0.0), random_seed));
	// PoE: Spline5 variance 0.0 (curve param carries no variance)
	float ph = poe_sat(poe_samplespline5(blur_phase, 0.0, trail_phase, h.y)); // -> Dummy (passthrough)
	vec3 m1 = (poe_sat(albedo.w) * (tbn_basis * blur_intensity_xyz)) * ph;
	vec3 bv = affects_blur == 1 ? m1 * albedo.w : m1;
	blur_offset += (poe_project3(proj, view, world_pos) - poe_project3(proj, view, world_pos + bv)).xy
			/ 0.05000000074505806;
	// Dangling root Saturate#2 <- SampleSpline5(unnamed keyless Spline5, 0 / 1.0, Hash33Stable(ids 2,3, seed).y):
	// no output reads it, so it contributes nothing.
}

// ================================================================ 27
// @graph   metadata/effects/graphs/general/zbias.fxgraph
// @stage   UVSetup PixelOutput_Calc
// @slot    inout world_pos WorldPosition
// @engine  camera_pos CameraPosition
// @param   depth_change float 5.0 "DepthChange"
// @header  custom_depth=on
// @status  unverified
void poeg_zbias(inout vec3 world_pos, vec3 camera_pos, float depth_change) {
	world_pos = depth_change * (100.0 * normalize(camera_pos - world_pos)) + world_pos; // PoE: ConstantPixel 100
	// PixelOutput_Calc: WorldNormal slot <- OutCustomDepth.connection (macro CUSTOM_DEPTH_OUTPUT) -> @header custom_depth=on.
}

// ================================================================ 28
// @graph   metadata/effects/graphs/themes/lightning/lightning_main.fxgraph
// @stage   VertexInit UVSetup Texturing_Init Texturing PixelOutput
// @slot    in vtx_color VertexColor
// @slot    in pixel_tmp1 PixelTmp1
// @slot    inout uv UV
// @slot    inout albedo AlbedoColor
// @param   lightning_steepness_vibrance vec2 0.550000011920929,0.550000011920929 "01. Lightning Steepness & Vibrance Range"
// @texture lightning_texture filter_linear_mipmap,repeat_enable "00. Lightning Texture ( 4x1 )"
// @param   decay_power float 1.0 "03. Decay Power"
// @param   lightning_color vec3 0.02107456885278225,0.031230522319674492,0.10114516317844391 "02. Lightning Color"
// @param   alphatest_threshold float 0.0 "AlphaTest Threshold"
// @status  unverified
// PixelTmp1 (written upstream): .x erosion, .y/.z cut-offs, .w strip pick (0..1 over the 4x1 atlas).
void poeg_lightning_main(vec4 vtx_color, vec4 pixel_tmp1, inout vec2 uv, inout vec4 albedo,
		vec2 lightning_steepness_vibrance, sampler2D lightning_texture, float decay_power,
		vec3 lightning_color, float alphatest_threshold) {
	// Texturing_Init: pick one of the four strips.
	uv = uv * vec2(0.25, 1.0) + vec2(floor(pixel_tmp1.w / 0.25) * 0.25, 0.0); // PoE: ConstantFloat 0.25
	// Texturing (UV passes through).
	float tex = texture(lightning_texture, uv).x;
	float a0 = poe_sat(tex + -(1.0 - poe_sat(poe_power(vtx_color.w, decay_power))));
	float ss = poe_sat(poe_ss(0.0, lightning_steepness_vibrance.x, poe_sat(a0 - pixel_tmp1.x)));
	float a = poe_sat(ss * poe_sat((tex - pixel_tmp1.y) - pixel_tmp1.z));
	float v = poe_sat(a * (1.0 - lightning_steepness_vibrance.y) + lightning_steepness_vibrance.y);
	albedo = vec4(poe_vibrance(v, lightning_color) * (lightning_color * 100.0), a); // PoE: MultiplyConst3 100
	// PixelOutput: AlphaTest(alpha, threshold) added to ConnectionPixel.
#ifndef POE_PARTICLES
	if (a < alphatest_threshold) discard;
#endif
}

// ================================================================ helpers (marked)

// PoE RemapHueHelper (utilitynodes.ffx RemapHueDecl); hue in degrees, PoE's pi is 3.1425.
#ifndef POE_NODE_REMAPHUEHELPER
#define POE_NODE_REMAPHUEHELPER
vec3 poe_remaphuehelper(float a_hue, float saturation, float brightness, vec3 color_map) {
	float angle = (a_hue / 180.0) * 3.1425;
	vec3 k = vec3(0.57735);
	float cos_a = cos(angle);
	float sat_new = saturation * 2.0;
	float bright_new = brightness * 2.0 - 1.0;
	vec3 hue_calc = color_map * cos_a + cross(k, color_map) * sin(angle) + k * dot(k, color_map) * (1.0 - cos_a);
	vec3 bright_calc = hue_calc + bright_new;
	float intensity = dot(bright_calc, vec3(0.299, 0.587, 0.114));
	return mix(vec3(intensity), bright_calc, sat_new);
}
#endif

// ================================================================ 29
// @graph   metadata/effects/spells/curses_02/marks/graphs/marked.fxgraph
// @stage   UVSetup PreLighting PreLighting_Final PixelOutput
// @slot    in uv UV
// @slot    in world_pos WorldPosition
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @engine  world_normal WorldNormal
// @engine  camera_pos CameraPosition
// @engine  time Time
// @engine  start_time StartTime
// @param   mark_stroke_color vec3 0.0,0.0,0.0 "04. Mark Stroke Color"
// @texture mark_texture filter_linear_mipmap,repeat_enable "02. Mark Texture"
// @param   mark_texture_tile float 4.0 "05. Mark Texture Tile"
// @param   stroke_ctrls vec2 0.30000001192092896,0.6000000238418579 "- Stroke CTRLs"
// @param   mark_stroke_intensity float 2.0 "03. Mark Stroke Intensity"
// @param   marking_speed float 2.0 "- Marking Speed"
// @param   inverse_marking_speed bool false "- Inverse Marking Speed"
// @param   feather float 0.5 "00. Feather"
// @param   mark_color vec3 2.0,3.500000238418579,7.999999523162842 "01. Mark Color"
// @param   mark_bright float 1.0 "01. Mark Bright"
// @param   clamp_saturation_fix float 0.3499999940395355 "- Clamp Saturation Fix"
// @param   clamp_emissive_min_max vec2 0.0,2.5 "- Clamp Emissive Min & Max"
// @header  hdr=on
// @status  unverified
// start_time = PoE StartTime = max(tool_time, start_time) (effect start in TIME's clock).
void poeg_marked(vec2 uv, vec3 world_pos, inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface,
		vec3 world_normal, vec3 camera_pos, float time, float start_time, vec3 mark_stroke_color,
		sampler2D mark_texture, float mark_texture_tile, vec2 stroke_ctrls, float mark_stroke_intensity,
		float marking_speed, bool inverse_marking_speed, float feather, vec3 mark_color, float mark_bright,
		float clamp_saturation_fix, vec2 clamp_emissive_min_max) {
	// PreLighting
	float t = (time - start_time) / marking_speed;
	float l = mix(t, 1.0 - t, float(inverse_marking_speed));
	vec2 muv = uv * mark_texture_tile;
	float s0 = textureLod(mark_texture, muv, stroke_ctrls.x * 10.0).x; // PoE: MultiplyConst 10
	float s1 = textureLod(mark_texture, muv, stroke_ctrls.y * 10.0).x;
	float fall = poe_sat(1.0 - l);
	float m = (((1.0 - s0) * s1) * mark_stroke_intensity) * poe_sat(poe_fit(l, 0.0, 0.15000000596046448, 0.0, 1.0))
			* poe_sat(poe_fit(fall, 0.0, 0.25, 0.0, 0.5));
	albedo = vec4(poe_sat3(mix(albedo.xyz, mark_stroke_color, m)), albedo.w);
	subsurface = poe_sat3(mix(subsurface, mark_stroke_color, m));
	// PoE ConstantFloat4 {0, 1, 0, 5}: FitRangeFromInput(in 0..1 -> out 0..5)
	float rim = poe_sat(1.0 - poe_power(poe_fresnel(camera_pos, world_pos, world_normal),
			poe_fit(poe_sat(l), 0.0, 1.0, 0.0, 5.0)) * 5.0); // PoE: ConstantPixel 5
	float ss = poe_ss(1.0, 0.800000011920929, rim); // PoE: ConstantFloat2 {1, 0.8}
	vec3 glow = (poe_power(1.0 - rim, feather) * (mark_color * mark_bright)) * poe_fit(fall, 0.0, 1.0, 0.0, 5.0);
	emissive = emissive + (texture(mark_texture, muv).x * s0) * mix(vec3(0.0), glow, ss);
	// PreLighting_Final
	vec3 ce = clamp(emissive, vec3(clamp_emissive_min_max.x), vec3(clamp_emissive_min_max.y));
	emissive = poe_remaphuehelper(0.0, poe_fit(clamp_saturation_fix, 0.0, 1.0, 0.5, 1.0), 0.5, ce);
	// PixelOutput: ConnectionPixel <- HDR (macro HDR_OUTPUT) -> @header hdr=on.
}

// ================================================================ 30
// @graph   metadata/effects/spells/monsters_effects/act2_four/perennialking/graphs/sand_tornado_setup.fxgraph
// @stage   VertexInit Texturing Lighting
// @slot    in vtx_color VertexColor
// @slot    inout albedo AlbedoColor
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @slot    out screenspace_shadow ScreenspaceShadow
// @slot    out indirect_color IndirectColor
// @slot    out ambient_occlusion Indirect.w
// @status  unverified-partial
void poeg_sand_tornado_setup(vec4 vtx_color, inout vec4 albedo, out float glossiness, out vec3 specular_color,
		out vec4 screenspace_shadow, out vec3 indirect_color, out float ambient_occlusion) {
	albedo = vec4(albedo.xyz, albedo.w * vtx_color.w);
	glossiness = 0.0;
	specular_color = vec3(0.0);
	// TODO(port): SurfaceData.screenspace_shadow_value has no Godot equivalent (see 09); the +1.0807
	// AddConst into ConnectionPixel is an ordering link only.
	screenspace_shadow = vec4(1.0); // WriteScreenspaceShadows(ConstantFloat 1.0)
	indirect_color = vec3(0.0); // IndirectColor.xyz <- Zero
	ambient_occlusion = 1.0; // IndirectColor.w <- One
}

// ================================================================ 31
// @graph   metadata/effects/spells/monsters_effects/act4_four/jellyfishnettler/graph/subsurfacerefractioncustom.fxgraph
// @stage   PreLighting
// @slot    in world_pos WorldPosition
// @slot    in uv UV
// @slot    inout albedo AlbedoColor
// @slot    out emissive EmissiveColor
// @slot    out subsurface SubsurfaceColor
// @engine  world_normal WorldNormal
// @engine  tbn_basis TbnBasis
// @engine  camera_pos CameraPosition
// @texture subsurface_tex source_color,filter_linear_mipmap,repeat_enable "02. SubsurfaceTex"
// @param   refraction_index float 1.0099999904632568 "09. RefractionIndex"
// @param   subsurface_depth float 0.20000000298023224 "03. SubsurfaceDepth"
// @param   thickness_smoothstep vec2 1.0,0.0 "12. ThicknessSmoothstep"
// @param   thickness_depth float 0.019999999552965164 "10. ThicknessDepth"
// @param   thickness_mip float 0.0 "11. ThicknessMip"
// @texture thickness_tex filter_linear_mipmap,repeat_enable "01. ThicknessTex"
// @param   subsurface_uv_mult float 1.0 "05. SubsurfaceUvMult"
// @param   dispersion float 0.019999999552965164 "04. Dispersion"
// @param   color_mip_range vec2 0.0,6.0 "08. ColorMipRange"
// @param   medium_color vec3 0.8137478828430176,0.1368076205253601,0.007570875342935324 "07. MediumColor"
// @param   medium_color_vibrance float 7.0 "06. MediumColorVibrance"
// @param   emissive_multi float 1.0 "EmissiveMulti"
// @status  unverified
// EmissiveColor is overwritten (InputEmissiveColor / InputSubsurfaceColor are dangling roots).
void poeg_subsurfacerefractioncustom(vec3 world_pos, vec2 uv, inout vec4 albedo, out vec3 emissive,
		out vec3 subsurface, vec3 world_normal, mat3 tbn_basis, vec3 camera_pos, sampler2D subsurface_tex,
		float refraction_index, float subsurface_depth, vec2 thickness_smoothstep, float thickness_depth,
		float thickness_mip, sampler2D thickness_tex, float subsurface_uv_mult, float dispersion,
		vec2 color_mip_range, vec3 medium_color, float medium_color_vibrance, float emissive_multi) {
	float a_in = albedo.w;
	albedo = vec4(albedo.xyz * a_in, a_in);
	vec3 view_vec = normalize(world_pos - camera_pos);
	vec3 rdir = poe_refractiondir(view_vec, world_normal, refraction_index);
	vec2 tuv = poe_subsurfaceuv(uv, tbn_basis, view_vec, thickness_depth);
	float th = poe_ss(thickness_smoothstep.x, thickness_smoothstep.y, textureLod(thickness_tex, tuv, thickness_mip).x);
	float d = poe_subsurfacedist(world_normal, rdir, 1.0 * th) / (1.0 * 2.0); // PoE: One * SmoothStep; One * 2
	vec2 suv = poe_subsurfaceuv(uv, tbn_basis, rdir, subsurface_depth * th);
	float mip = poe_fit(d, 0.0, 1.0, color_mip_range.x, color_mip_range.y);
	vec3 dc = poe_sampledispersedtexture(subsurface_tex, suv * subsurface_uv_mult, (uv - suv) * dispersion, mip).xyz;
	vec3 tint = pow(medium_color, vec3(d * medium_color_vibrance));
	subsurface = (dc * tint) * (1.0 - a_in);
	emissive = subsurface * emissive_multi;
}


// ================================================================ helpers (pool water)

// PoE ScreenspaceRaycast (copied from late_02, identical body).
#ifndef POE_NODE_SCREENSPACERAYCAST
#define POE_NODE_SCREENSPACERAYCAST
// PoE ScreenspaceRaycast (GetRaytracedLightAdaptiveStepping) is engine code not readable here:
// stand-in = fixed 32 step view-space march that stops at the first step behind the scene depth.
vec3 poe_screenspaceraycast(sampler2D dtex, mat4 view, mat4 proj, mat4 inv_proj, vec3 world_origin, vec3 world_dir) {
	vec3 vp = (view * vec4(world_origin, 1.0)).xyz;
	vec3 vd = normalize((view * vec4(world_dir, 0.0)).xyz);
	float stp = 0.05;
	for (int i = 0; i < 32; i++) {
		vp += vd * stp;
		stp *= 1.15;
		vec2 s = poe_project(proj, vp);
		if (s.x < 0.0 || s.x > 1.0 || s.y < 0.0 || s.y > 1.0) {
			break;
		}
		vec4 p = inv_proj * vec4(s * 2.0 - 1.0, texture(dtex, s).r, 1.0);
		float scene_z = (p.xyz / p.w).z;
		if (vp.z < scene_z) {
			break;
		}
	}
	return (inverse(view) * vec4(vp, 1.0)).xyz;
}
#endif

// PoE FieldSaturate (copied from texturing_07, identical body).
#ifndef POE_NODE_FIELDSATURATE
#define POE_NODE_FIELDSATURATE
vec3 poe_fieldsaturate(vec3 v) { return v.x < 0.0 ? vec3(0.0) : (v.x > 1.0 ? vec3(1.0, 0.0, 0.0) : v); }
#endif

// PoE SampleFlowTexture2 = SampleFlowingTex2(uv, phase, seed 0, flow_vec, 0, 1, tex) (copied from texturing_07).
#ifndef POE_NODE_SAMPLEFLOWTEXTURE2
#define POE_NODE_SAMPLEFLOWTEXTURE2
vec4 poe_sampleflowtexture2(sampler2D tex, vec2 uv, vec2 flow_vec, float phase) {
	vec2 gp = vec2(0.5, 0.0) + phase * 0.5;
	vec2 phases = fract(gp);
	vec2 seeds = floor(gp) * 2.0 + vec2(0.0, 1.0);
	vec2 weights = min(phases, 1.0 - phases) * 2.0;
	vec4 interp = vec4(0.0);
	float moment2 = 0.0;
	for (int i = 0; i < 2; i++) {
		vec3 h = poe_hash33(vec3(seeds[i], 0.0, 0.0)); // PoE: seed = 0
		vec2 node_uv = h.xy * 1.0 + uv - flow_vec * (phases[i] * 2.0 - 1.0 + 0.0); // PoE: randomization 1, phase offset 0
		interp += texture(tex, node_uv) * weights[i];
		moment2 += weights[i] * weights[i];
	}
	vec4 avg = textureLod(tex, vec2(0.5), 10.0);
	return (interp - avg) / sqrt(moment2) + avg;
}
#endif

// PoE GetLinearInterpNodes (untiling2): two nodes, each lasting 2 units of global phase.
#ifndef POE_NODE_LINEARINTERPNODES
#define POE_NODE_LINEARINTERPNODES
void poe_linearinterpnodes(float global_phase, out vec2 phases, out vec2 seeds, out vec2 weights) {
	vec2 gp = vec2(0.5, 0.0) + global_phase * 0.5;
	phases = fract(gp);
	seeds = floor(gp) * 2.0 + vec2(0.0, 1.0);
	weights = min(phases, 1.0 - phases) * 2.0;
}
#endif

// PoE RgToGradYFix: normal-map rg -> uv gradient, V flipped (textures have an upper-left origin).
#ifndef POE_NODE_RGTOGRADYFIX
#define POE_NODE_RGTOGRADYFIX
vec2 poe_rgtogradyfix(vec2 rg) {
	vec2 nxy = (rg - 0.5) * 2.0;
	vec3 n = vec3(nxy, sqrt(clamp(1.0 - dot(nxy, nxy), 0.0, 1.0))); // RgToNormal
	return poe_normaltograd(n) * vec2(1.0, -1.0);
}
#endif

// PoE CombineGroundNormals: weighted gradient sum in ground space (ground_to_world = diag(1, 1, -1)).
#ifndef POE_NODE_COMBINEGROUNDNORMALS
#define POE_NODE_COMBINEGROUNDNORMALS
vec3 poe_combinegroundnormals(vec3 world_normal0, vec3 world_normal1, float weight0, float weight1) {
	vec3 f = vec3(1.0, 1.0, -1.0); // diag matrix: its own transpose
	vec2 grad0 = poe_normaltograd(world_normal0 * f);
	vec2 grad1 = poe_normaltograd(world_normal1 * f);
	return poe_gradtonormal(grad0 * weight0 + grad1 * weight1) * f;
}
#endif

// PoE RefractionDirFake: bends in_ray_dir by the surface normal's deviation from base_normal.
#ifndef POE_NODE_REFRACTIONDIRFAKE
#define POE_NODE_REFRACTIONDIRFAKE
vec3 poe_refractiondirfake(vec3 in_ray_dir, vec3 surface_normal, vec3 base_normal, float refraction_mult) {
	vec3 x_vector = cross(base_normal, in_ray_dir);
	x_vector /= length(x_vector) + 1e-5;
	vec3 surface_y_vector = cross(x_vector, base_normal);
	surface_y_vector /= length(surface_y_vector) + 1e-5;
	vec3 ray_y_vector = cross(x_vector, in_ray_dir);
	ray_y_vector /= length(ray_y_vector) + 1e-5;
	vec3 delta = surface_normal - base_normal;
	vec2 local_refraction = vec2(dot(delta, x_vector), dot(delta, surface_y_vector));
	vec3 out_ray_dir = in_ray_dir + (x_vector * local_refraction.x + ray_y_vector * local_refraction.y) * refraction_mult;
	return out_ray_dir / (length(out_ray_dir) + 1e-5);
}
#endif

// PoE FieldSin / FieldCos (value, d/du, d/dv).
#ifndef POE_NODE_FIELDSIN
#define POE_NODE_FIELDSIN
vec3 poe_fieldsin(vec3 value) { return vec3(sin(value.x), value.yz * cos(value.x)); }
#endif
#ifndef POE_NODE_FIELDCOS
#define POE_NODE_FIELDCOS
vec3 poe_fieldcos(vec3 value) { return vec3(cos(value.x), value.yz * -sin(value.x)); }
#endif

// PoE WaterFieldRipple (mud_field_ripples): a sine ring travelling out of origin_pos under a moving group envelope.
#ifndef POE_NODE_WATERFIELDRIPPLE
#define POE_NODE_WATERFIELDRIPPLE
vec3 poe_waterfieldripple(vec2 planar_pos, vec2 origin_pos, float group_wavelength, float phase_wavelength,
		float group_speed, float phase_speed, float time) {
	vec2 planar_delta = planar_pos - origin_pos;
	vec3 center_field = vec3(length(planar_delta), normalize(planar_delta));
	float pi = 3.141592;
	vec3 phase_field = poe_fieldsin((center_field - vec3(phase_speed * time, 0.0, 0.0)) / phase_wavelength * 2.0 * pi);
	vec3 group_phase_field = poe_fieldsaturate((center_field - vec3(group_speed * time, 0.0, 0.0)) / group_wavelength
			+ vec3(1.0, 0.0, 0.0));
	vec3 group_field = (poe_fieldcos((group_phase_field - vec3(0.5, 0.0, 0.0)) * 2.0 * pi) + vec3(1.0, 0.0, 0.0)) * 0.5;
	return poe_fieldmul(phase_field, group_field);
}
#endif

// PoE water.ffx SampleFlowingTexture: two hashed, time-interpolated taps scrolled by flow_strength.
#ifndef POE_NODE_SAMPLEFLOWINGTEXTURE
#define POE_NODE_SAMPLEFLOWINGTEXTURE
vec4 poe_sampleflowingtexture(sampler2D tex, vec2 uv, vec2 flow_strength, float phase_offset, float time, float period,
		float seed) {
	vec2 phases, seeds, weights;
	poe_linearinterpnodes(time * (1.0 / period), phases, seeds, weights);
	vec4 res_sample = vec4(0.0);
	for (int i = 0; i < 2; i++) {
		vec3 node_hash = poe_hash33(vec3(seeds[i], seed, 0.0));
		vec2 node_uv = uv + node_hash.xy - flow_strength * period * (phases[i] * 2.0 - 1.0 + phase_offset);
		res_sample += texture(tex, node_uv) * weights[i];
	}
	return res_sample;
}
#endif

// PoE GetSurfaceRipplesField (effects.ffx): octaves of rotated, gravity-wave-speed scrolled normal taps.
// Returns a field (height, d/du, d/dv).
#ifndef POE_NODE_GETSURFACERIPPLESFIELD
#define POE_NODE_GETSURFACERIPPLESFIELD
vec3 poe_getsurfaceripplesfield(sampler2D normal_tex, vec2 uv, vec2 octave_amp_coeffs, vec2 octave_velocity_coeffs,
		vec2 flow_velocity, float octave_freq_mult, int octaves_count, float phase, float phase_noise) {
	vec3 surface_field = vec3(0.0);
	for (int octave_index = 0; octave_index < octaves_count; octave_index++) {
		vec3 octave_seed = poe_hs(vec3(0.0, 0.0, float(octave_index)));
		float octave_scale = pow(max(0.0, octave_freq_mult), float(octave_index));
		vec2 phases, seeds, weights;
		poe_linearinterpnodes(phase + phase_noise + octave_seed.z, phases, seeds, weights);
		phases -= phase_noise * 0.5;
		float ripple_velocity_scale = sqrt(octave_velocity_coeffs.x / octave_scale + octave_velocity_coeffs.y * octave_scale);
		float amp_mult = 1.0 / (octave_amp_coeffs.x + octave_amp_coeffs.y * octave_scale);
		for (int node_index = 0; node_index < 2; node_index++) {
			vec3 node_seed = poe_hs(vec3(seeds[node_index], float(octave_index), 0.0));
			float velocity_ang = node_seed.z * 2.0 * 3.1415;
			vec2 ripple_velocity = vec2(cos(velocity_ang), sin(velocity_ang)) * ripple_velocity_scale;
			float rotation_ang = node_seed.y * 2.0 * 3.1415;
			mat2 uv_to_final = mat2(vec2(cos(rotation_ang), sin(rotation_ang)), vec2(-sin(rotation_ang), cos(rotation_ang)));
			vec2 node_uv = uv * octave_scale + node_seed.xy
					- (flow_velocity + ripple_velocity) * octave_scale * (phases[node_index] * 2.0 - 1.0);
			vec4 normal_sample = texture(normal_tex, uv_to_final * node_uv); // mul(node_uv, uv_to_final)
			vec2 uv_grad = transpose(uv_to_final) * poe_rgtogradyfix(normal_sample.rg); // mul(grad, final_to_uv)
			surface_field += vec3(normal_sample.b, uv_grad) * amp_mult * weights[node_index];
		}
	}
	return surface_field;
}
#endif

// PoE GetFlowingWaterSurface: turbulent multi-octave ripple normal. flow_field is PoE's uvField (two float3 rows:
// u and v components as (value, d/du, d/dv)); pass zeros when the graph leaves it unconnected.
#ifndef POE_NODE_GETFLOWINGWATERSURFACE
#define POE_NODE_GETFLOWINGWATERSURFACE
vec3 poe_getflowingwatersurface(sampler2D water_normal_tex, sampler2D noise_tex, vec2 planar_pos, float world_to_uv,
		float height_mult, vec3 flow_field_u, vec3 flow_field_v, float time) {
	vec2 flow_velocity = vec2(flow_field_u.x, flow_field_v.x);
	float flow_deformation = length(flow_field_u.yz) + length(flow_field_v.yz);
	vec2 phase_noise = texture(noise_tex, planar_pos * 1e-3).rg;
	float world_to_noise = 4.0e-3;
	float noise_time_mult = 0.15;
	vec4 following_noise_sample = poe_sampleflowingtexture(noise_tex, planar_pos * world_to_noise,
			flow_velocity * world_to_noise / noise_time_mult, 0.0, time * noise_time_mult, 5.0, 0.0);
	vec2 turbulent_velocity = (following_noise_sample.rg - 0.5) * 30.0;
	vec2 octave_velocity_coeffs = vec2(0.5, 0.02);
	float amp = length(flow_velocity * world_to_uv) * 10.0 + 0.2;
	vec2 octave_amp_coeffs = vec2(1.0, 0.5);
	float freq_secondary = 0.5;
	float deformation_frequency = 0.5 * flow_deformation;
	vec3 flowing_water_field = vec3(0.0);
	vec2 phases, seeds, weights;
	poe_linearinterpnodes(deformation_frequency * freq_secondary, phases, seeds, weights);
	for (int node_index = 0; node_index < 2; node_index++) {
		float time_freq = 0.25 + seeds[node_index] / freq_secondary;
		float velocity_mult = 50.0 * world_to_uv / time_freq;
		flowing_water_field += poe_getsurfaceripplesfield(water_normal_tex, planar_pos * world_to_uv, octave_amp_coeffs,
				octave_velocity_coeffs * velocity_mult * velocity_mult,
				flow_velocity * world_to_uv / time_freq + turbulent_velocity * world_to_uv / time_freq,
				2.0, 4, time * time_freq + seeds[node_index] * 100.0, phase_noise.r * 0.0)
				* amp * height_mult * weights[node_index];
	}
	return poe_gradtonormal(flowing_water_field.yz) * vec3(1.0, 1.0, -1.0);
}
#endif

// PoE SampleFlowMaterial2: two rotated, hashed flow taps of colour + normal/ao/gloss; normal/ao/gloss keep their
// variance (PreserveVariance toward the mip 10 average); colour is the plain blend (PoE comments its
// PreserveVariance out, so its average tap is unused).
#ifndef POE_NODE_SAMPLEFLOWMATERIAL2
#define POE_NODE_SAMPLEFLOWMATERIAL2
void poe_sampleflowmaterial2(sampler2D color_tex, sampler2D nm_ao_gloss_tex, vec2 uv, float phase, float seed,
		vec2 flow_vec, out vec4 color, out vec3 tbn_normal, out float ao, out float glossiness) {
	vec4 interp_color = vec4(0.0);
	vec4 interp_grad_ao_gloss = vec4(0.0);
	vec2 phases, seeds, weights;
	poe_linearinterpnodes(phase, phases, seeds, weights);
	float moment2 = 0.0;
	for (int i = 0; i < 2; i++) {
		vec3 node_hash = poe_hash33(vec3(seeds[i], seed, 0.0));
		float ang = 3.1415 * 2.0 * node_hash.z;
		mat2 uv_to_final = mat2(vec2(cos(ang), sin(ang)), vec2(-sin(ang), cos(ang)));
		vec2 node_uv = uv_to_final * (node_hash.xy + uv - flow_vec * (phases[i] * 2.0 - 1.0));
		vec4 color_sample = texture(color_tex, node_uv);
		vec4 nm_ao_gloss_sample = texture(nm_ao_gloss_tex, node_uv);
		interp_color += color_sample * weights[i];
		vec2 normal_grad = transpose(uv_to_final) * poe_rgtogradyfix(nm_ao_gloss_sample.rg);
		interp_grad_ao_gloss += vec4(normal_grad, nm_ao_gloss_sample.ba) * weights[i];
		moment2 += weights[i] * weights[i];
	}
	vec4 avg_nm_ao_gloss_sample = textureLod(nm_ao_gloss_tex, vec2(0.5), 10.0);
	vec4 avg_grad_ao_gloss = vec4(poe_rgtogradyfix(avg_nm_ao_gloss_sample.rg), avg_nm_ao_gloss_sample.ba);
	color = interp_color;
	vec4 res = (interp_grad_ao_gloss - avg_grad_ao_gloss) / sqrt(moment2) + avg_grad_ao_gloss; // PreserveVariance
	tbn_normal = poe_gradtonormalyfix(res.xy);
	ao = res.z;
	glossiness = res.w;
}
#endif

// PoE GetLayeredFlowingWaterSubsurface: single scattering through four stacked, texture-tinted water layers
// between the surface and dst_world_pos. (PoE's noise_tex input and the outer-loop layer_hash are unused.)
#ifndef POE_NODE_GETLAYEREDFLOWINGWATERSUBSURFACE
#define POE_NODE_GETLAYEREDFLOWINGWATERSUBSURFACE
void poe_getlayeredflowingwatersubsurface(sampler2D premult_tex, vec3 surface_world_pos, vec2 surface_world_velocity,
		vec3 dst_world_pos, vec3 absorb_coef, vec3 albedo_color, vec4 layer_heights, float time,
		out vec3 intrinsic_color, out vec3 absorb_mult, out vec3 translucency) {
	vec3 view_dir = normalize(dst_world_pos - surface_world_pos);
	vec3 surface_world_norm = vec3(0.0, 0.0, -1.0);
	intrinsic_color = vec3(0.0);
	absorb_mult = vec3(1.0);
	translucency = vec3(0.0);
	float prev_ray_scale = 0.0;
	float max_ray_scale = dot(dst_world_pos - surface_world_pos, view_dir);
	vec2 phases, seeds, weights;
	poe_linearinterpnodes(time, phases, seeds, weights);
	for (int layer_index = 0; layer_index < 4; layer_index++) {
		float layer_ray_scale = layer_heights[layer_index] / max(1e-5, -dot(view_dir, surface_world_norm));
		float medium_path_length = min(layer_ray_scale, max_ray_scale) - prev_ray_scale;
		prev_ray_scale = layer_ray_scale;
		vec3 layer_world_pos = surface_world_pos + layer_ray_scale * view_dir;
		vec3 m_absorb;
		vec3 m_transl;
		vec3 medium_intrinsic_color = poe_getsinglescatteredlight(medium_path_length, 20.0, albedo_color, absorb_coef,
				m_absorb, m_transl);
		vec3 medium_absorb_mult = exp(-absorb_coef * medium_path_length);
		intrinsic_color = intrinsic_color + absorb_mult * medium_intrinsic_color;
		absorb_mult *= medium_absorb_mult;
		if (layer_ray_scale > max_ray_scale) {
			break;
		}
		float layer_velocity_mult = 1.0 + 0.1 * float(layer_index);
		vec4 layer_color = vec4(0.0);
		for (int node_index = 0; node_index < 2; node_index++) {
			vec3 layer_hash = poe_hash33(vec3(float(layer_index), seeds[node_index], 0.0));
			vec2 layer_uv = (layer_world_pos.xy - surface_world_velocity * layer_velocity_mult
					* (phases[node_index] * 2.0 - 1.0)) * 0.003 + layer_hash.xy;
			layer_color += texture(premult_tex, layer_uv) * weights[node_index];
		}
		intrinsic_color = intrinsic_color + absorb_mult * layer_color.rgb;
		translucency = translucency + absorb_mult * vec3(0.0); // PoE: layer_translucency = 0
		absorb_mult *= (1.0 - layer_color.a);
	}
}
#endif

// ================================================================ 32
// @graph   metadata/effects/spells/monsters_effects/act4_four/siren/graphs/sirenboss_arena_water/poolwater.fxgraph
// @stage   UVSetup Texturing PreLighting Lighting_Calc CustomLighting
// @slot    in world_pos WorldPosition
// @slot    out tbn_basis TbnBasis
// @slot    out albedo AlbedoColor
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @slot    out subsurface SubsurfaceColor
// @slot    out translucency3 Translucency3
// @slot    out world_normal WorldNormal
// @slot    out indirect_color IndirectColor
// @slot    out ambient_occlusion Indirect.w
// @slot    inout subsurface_light SubsurfaceLight
// @slot    out subsurface_world_pos SubsurfaceWorldPos
// @slot    out subsurface_seed SubsurfaceSeed
// @engine  time Time
// @engine  camera_pos CameraPosition
// @engine  view View
// @engine  proj Projection
// @engine  inv_proj InvProjection
// @engine  depth_texture SceneDepth
// @engine  opaque_texture OpaqueColor
// @engine  pixel_pos PixelPos
// @engine  model_origin ModelOrigin
// @engine  specific_object_pos SpecificObjectPosition
// @engine  tl_ripple_phase TimelineFloat
// @engine  tl_radial_velocity TimelineFloat
// @engine  tl_tangent_velocity TimelineFloat
// @engine  tl_ripple_speed_multi TimelineFloat
// @engine  tl_ripple_long TimelineFloat
// @param   subsurface_shadow_dist float 100.0 "08. Subsurface shadow dist"
// @texture layer1_color source_color,filter_linear_mipmap,repeat_enable "01. Layer1 color"
// @texture layer1_normal_gloss filter_linear_mipmap,repeat_enable "02. Layer1 normal gloss"
// @texture water_normal filter_linear_mipmap,repeat_enable "03. Water normal"
// @texture noise filter_linear_mipmap,repeat_enable "04. Noise"
// @param   world_to_normal_uv float 0.0010000000474974513 "10. World to normal uv"
// @param   surface_height_mult float 1.0 "11. Surface height mult"
// @param   wave_height_multi float 2.0 "Wave_Height_Multi"
// @param   refraction_index float 1.2999999523162842 "12. Refraction Index"
// @param   use_fake_refraction bool false "13. Use fake refraction"
// @param   absorb vec4 0.8413000106811523,0.5964000821113586,0.7493999600410461,0.015000001527369022 "06. Absorb"
// @param   albedo_color vec4 0.0,0.027810079976916313,0.005984941031783819,0.34810003638267517 "05. Albedo"
// @param   layer_heights vec4 50.0,100.0,150.0,200.0 "07. Layer heights"
// @texture water_caustics source_color,filter_linear_mipmap,repeat_enable "09. Water caustics"
// @status  unverified-partial
// Siren boss arena pool: flowing murky layers, ripple rings from a tracked object, refracted layered subsurface.
// The five TimelineFloat inputs are the graph's custom_dynamic values, in order: RipplePhase, RadialVelocity,
// TangentVelocity, RippleSpeed_Multi, RippleLong. SpecificObjectPosition is not in the PoE node sources; it is
// taken as an engine-supplied world position (the ripple origin).
// TODO(port): ScreenspaceRaycast (GetRaytracedLightAdaptiveStepping) is engine code: poe_screenspaceraycast stand-in.
// TODO(port): EnableFog (ENABLE_FOG macro) and WriteSubsurfacePos (SUBSURFACE_SHADOWS SurfaceData) are engine sinks;
// the subsurface shadow position and seed are written to new slots for the caller. ReadSubsurfaceLight /
// WriteSubsurfaceLight are the subsurface_light slot.
// TODO(port): ReadDispersedGBufferColor uses poe_computedispersedcolor, which skips PoE's depth-occlusion test
// (world_dir is unused by the PoE node too).
// GetFlowingWaterSurface.flow_field and GetLayeredFlowingWaterSubsurface.surface_world_velocity / noise_tex,
// SampleFlowMaterial2.seed and Lerp#0.alpha are unconnected (0). The FieldToTbnNormalYFix height output is unused.
// ConstantFloat2#5.y (80) also appears in unused_links with no destination; it is used as phase_wavelength.
void poeg_poolwater(vec3 world_pos, out mat3 tbn_basis, out vec4 albedo, out float glossiness, out vec3 specular_color,
		out vec3 subsurface, out vec3 translucency3, out vec3 world_normal, out vec3 indirect_color,
		out float ambient_occlusion, inout vec3 subsurface_light, out vec3 subsurface_world_pos,
		out float subsurface_seed, float time, vec3 camera_pos, mat4 view, mat4 proj, mat4 inv_proj,
		sampler2D depth_texture, sampler2D opaque_texture, vec2 pixel_pos, vec3 model_origin,
		vec3 specific_object_pos, float tl_ripple_phase, float tl_radial_velocity, float tl_tangent_velocity,
		float tl_ripple_speed_multi, float tl_ripple_long,
		float subsurface_shadow_dist, sampler2D layer1_color, sampler2D layer1_normal_gloss, sampler2D water_normal,
		sampler2D noise, float world_to_normal_uv, float surface_height_mult, float wave_height_multi,
		float refraction_index, bool use_fake_refraction, vec4 absorb, vec4 albedo_color, vec4 layer_heights,
		sampler2D water_caustics) {
	// UVSetup: CustomDepthTest discards pixels behind the scene depth (PoE: proj z > depth; reversed-Z here).
#ifndef POE_PARTICLES
	vec3 cdt = poe_project3(proj, view, world_pos);
	if (cdt.z < texture(depth_texture, cdt.xy).r) {
		discard;
	}
#endif
	tbn_basis = poe_getworldtbn(); // WorldPos <- InputWorldPos (unchanged)
	vec3 view_dir = poe_viewdir(camera_pos, world_pos);
	vec2 planar = world_pos.xy; // Add3#3 (b unconnected)
	// Texturing
	vec2 d0 = planar - model_origin.xy; // Subtract2#0
	vec2 flow_base = d0 * tl_radial_velocity + vec2(d0.y, -d0.x) * tl_tangent_velocity; // Add2#0
	vec4 fcol;
	vec3 fn;
	float fao;
	float fgloss;
	poe_sampleflowmaterial2(layer1_color, layer1_normal_gloss, planar * 0.004999999888241291, time * 0.5, 0.0,
			flow_base * 0.004999999888241291 / 0.5, fcol, fn, fao, fgloss);
	vec3 wn0 = poe_getflowingwatersurface(water_normal, noise, planar, world_to_normal_uv, surface_height_mult,
			vec3(0.0), vec3(0.0), time);
	vec3 wn1 = poe_getgroundtbn() * fn; // Transform#0
	vec3 n01 = poe_combinegroundnormals(wn0, wn1, 1.0, 1.0); // PoE: ConstantFloat2 1,1
	float wave_fade = 1.0 - tl_ripple_phase; // OneMinus#5
	vec2 ripple_speed = vec2(400.0, 600.0) * tl_ripple_speed_multi; // Multiply2#7: x group, y phase
	vec3 ripple = poe_waterfieldripple(planar, specific_object_pos.xy, mix(100.0, 200.0, tl_ripple_long), 80.0,
			ripple_speed.x, ripple_speed.y, tl_ripple_phase) * wave_fade;
	float ripple_height;
	vec3 wn2 = poe_getgroundtbn() * poe_fieldtotbnnormalyfix(ripple, wave_height_multi * wave_fade, ripple_height);
	vec3 surface_normal = normalize(poe_combinegroundnormals(n01, wn2, 1.0, 1.0)); // Normalize3#0
	vec3 rdir = mix(poe_refractiondir(view_dir, surface_normal, refraction_index),
			poe_refractiondirfake(view_dir, surface_normal, vec3(0.0, 0.0, -1.0), refraction_index),
			use_fake_refraction ? 1.0 : 0.0); // Lerp3#0
	vec3 hit = poe_screenspaceraycast(depth_texture, view, proj, inv_proj, world_pos, rdir);
	vec3 intrinsic;
	vec3 absorb_m;
	vec3 transl;
	poe_getlayeredflowingwatersubsurface(layer1_color, world_pos, vec2(0.0), hit, absorb.xyz * absorb.w,
			albedo_color.xyz * albedo_color.w, layer_heights, time, intrinsic, absorb_m, transl);
	float layer_clear = 1.0 - fcol.w; // OneMinus#3
	albedo = vec4(fcol.xyz, 1.0); // One
	glossiness = 1.0 - fgloss;
	specular_color = vec3(0.03999999910593033);
	subsurface = intrinsic * layer_clear;
	translucency3 = transl;
	indirect_color = vec3(0.0); // Texturing: IndirectColor.xyz <- InputIndirectColor (Godot has none to pass)
	ambient_occlusion = fao; // Texturing: IndirectColor.w <- SampleFlowMaterial2.ao
	// PreLighting
	world_normal = surface_normal;
	// Lighting_Calc: IndirectColor = (Zero, One) overrides the Texturing write.
	indirect_color = vec3(0.0);
	ambient_occlusion = 1.0;
	// CustomLighting: EnableFog + WriteSubsurfacePos, then ReadSubsurfaceLight + ... -> WriteSubsurfaceLight
	subsurface_world_pos = view_dir * mix(subsurface_shadow_dist, 5.0, 0.0) + world_pos; // Lerp#0 alpha unconnected
	subsurface_seed = poe_bayer16(uvec2(pixel_pos)); // ReadBayerNoise
	float caustic_phase = texture(noise, (world_pos * 0.00019999999494757503).xy).w * 5.0 + time * 0.30000001192092896;
	vec4 caustic = poe_sampleflowtexture2(water_caustics, hit.xy * 0.0020000000949949026,
			flow_base * 0.0020000000949949026 / 0.30000001192092896, caustic_phase);
	float depth_blend = clamp(dot(hit - world_pos, vec3(0.0, 0.0, 1.0)) * 0.009999999776482582, 0.0, 1.0);
	float caustic_mult = mix(1.0, poe_fit(caustic.x, 0.0, 1.0, 0.800000011920929, 5.0), depth_blend);
	vec3 dispersed = poe_computedispersedcolor(opaque_texture, proj, view, world_pos, hit, 0.10000000149011612);
	subsurface_light = subsurface_light + (absorb_m * layer_clear) * (dispersed * caustic_mult);
}

// ================================================================ 33
// @graph   metadata/effects/spells/monsters_effects/act4_four/siren/graphs/water_dump_01/diffusiverefraction.fxgraph
// @stage   VertexInit WorldTransform Texturing_Final PreLighting CustomLighting
// @slot    in vtx_color VertexColor
// @slot    inout albedo AlbedoColor
// @slot    in world_pos WorldPosition
// @slot    in uv UV
// @slot    in tbn_normal Normal
// @slot    in glossiness Glossiness
// @slot    out subsurface SubsurfaceColor
// @slot    out translucency3 Translucency3
// @slot    inout front_scattering FrontScattering
// @slot    inout subsurface_light SubsurfaceLight
// @engine  tbn_basis TbnBasis
// @engine  camera_pos CameraPosition
// @engine  model_scale ModelScale
// @engine  depth_texture SceneDepth
// @engine  proj Projection
// @engine  view View
// @engine  inv_proj InvProjection
// @engine  opaque_texture OpaqueColor
// @engine  pixel_pos PixelPos
// @engine  timeline TimelineFloat
// @param   depth_from_thickness curve 0,0,1,1;1,1,1,1 "Depth from Thickness"
// @texture thickness_map filter_linear_mipmap,repeat_enable "Thickness map"
// @param   thickness_depth float 0.25999999046325684 "Thickness Depth"
// @param   thickness_from_front_scattering bool false "Thickness from FrontScattering"
// @param   diffusion_from_depth vec2 0.20000000298023224,1.0 "Diffusion from Depth"
// @param   intrinsic_color vec4 0.0044128745794296265,0.0044128745794296265,0.010308654978871346,1.0 "Intrinsic Color"
// @param   absorb_color vec4 2.5,0.9750000238418579,0.7250000238418579,1.7450000047683716 "Absorb Color"
// @param   refraction_dist float 20.0 "Refraction Dist"
// @param   diffusion_from_roughness curve 0,0,1,1;1,1,1,1 "Diffusion from Roughness"
// @param   diffusion_from_thickness curve 0,0,1,1;1,1,1,1 "Diffusion from Thickness"
// @param   diffusion_iterations int 10 "Diffusion Iterations"
// @param   diffusion_from_depth_scale float 0.30000001192092896 "Diffusion from Depth"
// @status  unverified
// diffusiverefraction variant driven by the WO_CoreBrightness timeline (TimelineFloat): absorb x fit(t, 2..3) and
// the depth factor x fit(t, Diffusion from Depth). Vertex/WorldTransform/UV/TbnNormal/Glossiness/TbnBasis/WorldPos
// writes are pass-throughs. Dangling roots: MultiplyConst#0 (exposed "Diffusion from Depth" 0.3 on
// DepthDistance; param kept, unused) and ConstantFloat#12 (1.0). Absorb Color.w is not used (unused_links).
void poeg_diffusiverefraction_water_dump_01(vec4 vtx_color, inout vec4 albedo, vec3 world_pos, vec2 uv,
		vec3 tbn_normal, float glossiness, out vec3 subsurface, out vec3 translucency3, inout float front_scattering,
		inout vec3 subsurface_light, mat3 tbn_basis, vec3 camera_pos, vec3 model_scale, sampler2D depth_texture,
		mat4 proj, mat4 view, mat4 inv_proj, sampler2D opaque_texture, vec2 pixel_pos, float timeline,
		sampler2D depth_from_thickness, sampler2D thickness_map, float thickness_depth,
		bool thickness_from_front_scattering, vec2 diffusion_from_depth, vec4 intrinsic_color, vec4 absorb_color,
		float refraction_dist, sampler2D diffusion_from_roughness, sampler2D diffusion_from_thickness,
		int diffusion_iterations, float diffusion_from_depth_scale) {
	// Texturing_Final
	float a_in = albedo.w;
	albedo = vec4(albedo.xyz, vtx_color.w);
	// PreLighting
	vec3 rdir = poe_refractiondir(poe_viewdir(camera_pos, world_pos), tbn_basis * tbn_normal, 1.2999999523162842);
	vec2 suv = poe_subsurfaceuv(uv, tbn_basis, rdir, thickness_depth * 0.10000000149011612);
	float thick = mix(texture(thickness_map, suv).x, front_scattering, float(thickness_from_front_scattering));
	float depth_c = poe_curvetex(depth_from_thickness, poe_sat(thick));
	float dd = poe_depthdistance(depth_texture, proj, view, inv_proj, world_pos);
#ifndef POE_PARTICLES
	if (dd < 0.0) discard; // PoE DepthDistance discards pixels behind the scene
#endif
	float dd_scaled = dd * diffusion_from_depth_scale; // MultiplyConst#0: dangling in PoE (result unused)
	float scale_x = model_scale.x; // ModelTransformDecompose.scale.x (no Abs in this graph)
	float depth_sat = poe_sat((dd * poe_fit(timeline, 0.0, 1.0, diffusion_from_depth.x, diffusion_from_depth.y)
			* 0.10000000149011612) / scale_x);
	vec3 absorb_mult;
	vec3 transl;
	vec3 intrinsic = poe_getsinglescatteredlight(depth_c * depth_sat, 2.0, intrinsic_color.xyz * intrinsic_color.w,
			absorb_color.xyz * poe_fit(timeline, 0.0, 1.0, 2.0, 3.0), absorb_mult, transl);
	subsurface = (1.0 - a_in) * intrinsic;
	translucency3 = transl;
	front_scattering = 1.0; // One
	// CustomLighting: ReadSubsurfaceLight + ... -> WriteSubsurfaceLight
	float blur = poe_sat((poe_curvetex(diffusion_from_roughness, poe_sat(1.0 - glossiness))
			+ poe_curvetex(diffusion_from_thickness, poe_sat(thick))) * depth_sat);
	vec3 dst = world_pos + depth_c * (scale_x * (refraction_dist * rdir));
	vec3 dc = poe_readdiffusedgbuffercolor(opaque_texture, proj, view, pixel_pos, world_pos, dst, 0.0, blur,
			diffusion_iterations); // PoE: ConstantFloat#1 dispersion = 0
	subsurface_light += ((1.0 - a_in) * dc) * absorb_mult;
}

#endif // POEG_LATE_01_INC
