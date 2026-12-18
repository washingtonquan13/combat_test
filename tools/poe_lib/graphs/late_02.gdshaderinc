// PoE graph port: late_02 (20 graphs: material base graphs (dielectric / metal / spec-gloss, bent-normal variants,
// anisotropic), detail normal, glow / subsurface / translucency adds, refraction graphs, vertex colour and tweak
// utilities, one legacy trail motion-blur postfx).
// PoE space (cm, Z up). Callers convert. Every graph unverified.
// Lighting-model / blend-mode overrides in the .fxgraph header (overriden_lighting_model, overriden_blend_mode)
// have no registry key; they are recorded as `// PoE header:` comments above each function.
// DynamicFloat entity_glowmap_CTRLs (driver-set, default 0) is an ordinary float @param at its node position.
// Node-level custom parameters on nodes with several uniforms (Muddle "Muddle_Phase", RemapHue
// "SpecularFromAlbedo") are exposed as one @param per uniform, labelled "<PoE name> <uniform label>".
#ifndef POEG_LATE_02_INC
#define POEG_LATE_02_INC

#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ------------------------------------------------------------------ helper nodes

#ifndef POE_NODE_SAMPLESPLINE5
#define POE_NODE_SAMPLESPLINE5
float poe_samplespline5(sampler2D track, float variance, float t, float random_seed) {
	return poe_curvetex(track, clamp(t, 0.0, 1.0)) + (random_seed - 0.5) * 2.0 * variance;
}
#endif

#ifndef POE_NODE_GETREFRACTEDDIR
#define POE_NODE_GETREFRACTEDDIR
// PoE GetRefractedDir(ray_dir, normal, n1, n2): Snell refraction, returns ray_dir on total internal reflection.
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

#ifndef POE_NODE_READDISPERSEDGBUFFERCOLOR
#define POE_NODE_READDISPERSEDGBUFFERCOLOR
// PoE ReadDispersedGBufferColor = ComputeDispersedColor (water.ffx) on the opaque colour buffer (screen_tex).
vec3 poe_readdispersedgbuffercolor(sampler2D screen_tex, sampler2D dtex, mat4 view, mat4 proj, mat4 inv_proj,
		vec3 world_start_pos, vec3 world_dst_pos, vec3 world_dir, float dispersion) {
	vec3 vs = (view * vec4(world_start_pos, 1.0)).xyz;
	vec3 vdst = (view * vec4(world_dst_pos, 1.0)).xyz;
	vec3 vdir = (view * vec4(world_dir, 0.0)).xyz;
	vec2 end_s = poe_project(proj, vdst);
	vec2 start_s = poe_project(proj, vs);
	vec2 shift = (start_s - end_s) * dispersion;
	float l = length(shift);
	shift *= min(l, 0.003) / (l + 1e-7);
	vec3 unshifted = textureLod(screen_tex, end_s, 0.0).rgb;
	vec2 rs = end_s + shift * 2.0;
	vec3 rc = textureLod(screen_tex, rs, 0.0).rgb;
	vec4 rp = inv_proj * vec4(rs * 2.0 - 1.0, texture(dtex, rs).r, 1.0);
	rc = dot(rp.xyz / rp.w - vs, vdir) > 0.0 ? rc : unshifted;
	vec2 gs = end_s + shift;
	vec3 gc = textureLod(screen_tex, gs, 0.0).rgb;
	vec4 gp = inv_proj * vec4(gs * 2.0 - 1.0, texture(dtex, gs).r, 1.0);
	gc = dot(gp.xyz / gp.w - vs, vdir) > 0.0 ? gc : unshifted;
	return vec3(1.0, 0.0, 0.0) * rc + vec3(0.0, 1.0, 0.0) * gc + vec3(0.0, 0.0, 1.0) * unshifted;
}
#endif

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

#ifndef POE_NODE_FIXMODELTBN
#define POE_NODE_FIXMODELTBN
// PoE FixModelTBN: model TBN axes rescaled by the screen-space tangent frame (GetScreenspaceTangentFrame =
// Inverse2x2(d(uv)/ds) * d(pos)/ds), binormal flipped. Columns = PoE rows.
mat3 poe_fixmodeltbn(mat3 model_tbn_basis, vec3 world_pos, vec2 uv) {
#ifndef POE_PARTICLES
	vec3 dpx = dFdx(world_pos);
	vec3 dpy = dFdy(world_pos);
	vec2 duvx = dFdx(uv);
	vec2 duvy = dFdy(uv);
	float det = duvx.x * duvy.y - duvx.y * duvy.x;
	det = abs(det) > 0.0 ? det : 1e-7;
	vec3 t = (duvy.y * dpx - duvx.y * dpy) / det;
	vec3 b = (-duvy.x * dpx + duvx.x * dpy) / det;
	return mat3(normalize(model_tbn_basis[0]) * length(t), normalize(-model_tbn_basis[1]) * length(b), model_tbn_basis[2]);
#else
	// TODO(port): no screen derivatives in particle shaders; axis lengths not rescaled.
	return mat3(normalize(model_tbn_basis[0]), normalize(-model_tbn_basis[1]), model_tbn_basis[2]);
#endif
}
#endif

#ifndef POE_NODE_FIXNORMALTBN
#define POE_NODE_FIXNORMALTBN
// PoE FixNormalTBN: binormal flipped ("y is flipped"). Columns = PoE rows.
mat3 poe_fixnormaltbn(mat3 normal_tbn_basis) {
	return mat3(normal_tbn_basis[0], -normal_tbn_basis[1], normal_tbn_basis[2]);
}
#endif

#ifndef POE_NODE_INVERSE3X3
#define POE_NODE_INVERSE3X3
// PoE Inverse3x3 (matrix_operations): inverse with a 1e-7 determinant guard (GLSL inverse() is undefined
// for a singular matrix). Same formula transposed into GLSL column layout gives the inverse of the GLSL matrix.
mat3 poe_inverse3x3(mat3 m) {
	float det = m[0][0] * (m[1][1] * m[2][2] - m[2][1] * m[1][2]) - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0]) + m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0]);
	float invdet = 1.0 / (abs(det) > 0.0 ? det : 1e-7);
	mat3 res;
	res[0][0] = (m[1][1] * m[2][2] - m[2][1] * m[1][2]) * invdet;
	res[0][1] = (m[0][2] * m[2][1] - m[0][1] * m[2][2]) * invdet;
	res[0][2] = (m[0][1] * m[1][2] - m[0][2] * m[1][1]) * invdet;
	res[1][0] = (m[1][2] * m[2][0] - m[1][0] * m[2][2]) * invdet;
	res[1][1] = (m[0][0] * m[2][2] - m[0][2] * m[2][0]) * invdet;
	res[1][2] = (m[1][0] * m[0][2] - m[0][0] * m[1][2]) * invdet;
	res[2][0] = (m[1][0] * m[2][1] - m[2][0] * m[1][1]) * invdet;
	res[2][1] = (m[2][0] * m[0][1] - m[0][0] * m[2][1]) * invdet;
	res[2][2] = (m[0][0] * m[1][1] - m[1][0] * m[0][1]) * invdet;
	return res;
}
#endif

#ifndef POE_NODE_SUBSURFACEGLOW
#define POE_NODE_SUBSURFACEGLOW
// PoE SubsurfaceGlow: refract the view ray at the outer surface, walk glow_depth into the uv plane (3 dispersed taps
// of glow_tex), then closed-form absorption along the path. HLSL mul(v, Inverse3x3(tbn)) -> poe_inverse3x3(tbn) * v.
vec3 poe_subsurfaceglow(sampler2D glow_tex, vec3 camera_pos, vec3 world_pos, vec2 uv, vec3 outer_world_normal,
		vec3 inner_world_normal, vec3 diffuse_color, float absorb, float refraction_index, vec3 glow_color,
		float glow_depth, float dispersion, mat3 tbn_basis) {
	mat3 world_to_uv = poe_inverse3x3(tbn_basis);
	vec3 world_ray_dir = normalize(world_pos - camera_pos);
	vec3 refracted_world_dir = poe_getrefracteddir(world_ray_dir, outer_world_normal, 1.0, refraction_index);
	vec3 refracted_uv_dir = world_to_uv * refracted_world_dir;
	float cos_ang = abs(dot(refracted_world_dir, inner_world_normal)) + 1e-5;
	float path_length = glow_depth / (abs(cos_ang) + 1e-7);
	float uv_ray_depth = glow_depth / (abs(cos_ang) + 1e-7);
	vec2 inner_uv_delta = refracted_uv_dir.xy * uv_ray_depth;
	vec3 res_glow_color = vec3(0.0);
	res_glow_color += texture(glow_tex, uv + inner_uv_delta * 1.0).rgb * glow_color * vec3(1.0, 0.0, 0.0);
	res_glow_color += texture(glow_tex, uv + inner_uv_delta * (1.0 + dispersion)).rgb * glow_color * vec3(0.0, 1.0, 0.0);
	res_glow_color += texture(glow_tex, uv + inner_uv_delta * (1.0 + 2.0 * dispersion)).rgb * glow_color * vec3(0.0, 0.0, 1.0);
	vec3 emission = vec3(0.0);
	float total_absorb = 1.0;
	float a = (cos_ang - 1.0) * absorb;
	float b = -path_length * cos_ang * absorb;
	emission += clamp(absorb / a * (exp(a * path_length + b) - exp(b)) * diffuse_color * res_glow_color, 0.0, 1.0);
	total_absorb *= exp(-path_length * absorb);
	emission += clamp(total_absorb * res_glow_color, 0.0, 1.0);
	return emission;
}
#endif

#ifndef POE_NODE_SUBSURFACEREFRACTION
#define POE_NODE_SUBSURFACEREFRACTION
// PoE SubsurfaceRefraction: refracted (n = 1.33) view ray into the uv plane at subsurface_depth, 3 dispersed LOD taps
// of subsurface_tex, scattering lookup (x = |cos|, y = relative free run) gives average scatter count (r) and
// relative path (g). Outputs subsurface colour and glow emission.
void poe_subsurfacerefraction(sampler2D subsurface_tex, sampler2D scatter_lookup_tex, vec3 camera_pos, vec3 world_pos,
		vec2 uv, vec3 world_normal, vec4 scatter_color, vec4 mult_color, float subsurface_depth,
		vec3 subsurface_glow_mult, float dispersion, float blurriness, float cloudiness, mat3 tbn_basis,
		out vec3 subsurface_color, out vec3 emission) {
	float refraction_index = 1.33; // PoE: constant in the node
	mat3 world_to_uv = poe_inverse3x3(tbn_basis);
	vec3 world_ray_dir = normalize(world_pos - camera_pos);
	vec3 refracted_world_dir = poe_getrefracteddir(world_ray_dir, world_normal, 1.0, refraction_index);
	vec3 refracted_uv_dir = world_to_uv * refracted_world_dir;
	float cos_ang = abs(dot(refracted_world_dir, world_normal)) + 1e-5;
	float uv_ray_depth = subsurface_depth / abs(cos_ang);
	vec2 inner_uv_delta = refracted_uv_dir.xy * uv_ray_depth;
	float free_run_dist = 1.0 / (scatter_color.a + 1e-7);
	float subsurface_dist = subsurface_depth / abs(cos_ang);
	vec2 lookup_coord;
	lookup_coord.x = abs(dot(refracted_world_dir, world_normal));
	float rel_free_run_dist = free_run_dist / subsurface_depth;
	lookup_coord.y = clamp(1.0 / (rel_free_run_dist + 1.0), 0.0, 1.0);
	vec4 lookup_sample = textureLod(scatter_lookup_tex, lookup_coord, 0.0);
	float avg_scatter = lookup_sample.r;
	float rel_avg_path = lookup_sample.g;
	float avg_path = subsurface_depth * rel_avg_path;
	float lod = avg_scatter * blurriness;
	vec3 dispersed_color = vec3(0.0);
	dispersed_color += textureLod(subsurface_tex, uv + inner_uv_delta * 1.0, lod).rgb * vec3(1.0, 0.0, 0.0);
	dispersed_color += textureLod(subsurface_tex, uv + inner_uv_delta * (1.0 + dispersion), lod).rgb * vec3(0.0, 1.0, 0.0);
	dispersed_color += textureLod(subsurface_tex, uv + inner_uv_delta * (1.0 + 2.0 * dispersion), lod).rgb * vec3(0.0, 0.0, 1.0);
	float emission_mult_ratio = exp(-subsurface_dist * mult_color.a);
	float subsurface_mult_ratio = exp(-avg_path * mult_color.a);
	vec3 emission_mult = mix(mult_color.rgb, vec3(1.0), emission_mult_ratio); // PoE: computed and unused in the node
	vec3 subsurface_mult = mix(mult_color.rgb, vec3(1.0), subsurface_mult_ratio);
	float p = avg_scatter;
	vec3 refracted_color = mix(vec3(1.0), dispersed_color, 1.0 / (1.0 + cloudiness * avg_scatter));
	emission = pow(scatter_color.rgb, vec3(p)) * refracted_color * subsurface_mult * subsurface_glow_mult;
	subsurface_color = pow(scatter_color.rgb, vec3(p)) * refracted_color * subsurface_mult;
}
#endif

#ifndef POE_NODE_FRESNELVDOTH
#define POE_NODE_FRESNELVDOTH
// PoE Fresnel(VdotH) (lighting.ffx): exp2((-5.55473 VdotH - 6.98316) VdotH).
float poe_fresnelvdoth(float vdoth) {
	return exp2((-5.55473 * vdoth - 6.98316) * vdoth);
}
#endif

#ifndef POE_NODE_APPLYTONEMAPPING
#define POE_NODE_APPLYTONEMAPPING
// PoE ApplyToneMapping (lighting.ffx tone_mapping): exposure > 1 -> 1 - exp(-c exposure), else unchanged.
vec3 poe_applytonemapping(vec3 linear_color, float exposure) {
	return exposure > 1.0 ? (1.0 - exp(-linear_color * exposure)) : linear_color;
}
#endif

// ------------------------------------------------------------------ legacy trail postfx

// @graph   metadata/legacy/graphs/09_02_2024/postfx_trailphase_blur.fxgraph
// @stage   PixelInit UVSetup PixelOutput Texturing_Final
// @slot    inout world_pos WorldPosition
// @slot    inout tbn_basis TbnBasis
// @slot    inout albedo AlbedoColor
// @slot    inout connection_pixel ConnectionPixel
// @slot    out pixel_color PixelColor
// @engine  trail_phase TrailPhase
// @engine  node_id_hash NodeIDHash
// @engine  random_seed RandomSeed
// @engine  camera_pos CameraPosition
// @engine  screen_texture ScreenTexture
// @engine  view View
// @engine  proj Projection
// @engine  viewport_size ViewportSize
// @param   blur_intensity vec3 10.0,0.0,0.0 "Blur Intensity ( XYZ )"
// @param   blur_phase curve 0,1,0,-1;1,0,-1,0 "Blur Phase"
// @param   iteration_count int 3 "Iteration Count"
// @header  lighting=disabled
// @status  unverified
// PoE header: legacy graph ("do not use or copy"); overriden_blend_mode GBufferSurfaces; shader_group Trail, TrailUVs.
// TrailPhase / WorldPos / TbnBasis / AlbedoColor slot nodes pass their inputs through. Both NodeIDHash nodes
// (#1 -> hash.x, #0 -> hash.y) read the same engine value. Iteration Count range 1..10.
// OutPixelColor's connection output is 0; ConnectionPixel = InputConnectionPixel + 0.
// DisableGINormalOutput node: macro flag, no code here.
void poeg_postfx_trailphase_blur_legacy_09_02_2024(inout vec3 world_pos, inout mat3 tbn_basis, inout vec4 albedo,
		inout float connection_pixel, out vec4 pixel_color, float trail_phase, float node_id_hash, float random_seed,
		vec3 camera_pos, sampler2D screen_texture, mat4 view, mat4 proj, vec2 viewport_size, vec3 blur_intensity,
		sampler2D blur_phase, int iteration_count) {
	vec3 blur_dir = clamp(albedo.w, 0.0, 1.0) * (tbn_basis * blur_intensity); // PoE: Transform mul(v, tbn)
	vec3 h = poe_hs(vec3(node_id_hash, node_id_hash, random_seed));
	float phase = clamp(poe_samplespline5(blur_phase, 0.0 /* PoE: variance 0 */, trail_phase, h.y), 0.0, 1.0);
	vec3 blur_vec = blur_dir * phase; // PoE: Dummy pass-through
	vec3 blur = poe_worldspacemotionblur(screen_texture, view, proj, viewport_size, camera_pos, world_pos, blur_vec, iteration_count);
	pixel_color = vec4(blur, 1.0);
	connection_pixel = connection_pixel + 0.0; // PoE: OutPixelColor.connection
}

// ------------------------------------------------------------------ material base graphs

// @graph   metadata/materials/anisotropicspecgloss.fxgraph
// @stage   Texturing_Init
// @slot    in uv UV
// @slot    out albedo AlbedoColor
// @slot    out tbn_normal TbnNormal
// @slot    out fiber_dir TbnFiberDir
// @slot    out fiber_roughness FiberRoughness
// @slot    out tangent_roughness TangentRoughness
// @slot    out specular_color SpecularColor
// @slot    inout indirect IndirectColor
// @texture albedo_transparency_tex source_color,filter_linear_mipmap,repeat_enable "AlbedoTransparency_TEX"
// @texture normal_ao_gloss_tex filter_linear_mipmap,repeat_enable "NormalAOGloss_TEX"
// @texture anisotropic_tex filter_linear_mipmap,repeat_enable "Anisotropic_TEX"
// @param   roughness_fibre_mult1 float 0.25 "RoughnessFibre_MULT1"
// @param   use_constant_rough_fibre float 1.0 "UseConstant_RoughFibre"
// @param   use_gloss bool false "use gloss"
// @param   roughness_tangent_mult1 float 0.75 "RoughnessTangent_MULT1"
// @param   use_constant_rough_tangent float 1.0 "UseConstant_RoughTangent"
// @texture specular_colour_tex source_color,filter_linear_mipmap,repeat_enable "SpecularColour_TEX"
// @status  unverified
// PoE header: overriden_lighting_model Anisotropy.
// Faithful to the graph: the "use gloss" lerp is mix(normal.w, 1 - float(use_gloss), float(use_gloss)) (OneMinus is
// on the bool, not on the gloss channel). Anisotropic_TEX rgb = (x, y, w) through RGBToTbn (2v - 1).
void poeg_anisotropicspecgloss(in vec2 uv, out vec4 albedo, out vec3 tbn_normal, out vec2 fiber_dir,
		out float fiber_roughness, out float tangent_roughness, out vec3 specular_color, inout vec4 indirect,
		sampler2D albedo_transparency_tex, sampler2D normal_ao_gloss_tex, sampler2D anisotropic_tex,
		float roughness_fibre_mult1, float use_constant_rough_fibre, bool use_gloss, float roughness_tangent_mult1,
		float use_constant_rough_tangent, sampler2D specular_colour_tex) {
	albedo = texture(albedo_transparency_tex, uv);
	vec4 n = texture(normal_ao_gloss_tex, uv);
	tbn_normal = poe_normaltextotbn(n.x, n.y, 1.0); // PoE: NormalTexToTbn scale 1 (default)
	vec4 an = texture(anisotropic_tex, uv);
	vec3 av = 2.0 * vec3(an.x, an.y, an.w) - 1.0;
	float len = length(vec3(av.xy, 0.0)) + 1e-4; // PoE: AddConst 1e-4
	fiber_dir = vec2(av.x / len, av.y / len); // PoE: Divide2 (len > 0 always)
	float ug = use_gloss ? 1.0 : 0.0;
	float g = mix(n.w, 1.0 - ug, ug);
	fiber_roughness = mix(1.0 /* PoE: ConstantPixel 1 */, g, use_constant_rough_fibre) * roughness_fibre_mult1;
	tangent_roughness = mix(1.0 /* PoE: ConstantPixel 1 */, n.w, use_constant_rough_tangent) * roughness_tangent_mult1;
	specular_color = texture(specular_colour_tex, uv).rgb;
	indirect = vec4(indirect.xyz, n.z);
}

// @graph   metadata/materials/detailmap/detailmap_normal.fxgraph
// @stage   Texturing
// @slot    inout uv UV
// @slot    inout uv2 UV2
// @slot    inout tbn_normal TbnNormal
// @texture detail_normal filter_linear_mipmap,repeat_enable "DetailNormal"
// @param   detail_normal_uv_channel bool false "DetailNormal_UVChannel"
// @param   scale_xy vec2 1.0,1.0 "ScaleXY"
// @param   scale float 1.0 "Scale"
// @param   normal_intensity float 1.0 "Normal_Intensity"
// @texture mask filter_linear_mipmap,repeat_enable "Mask"
// @param   mask_uv_channel bool false "Mask_UVChannel"
// @param   enable_mask bool false "Enable_Mask"
// @status  unverified
// PoE header: overriden_lighting_model SpecGlossPbrMaterial.
// UV / UV2 / TbnNormal pass through Dummy chains. UV channel bools: false = UV1, true = UV2.
// Normal_Intensity is NormalTexToTbn#1's scale. SelectFloat3: Enable_Mask ? lerp : combined.
void poeg_detailmap_normal(inout vec2 uv, inout vec2 uv2, inout vec3 tbn_normal, sampler2D detail_normal,
		bool detail_normal_uv_channel, vec2 scale_xy, float scale, float normal_intensity, sampler2D mask,
		bool mask_uv_channel, bool enable_mask) {
	vec3 base_n = tbn_normal;
	vec2 duv = (detail_normal_uv_channel ? uv2 : uv) * (scale_xy * scale);
	vec4 d = texture(detail_normal, duv);
	vec3 dn = poe_normaltextotbn(d.x, d.y, normal_intensity);
	vec3 comb = poe_combinetbnnormals(base_n, dn, 1.0, 1.0); // PoE: CombineTbnNormals scale1/scale2 1 (default)
	float m = texture(mask, mask_uv_channel ? uv2 : uv).x;
	tbn_normal = enable_mask ? mix(comb, base_n, m) : comb;
}

// @graph   metadata/materials/dielectricspecgloss.fxgraph
// @stage   Texturing_Init
// @slot    in uv UV
// @slot    out albedo AlbedoColor
// @slot    out tbn_normal TbnNormal
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @slot    inout indirect IndirectColor
// @texture albedo_transparency_tex source_color,filter_linear_mipmap,repeat_enable "AlbedoTransparency_TEX"
// @texture normal_gloss_ao_tex filter_linear_mipmap,repeat_enable "NormalGlossAO_TEX"
// @param   normal_g_flip bool false "Normal_G_Flip"
// @param   normal_intensity float 1.0 "Normal Intensity"
// @param   use_roughness bool false "UseRoughness"
// @status  unverified
// PoE header: overriden_lighting_model SpecGlossPbrMaterial. "Normal Intensity" is NormalTexToTbn's scale.
void poeg_dielectricspecgloss(in vec2 uv, out vec4 albedo, out vec3 tbn_normal, out float glossiness,
		out vec3 specular_color, inout vec4 indirect, sampler2D albedo_transparency_tex, sampler2D normal_gloss_ao_tex,
		bool normal_g_flip, float normal_intensity, bool use_roughness) {
	albedo = texture(albedo_transparency_tex, uv);
	vec4 n = texture(normal_gloss_ao_tex, uv);
	float y = mix(n.y, 1.0 - n.y, normal_g_flip ? 1.0 : 0.0);
	tbn_normal = poe_normaltextotbn(n.x, y, normal_intensity);
	glossiness = mix(n.w, 1.0 - n.w, use_roughness ? 1.0 : 0.0);
	specular_color = vec3(0.04); // PoE: ConstantPixel 0.04
	indirect = vec4(indirect.xyz, n.z);
}

// @graph   metadata/materials/dielectricspecglossbn.fxgraph
// @stage   Texturing_Init
// @slot    in uv UV
// @slot    inout tbn_basis TbnBasis
// @slot    out albedo AlbedoColor
// @slot    out tbn_normal TbnNormal
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @slot    inout indirect IndirectColor
// @slot    out bent_normal BentNormal
// @slot    out bent_sharpness BentNormalShadowSharpness
// @slot    out connection_pixel ConnectionPixel
// @texture normal_gloss_ao_tex filter_linear_mipmap,repeat_enable "NormalGlossAO_TEX"
// @param   occlusion_power float 2.0 "OcclusionPower"
// @param   normal_lod_value float 0.5 "NormalLOD_value"
// @param   sharpness float 2.0 "Sharpness"
// @texture albedo_transparency_tex source_color,filter_linear_mipmap,repeat_enable "AlbedoTransparency_TEX"
// @param   use_roughness bool false "UseRoughness"
// @status  unverified
// PoE header: overriden_lighting_model SpecGlossPbrMaterial. UseBentNormalContactShadows node: macro flag, no code.
// Bent normal = Power(ao, OcclusionPower) * Normalize3(tbn_basis * normal sampled at LOD NormalLOD_value * 4).
// ConnectionPixel = OutputBentNormal.connection + OutputBentNormalShadowSharpness.connection (both 0);
// InputConnectionPixel is in the graph unlinked.
void poeg_dielectricspecglossbn(in vec2 uv, inout mat3 tbn_basis, out vec4 albedo, out vec3 tbn_normal,
		out float glossiness, out vec3 specular_color, inout vec4 indirect, out vec3 bent_normal,
		out float bent_sharpness, out float connection_pixel, sampler2D normal_gloss_ao_tex, float occlusion_power,
		float normal_lod_value, float sharpness, sampler2D albedo_transparency_tex, bool use_roughness) {
	vec4 n = texture(normal_gloss_ao_tex, uv);
	vec4 nl = textureLod(normal_gloss_ao_tex, uv, normal_lod_value * 4.0); // PoE: MultiplyConst 4
	vec3 bn = tbn_basis * poe_normaltextotbn(nl.x, nl.y, 1.0);
	bent_normal = poe_power(n.z, occlusion_power) * (bn / (length(bn) + 1e-7));
	bent_sharpness = sharpness;
	connection_pixel = 0.0 + 0.0;
	albedo = texture(albedo_transparency_tex, uv);
	tbn_normal = poe_normaltextotbn(n.x, n.y, 1.0); // PoE: NormalTexToTbn scale 1 (default)
	glossiness = mix(n.w, 1.0 - n.w, use_roughness ? 1.0 : 0.0);
	specular_color = vec3(0.04); // PoE: ConstantPixel 0.04
	indirect = vec4(indirect.xyz, n.z);
}

// @graph   metadata/materials/glowadd.fxgraph
// @stage   Texturing_Init
// @slot    in uv UV
// @slot    inout emissive EmissiveColor
// @texture glow_tex source_color,filter_linear_mipmap,repeat_enable "Glow_TEX"
// @param   entity_glowmap_ctrls float 0.0 "entity_glowmap_CTRLs"
// @param   glow_mult3 color3 1.0,1.0,1.0 "Glow_MULT3"
// @param   glow_mult1 float 1.0 "Glow_MULT1"
// @status  unverified
// Glow_TEX default file Orange_glow_DXT5.dds (not copied).
void poeg_glowadd(in vec2 uv, inout vec3 emissive, sampler2D glow_tex, float entity_glowmap_ctrls, vec3 glow_mult3,
		float glow_mult1) {
	vec3 g = texture(glow_tex, uv).rgb;
	emissive = emissive + g * (1.0 - entity_glowmap_ctrls) * glow_mult3 * glow_mult1;
}

// @graph   metadata/materials/metalrough.fxgraph
// @stage   Texturing_Init
// @slot    in uv UV
// @slot    out albedo AlbedoColor
// @slot    out tbn_normal TbnNormal
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @slot    inout indirect IndirectColor
// @texture albedo_transparency_tex source_color,filter_linear_mipmap,repeat_enable "AlbedoTransparency_TEX"
// @texture specular_mask_tex filter_linear_mipmap,repeat_enable "SpecularMask_TEX"
// @texture normal_gloss_ao_tex filter_linear_mipmap,repeat_enable "NormalGlossAO_TEX"
// @param   uses_gloss bool false "UsesGloss"
// @status  unverified
// PoE header: overriden_lighting_model SpecGlossPbrMaterial. Metal mask = SpecularMask_TEX.x: albedo lerps to
// ConstantPixel#0 (default 0), specular lerps 0.04 -> albedo.
void poeg_metalrough(in vec2 uv, out vec4 albedo, out vec3 tbn_normal, out float glossiness, out vec3 specular_color,
		inout vec4 indirect, sampler2D albedo_transparency_tex, sampler2D specular_mask_tex,
		sampler2D normal_gloss_ao_tex, bool uses_gloss) {
	vec4 a = texture(albedo_transparency_tex, uv);
	float metal = texture(specular_mask_tex, uv).x;
	albedo = vec4(poe_sat3(mix(a.xyz, vec3(0.0) /* PoE: ConstantPixel#0 0 */, metal)), a.w);
	vec4 n = texture(normal_gloss_ao_tex, uv);
	tbn_normal = poe_normaltextotbn(n.x, n.y, 1.0); // PoE: NormalTexToTbn scale 1 (default)
	glossiness = mix(1.0 - n.w, n.w, uses_gloss ? 1.0 : 0.0);
	specular_color = poe_sat3(mix(vec3(0.04) /* PoE: ConstantPixel#17 */, a.xyz, metal));
	indirect = vec4(indirect.xyz, n.z);
}

// @graph   metadata/materials/metalroughbn.fxgraph
// @stage   Texturing_Init
// @slot    in uv UV
// @slot    inout tbn_basis TbnBasis
// @slot    out albedo AlbedoColor
// @slot    out tbn_normal TbnNormal
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @slot    inout indirect IndirectColor
// @slot    out bent_normal BentNormal
// @slot    out bent_sharpness BentNormalShadowSharpness
// @slot    out connection_pixel ConnectionPixel
// @param   sharpness float 2.0 "Sharpness"
// @param   normal_lod_value float 0.5 "NormalLOD_value"
// @texture normal_gloss_ao_tex filter_linear_mipmap,repeat_enable "NormalGlossAO_TEX"
// @param   occlusion_power float 2.0 "OcclusionPower"
// @texture metal_tex filter_linear_mipmap,repeat_enable "Metal_TEX"
// @texture albedo_transparency_tex source_color,filter_linear_mipmap,repeat_enable "AlbedoTransparency_TEX"
// @param   uses_gloss bool false "UsesGloss"
// @status  unverified
// PoE header: overriden_lighting_model SpecGlossPbrMaterial. UseBentNormalContactShadows and
// UseBentNormalSpecularOcclusion nodes: macro flags, no code. InputConnectionPixel is in the graph unlinked.
void poeg_metalroughbn(in vec2 uv, inout mat3 tbn_basis, out vec4 albedo, out vec3 tbn_normal, out float glossiness,
		out vec3 specular_color, inout vec4 indirect, out vec3 bent_normal, out float bent_sharpness,
		out float connection_pixel, float sharpness, float normal_lod_value, sampler2D normal_gloss_ao_tex,
		float occlusion_power, sampler2D metal_tex, sampler2D albedo_transparency_tex, bool uses_gloss) {
	bent_sharpness = sharpness;
	vec4 nl = textureLod(normal_gloss_ao_tex, uv, normal_lod_value * 4.0); // PoE: MultiplyConst 4
	vec3 bn = tbn_basis * poe_normaltextotbn(nl.x, nl.y, 1.0);
	vec4 n = texture(normal_gloss_ao_tex, uv);
	bent_normal = poe_power(n.z, occlusion_power) * (bn / (length(bn) + 1e-7));
	connection_pixel = 0.0 + 0.0;
	float metal = texture(metal_tex, uv).x;
	vec4 a = texture(albedo_transparency_tex, uv);
	albedo = vec4(poe_sat3(mix(a.xyz, vec3(0.0) /* PoE: ConstantPixel#0 0 */, metal)), a.w);
	tbn_normal = poe_normaltextotbn(n.x, n.y, 1.0); // PoE: NormalTexToTbn scale 1 (default)
	glossiness = mix(1.0 - n.w, n.w, uses_gloss ? 1.0 : 0.0);
	specular_color = poe_sat3(mix(vec3(0.04) /* PoE: ConstantPixel#17 */, a.xyz, metal));
	indirect = vec4(indirect.xyz, n.z);
}

// ------------------------------------------------------------------ refraction graphs

// @graph   metadata/materials/refractionglowmask.fxgraph
// @stage   PreLighting Texturing_Final Texturing
// @slot    inout world_pos WorldPosition
// @slot    inout uv UV
// @slot    inout albedo AlbedoColor
// @slot    inout tbn_basis TbnBasis
// @slot    inout world_normal WorldNormal
// @slot    inout emissive EmissiveColor
// @engine  camera_pos CameraPosition
// @engine  time Time
// @texture glow_mask filter_linear_mipmap,repeat_enable "Glow_MASK"
// @param   muddle_uv_scale vec2 2.0,2.0 "Muddle_Phase U_Scale V_Scale"
// @param   muddle_freq float 30.0 "Muddle_Phase Frequency"
// @param   muddle_intensity float 0.0 "Muddle_Phase Intensity"
// @param   albedo_mult float 1.0 "Albedo_MULT"
// @param   absorb_const float 2.0 "Absorb_Const"
// @param   refraction_index float 1.3274 "Refraction_index"
// @param   glow_tint color3 1.0,1.0,1.0 "Glow_TINT"
// @param   thickness_contrast vec2 1.0,0.5 "Thickness_Contrast"
// @param   glow_depth_const float 6.5 "GlowDepth_Const"
// @texture subsurface_glow_tex source_color,filter_linear_mipmap,repeat_enable "SubsurfaceGlow_TEX"
// @param   color_clamp float 1.0 "Color Clamp"
// @param   entity_glowmap_ctrls float 0.0 "entity_glowmap_CTRLs"
// @status  unverified
// PoE header: overriden_lighting_model SpecGlossPbrMaterial.
// Texturing: WorldPos / UV / AlbedoColor / TbnBasis pass through. Texturing_Final: albedo.rgb *= 1 - Glow_MASK.x.
// PreLighting: emissive += min(SubsurfaceGlow, Color Clamp) * (1 - entity_glowmap_CTRLs). The glow colour and the
// diffuse colour read the albedo before the mask (InputAlbedoColor). SubsurfaceGlow dispersion is unlinked (0).
// Inner normal = Transform((0,0,1), tbn_basis). Muddle reads the global time.
void poeg_refractionglowmask(inout vec3 world_pos, inout vec2 uv, inout vec4 albedo, inout mat3 tbn_basis,
		inout vec3 world_normal, inout vec3 emissive, vec3 camera_pos, float time, sampler2D glow_mask,
		vec2 muddle_uv_scale, float muddle_freq, float muddle_intensity, float albedo_mult, float absorb_const,
		float refraction_index, vec3 glow_tint, vec2 thickness_contrast, float glow_depth_const,
		sampler2D subsurface_glow_tex, float color_clamp, float entity_glowmap_ctrls) {
	vec4 a0 = albedo;
	float mask = texture(glow_mask, uv).x;
	albedo = vec4(a0.xyz * (1.0 - mask), a0.w);
	vec2 muv = poe_muddle(uv, muddle_freq, muddle_uv_scale, muddle_intensity, time);
	vec3 inner_n = tbn_basis * vec3(0.0, 0.0, 1.0); // PoE: ConstantPixel3 (0,0,1)
	vec3 diffuse = a0.xyz * albedo_mult;
	vec3 glow_color = glow_tint * 1000000.0 /* PoE: MultiplyConst3 1e6 */ * mask * (1.0 - poe_ss(thickness_contrast.x, thickness_contrast.y, a0.w));
	mat3 tbn = poe_fixmodeltbn(tbn_basis, world_pos, uv);
	vec3 e = poe_subsurfaceglow(subsurface_glow_tex, camera_pos, world_pos, muv, world_normal, inner_n, diffuse,
			absorb_const, refraction_index, glow_color, glow_depth_const, 0.0 /* PoE: dispersion unlinked */, tbn);
	emissive = emissive + min(e, vec3(color_clamp)) * (1.0 - entity_glowmap_ctrls);
}

// @graph   metadata/materials/refractionv2.fxgraph
// @stage   PostLighting PixelOutput_Calc
// @slot    inout albedo AlbedoColor
// @slot    out tbn_normal TbnNormal
// @slot    out pixel_color PixelColor
// @slot    in world_pos WorldPosition
// @slot    in world_normal WorldNormal
// @slot    in indirect IndirectColor
// @slot    in specular_color SpecularColor
// @engine  camera_pos CameraPosition
// @engine  depth_texture SceneDepth
// @engine  screen_texture ScreenTexture
// @engine  view View
// @engine  proj Projection
// @engine  inv_proj InvProjection
// @engine  lit_diffuse LitDiffuse
// @engine  lit_emission LitEmission
// @engine  lit_ambient LitAmbient
// @engine  lit_subsurface LitSubsurface
// @engine  lit_specular LitSpecular
// @engine  exposure Exposure
// @param   density float 0.01 "Density"
// @param   thickness float 10.0 "Thickness"
// @param   refraction_index float 1.1553 "RefractionIndex"
// @param   dispersion float 0.1491 "Dispersion"
// @param   energy_conservation float 1.0 "EnergyConservation"
// @status  unverified-partial
// PoE header: overriden_lighting_model SpecGlossPbrMaterial; overriden_blend_mode GBufferSurfaces.
// RefractedLight / ReflectedLight read PoE's per-pixel lighting results (EmissionData diffuse / emission / ambient /
// subsurface / specular) and the global exposure: these arrive as Lit* / Exposure engine inputs.
// TODO(port): GetRaytracedLightViewStepping is engine code not readable here; poe_screenspaceraycast stand-in.
// The node works in view space; here in world space (same result under a rigid view transform).
// RefractedLight's mult_color input is unlinked and unused by the node. RefractedLight.connection (0) feeds
// TbnNormal (float broadcast); InputTbnNormal is in the graph unlinked. PixelOutput_Calc: albedo.w =
// OutPixelColor.connection (0), albedo.rgb passes through.
void poeg_refractionv2(inout vec4 albedo, out vec3 tbn_normal, out vec4 pixel_color, in vec3 world_pos,
		in vec3 world_normal, in vec4 indirect, in vec3 specular_color, vec3 camera_pos, sampler2D depth_texture,
		sampler2D screen_texture, mat4 view, mat4 proj, mat4 inv_proj, vec3 lit_diffuse, vec3 lit_emission,
		vec3 lit_ambient, vec3 lit_subsurface, vec3 lit_specular, float exposure, float density, float thickness,
		float refraction_index, float dispersion, float energy_conservation) {
	vec4 a0 = albedo;
	float surface_opacity = a0.w;
	// RefractedLight
	vec3 view_dir = normalize(world_pos - camera_pos);
	vec3 refracted_ray_dir = poe_getrefracteddir(view_dir, world_normal, 1.0, refraction_index);
	vec3 hit = poe_screenspaceraycast(depth_texture, view, proj, inv_proj, world_pos, refracted_ray_dir);
	vec3 opaque_light = poe_readdispersedgbuffercolor(screen_texture, depth_texture, view, proj, inv_proj, world_pos, hit,
			refracted_ray_dir, dispersion);
	float travel_dist = length(world_pos - hit);
	travel_dist = (thickness > 0.0) ? min(thickness, travel_dist) : travel_dist;
	vec3 absorb_light = lit_diffuse + lit_emission + indirect.rgb * a0.rgb + lit_ambient + lit_subsurface;
	absorb_light = poe_applytonemapping(absorb_light, exposure);
	vec3 reflectivity = mix(vec3(poe_fresnelvdoth(clamp(dot(world_normal, -view_dir), 0.0, 1.0))), vec3(1.0), specular_color);
	vec3 refracted_light = mix(absorb_light, opaque_light, exp(-travel_dist * density));
	refracted_light *= mix(vec3(1.0), 1.0 - reflectivity, energy_conservation);
	refracted_light = mix(refracted_light, absorb_light, surface_opacity);
	float refracted_connection = 0.0;
	tbn_normal = vec3(refracted_connection);
	// ReflectedLight: emissionData.specular (Fresnel already inside)
	vec3 reflected_light = lit_specular;
	pixel_color = vec4(refracted_light + reflected_light, a0.w);
	albedo = vec4(a0.xyz, 0.0 /* PoE: OutPixelColor.connection */);
}

// @graph   metadata/materials/specglossspecmaskopaque.fxgraph
// @stage   Texturing_Init
// @slot    in uv UV
// @slot    out albedo AlbedoColor
// @slot    out tbn_normal TbnNormal
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @slot    inout indirect IndirectColor
// @texture albedo_spec_mask_tex source_color,filter_linear_mipmap,repeat_enable "AlbedoSpecMask_TEX"
// @texture normal_gloss_ao_tex filter_linear_mipmap,repeat_enable "NormalGlossAO_TEX"
// @param   uses_roughness bool false "UsesRoughness"
// @param   spec_from_albedo_hue float 0.0 "SpecularFromAlbedo Hue"
// @param   spec_from_albedo_saturation float 0.5 "SpecularFromAlbedo Saturation"
// @param   spec_from_albedo_brightness float 0.5 "SpecularFromAlbedo Brightness"
// @param   specular_colour_mult1 float 1.0 "SpecularColour_MULT1"
// @status  unverified
// PoE header: overriden_lighting_model SpecGlossPbrMaterial. Spec mask = AlbedoSpecMask_TEX.w: albedo lerps to
// albedo * ConstantPixel#0 (default 0), specular lerps 0.04 -> RemapHue(albedo) * MULT1. Albedo alpha = 1.
void poeg_specglossspecmaskopaque(in vec2 uv, out vec4 albedo, out vec3 tbn_normal, out float glossiness,
		out vec3 specular_color, inout vec4 indirect, sampler2D albedo_spec_mask_tex, sampler2D normal_gloss_ao_tex,
		bool uses_roughness, float spec_from_albedo_hue, float spec_from_albedo_saturation,
		float spec_from_albedo_brightness, float specular_colour_mult1) {
	vec4 a = texture(albedo_spec_mask_tex, uv);
	albedo = vec4(poe_sat3(mix(a.xyz, a.xyz * 0.0 /* PoE: ConstantPixel#0 0 */, a.w)), 1.0 /* PoE: ConstantPixel#18 */);
	vec4 n = texture(normal_gloss_ao_tex, uv);
	tbn_normal = poe_normaltextotbn(n.x, n.y, 1.0); // PoE: NormalTexToTbn scale 1 (default)
	glossiness = mix(n.w, 1.0 - n.w, uses_roughness ? 1.0 : 0.0);
	vec3 rh = poe_remap_hue(a.xyz, spec_from_albedo_hue, spec_from_albedo_saturation, spec_from_albedo_brightness);
	specular_color = poe_sat3(mix(vec3(0.04) /* PoE: ConstantPixel#17 */, rh * specular_colour_mult1, a.w));
	indirect = vec4(indirect.xyz, n.z);
}

// ------------------------------------------------------------------ subsurface graphs

// @graph   metadata/materials/sss_fromalbedo.fxgraph
// @stage   Texturing
// @slot    inout albedo AlbedoColor
// @slot    out subsurface SubsurfaceColor
// @slot    out translucency SubsurfaceTranslucency
// @slot    out front_scattering SubsurfaceFrontScattering
// @param   albedo_mult4 float 1.0 "Albedo_MULT4"
// @param   subsurface_mult3 color3 1.0,1.0,1.0 "Subsurface_MULT3"
// @param   subsurface_mult1 float 1.0 "Subsurface_MULT1"
// @param   translucency_mult1 float 1.0 "Translucency_MULT1"
// @param   front_scatter_mult1 float 1.0 "FrontScatter_MULT1"
// @status  unverified
// PoE header: overriden_lighting_model SpecGlossPbrMaterial. Subsurface reads the albedo before Albedo_MULT4.
void poeg_sss_fromalbedo(inout vec4 albedo, out vec3 subsurface, out float translucency, out float front_scattering,
		float albedo_mult4, vec3 subsurface_mult3, float subsurface_mult1, float translucency_mult1,
		float front_scatter_mult1) {
	vec4 a0 = albedo;
	albedo = vec4(a0.xyz * albedo_mult4, a0.w);
	subsurface = subsurface_mult3 * (vec3(subsurface_mult1) * a0.xyz);
	translucency = translucency_mult1;
	front_scattering = front_scatter_mult1;
}

// @graph   metadata/materials/sss_fromalbedo_prelightcal.fxgraph
// @stage   PreLighting_Calc
// @slot    in albedo AlbedoColor
// @slot    out subsurface SubsurfaceColor
// @slot    out translucency SubsurfaceTranslucency
// @slot    out front_scattering SubsurfaceFrontScattering
// @param   subsurface_mult3 color3 1.0,1.0,1.0 "Subsurface_MULT3"
// @param   subsurface_mult1 float 1.0 "Subsurface_MULT1"
// @param   translucency_mult1 float 1.0 "Translucency_MULT1"
// @param   front_scatter_mult1 float 1.0 "FrontScatter_MULT1"
// @status  unverified
// PoE header: overriden_lighting_model SpecGlossPbrMaterial.
void poeg_sss_fromalbedo_prelightcal(in vec4 albedo, out vec3 subsurface, out float translucency,
		out float front_scattering, vec3 subsurface_mult3, float subsurface_mult1, float translucency_mult1,
		float front_scatter_mult1) {
	subsurface = subsurface_mult3 * (vec3(subsurface_mult1) * albedo.xyz);
	translucency = translucency_mult1;
	front_scattering = front_scatter_mult1;
}

// @graph   metadata/materials/sssadd.fxgraph
// @stage   Texturing_Init
// @slot    in uv UV
// @slot    inout subsurface SubsurfaceColor
// @slot    out translucency SubsurfaceTranslucency
// @slot    out front_scattering SubsurfaceFrontScattering
// @texture sss_tex source_color,filter_linear_mipmap,repeat_enable "SSS_TEX"
// @param   sss_mult_rgb color3 1.0,1.0,1.0 "SSS_MultRGB"
// @param   sss_mult_a float 1.0 "SSS_MultA"
// @param   sss_translucency float 1.0 "SSS_Translucency"
// @param   sss_fscattering float 1.0 "SSS_FScattering"
// @status  unverified
// PoE header: overriden_lighting_model SpecGlossPbrMaterial. SSS_TEX default file Blue_sss_DXT1.dds (not copied).
void poeg_sssadd(in vec2 uv, inout vec3 subsurface, out float translucency, out float front_scattering,
		sampler2D sss_tex, vec3 sss_mult_rgb, float sss_mult_a, float sss_translucency, float sss_fscattering) {
	subsurface = subsurface + texture(sss_tex, uv).rgb * sss_mult_rgb * sss_mult_a;
	translucency = sss_translucency;
	front_scattering = sss_fscattering;
}

// @graph   metadata/materials/subsurfacerefraction.fxgraph
// @stage   PreLighting Texturing
// @slot    inout uv UV
// @slot    inout tbn_basis TbnBasis
// @slot    inout world_pos WorldPosition
// @slot    inout world_normal WorldNormal
// @slot    inout emissive EmissiveColor
// @slot    out subsurface SubsurfaceColor
// @engine  camera_pos CameraPosition
// @param   scattering_opacity float 1.0 "07. Scattering Opacity"
// @param   depth_variation float 2.0 "05. Depth Variation"
// @param   scattering_color color3 0.0932,0.1269,0.1831 "06. Scattering Color"
// @param   clarity_opacity float 2.0 "09. Clarity Opacity"
// @param   clarity_color color3 0.2,0.315,0.5 "08. Clarity Color"
// @param   thickness_center_steepness vec2 0.75,0.25 "03. Thickness Map Center & Steepness"
// @param   thickness_mip float 2.0 "04. Thickness Map MIp"
// @texture thickness_map filter_linear_mipmap,repeat_enable "02. Thickness Map"
// @param   inner_glow_smoothstep vec2 0.0,1.0 "15. Inner Glow SmoothStep"
// @param   subsurface_glow color3 0.0,0.0,0.0 "10. Subsurface Glow"
// @param   outer_glow_smoothstep vec2 1.0,1.0 "16. Outer Glow SmoothStep"
// @param   outer_glow_color color3 0.0,0.0,0.0 "14. Outer Glow Color"
// @param   chromatic_aberration float 0.0 "11. Chromatic Aberration"
// @param   blurriness float 0.0 "12. Blurriness"
// @param   cloudiness float 0.3287 "13. Cloudiness"
// @texture noise_cloudy_02 source_color,filter_linear_mipmap,repeat_enable "noise_cloudy_02_BC7.dds"
// @texture scattering_lookup filter_linear,repeat_disable "scattering.dds"
// @param   entity_glowmap_ctrls float 0.0 "entity_glowmap_CTRLs"
// @status  unverified
// No lighting-model override. Texturing: UV / TbnBasis pass through; PreLighting: WorldPos / UV / WorldNormal pass.
// SubsurfaceRefraction's own textures are not exposed in the graph: noise_cloudy_02 (Art/particles/noises,
// sRGB, wrap) and scattering_lookup (Art/2DArt/Lookup/scattering.dds, linear, SamplerLinearClamp); not copied.
// emissive += emission * (1 - entity_glowmap_CTRLs); SubsurfaceColor = node subsurface colour
// (InputSubsurfaceColor is in the graph unlinked).
void poeg_subsurfacerefraction(inout vec2 uv, inout mat3 tbn_basis, inout vec3 world_pos, inout vec3 world_normal,
		inout vec3 emissive, out vec3 subsurface, vec3 camera_pos, float scattering_opacity, float depth_variation,
		vec3 scattering_color, float clarity_opacity, vec3 clarity_color, vec2 thickness_center_steepness,
		float thickness_mip, sampler2D thickness_map, vec2 inner_glow_smoothstep, vec3 subsurface_glow,
		vec2 outer_glow_smoothstep, vec3 outer_glow_color, float chromatic_aberration, float blurriness,
		float cloudiness, sampler2D noise_cloudy_02, sampler2D scattering_lookup, float entity_glowmap_ctrls) {
	float inv_depth = poe_divide(1.0, depth_variation);
	vec4 scatter_color = vec4(scattering_color, scattering_opacity * inv_depth);
	vec4 mult_color = vec4(clarity_color, clarity_opacity * inv_depth);
	float th = textureLod(thickness_map, uv, thickness_mip).x;
	float sub_depth = depth_variation * poe_ss(thickness_center_steepness.x, thickness_center_steepness.y, th);
	vec3 glow_mult = poe_ss(inner_glow_smoothstep.x, inner_glow_smoothstep.y, th) * subsurface_glow
			+ poe_ss(outer_glow_smoothstep.x, outer_glow_smoothstep.y, 1.0 - th) * outer_glow_color;
	mat3 tbn = poe_fixnormaltbn(tbn_basis);
	vec3 ss_color;
	vec3 emission;
	poe_subsurfacerefraction(noise_cloudy_02, scattering_lookup, camera_pos, world_pos, uv, world_normal, scatter_color,
			mult_color, sub_depth, glow_mult, chromatic_aberration, blurriness, cloudiness, tbn, ss_color, emission);
	emissive = emissive + emission * (1.0 - entity_glowmap_ctrls);
	subsurface = ss_color;
}

// @graph   metadata/materials/translucencytex.fxgraph
// @stage   Texturing_Final
// @slot    in uv UV
// @slot    inout albedo AlbedoColor
// @slot    out subsurface SubsurfaceColor
// @slot    out translucency SubsurfaceTranslucency3
// @texture translucency_map source_color,filter_linear_mipmap,repeat_enable "Translucency map"
// @status  unverified
// PoE header: overriden_lighting_model SpecGlossPbrMaterial. Albedo rgb moves into SubsurfaceColor (albedo rgb = 0).
// Translucency3 = 1 / max(1 - tex.rgb, 0.01) - 1. InputSubsurfaceColor / InputSubsurfaceTranslucency3 are in the
// graph unlinked.
void poeg_translucencytex(in vec2 uv, inout vec4 albedo, out vec3 subsurface, out vec3 translucency,
		sampler2D translucency_map) {
	vec4 a0 = albedo;
	albedo = vec4(vec3(0.0), a0.w);
	subsurface = a0.xyz;
	vec3 t = texture(translucency_map, uv).xyz;
	vec3 d = max(vec3(1.0) - t, vec3(0.01) /* PoE: ConstantFloat 0.01 */);
	translucency = vec3(poe_divide(1.0, d.x), poe_divide(1.0, d.y), poe_divide(1.0, d.z)) + (-1.0);
}

// ------------------------------------------------------------------ utility graphs

// @graph   metadata/materials/utility/addvertexcolour.fxgraph
// @stage   VertexInit Texturing
// @slot    inout vtx_color VertexColor
// @slot    inout albedo AlbedoColor
// @status  unverified
// PoE header: overriden_lighting_model SpecGlossPbrMaterial. VertexInit: VertexColor passes through.
void poeg_addvertexcolour(inout vec4 vtx_color, inout vec4 albedo) {
	albedo = vtx_color * albedo;
}

// @graph   metadata/materials/utility/addvertexcolouralpha.fxgraph
// @stage   VertexInit Texturing
// @slot    inout vtx_color VertexColor
// @slot    inout albedo AlbedoColor
// @status  unverified
// PoE header: overriden_lighting_model SpecGlossPbrMaterial. VertexInit: VertexColor passes through.
void poeg_addvertexcolouralpha(inout vec4 vtx_color, inout vec4 albedo) {
	albedo = vec4(albedo.xyz, albedo.w * vtx_color.w);
}

// @graph   metadata/materials/utility/tweak_gloss.fxgraph
// @stage   Texturing
// @slot    inout glossiness Glossiness
// @param   gloss_minmax vec2 0.0,1.0 "Gloss_MINMAX"
// @param   gloss_mult1 float 1.0 "Gloss_MULT1"
// @status  unverified
// PoE header: overriden_lighting_model SpecGlossPbrMaterial. Unexposed ConstantBool#0 (default false) picks
// between the fitted and the raw gloss: stays a constant.
void poeg_tweak_gloss(inout float glossiness, vec2 gloss_minmax, float gloss_mult1) {
	float fitted = poe_fit(glossiness, 0.0, 1.0, gloss_minmax.x, gloss_minmax.y); // PoE: FitRangeFromInput, in 0..1
	float g = mix(fitted, glossiness, 0.0 /* PoE: ConstantBool#0 false */);
	glossiness = clamp(g * gloss_mult1, 0.0, 1.0);
}

// @graph   metadata/materials/utility/tweak_speccolour.fxgraph
// @stage   Texturing
// @slot    inout specular_color SpecularColor
// @param   specular_mult1 float 1.0 "Specular_MULT1"
// @param   specular_mult3 color3 1.0,1.0,1.0 "Specular_MULT3"
// @status  unverified
// PoE header: overriden_lighting_model SpecGlossPbrMaterial.
void poeg_tweak_speccolour(inout vec3 specular_color, float specular_mult1, vec3 specular_mult3) {
	specular_color = poe_sat3(specular_color * specular_mult1 * specular_mult3);
}

#endif
