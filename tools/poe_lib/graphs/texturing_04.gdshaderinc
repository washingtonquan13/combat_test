// PoE graph port: texturing_04 (general/masks/mask_*static, 6 graphs).
// Contact, fresnel, dispersed-texture and the three spherical (mesh / object / emitter shape space) masks.
// Every graph builds one mask value M and writes it into the chosen channel (albedo, alpha, emissive,
// subsurface, specular) with one of 8 (10) operations.
// PoE space (cm, Z up). Callers convert. All graphs unverified.
#ifndef POEG_TEXTURING_04_INC
#define POEG_TEXTURING_04_INC

#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ------------------------------------------------------------------ helper nodes

// PoE Hash33Stable: PCG3 on asuint(val), scaled by 1 / 0xFFFFFFFF (poe_hs uses >>9 / 2^23 instead).
#ifndef POE_NODE_HASH33STABLE
#define POE_NODE_HASH33STABLE
vec3 poe_hash33stable(vec3 val) {
	return vec3(poe_pcg3(floatBitsToUint(val))) * (1.0 / 4294967295.0);
}
#endif

// PoE SmoothStep(center c, steepness s, x). Same curve as poe_ss, but NaN (c = 0 or 1) gives c, as the node does.
#ifndef POE_NODE_SMOOTHSTEP
#define POE_NODE_SMOOTHSTEP
float poe_smoothstep(float c, float s, float x) {
	float p = clamp(2.0 / max(1e-3, 1.0 - s) - 1.0, -1e5, 1e5);
	float hi_d = 1.0 - c;
	float hi = clamp((1.0 - max(c, x)) / hi_d, 0.0, 1.0);
	float lo = clamp(min(c, x) / c, 0.0, 1.0);
	float r = 1.0 - c + (-pow(hi, p) * hi_d + pow(lo, p) * c);
	return (isnan(r) || isinf(r)) ? c : r;
}
#endif

// Normals Erosion term shared by the mask graphs:
//   sat(-((Luminance(tbn.xy, 0) - 0.5) * 2 * lerp(ne.x, ne.y, h)))
#ifndef POE_NODE_MASKEROSION
#define POE_NODE_MASKEROSION
float poe_maskerosion(vec3 tbn_normal, vec2 normals_erosion, float h) {
	float l = poe_luma(vec3(tbn_normal.xy, 0.0));
	return poe_sat(-((l - 0.5) * 2.0 * mix(normals_erosion.x, normals_erosion.y, h)));
}
#endif

// Muddle term (fresnel / spherical masks): s = muddle source xy (pixel_tmp5.xy when Muddle Data is on).
//   a = (s - 0.5) * 2; l0 = lerp(a, s, edges.x); l1 = lerp(l0, s - 1, edges.y); m = max(l1.x, l1.y)
//   return lerp(intensity.x, intensity.y, h) * m
#ifndef POE_NODE_MASKMUDDLE
#define POE_NODE_MASKMUDDLE
float poe_maskmuddle(vec2 s, vec2 edges, vec2 intensity, float h) {
	vec2 a = (s - 0.5) * 2.0;
	vec2 l0 = mix(a, s, edges.x);
	vec2 l1 = mix(l0, s - 1.0, edges.y);
	float m = max(l1.x, l1.y);
	return mix(intensity.x, intensity.y, h) * m;
}
#endif

// Channel to Affect -> the 3-vector the operation works on (0 albedo xyz, 1 alpha broadcast, 2 emissive, 3 subsurface, 4 specular).
#ifndef POE_NODE_MASKSELECTCHANNEL
#define POE_NODE_MASKSELECTCHANNEL
vec3 poe_maskselectchannel(int ch, vec4 albedo, vec3 emissive, vec3 subsurface, vec3 specular_color) {
	vec3 r = vec3(0.0);
	if (ch == 0) { r = albedo.xyz; }
	if (ch == 1) { r = vec3(albedo.w); }
	if (ch == 2) { r = emissive; }
	if (ch == 3) { r = subsurface; }
	if (ch == 4) { r = specular_color; }
	return r;
}
#endif

// "Operation on Channel" + write-back. m is the mask value (broadcast to 3 in the scalar graphs).
// ops: 0 Add, 1 Subtract, 2 Multiply, 3 Override, 4 Max, 5 Min, 6 Erosion, 7 Threshold, 8 Color Saturation, 9 Color Hue.
// alpha_luma: the dispersed graph writes alpha as sat(luma(result)); the scalar mask graphs write sat(result.x).
#ifndef POE_NODE_MASKCHANNELOPERATION
#define POE_NODE_MASKCHANNELOPERATION
void poe_maskchanneloperation(int ch, int op, float scalar, vec3 m, bool alpha_luma, inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color) {
	vec3 sel = poe_maskselectchannel(ch, albedo, emissive, subsurface, specular_color);
	vec3 r = vec3(0.0);
	if (op == 0) { r = sel + m; }
	if (op == 1) { r = poe_sat3(sel - m); }
	if (op == 2) { r = sel * m; }
	if (op == 3) { r = m; }
	if (op == 4) { r = max(sel, m); }
	if (op == 5) { r = min(sel, m); }
	if (op == 6) { r = mix(sel * m, poe_sat3(sel - (vec3(1.0) - m)), poe_sat(scalar)); }
	if (op == 7) {
		float st = poe_sat(scalar);
		r = vec3(poe_smoothstep(m.x, st, sel.x), poe_smoothstep(m.y, st, sel.y), poe_smoothstep(m.z, st, sel.z));
	}
	if (op == 8) { r = mix(sel, poe_remap_hue(sel, 0.0, scalar, 0.5), poe_luma(m)); }
	if (op == 9) { r = mix(sel, poe_remap_hue(sel, scalar * 360.0, 0.5, 0.5), poe_luma(m)); }
	float a = albedo.w;
	if (ch == 1) { a = alpha_luma ? poe_luma(r) : r.x; }
	albedo = vec4(ch == 0 ? r : albedo.xyz, poe_sat(a));
	if (ch == 2) { emissive = r; }
	if (ch == 3) { subsurface = r; }
	if (ch == 4) { specular_color = r; }
}
#endif

// PoE ParticleEmitterShapeTransform (current frame): translation = emitter_pos + qrot(emitter_rot, r_pos * emitter_scale).
#ifndef POE_NODE_PARTICLEEMITTERSHAPETRANSFORM
#define POE_NODE_PARTICLEEMITTERSHAPETRANSFORM
void poe_particleemittershapetransform(vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 r_pos, out vec3 translation, out vec4 rotation, out vec3 scale) {
	translation = emitter_pos + poe_qrot(emitter_rot, r_pos * emitter_scale);
	rotation = emitter_rot;
	scale = emitter_scale;
}
#endif

// PoE Compose4x4(position, quat, scale). Matrix convention: GLSL column i = PoE row i, so Transform(v, M) = M * v.
#ifndef POE_NODE_COMPOSE4X4
#define POE_NODE_COMPOSE4X4
mat4 poe_compose4x4(vec3 position, vec4 q, vec3 scale) {
	float xx = q.x * q.x, yy = q.y * q.y, zz = q.z * q.z;
	float xy = q.x * q.y, xz = q.x * q.z, yz = q.y * q.z;
	float xw = q.x * q.w, yw = q.y * q.w, zw = q.z * q.w;
	vec3 r0 = vec3(1.0 - 2.0 * (yy + zz), 2.0 * (xy + zw), 2.0 * (xz - yw));
	vec3 r1 = vec3(2.0 * (xy - zw), 1.0 - 2.0 * (xx + zz), 2.0 * (yz + xw));
	vec3 r2 = vec3(2.0 * (xz + yw), 2.0 * (yz - xw), 1.0 - 2.0 * (xx + yy));
	return mat4(vec4(r0 * scale.x, 0.0), vec4(r1 * scale.y, 0.0), vec4(r2 * scale.z, 0.0), vec4(position, 1.0));
}
#endif

// Spherical mask distance from object-space style transform (shared by object and emitter shape masks):
//   center = Transform4((local_pos, 1), M).xyz; scale = row lengths of M;
//   inv = 1 / max(|scale|, 1e-4); dims_eff = lock ? dims * inv * inv : dims;
//   axis_i = dims_eff.i * row_i(M).xyz; p = (dot(d, axis0), dot(d, axis1), dot(d, axis2)); return length(p) / radius.
#ifndef POE_NODE_MASKSPHEREDISTANCE
#define POE_NODE_MASKSPHEREDISTANCE
float poe_maskspheredistance(mat4 m4, vec3 world_pos, vec3 local_pos, vec3 dims, bool dims_lock, float radius) {
	vec3 center = (m4 * vec4(local_pos, 1.0)).xyz;
	vec3 sub = world_pos - center;
	vec3 scale = vec3(length(m4[0].xyz), length(m4[1].xyz), length(m4[2].xyz));
	vec3 inv = vec3(poe_divide(1.0, max(abs(scale.x), 1e-4)), poe_divide(1.0, max(abs(scale.y), 1e-4)), poe_divide(1.0, max(abs(scale.z), 1e-4)));
	vec3 de = dims_lock ? dims * inv * inv : dims;
	vec3 p = vec3(dot(sub, de.x * m4[0].xyz), dot(sub, de.y * m4[1].xyz), dot(sub, de.z * m4[2].xyz));
	return poe_divide(length(p), radius);
}
#endif

// ------------------------------------------------------------------ graphs

// PoE: contact mask. M = curve(depth_distance / base) with depth lock to object scale.
// graph:   general/masks/mask_contactstatic.fxgraph
// @graph   general/masks/mask_contactstatic.fxgraph
// @stage   VertexInit UVSetup Texturing
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @slot    in tbn_normal Normal
// @engine  random_seed RandomSeed
// @engine  synced_random_seed SyncedRandomSeed
// @engine  node_id_hash_0 NodeIDHash
// @engine  node_id_hash_1 NodeIDHash
// @engine  model Model
// @engine  screen_uv ScreenUV
// @engine  depth_texture SceneDepth
// @engine  inv_proj InvProjection
// @engine  view_pos ViewPosition
// @param   channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param   mask_shape curve 0,1,smooth,smooth;1,0,smooth,smooth "Mask Shape"
// @param   base_contact_distance float 100.0 "Base Contact Distance"
// @param   depth_lock bool false "Depth Lock"
// @param   mask_ramp float 1.0 "Mask Ramp"
// @param   normals_erosion vec2 0.0,0.0 "Normals Erosion"
// @param   randomness_type bool false "Randomness Type"
// @param   mask_values bool false "Mask Values"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @param   ground_normals_influence vec2 0.0,0.0 "Ground Normals Influence"
// @param   material_normals_influence vec2 0.0,0.0 "Material Normals Influence"
// @status  unverified
void poeg_mask_contactstatic(
		inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color, in vec3 tbn_normal,
		float random_seed, float synced_random_seed, float node_id_hash_0, float node_id_hash_1,
		mat4 model, vec2 screen_uv, sampler2D depth_texture, mat4 inv_proj, vec3 view_pos,
		int channel_to_affect, sampler2D mask_shape, float base_contact_distance, bool depth_lock, float mask_ramp,
		vec2 normals_erosion, bool randomness_type, bool mask_values, int operation_on_channel, float operations_scalar,
		vec2 ground_normals_influence, vec2 material_normals_influence) {
	float seed = randomness_type ? synced_random_seed : random_seed;
	vec3 h0 = poe_hash33stable(vec3(node_id_hash_0, node_id_hash_1, seed));
	// PoE: ModelTransformDecompose scale = row lengths of the model matrix.
	vec3 sc = abs(vec3(length(model[0].xyz), length(model[1].xyz), length(model[2].xyz)));
	float base = max(base_contact_distance, 1e-4); // PoE: Epsilon 1e-4
	float cbrt = poe_power(sc.x * sc.y * sc.z, 1.0 / 3.0);
	float denom = depth_lock ? base * cbrt : base;
	float d = poe_depth_distance_cm(depth_texture, screen_uv, inv_proj, view_pos);
	if (d < 0.0) { discard; }
	float time = poe_power(poe_divide(d, denom), mask_ramp);
	float t = poe_curvetex(mask_shape, poe_sat(time));
	float er = poe_maskerosion(tbn_normal, normals_erosion, h0.z);
	float m = mask_values ? max(t - er, 0.0) : poe_sat(t - er);
	poe_maskchanneloperation(channel_to_affect, operation_on_channel, operations_scalar, vec3(m), false, albedo, emissive, subsurface, specular_color);
}

// PoE: fresnel mask. time = Power(lerp(dot(view, tbn_basis * (0,0,1)), dot(view, tbn_basis * tbn_normal), TBN), ramp) + muddle.
// TODO(port): tbn_basis engine input is new (mat3, columns = tangent, binormal, normal in PoE space).
// @graph   general/masks/mask_fresnelstatic.fxgraph
// @stage   VertexInit PixelInit UVSetup Texturing
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @slot    in tbn_normal Normal
// @slot    in world_pos WorldPosition
// @slot    inout pixel_tmp5 PixelTmp5
// @slot    in pixel_tmp5_init PixelTmp5
// @engine  random_seed RandomSeed
// @engine  synced_random_seed SyncedRandomSeed
// @engine  node_id_hash_0 NodeIDHash
// @engine  node_id_hash_1 NodeIDHash
// @engine  node_id_hash_2 NodeIDHash
// @engine  node_id_hash_3 NodeIDHash
// @engine  camera_pos CameraPosition
// @engine  tbn_basis TbnBasis
// @param   muddle_data int{Disabled,Read for this Graph Only} Disabled "Muddle Data"
// @param   channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param   mask_shape curve 0,1,smooth,smooth;1,0,smooth,smooth "Mask Shape"
// @param   fresnel_tbn float 0.0 "Fresnel TBN"
// @param   fresnel_ramp float 1.0 "Fresnel Ramp"
// @param   muddle_intensity vec2 0.0,0.0 "Muddle Intensity"
// @param   randomness_type bool false "Randomness Type"
// @param   muddle_edges_preservation vec2 0.0,0.0 "Muddle Edges Preservation"
// @param   normals_erosion vec2 0.0,0.0 "Normals Erosion"
// @param   mask_values bool false "Mask Values"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @param   ground_normals_influence vec2 0.0,0.0 "Ground Normals Influence"
// @param   material_normals_influence vec2 0.0,0.0 "Material Normals Influence"
// @status  unverified
void poeg_mask_fresnelstatic(
		inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color, in vec3 tbn_normal, in vec3 world_pos,
		inout vec4 pixel_tmp5, in vec4 pixel_tmp5_init,
		float random_seed, float synced_random_seed, float node_id_hash_0, float node_id_hash_1, float node_id_hash_2, float node_id_hash_3,
		vec3 camera_pos, mat3 tbn_basis,
		int muddle_data, int channel_to_affect, sampler2D mask_shape, float fresnel_tbn, float fresnel_ramp, vec2 muddle_intensity,
		bool randomness_type, vec2 muddle_edges_preservation, vec2 normals_erosion, bool mask_values, int operation_on_channel,
		float operations_scalar, vec2 ground_normals_influence, vec2 material_normals_influence) {
	float seed = randomness_type ? synced_random_seed : random_seed;
	vec3 h0 = poe_hash33stable(vec3(node_id_hash_0, node_id_hash_1, seed));
	vec3 h1 = poe_hash33stable(vec3(node_id_hash_2, node_id_hash_3, seed));
	// UVSetup: pixel_tmp5.xy takes the pixel-stage value when Muddle Data is on.
	vec2 src = muddle_data == 1 ? pixel_tmp5_init.xy : vec2(0.0);
	pixel_tmp5 = vec4(src, pixel_tmp5.zw);
	vec3 view = poe_safe_norm(world_pos - camera_pos);
	float d0 = dot(view, tbn_basis * vec3(0.0, 0.0, 1.0));
	float d1 = dot(view, tbn_basis * tbn_normal);
	float f = poe_power(mix(d0, d1, fresnel_tbn), fresnel_ramp);
	float time = f + poe_maskmuddle(src, muddle_edges_preservation, muddle_intensity, h1.y);
	float t = poe_curvetex(mask_shape, poe_sat(time));
	float er = poe_maskerosion(tbn_normal, normals_erosion, h0.z);
	float m = mask_values ? max(t - er, 0.0) : poe_sat(t - er);
	poe_maskchanneloperation(channel_to_affect, operation_on_channel, operations_scalar, vec3(m), false, albedo, emissive, subsurface, specular_color);
}

// PoE: dispersed texture mask (scrolling, rotating, collapsing UVs; 3-tap dispersed sample; per-channel remap curve).
// Texture Channel only feeds dead SelectChannel / Or nodes in the graph: kept as unused locals.
// TODO(port): vtx_uv2 slot is new (secondary UVs, UV Type 4); ground tile normal engine inputs are new.
// @graph   general/masks/mask_dispersedtexturestatic.fxgraph
// @stage   VertexInit PixelInit UVSetup Texturing
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @slot    in tbn_normal Normal
// @slot    in uv UV
// @slot    in vtx_uv VertexUV
// @slot    in vtx_uv2 VertexUV2
// @slot    in world_pos WorldPosition
// @slot    inout pixel_tmp5 PixelTmp5
// @slot    in pixel_tmp5_init PixelTmp5
// @engine  time Time
// @engine  vtx_color VertexColor
// @engine  random_seed RandomSeed
// @engine  synced_random_seed SyncedRandomSeed
// @engine  node_id_hash_0 NodeIDHash
// @engine  node_id_hash_1 NodeIDHash
// @engine  node_id_hash_2 NodeIDHash
// @engine  node_id_hash_3 NodeIDHash
// @engine  node_id_hash_4 NodeIDHash
// @engine  node_id_hash_5 NodeIDHash
// @engine  model Model
// @engine  ground_tile_normal_texture GroundTileNormalTexture
// @engine  tile_ground_tiling TileGroundTiling
// @engine  ground_scalemove_uv GroundScaleMoveUV
// @engine  tile_ground_normal_swizzle TileGroundNormalSwizzle
// @param   muddle_data int{Disabled,Read for this Graph Only} Disabled "Muddle Data"
// @param   channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param   texture_remap curve 0,0,linear,linear;1,1,linear,linear "Texture Remap"
// @texture mask_texture filter_linear_mipmap,repeat_enable "Texture"
// @param   uv_rotation vec2 0.0,0.0 "UV Rotation"
// @param   randomness_type bool false "Randomness Type"
// @param   uv_type int{Pixel UVs,Vertex UVs,World UVs,World UVs Locked to Object,Secondary UVs} Pixel UVs "UV Type"
// @param   uv_collapse vec2 0.0,0.0 "UV Collapse"
// @param   uv_axis bool false "UV Axis"
// @param   uv_tiling vec4 1.0,1.0,1.0,1.0 "UV Tiling"
// @param   uv_scrolling_time_function int{Time,Vertex Color W,Vertex Color X,Vertex Color Y,Vertex Color Z} Time "UV Scrolling Time Function"
// @param   uv_scrolling vec4 0.0,0.0,0.0,0.0 "UV Scrolling"
// @param   ground_normals_influence vec2 0.0,0.0 "Ground Normals Influence"
// @param   material_normals_influence vec2 0.0,0.0 "Material Normals Influence"
// @param   uv_offset vec4 0.0,0.0,0.0,0.0 "UV Offset"
// @param   muddle_intensity vec2 0.0,0.0 "Muddle Intensity"
// @param   texture_dispersion vec4 0.05,0.05,0.05,0.05 "Texture Dispersion"
// @param   texture_dispersion_scroll vec4 0.0,0.0,0.0,0.0 "Texture Dispersion Scroll"
// @param   muddle_dispersion_intensity vec2 0.0,0.0 "Muddle Dispersion Intensity"
// @param   texture_mip vec2 0.0,0.0 "Texture Mip"
// @param   normals_erosion vec2 0.0,0.0 "Normals Erosion"
// @param   texture_remap_values bool true "Texture Remap Values"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color Saturation,Color Hue} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @param   texture_channel int{Color (XYZ),Red Channel,Green Channel,Blue Channel,Alpha Channel} Color (XYZ) "Texture Channel"
// @status  unverified
void poeg_mask_dispersedtexturestatic(
		inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color, in vec3 tbn_normal,
		in vec2 uv, in vec2 vtx_uv, in vec2 vtx_uv2, in vec3 world_pos, inout vec4 pixel_tmp5, in vec4 pixel_tmp5_init,
		float time, vec4 vtx_color, float random_seed, float synced_random_seed,
		float node_id_hash_0, float node_id_hash_1, float node_id_hash_2, float node_id_hash_3, float node_id_hash_4, float node_id_hash_5,
		mat4 model, sampler2D ground_tile_normal_texture, vec2 tile_ground_tiling, vec4 ground_scalemove_uv, int tile_ground_normal_swizzle,
		int muddle_data, int channel_to_affect, sampler2D texture_remap, sampler2D mask_texture, vec2 uv_rotation, bool randomness_type,
		int uv_type, vec2 uv_collapse, bool uv_axis, vec4 uv_tiling, int uv_scrolling_time_function, vec4 uv_scrolling,
		vec2 ground_normals_influence, vec2 material_normals_influence, vec4 uv_offset, vec2 muddle_intensity,
		vec4 texture_dispersion, vec4 texture_dispersion_scroll, vec2 muddle_dispersion_intensity, vec2 texture_mip,
		vec2 normals_erosion, bool texture_remap_values, int operation_on_channel, float operations_scalar, int texture_channel) {
	float seed = randomness_type ? synced_random_seed : random_seed;
	vec3 h0 = poe_hash33stable(vec3(node_id_hash_1, seed, node_id_hash_0));
	vec3 h1 = poe_hash33stable(vec3(seed, node_id_hash_3, node_id_hash_2));
	vec3 h2 = poe_hash33stable(vec3(node_id_hash_4, node_id_hash_5, seed));

	// UVSetup: pixel_tmp5.xy takes the pixel-stage value when Muddle Data is on.
	vec2 src = muddle_data == 1 ? pixel_tmp5_init.xy : vec2(0.0);
	pixel_tmp5 = vec4(src, pixel_tmp5.zw);

	vec2 uvsel = uv - 0.5;
	if (uv_type == 1) { uvsel = vtx_uv - 0.5; }
	if (uv_type == 2) { uvsel = world_pos.xy * 0.0024; }                       // PoE: 0.0024 cm -> uv
	if (uv_type == 3) { uvsel = (world_pos - model[3].xyz).xy * 0.0024; }       // PoE: relative to ModelTransformDecompose translation
	if (uv_type == 4) { uvsel = vtx_uv2; }
	float collapse = mix(uv_collapse.x, uv_collapse.y, h0.x);
	float radius = length(uv - 0.5);
	vec2 sel = uvsel * poe_power(radius, collapse);
	if (uv_axis) { sel = poe_polar(sel); }
	vec2 tile = vec2(mix(uv_tiling.x, uv_tiling.y, h0.x), mix(uv_tiling.z, uv_tiling.w, h0.z));
	vec2 m20 = sel * tile;
	float tsel = time;
	if (uv_scrolling_time_function == 1) { tsel = vtx_color.w; }
	if (uv_scrolling_time_function == 2) { tsel = vtx_color.x; }
	if (uv_scrolling_time_function == 3) { tsel = vtx_color.y; }
	if (uv_scrolling_time_function == 4) { tsel = vtx_color.z; }
	vec2 m21 = tsel * vec2(mix(uv_scrolling.x, uv_scrolling.y, h0.y), mix(uv_scrolling.z, uv_scrolling.w, h0.x));
	float ang = mix(uv_rotation.x, uv_rotation.y, h0.z);
	vec2 a2_1 = poe_rot2(ang, m20 + m21) + 0.5;
	// Ground normal (tile ground normal texture), PoE: (n - 0.5) * 2 * lerp(influence, h0.y). scroll flag not exposed: false.
	vec2 gn = poe_materialoverridenormal(ground_tile_normal_texture, poe_tilegrounduvs(world_pos, false, tile_ground_tiling, ground_scalemove_uv), tile_ground_normal_swizzle).xy;
	vec2 a2_2 = a2_1 + (gn - 0.5) * 2.0 * mix(ground_normals_influence.x, ground_normals_influence.y, h0.y);
	vec2 a2_3 = a2_2 + tbn_normal.xy * mix(material_normals_influence.x, material_normals_influence.y, h0.z);
	vec2 a2_4 = a2_3 + vec2(mix(uv_offset.x, uv_offset.y, h1.y), mix(uv_offset.z, uv_offset.w, h1.z));
	vec2 mud = (src - 0.5) * 2.0;
	vec2 uv_s = a2_4 + mud * mix(muddle_intensity.x, muddle_intensity.y, h2.y);
	vec2 disp = vec2(mix(texture_dispersion.x, texture_dispersion.y, h1.x), mix(texture_dispersion.z, texture_dispersion.w, h1.y))
			+ poe_rot2(ang, time * vec2(mix(texture_dispersion_scroll.x, texture_dispersion_scroll.y, h0.z), mix(texture_dispersion_scroll.z, texture_dispersion_scroll.w, h0.y)));
	disp += mud * mix(muddle_dispersion_intensity.x, muddle_dispersion_intensity.y, h2.x);
	float mip = mix(texture_mip.x, texture_mip.y, h0.y);
	vec4 tex = poe_dispersed(mask_texture, uv_s, disp, mip);

	// Dead in the graph (no consumer): Texture Channel selection.
	float dead_chan = poe_selectchannel(tex, uint(max(texture_channel - 1, 0)));
	bool dead_or = (texture_channel == 1) || (texture_channel > 0);

	vec3 rem = vec3(poe_curvetex(texture_remap, tex.x), poe_curvetex(texture_remap, tex.y), poe_curvetex(texture_remap, tex.z));
	float er = poe_maskerosion(tbn_normal, normals_erosion, h1.z);
	vec3 sub = rem - er;
	vec3 mval = texture_remap_values ? max(sub, vec3(0.0)) : poe_sat3(rem);   // PoE: saturated branch clamps the remap, not the subtraction
	poe_maskchanneloperation(channel_to_affect, operation_on_channel, operations_scalar, mval, true, albedo, emissive, subsurface, specular_color);
}

// PoE: spherical mask in mesh space. d = Length((vtx_pos - local_pos) * dims) / radius + luma-normal term, ramped.
// @graph   general/masks/mask_spherical_meshspace_static.fxgraph
// @stage   VertexInit PixelInit UVSetup Texturing
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @slot    in tbn_normal Normal
// @slot    in vtx_pos VertexPosition
// @slot    inout pixel_tmp5 PixelTmp5
// @slot    in pixel_tmp5_init PixelTmp5
// @engine  random_seed RandomSeed
// @engine  synced_random_seed SyncedRandomSeed
// @engine  node_id_hash_0 NodeIDHash
// @engine  node_id_hash_1 NodeIDHash
// @param   muddle_data int{Disabled,Read for this Graph Only} Disabled "Muddle Data"
// @param   channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param   mask_shape curve 0,1,linear,linear;1,0,linear,linear "Mask Shape"
// @param   mask_local_position vec3 0.0,0.0,0.0 "Mask Local Position"
// @param   mask_dimensions vec3 1.0,1.0,1.0 "Mask Dimensions"
// @param   mask_radius float 100.0 "Mask Radius"
// @param   material_normals_influence vec2 0.0,0.0 "Material Normals Influence"
// @param   randomness_type bool false "Randomness Type"
// @param   mask_ramp float 1.0 "Mask Ramp"
// @param   muddle_edges_preservation vec2 0.0,0.0 "Muddle Edges Preservation"
// @param   muddle_intensity vec2 0.0,0.0 "Muddle Intensity"
// @param   normals_erosion vec2 0.0,0.0 "Normals Erosion"
// @param   mask_values bool false "Mask Values"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color Saturation,Color Hue} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @status  unverified
void poeg_mask_spherical_meshspace_static(
		inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color, in vec3 tbn_normal, in vec3 vtx_pos,
		inout vec4 pixel_tmp5, in vec4 pixel_tmp5_init,
		float random_seed, float synced_random_seed, float node_id_hash_0, float node_id_hash_1,
		int muddle_data, int channel_to_affect, sampler2D mask_shape, vec3 mask_local_position, vec3 mask_dimensions, float mask_radius,
		vec2 material_normals_influence, bool randomness_type, float mask_ramp, vec2 muddle_edges_preservation, vec2 muddle_intensity,
		vec2 normals_erosion, bool mask_values, int operation_on_channel, float operations_scalar) {
	float seed = randomness_type ? synced_random_seed : random_seed;
	vec3 h0 = poe_hash33stable(vec3(node_id_hash_0, node_id_hash_1, seed));
	vec2 src = muddle_data == 1 ? pixel_tmp5_init.xy : vec2(0.0);
	pixel_tmp5 = vec4(src, pixel_tmp5.zw);
	float d = poe_divide(length((vtx_pos - mask_local_position) * mask_dimensions), mask_radius);
	float a0 = d + mix(material_normals_influence.x, material_normals_influence.y, h0.x) * ((poe_luma(tbn_normal) - 0.5) * 2.0);
	float time = poe_power(a0, mask_ramp) + poe_maskmuddle(src, muddle_edges_preservation, muddle_intensity, h0.y);
	float t = poe_curvetex(mask_shape, poe_sat(time));
	float er = poe_maskerosion(tbn_normal, normals_erosion, h0.z);
	float m = mask_values ? max(t - er, 0.0) : poe_sat(t - er);
	poe_maskchanneloperation(channel_to_affect, operation_on_channel, operations_scalar, vec3(m), false, albedo, emissive, subsurface, specular_color);
}

// PoE: spherical mask in object space (Object Reference: false = parent ObjectTransform, true = AttachedObjectTransform).
// TODO(port): object_transform / attached_object_transform are new engine inputs (mat4, columns = PoE rows); the PoE nodes have no shader code in the ffx.
// @graph   general/masks/mask_spherical_objectspace_static.fxgraph
// @stage   PixelInit UVSetup Texturing
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @slot    in tbn_normal Normal
// @slot    in world_pos WorldPosition
// @slot    inout pixel_tmp5 PixelTmp5
// @slot    in pixel_tmp5_init PixelTmp5
// @engine  random_seed RandomSeed
// @engine  synced_random_seed SyncedRandomSeed
// @engine  node_id_hash_0 NodeIDHash
// @engine  node_id_hash_1 NodeIDHash
// @engine  object_transform ObjectTransform
// @engine  attached_object_transform AttachedObjectTransform
// @param   muddle_data int{Disabled,Read for this Graph Only} Disabled "Muddle Data"
// @param   channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param   mask_shape curve 0,1,linear,linear;1,0,linear,linear "Mask Shape"
// @param   mask_local_position vec3 0.0,0.0,0.0 "Mask Local Position"
// @param   object_reference bool false "Object Reference"
// @param   mask_dimensions vec3 1.0,1.0,1.0 "Mask Dimensions"
// @param   mask_dimensions_lock bool true "Mask Dimensions Lock"
// @param   mask_radius float 100.0 "Mask Radius"
// @param   material_normals_influence vec2 0.0,0.0 "Material Normals Influence"
// @param   randomness_type bool false "Randomness Type"
// @param   mask_ramp float 1.0 "Mask Ramp"
// @param   muddle_edges_preservation vec2 0.0,0.0 "Muddle Edges Preservation"
// @param   muddle_intensity vec2 0.0,0.0 "Muddle Intensity"
// @param   normals_erosion vec2 0.0,0.0 "Normals Erosion"
// @param   mask_values bool false "Mask Values"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color Saturation,Color Hue} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @status  unverified
void poeg_mask_spherical_objectspace_static(
		inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color, in vec3 tbn_normal, in vec3 world_pos,
		inout vec4 pixel_tmp5, in vec4 pixel_tmp5_init,
		float random_seed, float synced_random_seed, float node_id_hash_0, float node_id_hash_1,
		mat4 object_transform, mat4 attached_object_transform,
		int muddle_data, int channel_to_affect, sampler2D mask_shape, vec3 mask_local_position, bool object_reference,
		vec3 mask_dimensions, bool mask_dimensions_lock, float mask_radius, vec2 material_normals_influence, bool randomness_type,
		float mask_ramp, vec2 muddle_edges_preservation, vec2 muddle_intensity, vec2 normals_erosion, bool mask_values,
		int operation_on_channel, float operations_scalar) {
	float seed = randomness_type ? synced_random_seed : random_seed;
	vec3 h0 = poe_hash33stable(vec3(node_id_hash_0, node_id_hash_1, seed));
	vec2 src = muddle_data == 1 ? pixel_tmp5_init.xy : vec2(0.0);
	pixel_tmp5 = vec4(src, pixel_tmp5.zw);
	mat4 m4 = object_reference ? attached_object_transform : object_transform;
	float d = poe_maskspheredistance(m4, world_pos, mask_local_position, mask_dimensions, mask_dimensions_lock, mask_radius);
	float a0 = d + mix(material_normals_influence.x, material_normals_influence.y, h0.x) * ((poe_luma(tbn_normal) - 0.5) * 2.0);
	float time = poe_power(a0, mask_ramp) + poe_maskmuddle(src, muddle_edges_preservation, muddle_intensity, h0.y);
	float t = poe_curvetex(mask_shape, poe_sat(time));
	float er = poe_maskerosion(tbn_normal, normals_erosion, h0.z);
	float m = mask_values ? max(t - er, 0.0) : poe_sat(t - er);
	poe_maskchanneloperation(channel_to_affect, operation_on_channel, operations_scalar, vec3(m), false, albedo, emissive, subsurface, specular_color);
}

// PoE: spherical mask in emitter shape space. M4 = Compose4x4(ParticleEmitterShapeTransform). Mesh emitter flag is unlinked (false).
// TODO(port): bone / mesh emitter position (r_pos0) has no Godot source: taken as the emitter_shape_pos input (zero = emitter origin).
// @graph   general/masks/mask_spherical_emittershapespace_static.fxgraph
// @stage   VertexInit PixelInit UVSetup Texturing
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @slot    in tbn_normal Normal
// @slot    in world_pos WorldPosition
// @slot    inout pixel_tmp5 PixelTmp5
// @slot    in pixel_tmp5_init PixelTmp5
// @engine  random_seed RandomSeed
// @engine  synced_random_seed SyncedRandomSeed
// @engine  node_id_hash_0 NodeIDHash
// @engine  node_id_hash_1 NodeIDHash
// @engine  emitter_pos EmitterPosition
// @engine  emitter_rot EmitterRotation
// @engine  emitter_scale EmitterScale
// @engine  emitter_shape_pos EmitterShapePosition
// @param   muddle_data int{Disabled,Read for this Graph Only} Disabled "Muddle Data"
// @param   channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param   mask_shape curve 0,1,linear,linear;1,0,linear,linear "Mask Shape"
// @param   mask_local_position vec3 0.0,0.0,0.0 "Mask Local Position"
// @param   mask_dimensions vec3 1.0,1.0,1.0 "Mask Dimensions"
// @param   mask_dimensions_lock bool true "Mask Dimensions Lock"
// @param   mask_radius float 100.0 "Mask Radius"
// @param   material_normals_influence vec2 0.0,0.0 "Material Normals Influence"
// @param   randomness_type bool false "Randomness Type"
// @param   mask_ramp float 1.0 "Mask Ramp"
// @param   muddle_edges_preservation vec2 0.0,0.0 "Muddle Edges Preservation"
// @param   muddle_intensity vec2 0.0,0.0 "Muddle Intensity"
// @param   normals_erosion vec2 0.0,0.0 "Normals Erosion"
// @param   mask_values bool false "Mask Values"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color Saturation,Color Hue} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @status  unverified-partial
void poeg_mask_spherical_emittershapespace_static(
		inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color, in vec3 tbn_normal, in vec3 world_pos,
		inout vec4 pixel_tmp5, in vec4 pixel_tmp5_init,
		float random_seed, float synced_random_seed, float node_id_hash_0, float node_id_hash_1,
		vec3 emitter_pos, vec4 emitter_rot, vec3 emitter_scale, vec3 emitter_shape_pos,
		int muddle_data, int channel_to_affect, sampler2D mask_shape, vec3 mask_local_position, vec3 mask_dimensions,
		bool mask_dimensions_lock, float mask_radius, vec2 material_normals_influence, bool randomness_type, float mask_ramp,
		vec2 muddle_edges_preservation, vec2 muddle_intensity, vec2 normals_erosion, bool mask_values, int operation_on_channel,
		float operations_scalar) {
	float seed = randomness_type ? synced_random_seed : random_seed;
	vec3 h0 = poe_hash33stable(vec3(node_id_hash_0, node_id_hash_1, seed));
	vec2 src = muddle_data == 1 ? pixel_tmp5_init.xy : vec2(0.0);
	pixel_tmp5 = vec4(src, pixel_tmp5.zw);
	vec3 tr; vec4 ro; vec3 sc;
	poe_particleemittershapetransform(emitter_pos, emitter_rot, emitter_scale, emitter_shape_pos, tr, ro, sc);
	mat4 m4 = poe_compose4x4(tr, ro, sc);
	float d = poe_maskspheredistance(m4, world_pos, mask_local_position, mask_dimensions, mask_dimensions_lock, mask_radius);
	float a0 = d + mix(material_normals_influence.x, material_normals_influence.y, h0.x) * ((poe_luma(tbn_normal) - 0.5) * 2.0);
	float time = poe_power(a0, mask_ramp) + poe_maskmuddle(src, muddle_edges_preservation, muddle_intensity, h0.y);
	float t = poe_curvetex(mask_shape, poe_sat(time));
	float er = poe_maskerosion(tbn_normal, normals_erosion, h0.z);
	float m = mask_values ? max(t - er, 0.0) : poe_sat(t - er);
	poe_maskchanneloperation(channel_to_affect, operation_on_channel, operations_scalar, vec3(m), false, albedo, emissive, subsurface, specular_color);
}

#endif
