// PoE graph port: texturing_05 (28 graphs: MASK_* texture/uv masks, perparticle_* random-seed multipliers,
// rune drawing, flipbook samplers, trail alpha masks, shimmer/sss/fade misc).
// PoE space (cm, Z up). Callers convert. Every graph unverified (see @status).
// Curve params (SplineGrayscale / Spline5) are sampler2D read with poe_curvetex.
// Int params hold the dropdown INDEX (first option = 0). Where PoE's stored value differs from the index
// (mask_texturestatic "Texture Channel", trail UV Selection) the function maps it explicitly.
#ifndef POEG_TEXTURING_05_INC
#define POEG_TEXTURING_05_INC

#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ------------------------------------------------------------------ helper nodes

// PoE RotateUV(angle, in_uv, center): rotate in_uv about `center`.
#ifndef POE_NODE_ROTATEUV
#define POE_NODE_ROTATEUV
vec2 poe_rotateuv(float angle, vec2 in_uv, vec2 center) {
	return poe_rot2(angle, in_uv - center) + center;
}
#endif

// PoE SelectChannel3 (`in uint index`): 0..3 -> a,b,c,d, else 0.
#ifndef POE_NODE_SELECTCHANNEL3
#define POE_NODE_SELECTCHANNEL3
vec3 poe_selectchannel3(vec3 a, vec3 b, vec3 c, vec3 d, uint index) {
	return index == 0u ? a : (index == 1u ? b : (index == 2u ? c : (index == 3u ? d : vec3(0.0))));
}
#endif

// PoE SampleSpline5(track, saturate(time), random_seed): curve(t) + (seed - 0.5) * 2 * variance.
#ifndef POE_NODE_SAMPLESPLINE5
#define POE_NODE_SAMPLESPLINE5
float poe_samplespline5(sampler2D track, float variance, float t, float random_seed) {
	return poe_curvetex(track, clamp(t, 0.0, 1.0)) + (random_seed - 0.5) * 2.0 * variance;
}
#endif

// MASK_* "Randomness Type" hash position (mask_texturestatic). type: 0 Random, 1 per_Emitter, 2 per_Object,
// 3 per_Group, 4 per_Particle. Feed to poe_hs.
#ifndef POE_NODE_MASKHASHPOS
#define POE_NODE_MASKHASHPOS
vec3 poe_maskhashpos(int type, float node_id_hash, float synced_rs_attached, float random_seed,
		float emit_seed, uint pass_id, uint group_index) {
	vec3 a = vec3(node_id_hash + synced_rs_attached, random_seed, uintBitsToFloat(pass_id));
	vec3 b = vec3(emit_seed, node_id_hash, -1.7777);
	vec3 c = vec3(synced_rs_attached, node_id_hash, 0.5);
	vec3 d = vec3(node_id_hash + synced_rs_attached, 2.0, float(group_index));
	if (type == 4) return vec3(-1.7777, random_seed, emit_seed);
	return poe_selectchannel3(a, b, c, d, uint(max(type, 0)));
}
#endif

// MASK_* "Operation on Channel" chain: 0 Add, 1 Subtract (sat), 2 Multiply, 3 Override, 4 Max, 5 Min,
// 6 Erosion, 7 Threshold, 8 Color Saturation, 9 Color Hue. `ra` is the remap alpha of the lerps of 8 and 9.
#ifndef POE_NODE_MASKOP
#define POE_NODE_MASKOP
vec3 poe_maskop(int op, vec3 cur, vec3 tex, float scalar, float ra) {
	if (op == 0) return cur + tex;
	if (op == 1) return poe_sat3(cur - tex);
	if (op == 2) return cur * tex;
	if (op == 3) return tex;
	if (op == 4) return max(cur, tex);
	if (op == 5) return min(cur, tex);
	if (op == 6) return mix(cur * tex, poe_sat3(cur - (1.0 - tex)), poe_sat(scalar));
	if (op == 7) {
		float s = poe_sat(scalar);
		return vec3(poe_ss(tex.x, s, cur.x), poe_ss(tex.y, s, cur.y), poe_ss(tex.z, s, cur.z));
	}
	if (op == 8) return mix(cur, poe_remap_hue(cur, 0.0, scalar, 0.5), ra);
	if (op == 9) return mix(cur, poe_remap_hue(cur, 360.0 * scalar, 0.5, 0.5), ra);
	return vec3(0.0);
}
#endif

// basic_flipbook* frame: p = pow(sat(vtx alpha), speed.y); f = sat(fit(p, sat(ctrl.y), sat(ctrl.x), 0, 1))
// (the Saturate2 inputs are swapped in the graph); m = fit(f, 0, 1, ctrl.z, ctrl.w) * speed.x;
// frame = lerp(lerp(m, m + seed, offset_per_particle), seed, random_frame).
#ifndef POE_NODE_FLIPBOOKFRAME
#define POE_NODE_FLIPBOOKFRAME
float poe_flipbookframe(float vtx_a, vec2 speed, vec4 ctrl, bool random_frame, bool offset_per_particle, float seed) {
	float p = poe_power(poe_sat(vtx_a), speed.y);
	float f = poe_sat(poe_fit(p, poe_sat(ctrl.y), poe_sat(ctrl.x), 0.0, 1.0));
	float m = poe_fit(f, 0.0, 1.0, ctrl.z, ctrl.w) * speed.x;
	return mix(mix(m, m + seed, offset_per_particle ? 1.0 : 0.0), seed, random_frame ? 1.0 : 0.0);
}
#endif

// Flipbook sample: poe_flipbook outside particle shaders (explicit gradients); particle shaders have no
// derivatives, so the two frames are fetched with textureLod 0 (NOT IN SOURCE, same blend maths).
#ifndef POE_NODE_FLIPBOOKSAMPLE
#define POE_NODE_FLIPBOOKSAMPLE
vec4 poe_flipbooksample(sampler2D tex, vec2 uv, float frame, vec2 size) {
#ifndef POE_PARTICLES
	return poe_flipbook(tex, uv, frame, size);
#else
	float fc = size.x * size.y;
	float f0 = clamp(frame * (fc - 1.0), 0.0, fc - 1.0);
	float f1 = clamp(f0 + 1.0, 0.0, fc - 1.0);
	return mix(textureLod(tex, poe_fb_uv(uv, floor(f0), size), 0.0),
			textureLod(tex, poe_fb_uv(uv, floor(f1), size), 0.0), fract(f0));
#endif
}
#endif

// perparticle_*: v = fit(SmoothStep(steep.x, steep.y, random_seed), 0, 1, mm.x, mm.y).
#ifndef POE_NODE_PERPARTICLEVARIANCE
#define POE_NODE_PERPARTICLEVARIANCE
float poe_perparticlevariance(float random_seed, vec2 steepness, vec2 min_max) {
	return poe_fit(poe_ss(steepness.x, steepness.y, random_seed), 0.0, 1.0, min_max.x, min_max.y);
}
#endif

// ------------------------------------------------------------------ masks

// @graph   general/masks/mask_texturestatic.fxgraph
// @stage   VertexInit PixelInit UVSetup Texturing VertexOutput
// @slot    in uv UV
// @slot    in vtx_uv VertexUV
// @slot    in vtx_uv2 VertexUV2
// @slot    in vtx_color VertexColor
// @slot    in world_pos WorldPosition
// @slot    in tbn_normal Normal
// @slot    in pixel_tmp5 PixelTmp5
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @engine  time Time
// @engine  random_seed RandomSeed
// @engine  node_id_hash NodeIDHash
// @engine  synced_rs_attached SyncedRandomSeedAttached
// @engine  emit_seed ParticleEmitterSeed
// @engine  pass_id ParticleRenderPassID
// @engine  group_index ParticleGroupID
// @engine  model Model
// @engine  tile_ground_normal TileGroundNormalTexture
// @engine  tile_ground_normal_mode TileGroundNormalSwizzle
// @engine  tile_ground_tiling TileGroundTiling
// @engine  ground_scalemove_uv GroundScaleMoveUV
// @param   muddle_data int{Disabled,Read_for_this_Graph_Only} Disabled "Muddle Data"
// @param   channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @texture mask_tex filter_linear_mipmap,repeat_enable "Texture"
// @param   uv_rotation vec2 0.0,0.0 "UV Rotation"
// @param   randomness_type int{Random,per_Emitter,per_Object,per_Group,per_Particle} Random "Randomness Type"
// @param   uv_type int{Pixel_UVs,Vertex_UVs,World_UVs,World_UVs_Locked_to_Object,Secondary_UVs} Pixel_UVs "UV Type"
// @param   uv_collapse vec2 0.0,0.0 "UV Collapse"
// @param   uv_axis bool false "UV Axis"
// @param   uv_tiling vec4 1.0,1.0,1.0,1.0 "UV Tiling"
// @param   uv_tiling_multiplier vec2 1.0,1.0 "UV Tiling Multiplier"
// @param   uv_scrolling_time_function int{Time,Vertex_Color_W,Vertex_Color_X,Vertex_Color_Y,Vertex_Color_Z} Time "UV Scrolling Time Function"
// @param   uv_scrolling vec4 0.0,0.0,0.0,0.0 "UV Scrolling"
// @param   ground_normals_influence vec2 0.0,0.0 "Ground Normals Influence"
// @param   material_normals_influence vec2 0.0,0.0 "Material Normals Influence"
// @param   uv_offset vec4 0.0,0.0,0.0,0.0 "UV Offset"
// @param   muddle_intensity vec2 0.0,0.0 "Muddle Intensity"
// @param   texture_mip vec2 0.0,0.0 "Texture Mip"
// @param   normals_erosion vec2 0.0,0.0 "Normals Erosion"
// @param   texture_remap curve 0.0,0.0,1.0,1.0;1.0,1.0,1.0,1.0 "Texture Remap"
// @param   texture_channel int{Color_(RGB),Color_(RGB*A),Red_Channel,Green_Channel,Blue_Channel,Alpha_Channel} Color_(RGB) "Texture Channel"
// @param   texture_remap_values bool true "Texture Remap Values"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color_Saturation,Color_Hue} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @status  unverified-partial
// NOT PORTED 1:1: "Texture Channel" dropdown values are non-contiguous in PoE (0, 5, 1, 2, 3, 4); the int param
// here is the dropdown index and is mapped to the PoE value below. "Muddle Data" reads PixelTmp5.xy as in PoE.
void poeg_mask_texturestatic(vec2 uv, vec2 vtx_uv, vec2 vtx_uv2, vec4 vtx_color, vec3 world_pos, vec3 tbn_normal, vec4 pixel_tmp5,
		inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color,
		float time, float random_seed, float node_id_hash, float synced_rs_attached, float emit_seed, uint pass_id, uint group_index,
		mat4 model, sampler2D tile_ground_normal, int tile_ground_normal_mode, vec2 tile_ground_tiling, vec4 ground_scalemove_uv,
		int muddle_data, int channel_to_affect, sampler2D mask_tex, vec2 uv_rotation, int randomness_type, int uv_type,
		vec2 uv_collapse, bool uv_axis, vec4 uv_tiling, vec2 uv_tiling_multiplier, int uv_scrolling_time_function,
		vec4 uv_scrolling, vec2 ground_normals_influence, vec2 material_normals_influence, vec4 uv_offset,
		vec2 muddle_intensity, vec2 texture_mip, vec2 normals_erosion, sampler2D texture_remap, int texture_channel,
		bool texture_remap_values, int operation_on_channel, float operations_scalar) {
	vec3 h = poe_hs(poe_maskhashpos(randomness_type, node_id_hash, synced_rs_attached, random_seed, emit_seed, pass_id, group_index));
	float mip = mix(texture_mip.x, texture_mip.y, h.x);
	float rot = mix(uv_rotation.x, uv_rotation.y, h.z);
	float collapse = mix(uv_collapse.x, uv_collapse.y, h.y);
	vec2 tiling = vec2(mix(uv_tiling.x, uv_tiling.y, h.y), mix(uv_tiling.z, uv_tiling.w, h.z));
	float tiling_mult = mix(uv_tiling_multiplier.x, uv_tiling_multiplier.y, h.z);
	vec2 scroll = vec2(mix(uv_scrolling.x, uv_scrolling.y, h.x), mix(uv_scrolling.z, uv_scrolling.w, h.y));
	float ground_inf = mix(ground_normals_influence.x, ground_normals_influence.y, h.x);
	float mat_inf = mix(material_normals_influence.x, material_normals_influence.y, h.z);
	vec2 off = vec2(mix(uv_offset.x, uv_offset.y, h.x), mix(uv_offset.z, uv_offset.w, h.y));
	float muddle_int = mix(muddle_intensity.x, muddle_intensity.y, h.z);
	float erosion_k = mix(normals_erosion.x, normals_erosion.y, h.y);

	// base UV per type; the collapse factor is always taken from the pixel UV
	vec2 base;
	if (uv_type == 0) base = uv - 0.5;
	else if (uv_type == 1) base = vtx_uv - 0.5;
	else if (uv_type == 2) base = 0.0024 * world_pos.xy;
	else if (uv_type == 3) base = 0.0024 * (world_pos - model[3].xyz).xy;
	else base = vtx_uv2;
	vec2 m2 = base * poe_power(length(vec3(uv - 0.5, 0.0)), collapse);
	vec2 sel = uv_axis ? poe_polar(m2) : m2;
	float t = uv_scrolling_time_function == 0 ? time : (uv_scrolling_time_function == 1 ? vtx_color.w
			: (uv_scrolling_time_function == 2 ? vtx_color.x : (uv_scrolling_time_function == 3 ? vtx_color.y : vtx_color.z)));
	vec2 in_uv = sel * (tiling * tiling_mult) + t * scroll;
	vec2 gn = poe_materialoverridenormal(tile_ground_normal, poe_tilegrounduvs(world_pos, false, tile_ground_tiling, ground_scalemove_uv), tile_ground_normal_mode).xy;
	vec2 muddle_sel = muddle_data == 1 ? pixel_tmp5.xy : vec2(0.0);
	vec2 muv = poe_rot2(rot, in_uv) + 0.5
			+ (gn - 0.5) * 2.0 * ground_inf
			+ tbn_normal.xy * mat_inf
			+ off
			+ ((muddle_sel - 0.5) * 2.0) * muddle_int;
	vec4 color = textureLod(mask_tex, muv, mip);

	float e = poe_sat(-((poe_luma(vec3(tbn_normal.xy, 0.0)) - 0.5) * 2.0 * erosion_k));
	// PoE Texture Channel value: 0 RGB, 5 RGB*A, 1..4 R,G,B,A
	int tc = texture_channel == 0 ? 0 : (texture_channel == 1 ? 5 : texture_channel - 1);
	float chan = tc == 5 ? color.w : poe_selectchannel(color, uint(tc - 1));
	float sp = poe_curvetex(texture_remap, clamp(chan, 0.0, 1.0)) - e;
	float scalar_tex = texture_remap_values ? max(sp, 0.0) : poe_sat(sp);
	vec3 tex;
	if (tc == 5) tex = max(color.rgb - e, vec3(0.0)) * poe_curvetex(texture_remap, clamp(color.w, 0.0, 1.0));
	else if (tc > 0) tex = vec3(scalar_tex);
	else tex = max(color.rgb - e, vec3(0.0));

	vec3 cur = channel_to_affect == 0 ? albedo.rgb : (channel_to_affect == 1 ? vec3(albedo.a)
			: (channel_to_affect == 2 ? emissive : (channel_to_affect == 3 ? subsurface : specular_color)));
	vec3 res = poe_maskop(operation_on_channel, cur, tex, operations_scalar, scalar_tex);
	if (channel_to_affect == 0) albedo.rgb = res;
	albedo.a = poe_sat(channel_to_affect == 1 ? res.x : albedo.a);
	if (channel_to_affect == 2) emissive = res;
	if (channel_to_affect == 3) subsurface = res;
	if (channel_to_affect == 4) specular_color = res;
}

// @graph   general/masks/mask_texturestatic_atlas.fxgraph
// @stage   VertexInit PixelInit UVSetup Texturing
// @slot    in uv UV
// @slot    in vtx_uv VertexUV
// @slot    in vtx_uv2 VertexUV2
// @slot    in vtx_color VertexColor
// @slot    in world_pos WorldPosition
// @slot    in tbn_normal Normal
// @slot    in pixel_tmp5 PixelTmp5
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @engine  time Time
// @engine  random_seed RandomSeed
// @engine  synced_random_seed SyncedRandomSeed
// @engine  node_id_hash NodeIDHash
// @engine  tile_ground_normal TileGroundNormalTexture
// @engine  tile_ground_normal_mode TileGroundNormalSwizzle
// @engine  tile_ground_tiling TileGroundTiling
// @engine  ground_scalemove_uv GroundScaleMoveUV
// @param   muddle_data int{Disabled,Read_for_this_Graph_Only} Disabled "Muddle Data"
// @param   channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @texture mask_tex filter_linear_mipmap,repeat_enable "Texture"
// @param   uv_rotation vec2 0.0,0.0 "UV Rotation"
// @param   randomness_synchronized bool false "Randomness Type"
// @param   uv_type int{Pixel_UVs,Vertex_UVs,Secondary_UVs} Pixel_UVs "UV Type"
// @param   uv_collapse vec2 0.0,0.0 "UV Collapse"
// @param   uv_axis bool false "UV Axis"
// @param   uv_tiling vec4 1.0,1.0,1.0,1.0 "UV Tiling"
// @param   uv_scrolling_time_function int{Time,Vertex_Color_W,Vertex_Color_X,Vertex_Color_Y,Vertex_Color_Z} Time "UV Scrolling Time Function"
// @param   uv_scrolling vec4 0.0,0.0,0.0,0.0 "UV Scrolling"
// @param   ground_normals_influence vec2 0.0,0.0 "Ground Normals Influence"
// @param   material_normals_influence vec2 0.0,0.0 "Material Normals Influence"
// @param   uv_offset vec4 0.0,0.0,0.0,0.0 "UV Offset"
// @param   number_of_frames vec2 2.0,2.0 "Number of Frames"
// @param   muddle_intensity vec2 0.0,0.0 "Muddle Intensity"
// @param   texture_mip vec2 0.0,0.0 "Texture Mip"
// @param   normals_erosion vec2 0.0,0.0 "Normals Erosion"
// @param   texture_remap curve 0.0,0.0,1.0,1.0;1.0,1.0,1.0,1.0 "Texture Remap"
// @param   texture_channel int{Color_(XYZ),Red_Channel,Green_Channel,Blue_Channel,Alpha_Channel} Color_(XYZ) "Texture Channel"
// @param   texture_remap_values bool true "Texture Remap Values"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color_Saturation,Color_Hue} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @status  unverified-partial
// NOT PORTED 1:1: the atlas row offset divides by Max2.y (frame count Y) in the source graph (the column uses X);
// kept as in the graph.
void poeg_mask_texturestatic_atlas(vec2 uv, vec2 vtx_uv, vec2 vtx_uv2, vec4 vtx_color, vec3 world_pos, vec3 tbn_normal, vec4 pixel_tmp5,
		inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color,
		float time, float random_seed, float synced_random_seed, float node_id_hash,
		sampler2D tile_ground_normal, int tile_ground_normal_mode, vec2 tile_ground_tiling, vec4 ground_scalemove_uv,
		int muddle_data, int channel_to_affect, sampler2D mask_tex, vec2 uv_rotation, bool randomness_synchronized, int uv_type,
		vec2 uv_collapse, bool uv_axis, vec4 uv_tiling, int uv_scrolling_time_function,
		vec4 uv_scrolling, vec2 ground_normals_influence, vec2 material_normals_influence, vec4 uv_offset,
		vec2 number_of_frames, vec2 muddle_intensity, vec2 texture_mip, vec2 normals_erosion, sampler2D texture_remap,
		int texture_channel, bool texture_remap_values, int operation_on_channel, float operations_scalar) {
	float rs = randomness_synchronized ? synced_random_seed : random_seed;
	vec3 h0 = poe_hs(vec3(node_id_hash, rs, node_id_hash));
	vec3 h1 = poe_hs(vec3(rs, node_id_hash, node_id_hash));
	float mip = mix(texture_mip.x, texture_mip.y, h0.y);
	float rot = mix(uv_rotation.x, uv_rotation.y, h0.z);
	float collapse = mix(uv_collapse.x, uv_collapse.y, h0.x);
	vec2 tiling = vec2(mix(uv_tiling.x, uv_tiling.y, h0.x), mix(uv_tiling.z, uv_tiling.w, h0.z));
	vec2 scroll = vec2(mix(uv_scrolling.x, uv_scrolling.y, h0.y), mix(uv_scrolling.z, uv_scrolling.w, h0.x));
	float ground_inf = mix(ground_normals_influence.x, ground_normals_influence.y, h0.y);
	float mat_inf = mix(material_normals_influence.x, material_normals_influence.y, h0.z);
	vec2 off = vec2(mix(uv_offset.x, uv_offset.y, h1.y), mix(uv_offset.z, uv_offset.w, h1.z));
	float muddle_int = mix(muddle_intensity.x, muddle_intensity.y, h1.x);
	float erosion_k = mix(normals_erosion.x, normals_erosion.y, h1.z);

	vec2 base = uv_type == 0 ? uv - 0.5 : (uv_type == 1 ? vtx_uv - 0.5 : vtx_uv2);
	vec2 m2 = base * poe_power(length(vec3(uv - 0.5, 0.0)), collapse);
	vec2 sel = uv_axis ? poe_polar(m2) : m2;
	float t = uv_scrolling_time_function == 0 ? time : (uv_scrolling_time_function == 1 ? vtx_color.w
			: (uv_scrolling_time_function == 2 ? vtx_color.x : (uv_scrolling_time_function == 3 ? vtx_color.y : vtx_color.z)));
	vec2 in_uv = sel * tiling + t * scroll;
	vec2 gn = poe_materialoverridenormal(tile_ground_normal, poe_tilegrounduvs(world_pos, false, tile_ground_tiling, ground_scalemove_uv), tile_ground_normal_mode).xy;

	vec2 mf = max(round(number_of_frames), vec2(1.0));
	float total = mf.x * mf.y;
	float ft = total * h1.x;
	float f0 = ft - total * trunc(ft / total); // HLSL fmod
	float fx = f0 - mf.x * trunc(f0 / mf.x);
	vec2 atlas = vec2((1.0 / mf.x) * floor(fx), (1.0 / mf.y) * floor(f0 / mf.y));
	vec2 muddle_sel = muddle_data == 1 ? pixel_tmp5.xy : vec2(0.0);
	vec2 muv = (poe_rot2(rot, in_uv) + 0.5 + (gn - 0.5) * 2.0 * ground_inf + tbn_normal.xy * mat_inf + off) * (1.0 / mf)
			+ atlas
			+ ((muddle_sel - 0.5) * 2.0) * muddle_int;
	vec4 color = textureLod(mask_tex, muv, mip);

	float e = poe_sat(-((poe_luma(vec3(tbn_normal.xy, 0.0)) - 0.5) * 2.0 * erosion_k));
	float chan = poe_selectchannel(color, uint(texture_channel - 1));
	float sp = poe_curvetex(texture_remap, clamp(chan, 0.0, 1.0)) - e;
	float scalar_tex = texture_remap_values ? max(sp, 0.0) : poe_sat(sp);
	vec3 tex = texture_channel > 0 ? vec3(scalar_tex) : max(color.rgb - e, vec3(0.0));

	vec3 cur = channel_to_affect == 0 ? albedo.rgb : (channel_to_affect == 1 ? vec3(albedo.a)
			: (channel_to_affect == 2 ? emissive : (channel_to_affect == 3 ? subsurface : specular_color)));
	vec3 res = poe_maskop(operation_on_channel, cur, tex, operations_scalar, scalar_tex);
	if (channel_to_affect == 0) albedo.rgb = res;
	albedo.a = poe_sat(channel_to_affect == 1 ? res.x : albedo.a);
	if (channel_to_affect == 2) emissive = res;
	if (channel_to_affect == 3) subsurface = res;
	if (channel_to_affect == 4) specular_color = res;
}

// @graph   general/masks/mask_uvs_static.fxgraph
// @stage   VertexInit PixelInit UVSetup Texturing VertexOutput
// @slot    in uv UV
// @slot    in vtx_uv VertexUV
// @slot    in vtx_uv2 VertexUV2
// @slot    in world_pos WorldPosition
// @slot    in tbn_normal Normal
// @slot    in pixel_tmp5 PixelTmp5
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @engine  random_seed RandomSeed
// @engine  synced_random_seed SyncedRandomSeed
// @engine  node_id_hash NodeIDHash
// @engine  tile_ground_normal TileGroundNormalTexture
// @engine  tile_ground_normal_mode TileGroundNormalSwizzle
// @engine  tile_ground_tiling TileGroundTiling
// @engine  ground_scalemove_uv GroundScaleMoveUV
// @param   muddle_data int{Disabled,Read_for_this_Graph_Only} Disabled "Muddle Data"
// @param   channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param   mask_shape curve 0.0,1.0,-1.0,-1.0;1.0,0.0,-1.0,-1.0 "Mask Shape"
// @param   uv_selection int{Default,Vertex_UVs,Pixel_UVs,Vertex_UV2} Default "UV Selection"
// @param   ground_normals_influence vec2 0.0,0.0 "Ground Normals Influence"
// @param   randomness_synchronized bool false "Randomness Type"
// @param   material_normals_influence vec2 0.0,0.0 "Material Normals Influence"
// @param   muddle_edges_preservation vec2 0.0,0.0 "Muddle Edges Preservation"
// @param   muddle_intensity vec2 0.0,0.0 "Muddle Intensity"
// @param   mask_type int{U_Coordinate,V_Coordinate,Radial} U_Coordinate "Mask Type"
// @param   uv_influence_on_intensity vec2 0.0,0.0 "UV Influence on Intensity"
// @param   offset_adjustment vec2 0.0,0.0 "Offset Adjustment"
// @param   scale_adjustment vec2 1.0,1.0 "Scale Adjustment"
// @param   mask_ramp float 1.0 "Mask Ramp"
// @param   normals_erosion vec2 0.0,0.0 "Normals Erosion"
// @param   mask_values_unbound bool true "Mask Values"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color_Saturation,Color_Hue} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @status  unverified
void poeg_mask_uvs_static(vec2 uv, vec2 vtx_uv, vec2 vtx_uv2, vec3 world_pos, vec3 tbn_normal, vec4 pixel_tmp5,
		inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color,
		float random_seed, float synced_random_seed, float node_id_hash,
		sampler2D tile_ground_normal, int tile_ground_normal_mode, vec2 tile_ground_tiling, vec4 ground_scalemove_uv,
		int muddle_data, int channel_to_affect, sampler2D mask_shape, int uv_selection, vec2 ground_normals_influence,
		bool randomness_synchronized, vec2 material_normals_influence, vec2 muddle_edges_preservation,
		vec2 muddle_intensity, int mask_type, vec2 uv_influence_on_intensity, vec2 offset_adjustment,
		vec2 scale_adjustment, float mask_ramp, vec2 normals_erosion, bool mask_values_unbound,
		int operation_on_channel, float operations_scalar) {
	float rs = randomness_synchronized ? synced_random_seed : random_seed;
	vec3 h0 = poe_hs(vec3(rs, node_id_hash, node_id_hash));
	vec3 h1 = poe_hs(vec3(node_id_hash, rs, node_id_hash));
	vec2 uvsel = uv_selection <= 1 ? vtx_uv : (uv_selection == 2 ? uv : vtx_uv2);
	vec2 gn = poe_materialoverridenormal(tile_ground_normal, poe_tilegrounduvs(world_pos, false, tile_ground_tiling, ground_scalemove_uv), tile_ground_normal_mode).xy;
	vec2 G = (gn - 0.5) * 2.0 * mix(ground_normals_influence.x, ground_normals_influence.y, h0.x);
	vec2 M = tbn_normal.xy * mix(material_normals_influence.x, material_normals_influence.y, h0.z);
	vec2 s = muddle_data == 1 ? pixel_tmp5.xy : vec2(0.0);
	vec2 L1 = mix(2.0 * (s - 0.5), s, muddle_edges_preservation.x);
	vec2 L2 = mix(L1, s - 1.0, muddle_edges_preservation.y);
	float mi = mix(muddle_intensity.x, muddle_intensity.y, h1.x);
	vec2 sel3 = mask_type == 2 ? vec2(length(2.0 * (uvsel - 0.5))) : uvsel;
	vec2 L4 = mix(vec2(mi), mi * sel3, uv_influence_on_intensity.x);
	vec2 L3 = mix(L4, 1.0 - sel3, uv_influence_on_intensity.y);
	vec2 muddle = L2 * L3;
	vec2 m2 = uvsel + G + M + muddle;
	float coord;
	if (mask_type == 2) {
		vec2 c = (2.0 * (uvsel - 0.5) + G + M + offset_adjustment) * scale_adjustment;
		coord = length(c) + poe_luma(vec3(muddle, 0.0));
	} else {
		coord = mask_type == 1 ? m2.y : m2.x;
	}
	float e = poe_sat(-((poe_luma(vec3(tbn_normal.xy, 0.0)) - 0.5) * 2.0 * mix(normals_erosion.x, normals_erosion.y, h0.y)));
	float mask = poe_curvetex(mask_shape, clamp(poe_power(poe_sat(coord), mask_ramp), 0.0, 1.0)) - e;
	float mask_val = mask_values_unbound ? max(mask, 0.0) : poe_sat(mask);
	vec3 tex = vec3(mask_val);

	vec3 cur = channel_to_affect == 0 ? albedo.rgb : (channel_to_affect == 1 ? vec3(albedo.a)
			: (channel_to_affect == 2 ? emissive : (channel_to_affect == 3 ? subsurface : specular_color)));
	vec3 res = poe_maskop(operation_on_channel, cur, tex, operations_scalar, mask_val);
	if (channel_to_affect == 0) albedo.rgb = res;
	albedo.a = poe_sat(channel_to_affect == 1 ? res.x : albedo.a);
	if (channel_to_affect == 2) emissive = res;
	if (channel_to_affect == 3) subsurface = res;
	if (channel_to_affect == 4) specular_color = res;
}

// ------------------------------------------------------------------ per-particle random-seed multipliers

// @graph   general/particlerandomseed/perparticle_albedo2colors.fxgraph
// @stage   Texturing_Final
// @slot    inout albedo AlbedoColor
// @engine  random_seed RandomSeed
// @param   color_a vec3 15.0,1.0,1.0 "02. Color A"
// @param   color_b vec3 0.0,1.0,15.0 "03. Color B"
// @param   variance_steepness vec2 0.0,0.0 "01. Variance Steepness"
// @param   min_max_variance vec2 0.0,1.0 "00. Min & Max Variance"
// @status  unverified
void poeg_perparticle_albedo2colors(inout vec4 albedo, float random_seed, vec3 color_a, vec3 color_b,
		vec2 variance_steepness, vec2 min_max_variance) {
	float v = poe_perparticlevariance(random_seed, variance_steepness, min_max_variance);
	albedo.rgb *= mix(color_a, color_b, v);
}

// @graph   general/particlerandomseed/perparticle_albedohueshift.fxgraph
// @stage   Texturing_Final
// @slot    inout albedo AlbedoColor
// @engine  random_seed RandomSeed
// @param   min_max_variance vec2 0.0,1.0 "00. Min & Max Variance"
// @param   variance_steepness vec2 0.0,0.0 "01. Variance Steepness"
// @status  unverified
void poeg_perparticle_albedohueshift(inout vec4 albedo, float random_seed, vec2 min_max_variance, vec2 variance_steepness) {
	float v = poe_perparticlevariance(random_seed, variance_steepness, min_max_variance);
	albedo.rgb = poe_remap_hue(albedo.rgb, 360.0 * v, 0.5, 0.5);
}

// @graph   general/particlerandomseed/perparticle_albedomulti.fxgraph
// @stage   Texturing_Final
// @slot    inout albedo AlbedoColor
// @engine  random_seed RandomSeed
// @param   min_max_variance vec2 0.0,1.0 "00. Min & Max Variance"
// @param   variance_steepness vec2 0.0,0.0 "01. Variance Steepness"
// @status  unverified
void poeg_perparticle_albedomulti(inout vec4 albedo, float random_seed, vec2 min_max_variance, vec2 variance_steepness) {
	float v = poe_perparticlevariance(random_seed, variance_steepness, min_max_variance);
	albedo.rgb *= v;
}

// @graph   general/particlerandomseed/perparticle_albedomulti_tex.fxgraph
// @stage   Texturing
// @slot    inout albedo AlbedoColor
// @engine  random_seed RandomSeed
// @param   min_max_variance vec2 0.0,1.0 "00. Min & Max Variance"
// @param   variance_steepness vec2 0.0,0.0 "01. Variance Steepness"
// @status  unverified
void poeg_perparticle_albedomulti_tex(inout vec4 albedo, float random_seed, vec2 min_max_variance, vec2 variance_steepness) {
	float v = poe_perparticlevariance(random_seed, variance_steepness, min_max_variance);
	albedo.rgb *= v;
}

// @graph   general/particlerandomseed/perparticle_alphamulti.fxgraph
// @stage   Texturing_Final
// @slot    inout albedo AlbedoColor
// @engine  random_seed RandomSeed
// @param   min_max_variance vec2 1.0,2.0 "00. Min & Max Variance"
// @param   variance_steepness vec2 0.0,0.0 "01. Variance Steepness"
// @status  unverified
void poeg_perparticle_alphamulti(inout vec4 albedo, float random_seed, vec2 min_max_variance, vec2 variance_steepness) {
	float v = poe_perparticlevariance(random_seed, variance_steepness, min_max_variance);
	albedo.a *= v;
}

// @graph   general/particlerandomseed/perparticle_alphamulti_tex.fxgraph
// @stage   Texturing
// @slot    inout albedo AlbedoColor
// @engine  random_seed RandomSeed
// @param   variance_steepness vec2 0.0,0.0 "01. Variance Steepness"
// @param   min_max_variance vec2 1.0,2.0 "00. Min & Max Variance"
// @status  unverified
void poeg_perparticle_alphamulti_tex(inout vec4 albedo, float random_seed, vec2 variance_steepness, vec2 min_max_variance) {
	float v = poe_perparticlevariance(random_seed, variance_steepness, min_max_variance);
	albedo.a *= v;
}

// @graph   general/particlerandomseed/perparticle_sssmulti.fxgraph
// @stage   Texturing_Final
// @slot    inout subsurface SubsurfaceColor
// @engine  random_seed RandomSeed
// @param   min_max_variance vec2 0.0,1.0 "00. Min & Max Variance"
// @param   variance_steepness vec2 0.0,0.0 "01. Variance Steepness"
// @status  unverified
void poeg_perparticle_sssmulti(inout vec3 subsurface, float random_seed, vec2 min_max_variance, vec2 variance_steepness) {
	float v = poe_perparticlevariance(random_seed, variance_steepness, min_max_variance);
	subsurface *= v;
}

// @graph   general/particlerandomseed/perparticle_ssssaturation.fxgraph
// @stage   Texturing_Final
// @slot    inout subsurface SubsurfaceColor
// @engine  random_seed RandomSeed
// @param   min_max_variance vec2 0.0,1.0 "00. Min & Max Variance"
// @param   variance_steepness vec2 0.0,0.0 "01. Variance Steepness"
// @status  unverified
void poeg_perparticle_ssssaturation(inout vec3 subsurface, float random_seed, vec2 min_max_variance, vec2 variance_steepness) {
	float v = poe_perparticlevariance(random_seed, variance_steepness, min_max_variance);
	subsurface = poe_remap_hue(subsurface, 0.0, v, 0.5);
}

// ------------------------------------------------------------------ runes

// @graph   general/runes/runedraw.fxgraph
// @stage   UVSetup_Calc Texturing_Final Texturing Texturing_Init
// @slot    in uv UV
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @engine  vtx_color VertexColor
// @engine  uv2 VertexVariance
// @param   invert_stages bool false "- Invert Stages"
// @param   debugger float 0.1 "- DEBUGGER"
// @param   debug_graph bool false "- DEBUG GRAPH"
// @param   fade_when_to_start float 0.5 "11. FADE STAGE - When to Start"
// @param   draw_threshold float 0.0 "10. DRAW STAGE - Threshold"
// @texture rune_tex filter_linear_mipmap,repeat_enable "00. BASE RUNE Texture"
// @param   flip_texture_x bool false "- Flip Texture X"
// @param   flip_texture_y bool false "- Flip Texture Y"
// @param   rune_rotation_move vec3 0.0,0.0,0.0 "03. Rune Rotation & Move"
// @param   uv_pivot_rotation_fix vec2 0.5,0.5 "- UV Pivot Rotation Fix"
// @param   rune_masking_smoothstep vec2 0.0,0.0 "02. Rune Masking Smoothstep"
// @texture mask_tex filter_linear_mipmap,repeat_enable "01. BASE RUNE Masking"
// @texture muddle_tex filter_linear_mipmap,repeat_enable "04. RUNE Masking Muddle"
// @param   luma_compensator float 0.0 "06. Luma Compensator"
// @param   base_rune_rgb_intensity vec4 1.0,1.0,1.0,1.0 "05. Base Rune RGB Intensity"
// @param   final_luminance_smoothstep vec2 0.0,0.0 "25. Final Luminance Smoothstep"
// @param   draw_leading_delay float 0.0 "09. DRAW STAGE - Leading Delay"
// @param   draw_lead_rgb vec3 15.0,0.0,0.0 "07. DRAW STAGE - Lead RGB"
// @param   draw_lead_masking_smoothstep vec2 1.0,0.9 "08. DRAW STAGE - Lead Masking Smoothstep"
// @param   fade_booster float 1.35 "15. FADE STAGE - Fade Booster"
// @param   fade_texture_threshold float 0.9 "14. FADE STAGE - Texture Threshold"
// @texture fade_tex filter_linear_mipmap,repeat_enable "12. FADE STAGE - Fade Texture"
// @param   fade_texture_tile vec2 1.0,1.0 "13. FADE STAGE - Texture Tile"
// @param   fade_invert_color_multi bool false "18. FADE STAGE - Invert Color Multi"
// @param   fade_color_multi_curve float 5.0 "17. FADE STAGE - Color Multi Curve"
// @param   fade_color_multi bool false "16. FADE STAGE - Color Multi"
// @param   fade_invert_glow_alpha bool false "21. FADE STAGE - Invert Glow Alpha"
// @param   fade_glow_alpha_curve float 2.5 "20. FADE STAGE - Glow Alpha Curve"
// @param   fade_glow_alpha_smoothstep vec2 0.0,0.0 "24. FADE STAGE - Glow Alpha Smoothstep"
// @param   fade_glow_alpha_scale float 1.0 "22. FADE STAGE - Glow Alpha Scale"
// @param   fade_glow_alpha_color vec4 0.0,0.5,2.0,1.0 "23. FADE STAGE - Glow Alpha Color"
// @param   fade_glow_alpha bool false "19. FADE STAGE - Glow Alpha"
// @status  unverified-partial
// NOT PORTED 1:1: MuddleTex "variance" is FromVertexVariance; taken as uv2.x (the node's channel is not
// visible in the dump). The MuddleTex freq 1 / scroll 0 / intensity 0 constants make it an identity on the UV.
// The "- UV Pivot Rotation Fix" default is unset in the graph; 0.5,0.5 assumed (centre).
void poeg_runedraw(vec2 uv, inout vec4 albedo, inout vec3 emissive, vec4 vtx_color, vec2 uv2,
		bool invert_stages, float debugger, bool debug_graph, float fade_when_to_start, float draw_threshold,
		sampler2D rune_tex, bool flip_texture_x, bool flip_texture_y, vec3 rune_rotation_move, vec2 uv_pivot_rotation_fix,
		vec2 rune_masking_smoothstep, sampler2D mask_tex, sampler2D muddle_tex, float luma_compensator,
		vec4 base_rune_rgb_intensity, vec2 final_luminance_smoothstep, float draw_leading_delay, vec3 draw_lead_rgb,
		vec2 draw_lead_masking_smoothstep, float fade_booster, float fade_texture_threshold, sampler2D fade_tex,
		vec2 fade_texture_tile, bool fade_invert_color_multi, float fade_color_multi_curve, bool fade_color_multi,
		bool fade_invert_glow_alpha, float fade_glow_alpha_curve, vec2 fade_glow_alpha_smoothstep,
		float fade_glow_alpha_scale, vec4 fade_glow_alpha_color, bool fade_glow_alpha) {
	float fade = mix(mix(vtx_color.w, 1.0 - vtx_color.w, invert_stages ? 1.0 : 0.0), debugger, debug_graph ? 1.0 : 0.0);
	float sat_fade = poe_sat(fade);
	vec2 flip = vec2(flip_texture_x ? -1.0 : 1.0, flip_texture_y ? -1.0 : 1.0);
	vec2 uvr = flip * poe_rotateuv(6.28318977 * rune_rotation_move.x, uv, uv_pivot_rotation_fix)
			+ vec2(rune_rotation_move.y, rune_rotation_move.z);
	float lum_r = poe_luma(texture(rune_tex, uvr).rgb);
	vec2 muv = poe_muddletex(muddle_tex, false, uvr, 1.0, vec2(0.0), 0.0, uv2.x, 0.0);
	float lum_m = poe_luma(texture(mask_tex, muv).rgb);

	float when = clamp(fade_when_to_start, 0.0, 0.99);
	float a = poe_sat(poe_fit(sat_fade, when, 0.0, 0.0, 1.0));
	float thr_trunc = trunc(draw_threshold);
	float thr_sat = poe_sat(draw_threshold);
	float center_d = poe_fit(a, 0.0, 1.0, 0.0, mix(1.165, 1.05, thr_trunc));
	// PoE: FitRange constants {in_max 1.0; out_min 0.95; out_max 1.0}, in_min 0
	float steep_d = poe_fit(thr_sat, 0.0, 1.0, 0.95, 1.0);

	// Texturing_Init
	albedo.w = albedo.w * (poe_ss(center_d, steep_d, lum_r) * poe_ss(rune_masking_smoothstep.x, rune_masking_smoothstep.y, lum_m));
	albedo.rgb = poe_sat3(albedo.rgb * ((1.0 - lum_r) * luma_compensator + poe_sat(lum_r)))
			* base_rune_rgb_intensity.xyz * base_rune_rgb_intensity.w;

	// Texturing
	albedo.rgb *= poe_ss(final_luminance_smoothstep.x, final_luminance_smoothstep.y, albedo.w);
	float center_e = poe_fit(poe_sat(center_d), 0.0, 1.0, 0.0, mix(1.1, 1.05, thr_trunc));
	float ss4 = poe_ss(center_e, steep_d, 0.1 * draw_leading_delay + lum_r);
	float ss5 = poe_ss(draw_lead_masking_smoothstep.x, draw_lead_masking_smoothstep.y, lum_m);
	emissive = mix(vec3(0.0), draw_lead_rgb * (1.0 - ss4), ss5);

	// Texturing_Final
	float fit3 = poe_fit(sat_fade, when, 1.0, 0.0, clamp(fade_booster, 1.0, 5.0));
	float s3 = poe_sat(fit3);
	float fade_lum = poe_luma(texture(fade_tex, flip * (fade_texture_tile * uv)).rgb);
	albedo.w = albedo.w * poe_ss(fit3, clamp(fade_texture_threshold, 0.85, 1.0), fade_lum);
	float cm_base = mix(1.0 - s3, s3, fade_invert_color_multi ? 1.0 : 0.0);
	albedo.rgb = mix(albedo.rgb, albedo.rgb * poe_power(cm_base, clamp(fade_color_multi_curve, 0.001, 255.0)),
			fade_color_multi ? 1.0 : 0.0);
	float glow_base = mix(s3, 1.0 - s3, fade_invert_glow_alpha ? 1.0 : 0.0);
	float ss7 = poe_ss(fade_glow_alpha_smoothstep.x, fade_glow_alpha_smoothstep.y,
			poe_sat(mix(1.0, 1.0 - albedo.w, fade_glow_alpha_scale)));
	vec3 glow = poe_power(glow_base, clamp(fade_glow_alpha_curve, 0.001, 255.0))
			* (ss7 * fade_glow_alpha_color.xyz * fade_glow_alpha_color.w);
	emissive = mix(emissive, emissive + glow, fade_glow_alpha ? 1.0 : 0.0);
}

// @graph   general/runes/utility/runedraw_rgb_mask.fxgraph
// @stage   UVSetup_Final Texturing_Final
// @slot    in uv UV
// @slot    inout albedo AlbedoColor
// @param   r_color vec3 1.0,0.1,0.0 "00. R Color"
// @texture color_mask filter_linear_mipmap,repeat_enable "- Color Mask"
// @param   rotate_uv float 0.0 "05. Rotate UV"
// @param   uv_pivot_fix vec2 -0.5,-0.5 "- UV Pivot Fix"
// @param   uv_tile_move vec4 1.0,1.0,0.0,0.0 "04. UV Tile & Move"
// @param   blur_level float 0.0 "- Blur Level"
// @param   use_r bool false "- 01. Use R Channel"
// @param   g_color vec3 0.065,0.12,1.0 "01. G Color"
// @param   use_g bool false "- 02. Use G Channel"
// @param   b_color vec3 0.3,0.4,1.0 "02. B Color"
// @param   use_b bool false "- 03. Use B Channel"
// @param   dont_saturate bool false "- DONT SATURATE"
// @param   final_intensity float 10.0 "03. Final Intensity Multiplier"
// @status  unverified
void poeg_runedraw_rgb_mask(vec2 uv, inout vec4 albedo, vec3 r_color, sampler2D color_mask, float rotate_uv, vec2 uv_pivot_fix,
		vec4 uv_tile_move, float blur_level, bool use_r, vec3 g_color, bool use_g, vec3 b_color, bool use_b,
		bool dont_saturate, float final_intensity) {
	vec2 muv = poe_rotateuv(rotate_uv * 3.14, uv, uv_pivot_fix) * uv_tile_move.xy + uv_tile_move.zw;
	vec4 m = textureLod(color_mask, muv, blur_level * 10.0);
	vec3 base = albedo.rgb;
	vec3 r = mix(base, base * r_color, m.x * (use_r ? 1.0 : 0.0));
	vec3 g = mix(r, base * g_color, m.y * (use_g ? 1.0 : 0.0));
	vec3 b = mix(g, base * b_color, m.z * (use_b ? 1.0 : 0.0));
	albedo.rgb = mix(poe_sat3(b), b, dont_saturate ? 1.0 : 0.0) * final_intensity;
}

// @graph   general/runes/utility/runedraw_rgb_mask_emissive.fxgraph
// @stage   UVSetup_Final Texturing_Final
// @slot    in uv UV
// @slot    inout emissive EmissiveColor
// @param   r_color vec3 1.0,0.1,0.0 "00. R Color"
// @texture color_mask filter_linear_mipmap,repeat_enable "- Color Mask"
// @param   rotate_uv float 0.0 "05. Rotate UV"
// @param   uv_pivot_fix vec2 -0.5,-0.5 "- UV Pivot Fix"
// @param   uv_tile_move vec4 1.0,1.0,0.0,0.0 "04. UV Tile & Move"
// @param   blur_level float 0.0 "- Blur Level"
// @param   use_r bool false "- 01. Use R Channel"
// @param   g_color vec3 0.065,0.12,1.0 "01. G Color"
// @param   use_g bool false "- 02. Use G Channel"
// @param   b_color vec3 0.3,0.4,1.0 "02. B Color"
// @param   use_b bool false "- 03. Use B Channel"
// @param   dont_saturate bool false "- DONT SATURATE"
// @param   final_intensity float 10.0 "03. Final Intensity Multiplier"
// @status  unverified
void poeg_runedraw_rgb_mask_emissive(vec2 uv, inout vec3 emissive, vec3 r_color, sampler2D color_mask, float rotate_uv, vec2 uv_pivot_fix,
		vec4 uv_tile_move, float blur_level, bool use_r, vec3 g_color, bool use_g, vec3 b_color, bool use_b,
		bool dont_saturate, float final_intensity) {
	vec2 muv = poe_rotateuv(rotate_uv * 3.14, uv, uv_pivot_fix) * uv_tile_move.xy + uv_tile_move.zw;
	vec4 m = textureLod(color_mask, muv, blur_level * 10.0);
	vec3 base = emissive;
	vec3 r = mix(base, base * r_color, m.x * (use_r ? 1.0 : 0.0));
	vec3 g = mix(r, base * g_color, m.y * (use_g ? 1.0 : 0.0));
	vec3 b = mix(g, base * b_color, m.z * (use_b ? 1.0 : 0.0));
	emissive = mix(poe_sat3(b), b, dont_saturate ? 1.0 : 0.0) * final_intensity;
}

// ------------------------------------------------------------------ samplers

// @graph   general/samplers/basic_colournovtxdata.fxgraph
// @stage   UVSetup_Final Animation Texturing_Init
// @slot    in uv UV
// @slot    in vtx_color VertexColor
// @slot    inout albedo AlbedoColor
// @slot    out specular_power SpecularPower
// @slot    out specular_color SpecularColor
// @texture color_tex filter_linear_mipmap,repeat_enable "00. Texture"
// @param   vtx_alpha_influence float 0.0 "01. VTX Alpha Influence"
// @param   spec_power float 5.0 "Specular Power"
// @param   spec_intensity float 0.0 "Specular Intensity"
// @status  unverified
void poeg_basic_colournovtxdata(vec2 uv, vec4 vtx_color, inout vec4 albedo, out float specular_power, out vec3 specular_color,
		sampler2D color_tex, float vtx_alpha_influence, float spec_power, float spec_intensity) {
	vec4 t = texture(color_tex, uv);
	albedo.rgb = t.rgb;
	albedo.a = mix(t.a, t.a * vtx_color.w, vtx_alpha_influence);
	specular_power = spec_power;
	specular_color = vec3(spec_intensity);
}

// @graph   general/samplers/basic_flipbook.fxgraph
// @stage   UVSetup_Final Texturing_Init
// @slot    in uv UV
// @slot    inout albedo AlbedoColor
// @slot    out specular_power SpecularPower
// @slot    out specular_color SpecularColor
// @engine  vtx_color VertexColor
// @engine  random_seed RandomSeed
// @texture flipbook_tex filter_linear_mipmap,repeat_enable "00. Flipbook Texture"
// @param   frames vec2 16.0,16.0 "01. Number of Frames X & Y"
// @param   random_frame bool false "- Random Frame per Particle"
// @param   offset_per_particle bool false "- Animation Offset per Particle"
// @param   anim_controls vec4 0.0,1.0,0.0,1.0 "03. Animation Controls"
// @param   anim_speed_curve vec2 1.0,1.0 "02. Animation Speed & Curve"
// @status  unverified
void poeg_basic_flipbook(vec2 uv, inout vec4 albedo, out float specular_power, out vec3 specular_color,
		vec4 vtx_color, float random_seed, sampler2D flipbook_tex, vec2 frames, bool random_frame,
		bool offset_per_particle, vec4 anim_controls, vec2 anim_speed_curve) {
	float frame = poe_flipbookframe(vtx_color.w, anim_speed_curve, anim_controls, random_frame, offset_per_particle, random_seed);
	albedo.rgb = poe_flipbooksample(flipbook_tex, uv, frame, frames).rgb;
	specular_power = 5.0; // PoE: 5.0
	specular_color = vec3(0.0); // PoE: 0
}

// @graph   general/samplers/basic_flipbookpbr.fxgraph
// @stage   UVSetup_Final Texturing_Init
// @slot    in uv UV
// @slot    inout albedo AlbedoColor
// @slot    out tbn_normal Normal
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @slot    inout indirect_color IndirectColor
// @engine  vtx_color VertexColor
// @engine  random_seed RandomSeed
// @texture albedo_tex filter_linear_mipmap,repeat_enable,source_color "00. Flipbook Albedo"
// @param   frames vec2 16.0,16.0 "04. Number of Frames X & Y"
// @param   random_frame bool false "- Random Frame per Particle"
// @param   offset_per_particle bool false "- Animation Offset per Particle"
// @param   anim_controls vec4 0.0,1.0,0.0,1.0 "06. Animation Controls"
// @param   anim_speed_curve vec2 1.0,1.0 "05. Animation Speed & Curve"
// @texture normal_tex filter_linear_mipmap,repeat_enable "01. Flipbook Normal"
// @param   normal_intensity float 1.0 "02. Normal Intensity"
// @param   use_roughness bool false "03. Use Roughness"
// @status  unverified
void poeg_basic_flipbookpbr(vec2 uv, inout vec4 albedo, out vec3 tbn_normal, out float glossiness, out vec3 specular_color,
		inout vec4 indirect_color, vec4 vtx_color, float random_seed, sampler2D albedo_tex, vec2 frames,
		bool random_frame, bool offset_per_particle, vec4 anim_controls, vec2 anim_speed_curve,
		sampler2D normal_tex, float normal_intensity, bool use_roughness) {
	float frame = poe_flipbookframe(vtx_color.w, anim_speed_curve, anim_controls, random_frame, offset_per_particle, random_seed);
	albedo.rgb = poe_flipbooksample(albedo_tex, uv, frame, frames).rgb;
	vec4 nrm = poe_flipbooksample(normal_tex, uv, frame, frames);
	tbn_normal = poe_normaltextotbn(nrm.x, nrm.y, normal_intensity);
	glossiness = mix(nrm.w, 1.0 - nrm.w, use_roughness ? 1.0 : 0.0);
	specular_color = vec3(0.04); // PoE: 0.04
	indirect_color = vec4(indirect_color.xyz, nrm.z);
}

// @graph   general/samplers/basicfade_fresnel.fxgraph
// @stage   VertexInit Texturing
// @slot    in vtx_color VertexColor
// @slot    in world_pos WorldPosition
// @slot    inout albedo AlbedoColor
// @slot    in tbn_normal Normal
// @engine  tbn_basis TbnBasis
// @engine  camera_pos CameraPosition
// @param   fresnel_mask_smoothstep vec2 0.0,0.0 "02. Fresnel Mask Smoothstep"
// @param   alpha_power float 1.0 "01. Alpha Power"
// @param   fade_controls vec4 0.0,1.0,-1.0,1.0 "00. Fade Controls"
// @param   invert_fresnel_mask bool false "- Invert Fresnel Mask"
// @status  unverified
void poeg_basicfade_fresnel(vec4 vtx_color, vec3 world_pos, inout vec4 albedo, vec3 tbn_normal, mat3 tbn_basis, vec3 camera_pos,
		vec2 fresnel_mask_smoothstep, float alpha_power, vec4 fade_controls, bool invert_fresnel_mask) {
	float d = dot(normalize(camera_pos - world_pos), tbn_normal * tbn_basis);
	float fres = mix(1.0 - d, d, invert_fresnel_mask ? 1.0 : 0.0);
	float a = poe_power(poe_sat(vtx_color.w), alpha_power);
	float fit4 = poe_sat(poe_fit(a, poe_sat(fade_controls.x), poe_sat(fade_controls.y), 0.0, 1.0));
	float steep = poe_fit(fit4, 0.0, 1.0, clamp(fade_controls.z, -1.0, 1.0), fade_controls.w);
	float inner = poe_ss(-0.01, steep, fres);
	float outer = poe_ss(fresnel_mask_smoothstep.x, fresnel_mask_smoothstep.y, inner);
	albedo.w *= outer;
}

// ------------------------------------------------------------------ misc texturing

// @graph   general/multiplytexalpha.fxgraph
// @stage   VertexInit Texturing
// @slot    in vtx_uv VertexUV
// @slot    inout albedo AlbedoColor
// @texture mask_tex filter_linear_mipmap,repeat_enable,source_color "Mask_tex"
// @param   scale float 1.0 "scale"
// @status  unverified
void poeg_multiplytexalpha(vec2 vtx_uv, inout vec4 albedo, sampler2D mask_tex, float scale) {
	vec4 t = texture(mask_tex, vtx_uv);
	albedo.a *= t.a;
	albedo.rgb = albedo.rgb * t.rgb * scale;
}

// @graph   general/normaldetail_tex.fxgraph
// @stage   UVSetup Texturing_Final
// @slot    in uv UV
// @slot    inout tbn_normal Normal
// @engine  time Time
// @param   texture_tiling vec2 1.0,1.0 "Texture_Tiling"
// @param   texture_scroll vec2 0.0,-0.08 "Texture_Scroll"
// @texture normal_tex filter_linear_mipmap,repeat_enable "Normal_Tex"
// @param   normal_tex_flip_g bool false "Normal_Tex_Flip_G"
// @param   normal_scales vec2 1.0,1.0 "Normal_Scales"
// @status  unverified
void poeg_normaldetail_tex(vec2 uv, inout vec3 tbn_normal, float time, vec2 texture_tiling, vec2 texture_scroll,
		sampler2D normal_tex, bool normal_tex_flip_g, vec2 normal_scales) {
	vec4 t = texture(normal_tex, uv * texture_tiling + texture_scroll * time);
	float y = normal_tex_flip_g ? 1.0 - t.y : t.y;
	tbn_normal = poe_combinetbnnormals(tbn_normal, poe_normaltextotbn(t.x, y, 1.0), normal_scales.x, normal_scales.y);
}

// @graph   general/shimmer.fxgraph
// @stage   Texturing
// @slot    inout albedo AlbedoColor
// @status  unverified
void poeg_shimmer(inout vec4 albedo) {
	vec2 t = (2.0 * albedo.xy - 1.0) * albedo.w;
	albedo = vec4(max(t, vec2(0.0)), max(-t, vec2(0.0)));
}

// @graph   general/shimmermulti.fxgraph
// @stage   Texturing_Final
// @slot    inout albedo AlbedoColor
// @param   shimmer_multi float 1.0 "- Shimmer Multi"
// @param   individual_ctrls vec4 1.0,1.0,1.0,1.0 "- Individual CTRLs"
// @status  unverified
void poeg_shimmermulti(inout vec4 albedo, float shimmer_multi, vec4 individual_ctrls) {
	albedo = albedo * shimmer_multi * individual_ctrls;
}

// @graph   general/smoothstepfade.fxgraph
// @stage   Texturing_Final
// @slot    inout albedo AlbedoColor
// @slot    in tbn_normal Normal
// @param   steepness float 0.7 "Steepness"
// @param   center_point float 1.0 "CenterPoint"
// @param   stepped_fade bool false "Stepped Fade"
// @param   steps_number float 9.0 "Steps Number"
// @status  unverified
void poeg_smoothstepfade(inout vec4 albedo, vec3 tbn_normal, float steepness, float center_point, bool stepped_fade, float steps_number) {
	float a = stepped_fade ? ceil(albedo.w * steps_number) / steps_number : albedo.w;
	albedo.w = poe_ss(center_point * tbn_normal.z, steepness, a);
}

// @graph   general/softalphaparticle.fxgraph
// @stage   Texturing
// @slot    in world_pos WorldPosition
// @slot    in view_pos ViewPosition
// @slot    inout albedo AlbedoColor
// @engine  depth_texture SceneDepth
// @engine  screen_uv ScreenUV
// @engine  inv_proj InvProjection
// @param   distance_center_steepness vec2 0.0,0.0 "Distance Center & Steepness"
// @param   distance float 20.0 "Distance"
// @status  unverified
void poeg_softalphaparticle(vec3 world_pos, vec3 view_pos, inout vec4 albedo,
		sampler2D depth_texture, vec2 screen_uv, mat4 inv_proj,
		vec2 distance_center_steepness, float distance) {
	float dd = poe_depth_distance_cm(depth_texture, screen_uv, inv_proj, view_pos);
#ifndef POE_PARTICLES
	if (dd < 0.0) discard; // PoE DepthDistance discards behind-scene pixels
#endif
	float d = abs(distance) > 0.0 ? dd / distance : 0.0;
	float s = poe_sat(poe_ss(distance_center_steepness.x, distance_center_steepness.y, d));
	albedo.a *= s;
}

// @graph   general/sssmult.fxgraph
// @stage   Texturing
// @slot    inout subsurface SubsurfaceColor
// @slot    out translucency Translucency
// @slot    out front_scattering FrontScattering
// @param   sss_mult_rgb vec3 1.0,1.0,1.0 "SSS_MultRGB"
// @param   sss_mult_a float 1.0 "SSS_MultA"
// @param   sss_translucency float 1.0 "SSS_Translucency"
// @param   sss_fscattering float 1.0 "SSS_FScattering"
// @status  unverified
void poeg_sssmult(inout vec3 subsurface, out float translucency, out float front_scattering,
		vec3 sss_mult_rgb, float sss_mult_a, float sss_translucency, float sss_fscattering) {
	subsurface = subsurface * (sss_mult_rgb * sss_mult_a);
	translucency = sss_translucency;
	front_scattering = sss_fscattering;
}

// @graph   general/subsurfaceshadows.fxgraph
// @stage   Texturing_Final
// @slot    in world_pos WorldPosition
// @slot    out subsurface_world_pos SubsurfacePos
// @slot    out subsurface_seed SubsurfaceSeed
// @engine  camera_pos CameraPosition
// @engine  bayer_noise ReadBayerNoise
// @param   depth float 10.0 "01. Depth"
// @param   noise_bias float 0.0 "02. Noise bias"
// @status  unverified-partial
// NOT PORTED: the graph feeds WriteSubsurfacePos (world position pushed `depth` cm along the view ray plus a
// bayer-noise seed) which no Godot slot consumes yet. The two values are emitted as out params for a caller.
void poeg_subsurfaceshadows(vec3 world_pos, out vec3 subsurface_world_pos, out float subsurface_seed,
		vec3 camera_pos, float bayer_noise, float depth, float noise_bias) {
	subsurface_world_pos = world_pos + normalize(world_pos - camera_pos) * depth;
	subsurface_seed = bayer_noise + noise_bias;
}

// ------------------------------------------------------------------ trails

// @graph   general/trails/alpha_emitalpha.fxgraph
// @stage   PixelInit Texturing
// @slot    inout albedo AlbedoColor
// @engine  trail_start_time TrailStartTime
// @engine  random_seed RandomSeed
// @param   emit_alpha_curve curve 0.0,0.0,0.0,2.0;0.5,1.0,0.0,0.0;1.0,0.0,-2.0,0.0 "00. Emit Alpha Curve"
// @param   total_trail_time float 1.0 "- Total Trail Time"
// @param   erosion_intensity float 0.0 "01. Erosion Intensity"
// @status  unverified
void poeg_alpha_emitalpha(inout vec4 albedo, float trail_start_time, float random_seed,
		sampler2D emit_alpha_curve, float total_trail_time, float erosion_intensity) {
	// PoE: Spline5 variance 0.0 (allow_variance set but unused)
	float c = clamp(poe_samplespline5(emit_alpha_curve, 0.0, poe_sat(poe_divide(trail_start_time, total_trail_time)), random_seed), 0.0, 1.0);
	albedo.w = mix(albedo.w * c, albedo.w - (1.0 - c), erosion_intensity);
}

// @graph   general/trails/alpha_texture_mask.fxgraph
// @stage   PixelInit Texturing_Init
// @slot    inout albedo AlbedoColor
// @engine  trail_uv_moving_normalized TrailUVMovingNormalized
// @engine  trail_uv_moving_square TrailUVMovingSquare
// @engine  trail_uv_standing_normalized TrailUVStandingNormalized
// @engine  trail_uv_standing_square TrailUVStandingSquare
// @engine  time Time
// @engine  random_seed RandomSeed
// @param   texture_smoothstep vec2 0.0,0.0 "05. Texture Smoothstep"
// @texture mask_tex filter_linear_mipmap,repeat_enable "00. Mask Texture ( GRAYSCALE )"
// @param   rotate_uv float 0.0 "- Rotate UV"
// @param   uv_selection int{Moving,Moving_Squared,Standing,Standing_Squared} Moving "- UV Selection"
// @param   texture_skewing float 0.0 "04. Texture Skewing"
// @param   texture_tile vec2 1.0,1.0 "02. Texture Tile"
// @param   texture_scrolling vec2 0.0,0.0 "03. Texture Scrolling"
// @param   uv_random_offset_per_trail int{No_Randomness,Random_U_and_V,Random_U,Random_V} Random_U_and_V "- UV Random Offset per Trail"
// @param   uv_offset vec2 0.0,0.5 "- UV Offset"
// @param   invert_luminance bool false "- Invert Luminance"
// @param   mask_solidness float 0.0 "01. Mask Solidness"
// @param   uv_offset_per_trail bool false "- UV Offset per Trail"
// @param   u_offset_per_trail bool false "- U Offset per Trail"
// @param   v_offset_per_trail bool false "- V Offset per Trail"
// @status  unverified
// The three "... Offset per Trail" bools feed a branch with no output in the graph; accepted and unused.
void poeg_alpha_texture_mask(inout vec4 albedo, vec2 trail_uv_moving_normalized, vec2 trail_uv_moving_square,
		vec2 trail_uv_standing_normalized, vec2 trail_uv_standing_square, float time, float random_seed,
		vec2 texture_smoothstep, sampler2D mask_tex, float rotate_uv, int uv_selection, float texture_skewing,
		vec2 texture_tile, vec2 texture_scrolling, int uv_random_offset_per_trail, vec2 uv_offset,
		bool invert_luminance, float mask_solidness, bool uv_offset_per_trail, bool u_offset_per_trail,
		bool v_offset_per_trail) {
	vec2 sel;
	if (uv_selection == 0) sel = trail_uv_moving_normalized + vec2(0.0, -0.5);
	else if (uv_selection == 1) sel = trail_uv_moving_square;
	else if (uv_selection == 2) sel = trail_uv_standing_normalized + vec2(0.0, -0.5);
	else sel = trail_uv_standing_square;
	vec2 skewed = sel + vec2(texture_skewing * sel.y, 0.0);
	vec2 uv1 = skewed * texture_tile + fract(texture_scrolling * time);
	float rnd = 400.0 * 2.0 * (random_seed - 0.5);
	vec2 rnd_off = uv_random_offset_per_trail == 1 ? vec2(rnd, rnd)
			: (uv_random_offset_per_trail == 2 ? vec2(rnd, 0.0) : (uv_random_offset_per_trail == 3 ? vec2(0.0, rnd) : vec2(0.0)));
	vec2 uv2 = uv1 + rnd_off + uv_offset;
	vec2 uv = poe_rot2(rotate_uv * 3.14159265, uv2);
	float s = texture(mask_tex, uv).x;
	if (invert_luminance) s = 1.0 - s;
	float v = 1.0 * (s + mask_solidness);
	albedo.w = clamp(albedo.w * clamp(poe_ss(texture_smoothstep.x, texture_smoothstep.y, v), 0.0, 1.0), 0.0, 1.0);
}

#endif
