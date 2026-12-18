// PoE2 graph port, batch vertex_01 (vertex displacement / transform graphs).
// Lab/reference only: PoE-derived shader code never ships.
// Graphs work in PoE space (cm, PoE axes); callers convert. Multi-stage graphs are one
// function that runs its stages in PoE order: VertexInit -> LocalTransform(_Calc, _Final)
// -> WorldTransform(_Final) -> VertexOutput. Slots only passed through unchanged are left
// out of the signature (no effect) unless the graph has nothing else.
// Requires poe_nodes.gdshaderinc.
#ifndef POEG_VERTEX_01_INC
#define POEG_VERTEX_01_INC
#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"
// Shared nodes used: poe_divide, poe_power, poe_perlinnoise31, poe_evolvingnoise21.

// ================================================================ nodes

#ifndef POE_NODE_NODEIDHASH
#define POE_NODE_NODEIDHASH
// PoE NodeIDHash = HashUToF(HashU11(UNIQUE_NODE_ID)): a constant per node instance.
// We derive one per node from the material's node_id_hash and a per-graph node key k.
float poe_nodeidhash(float node_id_hash, float k) { return fract(node_id_hash + poe_nid(k)); }
#endif

#ifndef POE_NODE_UNIQUERANDOMVALUE
#define POE_NODE_UNIQUERANDOMVALUE
// PoE UniqueRandomValue: hash33Stable(float3(HashUToF(HashU11(UNIQUE_NODE_ID)), random_seed, seed)).
vec3 poe_uniquerandomvalue(float node_id_hash, float k, float random_seed, float seed) {
	return poe_hs(vec3(poe_nodeidhash(node_id_hash, k), random_seed, seed));
}
#endif

#ifndef POE_NODE_MUDDLE3
#define POE_NODE_MUDDLE3
// PoE Muddle3: s = sin(in_pos * freq + time * speed);
//   out = in_pos + lerp(s, (s.x + s.y + s.z) * normal, align_norm) * intensity.
vec3 poe_muddle3(vec3 in_pos, vec3 normal, float freq, float speed, float intensity, float align_norm, float t) {
	vec3 s = sin(in_pos * freq + t * speed);
	return in_pos + mix(s, (s.x + s.y + s.z) * normal, align_norm) * intensity;
}
#endif

#ifndef POE_NODE_HEIGHTMAPPROJECT
#define POE_NODE_HEIGHTMAPPROJECT
// PoE HeightmapProject (legacy.ffx). vertex_height / origin_height are
// GetHeightAtWorldPos(in_pos / model_origin, mip_level), supplied by the caller.
vec3 poe_heightmapproject(vec3 in_pos, vec3 model_origin, float vertex_height, float origin_height, float projection_offset) {
	vec3 projection_delta = vec3(0.0, 0.0, vertex_height - origin_height);
	vec3 planar_delta = vec3(in_pos.xy - model_origin.xy, 0.0);
	float origin_dist = length(planar_delta);
	vec3 dist = planar_delta + projection_delta;
	vec3 corrected_delta = dist / (length(dist) + 1e-7) * origin_dist - planar_delta;
	projection_delta = mix(projection_delta, corrected_delta, 1.0);
	return in_pos + projection_delta + vec3(0.0, 0.0, -projection_offset);
}
#endif

// PoE VertexDeform group epilogue. The group body f() is run at p, p+x*eps, p+y*eps, p+z*eps
// by the caller (GLSL has no function pointers); eps = in_eps <= 0 ? 0.1 : in_eps.
// HLSL: deform_to_world[i] (ROW i) = (f_i - f_0) / eps; basis rows t, b, n;
//   t' = mul(t, D), b' = mul(b, D), n' = mul(n, transpose(Inverse3x3(D))), each normalised.
// Row-vector mul(v, D) with rows R_i is sum v_i R_i = J v where GLSL J = mat3(R0, R1, R2)
// (columns). mul(n, D^-T) = D^-1 n = inverse(transpose(J)) n.
#ifndef POE_NODE_VERTEXDEFORM_EPS
#define POE_NODE_VERTEXDEFORM_EPS
float poe_vertexdeform_eps(float in_eps) { return in_eps <= 0.0 ? 0.1 : in_eps; }
#endif

#ifndef POE_NODE_VERTEXDEFORM_BASIS
#define POE_NODE_VERTEXDEFORM_BASIS
void poe_vertexdeform_basis(vec3 f0, vec3 fx, vec3 fy, vec3 fz, float eps, inout vec3 tangent, inout vec3 binormal, inout vec3 normal) {
	mat3 j = mat3((fx - f0) / eps, (fy - f0) / eps, (fz - f0) / eps);
	tangent = normalize(j * tangent);
	binormal = normalize(j * binormal);
	normal = normalize(inverse(transpose(j)) * normal);
}
#endif

// ================================================================ graphs

// @graph   metadata/art/particles/curses_02/marks/mark_sniper.fxgraph
// @stage   LocalTransform WorldTransform
// @slot    inout vtx_uv VertexUV
// @slot    inout vtx_pos VertexPosition
// @slot    inout vtx_normal VertexNormal
// @status  unverified
// Pass-through only (UV at LocalTransform, position/normal at WorldTransform).
// NoMipmaps_0 is unreached.
void poeg_mark_sniper(inout vec2 vtx_uv, inout vec3 vtx_pos, inout vec3 vtx_normal) {
}

// @graph   metadata/effects/environment/act3_four/g3_10/bloodaltar/graph/scaletoboundingbox.fxgraph
// @stage   LocalTransform WorldTransform
// @slot    inout particle_scale VertexParticleScale
// @engine  object_bbox ObjectBoundingBox
// @status  unverified-partial
// TODO(port): ObjectBoundingBox node source not found; taken as an engine vec3 (bounding box
// extents, PoE cm). UV / position / normal are passed through.
void poeg_scaletoboundingbox(inout vec3 particle_scale, vec3 object_bbox) {
	// LocalTransform
	vec2 l = mix(object_bbox.xy, vec2(200.0), 0.633); // PoE: 200.0, 0.633
	particle_scale.xy = l * particle_scale.xy;
}

// @graph   metadata/effects/graphs/general/cameradepthbias.fxgraph
// @stage   WorldTransform_Final
// @slot    inout vtx_pos VertexPosition
// @engine  camera_pos CameraPosition
// @param   camera_distance_bias float 0.0 "Camera Distance Bias"
// @status  unverified
// camera_pos must arrive in PoE space like vtx_pos.
void poeg_cameradepthbias(inout vec3 vtx_pos, vec3 camera_pos, float camera_distance_bias) {
	vec3 d = camera_pos - vtx_pos;
	vtx_pos += d / (length(d) + 1e-7) * camera_distance_bias; // Normalize3
}

// @graph   metadata/effects/graphs/general/effectspacks/local/vtx_expand.fxgraph
// @stage   VertexInit
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_normal VertexNormal
// @slot    in vtx_tmp6 VertexTmp6
// @param   expansion_amount float 0.0 "Expansion Amount"
// @param   mask_channel int{Temp6 - X,Temp6 - Y,Temp6 - Z,Temp6 - W,None} None "Mask Channel"
// @status  unverified
void poeg_vtx_expand_local(inout vec3 vtx_pos, vec3 vtx_normal, vec4 vtx_tmp6,
		float expansion_amount, int mask_channel) {
	float ch = mask_channel == 0 ? vtx_tmp6.x : mask_channel == 1 ? vtx_tmp6.y
			: mask_channel == 2 ? vtx_tmp6.z : mask_channel == 3 ? vtx_tmp6.w : 0.0; // SelectChannel
	float a = mask_channel == 4 ? 1.0 : ch; // PoE: EqualsUInt 4
	vtx_pos = mix(vtx_pos, vtx_pos + vtx_normal * expansion_amount, a);
}

// @graph   metadata/effects/graphs/general/effectspacks/world/vtx_expand.fxgraph
// @stage   WorldTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_normal VertexNormal
// @slot    in vtx_tmp6 VertexTmp6
// @param   expansion_amount float 0.0 "Expansion Amount"
// @param   mask_channel int{Temp6 - X,Temp6 - Y,Temp6 - Z,Temp6 - W,None} None "Mask Channel"
// @status  unverified
void poeg_vtx_expand_world(inout vec3 vtx_pos, vec3 vtx_normal, vec4 vtx_tmp6,
		float expansion_amount, int mask_channel) {
	float ch = mask_channel == 0 ? vtx_tmp6.x : mask_channel == 1 ? vtx_tmp6.y
			: mask_channel == 2 ? vtx_tmp6.z : mask_channel == 3 ? vtx_tmp6.w : 0.0; // SelectChannel
	float a = mask_channel == 4 ? 1.0 : ch; // PoE: EqualsUInt 4
	vtx_pos = mix(vtx_pos, vtx_pos + vtx_normal * expansion_amount, a);
}

// @graph   metadata/effects/graphs/general/expand.fxgraph
// @stage   WorldTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_normal VertexNormal
// @param   expand_scale float 0.0 "expand_scale"
// @status  unverified
void poeg_expand(inout vec3 vtx_pos, vec3 vtx_normal, float expand_scale) {
	vtx_pos += expand_scale * vtx_normal;
}

// @graph   metadata/effects/graphs/general/heightmapproject.fxgraph
// @stage   WorldTransform
// @slot    inout vtx_pos VertexPosition
// @engine  model_origin ModelOrigin
// @engine  terrain_h TerrainHeight
// @engine  terrain_h_origin TerrainHeightAtOrigin
// @param   mip_level float 0.0 "Mip Level"
// @param   projection_offset float 10.0 "ProjectionOffset"
// @status  unverified-partial
// TODO(port): GetHeightAtWorldPos(pos, mip_level) is the PoE scene heightmap; here the caller
// supplies terrain_h (at vtx_pos) and terrain_h_origin (at model_origin), so mip_level is unused.
void poeg_heightmapproject(inout vec3 vtx_pos, vec3 model_origin, float terrain_h,
		float terrain_h_origin, float mip_level, float projection_offset) {
	vtx_pos = poe_heightmapproject(vtx_pos, model_origin, terrain_h, terrain_h_origin, projection_offset);
}

// @graph   metadata/effects/graphs/general/heightterrainproject_retainmesh.fxgraph
// @stage   WorldTransform
// @slot    inout vtx_pos VertexPosition
// @engine  particle_origin MeshParticleOrigin
// @engine  terrain_h_origin TerrainHeightAtOrigin
// @param   offset float 0.0 "Offset"
// @status  unverified-partial
// MeshParticleLocalToWorld((0,0,0,1)) = particle transform origin on GPU particle draws,
// (0,0,0) otherwise: the caller supplies it. TODO(port): TerrainHeightMap reads the scene
// heightmap; terrain_h_origin is the caller's terrain height at particle_origin.xy.
void poeg_heightterrainproject_retainmesh(inout vec3 vtx_pos, vec3 particle_origin,
		float terrain_h_origin, float offset) {
	vec3 projected = vec3(particle_origin.xy, terrain_h_origin); // TerrainHeightMap
	vec3 a = projected + vec3(0.0, 0.0, poe_fit(offset, 0.0, 1.0, 0.0, -1.0)); // PoE: FitRange {_,1,_,-1}
	vtx_pos += a - particle_origin;
}

// @graph   metadata/effects/graphs/general/muddlepos.fxgraph
// @stage   LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_normal VertexNormal
// @engine  time Time
// @param   muddle_pos float 30.0 "MuddlePos"
// @status  unverified
// "MuddlePos" is the Muddle3 Frequency; Speed 30, Intensity 0.1, AlignNorm 0.1 are node defaults.
void poeg_muddlepos(inout vec3 vtx_pos, vec3 vtx_normal, float time, float muddle_pos) {
	vtx_pos = poe_muddle3(vtx_pos, vtx_normal, muddle_pos, 30.0, 0.1, 0.1, time); // PoE: 30, 0.1, 0.1
}

// @graph   metadata/effects/graphs/general/muddlepos_tex.fxgraph
// @stage   LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_normal VertexNormal
// @slot    in vtx_uv VertexUV
// @engine  time Time
// @texture texture_01 filter_linear_mipmap,repeat_enable "01. Texture"
// @param   muddle_pos float 30.0 "MuddlePos"
// @status  unverified
void poeg_muddlepos_tex(inout vec3 vtx_pos, vec3 vtx_normal, vec2 vtx_uv, float time,
		sampler2D texture_01, float muddle_pos) {
	vec3 n = textureLod(texture_01, vtx_uv, 0.0).rgb * vtx_normal; // SampleTextureLod, lod 0
	vtx_pos = poe_muddle3(vtx_pos, n, muddle_pos, 30.0, 0.1, 0.1, time); // PoE: 30, 0.1, 0.1
}

// @graph   metadata/effects/graphs/general/projectiveuvs.fxgraph
// @stage   WorldTransform
// @slot    out vtx_uv VertexUV
// @slot    in vtx_pos VertexPosition
// @param   scale float 0.0 "scale"
// @status  unverified
void poeg_projectiveuvs(out vec2 vtx_uv, vec3 vtx_pos, float scale) {
	vtx_uv = scale * vtx_pos.xy;
}

// @graph   metadata/effects/graphs/general/scalemoveuv.fxgraph
// @stage   WorldTransform
// @slot    inout vtx_uv VertexUV
// @engine  time Time
// @param   uv_move vec2 0.0,0.0 "UV_move"
// @param   uv_tiling vec2 1.0,1.0 "UV_tiling"
// @status  unverified
void poeg_scalemoveuv(inout vec2 vtx_uv, float time, vec2 uv_move, vec2 uv_tiling) {
	vtx_uv = vtx_uv * uv_tiling + uv_move * time;
}

// @graph   metadata/effects/graphs/general/trails/attackgeometry/shape_meleeshape.fxgraph
// @stage   VertexInit LocalTransform_Final LocalTransform_Calc
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_binormal VertexBinormal
// @slot    in vtx_trail_phase VertexTrailPhase
// @slot    inout vtx_trail_pivot VertexTrailPivot
// @slot    in vtx_trail_start_time VertexTrailStartTime
// @slot    inout vtx_trail_uv_moving_sq VertexTrailUVMovingSquare
// @slot    inout vtx_trail_uv_standing_sq VertexTrailUVStandingSquare
// @engine  model_scale ModelScale
// @param   curvature_controls curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "Curvature Controls"
// @param   over_life_controls curve 0.0,1.0,-1.0,-1.0;1.0,0.0,-1.0,-1.0 "Over Life Controls"
// @param   base_shape_length float 1.0 "Base Shape Length"
// @param   final_shape_controls curve 0.0,0.0,4.0,4.0;0.5,1.0,0.0,0.0;1.0,0.0,-4.0,-4.0 "Final Shape Controls"
// @param   base_angle_radius float 0.0 "Base Angle Radius"
// @param   rotation_offset_axis int{X Axis,Y Axis,Z Axis} Z Axis "Rotation Offset Axis"
// @param   rotation_offset vec2 0.0,0.0 "Rotation Offset"
// @status  unverified
// model_scale = ModelTransformDecompose.scale in PoE axis order (see REGISTRY note).
// Rotation Offset Axis / Rotation Offset feed only unreached nodes (kept as params).
// Normal / tangent / binormal at LocalTransform_Final are passed through.
void poeg_shape_meleeshape(inout vec3 vtx_pos, vec3 vtx_binormal, float vtx_trail_phase,
		inout vec3 vtx_trail_pivot, float vtx_trail_start_time, inout vec2 vtx_trail_uv_moving_sq,
		inout vec2 vtx_trail_uv_standing_sq, vec3 model_scale, sampler2D curvature_controls,
		sampler2D over_life_controls, float base_shape_length, sampler2D final_shape_controls,
		float base_angle_radius, int rotation_offset_axis, vec2 rotation_offset) {
	vec3 nb = -vtx_binormal;
	// VertexInit
	vec3 p0 = poe_curvetex(curvature_controls, vtx_trail_start_time) * 100.0 * nb + vtx_trail_pivot; // PoE: 100
	vtx_pos = p0 + (vtx_pos - vtx_trail_pivot);
	vtx_trail_pivot = p0;
	float ol = poe_curvetex(over_life_controls, vtx_trail_phase);
	vtx_trail_uv_moving_sq.y *= ol;
	vtx_trail_uv_standing_sq.y *= ol;
	// LocalTransform_Calc
	vec3 pc = vtx_trail_pivot + nb * 0.5 * 100.0; // PoE: 0.5, 100
	vec3 a7 = ol * (vtx_pos - pc) + pc;
	vec3 a9 = poe_curvetex(final_shape_controls, vtx_trail_start_time) * (a7 - pc) + pc;
	vec3 a1 = pc + nb * -100.0; // PoE: -100
	vec3 a0 = base_shape_length * (a9 - a1) + a1;
	vec3 a5 = (base_angle_radius * -100.0) * nb * model_scale + vtx_trail_pivot; // PoE: -100
	vtx_pos = a0 - a5 + vtx_trail_pivot;
	// LocalTransform_Final: pass-through
}

// @graph   metadata/effects/graphs/general/trails/attackgeometry/shape_thickness.fxgraph
// @stage   VertexInit LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_normal VertexNormal
// @slot    in vtx_trail_uv_moving_norm VertexTrailUVMovingNormalized
// @param   amplitude float 50.0 "Amplitude"
// @param   y_coordinate_controls curve 0.0,0.0,4.0,4.0;0.5,1.0,0.0,0.0;1.0,0.0,-4.0,-4.0 "Y Coordinate Controls"
// @param   x_coordinate_controls curve 0.0,0.0,4.0,4.0;0.5,1.0,0.0,0.0;1.0,0.0,-4.0,-4.0 "X Coordinate Controls"
// @status  unverified
void poeg_shape_thickness(inout vec3 vtx_pos, vec3 vtx_normal, vec2 vtx_trail_uv_moving_norm,
		float amplitude, sampler2D y_coordinate_controls, sampler2D x_coordinate_controls) {
	float m = poe_curvetex(y_coordinate_controls, vtx_trail_uv_moving_norm.y)
			* poe_curvetex(x_coordinate_controls, vtx_trail_uv_moving_norm.x);
	vtx_pos += amplitude * m * vtx_normal;
}

// @graph   metadata/effects/graphs/general/trails/trail_vertexuvselect.fxgraph
// @stage   VertexInit
// @slot    out vtx_uv VertexUV
// @slot    in vtx_trail_uv_moving_norm VertexTrailUVMovingNormalized
// @slot    in vtx_trail_uv_moving_sq VertexTrailUVMovingSquare
// @slot    in vtx_trail_uv_standing_norm VertexTrailUVStandingNormalized
// @slot    in vtx_trail_uv_standing_sq VertexTrailUVStandingSquare
// @engine  time Time
// @engine  random_seed RandomSeed
// @param   rotate_uv float 0.0 "- Rotate UV"
// @param   uv_selection int{Moving,Moving Squared,Standing,Standing Squared} Moving "- UV Selection"
// @param   texture_skewing float 0.0 "02. Texture Skewing"
// @param   texture_tile vec2 1.0,1.0 "00. Texture Tile"
// @param   texture_scrolling vec2 0.0,0.0 "01. Texture Scrolling"
// @param   uv_random_offset int{No Randomness,Random U & V,Random U,Random V} No Randomness "- UV Random Offset per Trail"
// @param   uv_offset vec2 0.0,0.0 "- UV Offset"
// @status  unverified
// "- UV Selection" PoE values are 1..4 (option index + 1); compared here by index.
void poeg_trail_vertexuvselect(out vec2 vtx_uv, vec2 vtx_trail_uv_moving_norm,
		vec2 vtx_trail_uv_moving_sq, vec2 vtx_trail_uv_standing_norm, vec2 vtx_trail_uv_standing_sq,
		float time, float random_seed, float rotate_uv, int uv_selection, float texture_skewing,
		vec2 texture_tile, vec2 texture_scrolling, int uv_random_offset, vec2 uv_offset) {
	vec2 c = vec2(0.0, -0.5); // PoE: (0, -0.5)
	vec2 b = uv_selection == 0 ? vtx_trail_uv_moving_norm + c // PoE 1
			: uv_selection == 1 ? vtx_trail_uv_moving_sq // PoE 2
			: uv_selection == 2 ? vtx_trail_uv_standing_norm + c // PoE 3
			: vtx_trail_uv_standing_sq;
	b.x += texture_skewing * b.y;
	vec2 uv = b * texture_tile + texture_scrolling * time;
	float r = (random_seed - 0.5) * 2.0 * 400.0; // PoE: -0.5, 2, 400
	vec2 ro = uv_random_offset == 1 ? vec2(r) : uv_random_offset == 2 ? vec2(r, 0.0)
			: uv_random_offset == 3 ? vec2(0.0, r) : vec2(0.0);
	uv += ro + uv_offset;
	vtx_uv = poe_rot2(rotate_uv * 3.14159265, uv); // Pi
}

// @graph   metadata/effects/graphs/general/trails/vtx_curlnoise.fxgraph
// @stage   VertexInit LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_trail_phase VertexTrailPhase
// @slot    inout vtx_trail_pivot VertexTrailPivot
// @engine  time Time
// @engine  random_seed RandomSeed
// @engine  synced_rs SyncedRandomSeed
// @engine  node_id_hash NodeIDHash
// @param   amplitude vec2 1.0,1.0 "Amplitude"
// @param   randomness_type int{Desynchronized,Synchronized} Desynchronized "Randomness Type"
// @param   noise_frequency vec2 1.0,1.0 "Noise Frequency"
// @param   center_to_pivot bool false "Center to Pivot"
// @param   noise_scrolling vec3 0.0,0.0,0.0 "Noise Scrolling"
// @param   damp curve 0.0,0.0,1.0,1.0;1.0,1.0,1.0,1.0 "Damp"
// @param   x_axis_bias vec2 1.0,1.0 "X Axis Bias"
// @param   y_axis_bias vec2 1.0,1.0 "Y Axis Bias"
// @param   z_axis_bias vec2 1.0,1.0 "Z Axis Bias"
// @status  unverified
void poeg_vtx_curlnoise(inout vec3 vtx_pos, float vtx_trail_phase, inout vec3 vtx_trail_pivot,
		float time, float random_seed, float synced_rs, float node_id_hash, vec2 amplitude,
		int randomness_type, vec2 noise_frequency, bool center_to_pivot, vec3 noise_scrolling,
		sampler2D damp, vec2 x_axis_bias, vec2 y_axis_bias, vec2 z_axis_bias) {
	float s = randomness_type == 1 ? synced_rs : random_seed;
	vec3 h1 = poe_hs(vec3(s, poe_nodeidhash(node_id_hash, 6.0), poe_nodeidhash(node_id_hash, 5.0)));
	float amp = mix(amplitude.x, amplitude.y, h1.y) * 100.0; // PoE: 100
	float fr = mix(noise_frequency.x, noise_frequency.y, h1.x);
	vec3 base = center_to_pivot ? vtx_trail_pivot : vtx_pos;
	vec3 h0 = poe_hs(vec3(poe_nodeidhash(node_id_hash, 3.0), poe_nodeidhash(node_id_hash, 4.0), s));
	vec3 q = fr * (base * 0.01) + noise_scrolling * time + (h0 - 0.5) * 200.0; // PoE: 0.01, -0.5, 200
	vec3 h2 = poe_hs(vec3(s, poe_nodeidhash(node_id_hash, 7.0), synced_rs));
	vec3 n = vec3(poe_vn(q + vec3(h2.x * 95.0, 0.0, 0.0)), // PoE: 95
			poe_vn(q + vec3(0.0, h2.y * 115.0, 0.0)), // PoE: 115
			poe_vn(q + vec3(0.0, 0.0, h2.z * 100.0))); // PoE: 100
	vec3 d = amp * ((n - 0.5) * 2.0);
	d *= poe_curvetex(damp, vtx_trail_phase); // SampleSpline5NoVariance
	vec3 bias = vec3(mix(x_axis_bias.x, x_axis_bias.y, h0.x), mix(y_axis_bias.x, y_axis_bias.y, h0.y),
			mix(z_axis_bias.x, z_axis_bias.y, h0.z));
	d *= bias;
	vtx_pos += d;
	vtx_trail_pivot = center_to_pivot ? vtx_trail_pivot + d : vtx_trail_pivot;
}

// @graph   metadata/effects/graphs/general/trails/vtx_emitcurlnoise.fxgraph
// @stage   VertexInit LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    inout vtx_trail_pivot VertexTrailPivot
// @slot    in vtx_trail_start_time VertexTrailStartTime
// @engine  time Time
// @engine  random_seed RandomSeed
// @engine  synced_rs SyncedRandomSeed
// @engine  node_id_hash NodeIDHash
// @param   x_axis_bias vec2 1.0,1.0 "X Axis Bias"
// @param   randomness_type int{Desynchronized,Synchronized} Desynchronized "Randomness Type"
// @param   y_axis_bias vec2 1.0,1.0 "Y Axis Bias"
// @param   z_axis_bias vec2 1.0,1.0 "Z Axis Bias"
// @param   amplitude vec2 1.0,1.0 "Amplitude"
// @param   noise_frequency vec2 1.0,1.0 "Noise Frequency"
// @param   center_to_pivot bool false "Center to Pivot"
// @param   noise_scrolling vec3 0.0,0.0,0.0 "Noise Scrolling"
// @param   dampening_curve curve 0.0,0.0,4.0,4.0;0.5,1.0,0.0,0.0;1.0,0.0,-4.0,-4.0 "Dampening Curve"
// @param   total_trail_time float 1.0 "Total Trail Time"
// @status  unverified
// Curve input start_time / total can leave 0..1; PoE splines clamp to the end keys, as
// poe_curvetex does.
void poeg_vtx_emitcurlnoise(inout vec3 vtx_pos, inout vec3 vtx_trail_pivot, float vtx_trail_start_time,
		float time, float random_seed, float synced_rs, float node_id_hash, vec2 x_axis_bias,
		int randomness_type, vec2 y_axis_bias, vec2 z_axis_bias, vec2 amplitude, vec2 noise_frequency,
		bool center_to_pivot, vec3 noise_scrolling, sampler2D dampening_curve, float total_trail_time) {
	float s = randomness_type == 1 ? synced_rs : random_seed;
	vec3 h0 = poe_hs(vec3(poe_nodeidhash(node_id_hash, 3.0), poe_nodeidhash(node_id_hash, 4.0), s));
	vec3 bias = vec3(mix(x_axis_bias.x, x_axis_bias.y, h0.x), mix(y_axis_bias.x, y_axis_bias.y, h0.y),
			mix(z_axis_bias.x, z_axis_bias.y, h0.z));
	vec3 h1 = poe_hs(vec3(s, poe_nodeidhash(node_id_hash, 6.0), poe_nodeidhash(node_id_hash, 5.0)));
	float amp = mix(amplitude.x, amplitude.y, h1.y) * 100.0; // PoE: 100
	float fr = mix(noise_frequency.x, noise_frequency.y, h1.x);
	vec3 base = center_to_pivot ? vtx_trail_pivot : vtx_pos;
	vec3 q = fr * (base * 0.01) + noise_scrolling * time + (h0 - 0.5) * 200.0; // PoE: 0.01, -0.5, 200
	vec3 h2 = poe_hs(vec3(s, synced_rs, poe_nodeidhash(node_id_hash, 8.0)));
	vec3 n = vec3(poe_vn(q + vec3(h2.x * 100.0, 0.0, 0.0)), // PoE: 100
			poe_vn(q + vec3(0.0, h2.y * 105.0, 0.0)), // PoE: 105
			poe_vn(q + vec3(0.0, 0.0, h2.z * 125.0))); // PoE: 125
	vec3 d = amp * ((n - 0.5) * 2.0);
	d *= poe_curvetex(dampening_curve, poe_divide(vtx_trail_start_time, total_trail_time));
	d = bias * d;
	vtx_pos += d;
	vtx_trail_pivot = center_to_pivot ? vtx_trail_pivot + d : vtx_trail_pivot;
}

// @graph   metadata/effects/graphs/general/trails/vtx_emitscale.fxgraph
// @stage   VertexInit WorldTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_binormal VertexBinormal
// @slot    inout vtx_trail_pivot VertexTrailPivot
// @slot    in vtx_trail_start_time VertexTrailStartTime
// @engine  random_seed RandomSeed
// @param   scale_control curve 0.0,0.0,4.0,4.0;0.5,1.0,0.0,0.0;1.0,0.0,-4.0,-4.0 "00. Scale Control"
// @param   total_trail_time float 1.0 "- Total Trail Time"
// @param   pivot_control curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "01. Pivot Control"
// @status  unverified
// "01. Pivot Control" allows negative values (CurveTexture min_value must allow them).
void poeg_vtx_emitscale(inout vec3 vtx_pos, vec3 vtx_binormal, inout vec3 vtx_trail_pivot,
		float vtx_trail_start_time, float random_seed, sampler2D scale_control, float total_trail_time,
		sampler2D pivot_control) {
	float t = poe_divide(vtx_trail_start_time, total_trail_time);
	float sc = poe_curvetex(scale_control, t) + (random_seed - 0.5) * 2.0 * 0.0; // SampleSpline5, PoE variance 0.0
	sc = max(sc, 0.0);
	vec3 piv = (-vtx_binormal * 0.5) * (poe_curvetex(pivot_control, t) * 100.0 * vec3(1.0)); // PoE: 0.5, 100, (1,1,1)
	vec3 p = vtx_trail_pivot + piv;
	vtx_pos = sc * (vtx_pos - p) + p;
	vtx_trail_pivot = p;
}

// @graph   metadata/effects/graphs/general/trails/vtx_grdprojectedtrail.fxgraph
// @stage   WorldTransform
// @slot    inout vtx_pos VertexPosition
// @engine  terrain_h TerrainHeight
// @status  unverified-partial
// TODO(port): TerrainHeightMap (mip 0) reads the scene heightmap; terrain_h is the caller's
// terrain height at vtx_pos.xy, in PoE z.
void poeg_vtx_grdprojectedtrail(inout vec3 vtx_pos, float terrain_h) {
	vec3 projected = vec3(vtx_pos.xy, terrain_h); // TerrainHeightMap.projected_world_pos
	vtx_pos = projected + vec3(0.0, 0.0, -0.01); // PoE: -0.01
}

// @graph   metadata/effects/graphs/general/trails/vtx_pertrail_scale.fxgraph
// @stage   VertexInit Animation LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_trail_pivot VertexTrailPivot
// @slot    inout vtx_trail_uv_moving_sq VertexTrailUVMovingSquare
// @slot    inout vtx_trail_uv_standing_sq VertexTrailUVStandingSquare
// @engine  random_seed RandomSeed
// @param   variance_range vec2 0.5,2.0 "00. Variance Range"
// @status  unverified
void poeg_vtx_pertrail_scale(inout vec3 vtx_pos, vec3 vtx_trail_pivot, inout vec2 vtx_trail_uv_moving_sq,
		inout vec2 vtx_trail_uv_standing_sq, float random_seed, vec2 variance_range) {
	// Animation
	vtx_trail_uv_moving_sq.y *= random_seed;
	vtx_trail_uv_standing_sq.y *= random_seed;
	// LocalTransform
	float s = poe_fit(random_seed, 0.0, 1.0, variance_range.x, variance_range.y); // FitRangeFromInput
	vtx_pos = s * (vtx_pos - vtx_trail_pivot) + vtx_trail_pivot;
}

// @graph   metadata/effects/graphs/general/trails/vtx_rowmask_reshape.fxgraph
// @stage   VertexInit LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_normal VertexNormal
// @slot    in vtx_trail_uv_moving_norm VertexTrailUVMovingNormalized
// @param   amplitude float 10.0 "- Amplitude"
// @param   edges_control curve 0.0,0.0,4.0,4.0;0.5,1.0,0.0,0.0;1.0,0.0,-4.0,-4.0 "01. Edges Control"
// @param   ends_control curve 0.0,0.0,4.0,4.0;0.5,1.0,0.0,0.0;1.0,0.0,-4.0,-4.0 "00. Ends Control"
// @status  unverified
// VertexTrailRowMask is passed through only.
void poeg_vtx_rowmask_reshape(inout vec3 vtx_pos, vec3 vtx_normal, vec2 vtx_trail_uv_moving_norm,
		float amplitude, sampler2D edges_control, sampler2D ends_control) {
	float m = poe_curvetex(edges_control, vtx_trail_uv_moving_norm.y)
			* poe_curvetex(ends_control, vtx_trail_uv_moving_norm.x);
	vtx_pos += (amplitude * m) * vtx_normal;
}

// @graph   metadata/effects/graphs/general/trails/vtx_trailphase_scale.fxgraph
// @stage   VertexInit LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_binormal VertexBinormal
// @slot    in vtx_trail_phase VertexTrailPhase
// @slot    inout vtx_trail_pivot VertexTrailPivot
// @slot    inout vtx_trail_uv_moving_sq VertexTrailUVMovingSquare
// @slot    inout vtx_trail_uv_standing_sq VertexTrailUVStandingSquare
// @engine  random_seed RandomSeed
// @param   scale_curve curve 0.0,0.0,4.0,4.0;0.5,1.0,0.0,0.0;1.0,0.0,-4.0,-4.0 "00. Scale Curve"
// @param   stick_to_trail bool false "RANDOMNESS - 02. Stick to Trail"
// @param   frequency float 1.0 "RANDOMNESS - 01. Frequency"
// @param   center_variance_pivot bool false "RANDOMNESS - 03. Center Variance Pivot"
// @param   variance_curve curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "RANDOMNESS - 00. Variance Curve"
// @param   pivot_control curve 0.0,0.0,0.0,0.0;1.0,0.0,0.0,0.0 "01. Pivot Control"
// @status  unverified
// Variance / Pivot curves allow negative values. VertexTrailStartTime is passed through only.
void poeg_vtx_trailphase_scale(inout vec3 vtx_pos, vec3 vtx_binormal, float vtx_trail_phase,
		inout vec3 vtx_trail_pivot, inout vec2 vtx_trail_uv_moving_sq, inout vec2 vtx_trail_uv_standing_sq,
		float random_seed, sampler2D scale_curve, bool stick_to_trail, float frequency,
		bool center_variance_pivot, sampler2D variance_curve, sampler2D pivot_control) {
	// VertexInit
	vec2 uv2 = stick_to_trail ? vtx_trail_uv_moving_sq : vtx_trail_uv_standing_sq;
	vec2 q = uv2 * vec2(frequency, 0.0) + random_seed * 10.0; // PoE: 10
	float nz = poe_vn(vec3(q, random_seed)); // Noise31
	float sv = center_variance_pivot ? (nz - 0.5) * 2.0 : nz;
	float m = max(poe_curvetex(scale_curve, vtx_trail_phase) + sv * poe_curvetex(variance_curve, vtx_trail_phase), 0.0);
	vtx_trail_uv_moving_sq.y *= m;
	vtx_trail_uv_standing_sq.y *= m;
	// LocalTransform
	vec3 p = vtx_trail_pivot + (vtx_binormal * -0.5) * (poe_curvetex(pivot_control, vtx_trail_phase) * 100.0); // PoE: -0.5, 100
	vtx_pos = m * (vtx_pos - p) + p;
	vtx_trail_pivot = p;
}

// @graph   metadata/effects/graphs/general/vertexoperations/utility/fx_cyl_ctrls.fxgraph
// @stage   VertexInit LocalTransform
// @slot    inout vtx_pos VertexPosition
// @param   radius_height_scale vec2 0.5,0.0 "00. Radius and Height Scale"
// @param   individual_multiplier vec2 0.0,0.0 "03. Individual Multiplier ( X & Y )"
// @param   bottom_multiplier vec2 1.0,1.0 "04. Bottom Multiplier ( X & Y )"
// @param   mask_intensity vec2 1.0,0.0 "01. Top & Bottom Mask Intensity"
// @param   mask_move vec2 0.0,0.0 "02. Top & Bottom Mask Move"
// @param   enable_mask_height bool false "- Enable Mask for Height Scale"
// @status  unverified
// FitRange {_,1,1,2} = fit(v, 0, 1, 1, 2) = v + 1. The VertexInit position (mask source) is the
// incoming vtx_pos (VertexInit passes it through).
void poeg_fx_cyl_ctrls(inout vec3 vtx_pos, vec2 radius_height_scale, vec2 individual_multiplier,
		vec2 bottom_multiplier, vec2 mask_intensity, vec2 mask_move, bool enable_mask_height) {
	vec3 ip = vtx_pos;
	float d = poe_divide(abs(ip.z), 100.0); // Length3 of (0,0,z); PoE: 100
	vec2 m = vec2(d, 1.0 - d) * poe_sat2(mask_intensity);
	float a = poe_sat((m.x + mask_move.x) + (m.y + mask_move.y));
	vec2 m3 = vtx_pos.xy * vec2(poe_fit(individual_multiplier.x, 0.0, 1.0, 1.0, 2.0),
			poe_fit(individual_multiplier.y, 0.0, 1.0, 1.0, 2.0)); // PoE: FitRange {_,1,1,2}
	vec2 l = mix(m3, m3 * bottom_multiplier, m.y);
	vec2 xy = mix(vtx_pos.xy, poe_fit(radius_height_scale.x, 0.0, 1.0, 1.0, 2.0) * l, a);
	float zs = vtx_pos.z * poe_fit(radius_height_scale.y, 0.0, 1.0, 1.0, 2.0);
	float z = mix(zs, mix(vtx_pos.z, zs, a), float(enable_mask_height));
	vtx_pos = vec3(xy, z);
}

// @graph   metadata/effects/graphs/general/vertexoperations/utility/fx_ring_ctrls.fxgraph
// @stage   LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_color VertexColor
// @param   radius float 0.0 "00. Radius"
// @param   alpha_power float 1.0 "01. Alpha Power"
// @param   alpha_ctrls vec4 0.0,1.0,0.0,1.0 "02. Alpha CTRLs"
// @param   radius_by_alpha bool false "- Radius by Alpha"
// @param   outer_radius float 0.0 "03. Outer Radius"
// @param   outer_alpha_power float 1.0 "04. Outer Radius Alpha Power"
// @param   outer_alpha_ctrls vec4 0.0,1.0,0.0,1.0 "05. Outer Radius Alpha CTRLs"
// @param   outer_radius_by_alpha bool false "- Outer Radius by Alpha"
// @status  unverified
void poeg_fx_ring_ctrls(inout vec3 vtx_pos, vec4 vtx_color, float radius, float alpha_power,
		vec4 alpha_ctrls, bool radius_by_alpha, float outer_radius, float outer_alpha_power,
		vec4 outer_alpha_ctrls, bool outer_radius_by_alpha) {
	float p1 = poe_power(poe_sat(vtx_color.w), alpha_power);
	float f1 = poe_fit(poe_sat(poe_fit(p1, poe_sat(alpha_ctrls.x), poe_sat(alpha_ctrls.y), 0.0, 1.0)),
			0.0, 1.0, alpha_ctrls.z, alpha_ctrls.w);
	float r = mix(radius, f1, float(radius_by_alpha));
	float r1 = 1.0 - poe_sat(length(vtx_pos.xy) * 0.01); // PoE: 0.01
	vec3 l0 = mix(vtx_pos, vtx_pos * vec3(r, r, 1.0), poe_sat(poe_ss(0.0, 0.8, r1))); // PoE: (0, 0.8)
	float p2 = poe_power(poe_sat(vtx_color.w), outer_alpha_power);
	float f2 = poe_fit(poe_sat(poe_fit(p2, poe_sat(outer_alpha_ctrls.x), poe_sat(outer_alpha_ctrls.y), 0.0, 1.0)),
			0.0, 1.0, outer_alpha_ctrls.z, outer_alpha_ctrls.w);
	float r2 = poe_fit(mix(outer_radius, f2, float(outer_radius_by_alpha)), 0.0, 1.0, 1.0, 2.0); // PoE: FitRange {_,1,1,2}
	vtx_pos = mix(l0, l0 * vec3(r2, r2, 1.0), 1.0 - poe_sat(poe_ss(0.0, 0.8, r1))); // PoE: (0, 0.8)
}

// @graph   metadata/effects/graphs/general/vertexoperations/utility/meshparticle_randomorientation.fxgraph
// @stage   LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    inout vtx_normal VertexNormal
// @slot    inout vtx_tangent VertexTangent
// @slot    inout vtx_binormal VertexBinormal
// @engine  random_seed RandomSeed
// @param   axis_of_influence vec3 0.0,0.0,1.0 "- Axis of Influence X Y Z"
// @param   variance_steepness vec2 0.0,0.0 "00. Variance Steepness"
// @status  unverified
void poeg_meshparticle_randomorientation(inout vec3 vtx_pos, inout vec3 vtx_normal, inout vec4 vtx_tangent,
		inout vec3 vtx_binormal, float random_seed, vec3 axis_of_influence, vec2 variance_steepness) {
	float s = poe_ss(variance_steepness.x, variance_steepness.y, random_seed);
	vec3 ang = poe_fit(s, 0.0, 1.0, -3.14, 3.14) * axis_of_influence; // PoE: FitRange {_,1,-3.14,3.14}
	vtx_pos = poe_rot3(ang, vtx_pos);
	vtx_normal = poe_rot3(ang, vtx_normal);
	vtx_tangent.xyz = poe_rot3(ang, vtx_tangent.xyz);
	vtx_binormal = poe_rot3(ang, vtx_binormal);
}

// @graph   metadata/effects/graphs/general/vertexoperations/utility/meshparticle_randomscale.fxgraph
// @stage   LocalTransform
// @slot    inout vtx_pos VertexPosition
// @engine  random_seed RandomSeed
// @engine  node_id_hash NodeIDHash
// @param   x_axis_min_max vec2 0.0,5.0 "00. X Axis Min & Max"
// @param   y_axis_min_max vec2 0.0,5.0 "01. Y Axis Min & Max"
// @param   z_axis_min_max vec2 0.0,5.0 "02. Z Axis Min & Max"
// @param   axis_of_influence vec3 0.0,0.0,0.0 "- Axis of Influence X Y Z"
// @status  unverified
void poeg_meshparticle_randomscale(inout vec3 vtx_pos, float random_seed, float node_id_hash,
		vec2 x_axis_min_max, vec2 y_axis_min_max, vec2 z_axis_min_max, vec3 axis_of_influence) {
	vec3 h = poe_hash33(vec3(poe_nodeidhash(node_id_hash, 1.0), random_seed, poe_nodeidhash(node_id_hash, 0.0))); // Noise33
	vec3 s = vec3(poe_fit(h.x, 0.0, 1.0, x_axis_min_max.x, x_axis_min_max.y),
			poe_fit(h.y, 0.0, 1.0, y_axis_min_max.x, y_axis_min_max.y),
			poe_fit(h.z, 0.0, 1.0, z_axis_min_max.x, z_axis_min_max.y));
	vtx_pos = mix(vtx_pos, vtx_pos * s, axis_of_influence);
}

// @graph   metadata/effects/graphs/general/vertexoperations/utility/vtx_meshparticlerampscale.fxgraph
// @stage   WorldTransform LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_uv VertexUV
// @engine  terrain_h TerrainHeight
// @param   mask_smoothstep vec2 1.0,0.0 "- Mask Smoothstep"
// @param   uv_mask_offset vec2 0.0,0.0 "- U & V Mask Offset"
// @param   u_or_v_mask bool false "- U or V Mask"
// @param   invert_mask bool false "- Invert Mask"
// @param   x_min_max vec2 1.0,1.0 "00. X Min & Max"
// @param   y_min_max vec2 1.0,1.0 "01. Y Min & Max"
// @param   z_min_max vec2 1.0,1.0 "02. Z Min & Max"
// @param   lock_to_ground bool false "Lock Mesh to the Ground"
// @status  unverified-partial
// TODO(port): TerrainHeightMap (mip 0) at the world position; terrain_h is the caller's terrain
// height at the WorldTransform-stage vtx_pos.xy. LocalTransform runs first, then WorldTransform.
void poeg_vtx_meshparticlerampscale(inout vec3 vtx_pos, vec2 vtx_uv, float terrain_h, vec2 mask_smoothstep,
		vec2 uv_mask_offset, bool u_or_v_mask, bool invert_mask, vec2 x_min_max, vec2 y_min_max,
		vec2 z_min_max, bool lock_to_ground) {
	vec2 u = uv_mask_offset + vtx_uv;
	float l = mix(u.x, u.y, float(u_or_v_mask));
	l = mix(l, 1.0 - l, float(invert_mask));
	float ssv = poe_ss(mask_smoothstep.x, mask_smoothstep.y, l);
	// LocalTransform
	vtx_pos *= vec3(poe_fit(ssv, 0.0, 1.0, x_min_max.x, x_min_max.y),
			poe_fit(ssv, 0.0, 1.0, y_min_max.x, y_min_max.y),
			poe_fit(ssv, 0.0, 1.0, z_min_max.x, z_min_max.y));
	// WorldTransform
	vec3 projected = vec3(vtx_pos.xy, terrain_h); // TerrainHeightMap.projected_world_pos
	vec3 locked = vec3(projected.xy, mix(vtx_pos.z, projected.z, ssv));
	vtx_pos = lock_to_ground ? locked : vtx_pos;
}

// @graph   metadata/effects/graphs/general/vertexoperations/vtx_displacementfield.fxgraph
// @stage   WorldTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_color VertexColor
// @engine  time Time
// @engine  random_seed RandomSeed
// @texture flowmap filter_linear_mipmap,repeat_enable "- Flowmap ( NO SRGB )"
// @param   turbulence_speed float 0.0 "03. Turbulence Speed"
// @param   flowmap_scrolling vec2 0.0,0.0 "01. Flowmap Scrolling"
// @param   flowmap_frequency float 0.5 "02. Flowmap Frequency"
// @param   turbulence_intensity vec3 1.0,1.0,1.0 "00. X Y Z Turbulence Intensity"
// @param   alpha_power float 1.0 "04. Alpha Power"
// @param   invert_alpha bool false "05. Invert Alpha Value"
// @param   turbulence_by_alpha bool false "- Turbulence By Alpha"
// @status  unverified
void poeg_vtx_displacementfield(inout vec3 vtx_pos, vec4 vtx_color, float time, float random_seed,
		sampler2D flowmap, float turbulence_speed, vec2 flowmap_scrolling, float flowmap_frequency,
		vec3 turbulence_intensity, float alpha_power, bool invert_alpha, bool turbulence_by_alpha) {
	float ang = time * turbulence_speed * 6.28; // PoE: 6.28
	float fq = flowmap_frequency * 1000.0; // PoE: 1000
	vec2 uv = flowmap_scrolling * time + vec2(poe_divide(vtx_pos.x, fq), poe_divide(vtx_pos.y, fq)); // Divide2
	uv = poe_rot2(ang, uv) + (random_seed - 0.5) * 2.0 * 100.0; // PoE: -0.5, 2, 100
	vec3 t = (2.0 * textureLod(flowmap, uv, 0.0).rgb - 1.0) * turbulence_intensity * 100.0; // RGBToTbn; PoE: 100
	float p = poe_power(vtx_color.w, alpha_power);
	float a = mix(1.0, mix(1.0 - p, p, float(invert_alpha)), float(turbulence_by_alpha));
	vtx_pos = mix(vtx_pos, t + vtx_pos, a);
}

// @graph   metadata/effects/graphs/general/vertexoperations/vtx_posrotoffset.fxgraph
// @stage   LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    inout vtx_normal VertexNormal
// @slot    inout vtx_tangent VertexTangent
// @slot    inout vtx_binormal VertexBinormal
// @engine  random_seed RandomSeed
// @engine  synced_rs SyncedRandomSeed
// @engine  node_id_hash NodeIDHash
// @param   rotation_offset_x vec2 0.0,0.0 "Rotation Offset X"
// @param   rotation_offset_y vec2 0.0,0.0 "Rotation Offset Y"
// @param   rotation_offset_z vec2 0.0,0.0 "Rotation Offset Z"
// @param   translation_offset_x vec2 0.0,0.0 "Translation Offset X"
// @param   translation_offset_y vec2 0.0,0.0 "Translation Offset Y"
// @param   translation_offset_z vec2 0.0,0.0 "Translation Offset Z"
// @status  unverified
// Rotation order Z, then Y, then X (Rotate3 with a single-axis angle each).
void poeg_vtx_posrotoffset(inout vec3 vtx_pos, inout vec3 vtx_normal, inout vec4 vtx_tangent,
		inout vec3 vtx_binormal, float random_seed, float synced_rs, float node_id_hash,
		vec2 rotation_offset_x, vec2 rotation_offset_y, vec2 rotation_offset_z,
		vec2 translation_offset_x, vec2 translation_offset_y, vec2 translation_offset_z) {
	vec3 h = poe_hs(vec3(synced_rs, poe_nodeidhash(node_id_hash, 0.0), random_seed));
	vec3 r = vec3(mix(rotation_offset_x.x, rotation_offset_x.y, h.x),
			mix(rotation_offset_y.x, rotation_offset_y.y, h.y),
			mix(rotation_offset_z.x, rotation_offset_z.y, h.z));
	vec3 t = vec3(mix(translation_offset_x.x, translation_offset_x.y, h.z),
			mix(translation_offset_y.x, translation_offset_y.y, h.x),
			mix(translation_offset_z.x, translation_offset_z.y, h.y));
	vec3 az = vec3(0.0, 0.0, r.z);
	vec3 ay = vec3(0.0, r.y, 0.0);
	vec3 ax = vec3(r.x, 0.0, 0.0);
	vtx_pos = poe_rot3(ax, poe_rot3(ay, poe_rot3(az, vtx_pos + t)));
	vtx_normal = poe_rot3(ax, poe_rot3(ay, poe_rot3(az, vtx_normal)));
	vtx_tangent.xyz = poe_rot3(ax, poe_rot3(ay, poe_rot3(az, vtx_tangent.xyz)));
	vtx_binormal = poe_rot3(ax, poe_rot3(ay, poe_rot3(az, vtx_binormal)));
}

// @graph   metadata/effects/graphs/general/vertexoperations/vtx_turbulence.fxgraph
// @stage   LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_uv VertexUV
// @engine  time Time
// @engine  random_seed RandomSeed
// @texture flow_map filter_linear_mipmap,repeat_enable "- Flow Map"
// @param   flow_map_scroll vec2 0.5,0.5 "01. Flow Map Scroll"
// @param   seed_scroll_variance vec2 0.0,0.0 "06. Particle Seed Scroll Variance"
// @param   global_map_frequency float 1.0 "- Global Map Frequency"
// @param   seed_frequency_variance float 0.0 "07. Particle Seed Frequency Variance"
// @param   frequency float 0.4705 "00. Frequency"
// @param   flow_map_lod float 0.0 "- Flow Map LOD"
// @param   intensity vec3 1.0,1.0,1.0 "04. Intensity X Y Z"
// @param   global_bias float 250.0 "05. Global Bias"
// @param   mask_smoothstep vec2 0.0,0.0 "03. Mask Smoothstep"
// @param   mask_scale_move vec2 -1.0,0.0 "02. Mask Scale & Move"
// @param   mask_off bool false "- Mask OFF"
// @status  unverified
void poeg_vtx_turbulence(inout vec3 vtx_pos, vec2 vtx_uv, float time, float random_seed, sampler2D flow_map,
		vec2 flow_map_scroll, vec2 seed_scroll_variance, float global_map_frequency,
		float seed_frequency_variance, float frequency, float flow_map_lod, vec3 intensity,
		float global_bias, vec2 mask_smoothstep, vec2 mask_scale_move, bool mask_off) {
	vec2 sc = time * (flow_map_scroll + poe_fit(random_seed, 0.0, 1.0, 0.0, 1.0) * seed_scroll_variance); // PoE: FitRange {_,1,_,1}
	float fq = global_map_frequency + poe_fit(random_seed, 0.0, 1.0, 0.0, 1.0) * seed_frequency_variance; // PoE: FitRange {_,1,_,1}
	vec2 uv = (sc + vtx_uv.y * fq) * frequency;
	vec3 t = (2.0 * textureLod(flow_map, uv, flow_map_lod * 10.0).rgb - 1.0) * intensity * global_bias; // PoE: lod x10
	float s = poe_sat(vtx_uv.y * mask_scale_move.x + mask_scale_move.y);
	float m = poe_ss(mask_smoothstep.x, mask_smoothstep.y, poe_sat(s * (1.0 - s) * 2.0)); // PoE: 2
	vtx_pos = mix(vtx_pos, t + vtx_pos, mix(m, 1.0, float(mask_off)));
}

// @graph   metadata/effects/graphs/themes/debris/vtx_debrisreshaper.fxgraph
// @stage   VertexInit LocalTransform
// @slot    inout vtx_pos VertexPosition
// @engine  random_seed RandomSeed
// @engine  synced_rs SyncedRandomSeed
// @engine  node_id_hash NodeIDHash
// @texture flow_tex filter_linear_mipmap,repeat_enable "(internal) flow_muddledouble_01"
// @param   displacement_smoothness vec2 0.0,0.0 "Displacement Smoothness"
// @param   randomness_type bool false "Randomness Type"
// @param   displacement_amplitude vec2 0.5,2.0 "Displacement Amplitude"
// @status  unverified
// The flow texture is a fixed (unexposed) PoE texture; bound as a sampler param.
// "Randomness Type": false = Desynchronized, true = Synchronized.
void poeg_vtx_debrisreshaper(inout vec3 vtx_pos, float random_seed, float synced_rs, float node_id_hash,
		sampler2D flow_tex, vec2 displacement_smoothness, bool randomness_type, vec2 displacement_amplitude) {
	vec3 ip = vtx_pos; // VertexInit position (passed through)
	vec2 uvb = (ip.xy + ip.z) * 0.005 + 0.5; // PoE: 0.005, 0.5
	vec3 h0 = poe_hs(vec3(random_seed, poe_nodeidhash(node_id_hash, 0.0), poe_nodeidhash(node_id_hash, 1.0)));
	vec2 uv = (uvb + (h0.xy - 0.5) * 2.0) * vec2(h0.x, h0.z);
	vec3 h1 = poe_hs(vec3(random_seed, poe_nodeidhash(node_id_hash, 2.0), poe_nodeidhash(node_id_hash, 3.0)));
	vec3 h2 = poe_hs(vec3(poe_nodeidhash(node_id_hash, 4.0), synced_rs, poe_nodeidhash(node_id_hash, 5.0)));
	float sel = randomness_type ? h2.z : h1.x;
	float lod = mix(displacement_smoothness.x, displacement_smoothness.y, sel);
	vec3 d = vtx_pos * textureLod(flow_tex, uv, lod).rgb * 2.0; // PoE: 2
	vtx_pos = mix(vtx_pos, d, mix(displacement_amplitude.x, displacement_amplitude.y, sel));
}

// @graph   metadata/effects/graphs/themes/lightning/utility_beamlengthfactor.fxgraph
// @stage   VertexInit
// @slot    inout vtx_tmp1 VertexTmp1
// @status  unverified
void poeg_utility_beamlengthfactor(inout vec4 vtx_tmp1) {
	vtx_tmp1.x = 1.0; // One
}

// @graph   metadata/effects/graphs/themes/lightning/vtx_boltdisplacement.fxgraph
// @stage   VertexInit LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_uv VertexUV
// @slot    in vtx_color VertexColor
// @engine  random_seed RandomSeed
// @engine  model_scale ModelScale
// @texture flow_map filter_linear_mipmap,repeat_enable "00. Displacement Flow Map"
// @param   flow_map_frequency float 1.0 "01. Flow Map Frequency"
// @param   per_particle_offset bool false "- Per Particle Offset"
// @param   reverse_flow bool false "06. Reverse Flow"
// @param   flow_along_bolt_power float 4.0 "04. Flow Along Bolt Power"
// @param   flow_along_bolt_speed float 0.0 "05. Flow Along Bolt Speed"
// @param   flow_map_mip float 0.0 "- Flow Map Mip"
// @param   xyz_amplitude vec3 0.0,0.5,0.0 "02. XYZ Amplitude"
// @param   global_amplitude float 1.0 "03. Global Amplitude"
// @param   amplitude_by_beam_length bool false "- Amplitude Scales by Beam Length"
// @param   cap_ends bool false "- Cap Ends"
// @status  unverified
// model_scale.y (ModelTransformDecompose.scale.y) is the beam length.
void poeg_vtx_boltdisplacement(inout vec3 vtx_pos, vec2 vtx_uv, vec4 vtx_color, float random_seed,
		vec3 model_scale, sampler2D flow_map, float flow_map_frequency, bool per_particle_offset,
		bool reverse_flow, float flow_along_bolt_power, float flow_along_bolt_speed, float flow_map_mip,
		vec3 xyz_amplitude, float global_amplitude, bool amplitude_by_beam_length, bool cap_ends) {
	float sy = model_scale.y;
	vec2 uv = vtx_uv * flow_map_frequency * sqrt(sy);
	vec3 n = poe_hash33(vec3(random_seed)); // Noise33
	uv = per_particle_offset ? uv + n.xy * 10.0 : uv; // PoE: 10
	float w = reverse_flow ? 1.0 - vtx_color.w : vtx_color.w;
	uv.y += poe_power(w, flow_along_bolt_power) * flow_along_bolt_speed;
	vec3 t = 2.0 * textureLod(flow_map, uv, flow_map_mip).rgb - 1.0; // RGBToTbn
	vec3 sgn = floor(n * 2.0) * 2.0 - 1.0; // PoE: 2, 2, -1
	vec3 amp = xyz_amplitude * sgn * global_amplitude;
	float sl = poe_sat(sy);
	vec3 ampd = vec3(poe_divide(amp.x, sl), poe_divide(amp.y, sl), poe_divide(amp.z, sl)); // Divide3
	amp = amplitude_by_beam_length ? ampd : amp;
	float cap = poe_sat(vtx_uv.y * (1.0 - vtx_uv.y) * 4.0 + poe_sat(1.0 - float(cap_ends))); // PoE: 4
	vec3 a = t * amp * 3.14 * poe_sat(sy) * cap; // PoE: 3.14
	vtx_pos = poe_rot3(a, vtx_pos);
}

// @graph   metadata/effects/graphs/themes/lightning/vtx_groundblocking.fxgraph
// @stage   WorldTransform
// @slot    inout vtx_pos VertexPosition
// @engine  terrain_h TerrainHeight
// @status  unverified-partial
// TODO(port): TerrainHeightMap reads the scene heightmap; terrain_h is the caller's terrain height
// at vtx_pos.xy, in PoE z.
void poeg_vtx_groundblocking(inout vec3 vtx_pos, float terrain_h) {
	vtx_pos.z = min(vtx_pos.z, terrain_h + -0.1); // PoE: -0.1
}

// @graph   metadata/effects/graphs/themes/lightning/vtx_jacobsladder.fxgraph
// @stage   VertexInit WorldTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_uv VertexUV
// @slot    in vtx_color VertexColor
// @engine  time Time
// @engine  random_seed RandomSeed
// @engine  node_id_hash NodeIDHash
// @engine  particle_phase ParticlePhase
// @engine  model_scale ModelScale
// @param   amplitude_variance float 0.0 "01. Amplitude Variance"
// @param   amplitude float 150.0 "00. Amplitude"
// @param   heat_field_curve float 1.0 "03. Heat Field Curve"
// @param   time_function int{Vertex Color W,Time,Particle Duration} Vertex Color W "04. Time Function"
// @param   time_speed vec2 1.0,1.0 "05. Time Speed"
// @param   horizontal_wave_variance float 0.0 "02. Horizontal Wave Field Variance"
// @param   beam_length_factor bool false "- Beam Length Factor"
// @status  unverified
// ParticlesRender_VertexParticlePhase is read through the particle_phase engine input.
void poeg_vtx_jacobsladder(inout vec3 vtx_pos, vec2 vtx_uv, vec4 vtx_color, float time, float random_seed,
		float node_id_hash, float particle_phase, vec3 model_scale, float amplitude_variance,
		float amplitude, float heat_field_curve, int time_function, vec2 time_speed,
		float horizontal_wave_variance, bool beam_length_factor) {
	vec3 u = poe_uniquerandomvalue(node_id_hash, 0.0, random_seed, random_seed);
	float amp = -(poe_sat(u.y + poe_sat(1.0 - amplitude_variance)) * amplitude);
	float tf = time_function == 0 ? poe_power(vtx_color.w, heat_field_curve) : 0.0;
	tf = time_function == 1 ? -(time * mix(time_speed.x, time_speed.y, u.x)) : tf;
	tf = time_function == 2 ? 1.0 - particle_phase : tf;
	float a = poe_sat(1.0 - fract(tf)); // Frac = x - floor(x)
	float s = poe_sat(u.z * (0.0 - horizontal_wave_variance) + horizontal_wave_variance);
	float ssv = poe_ss(a, s, vtx_uv.y);
	float wave = amp * a * (ssv * (1.0 - ssv) * 4.0); // PoE: 4
	float blf = beam_length_factor ? poe_sat(sqrt(model_scale.y)) : 1.0;
	vtx_pos.z += wave * blf;
}

// @graph   metadata/effects/spells/environment_effects/act4_four/graphs/velocity.fxgraph
// @stage   VertexInit WorldTransform LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    in vtx_color VertexColor
// @engine  random_seed RandomSeed
// @param   height float 800.0 "- Height"
// @status  unverified
// Internal splines: area of constant 1 (variance 0) = sat(t); height spline
// (0:0.35 Smooth, 0.5:1 Smooth, 1:0 Linear, variance 0.225) via poe_curve8.
void poeg_velocity(inout vec3 vtx_pos, vec4 vtx_color, float random_seed, float height) {
	// LocalTransform
	vtx_pos.x = (vtx_pos.x + vtx_color.x) * 1.0; // PoE: 1.0
	// WorldTransform
	float area = poe_sat(vtx_color.x) + (random_seed - 0.5) * 2.0 * 0.0 * poe_sat(vtx_color.x); // SampleSpline5Area, variance 0
	float sp = poe_curve8(vec4(0.0, 0.5, 1.0, 0.0), vec4(0.0), vec4(0.35, 1.0, 0.0, 0.0), vec4(0.0), vec4(2.0, 2.0, 0.0, -1.0), vec4(-1.0), vec4(0.0), vec4(0.0), vec4(0.0), vec4(0.0), poe_sat(vtx_color.y));
	sp += (random_seed - 0.5) * 2.0 * 0.225; // PoE: variance 0.225
	vtx_pos.z -= area * height * sp;
}

// ---------------------------------------------------------------- shared selector
#ifndef POEG_V01_SEEDSEL
#define POEG_V01_SEEDSEL
// The grd_zones / siren "Randomness Type" pattern: SelectChannel3 over four seed vectors
// (an out-of-range index gives (0,0,0)), with index 4 swapped for (zc, random_seed, emit_seed).
// poe_index is the PoE option value (No Offset = 100).
vec3 poeg_v01_seedsel(int poe_index, float zc, float graph_id_hash, float synced_rs_attached,
		float random_seed, uint pass_id, float emit_seed, uint group_index) {
	float add = graph_id_hash + synced_rs_attached;
	vec3 a = vec3(add, random_seed, uintBitsToFloat(pass_id));
	vec3 b = vec3(emit_seed, graph_id_hash, zc);
	vec3 c = vec3(synced_rs_attached, graph_id_hash, 0.5);
	vec3 d = vec3(add, 2.0, float(group_index));
	vec3 sel = poe_index == 0 ? a : poe_index == 1 ? b : poe_index == 2 ? c : poe_index == 3 ? d : vec3(0.0);
	return poe_index == 4 ? vec3(zc, random_seed, emit_seed) : sel;
}
#endif

// @graph   metadata/effects/spells/grd_zones/graphs/utility/grdzone_conversionvalue_toscale.fxgraph
// @stage   VertexInit LocalTransform
// @slot    inout particle_scale VertexParticleScale
// @slot    inout vtx_pos VertexPosition
// @engine  random_seed RandomSeed
// @engine  synced_rs_attached SyncedRandomSeedAttached
// @engine  graph_id_hash GraphIDHash
// @engine  pass_id ParticleRenderPassID
// @engine  emit_seed ParticleEmitterSeed
// @engine  group_index ParticleGroupIndex
// @engine  effect_values EffectValues
// @param   scale vec2 1.0,1.0 "Scale"
// @param   randomness_type int{Random,per Emitter,per Object,per Group,per Particle} Random "Randomness Type"
// @param   over_life_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier"
// @param   what_to_scale bool true "What to Scale"
// @status  unverified
// "What to Scale": true = ParticleScale (Local), false = VertexPosition (Local).
void poeg_grdzone_conversionvalue_toscale(inout vec3 particle_scale, inout vec3 vtx_pos, float random_seed,
		float synced_rs_attached, float graph_id_hash, uint pass_id, float emit_seed, uint group_index,
		vec4 effect_values, vec2 scale, int randomness_type, sampler2D over_life_multiplier, bool what_to_scale) {
	vec3 h = poe_hs(poeg_v01_seedsel(randomness_type, -1.7777, graph_id_hash, synced_rs_attached, random_seed, pass_id, emit_seed, group_index)); // PoE: -1.7777
	float w = effect_values.w;
	float x = poe_sat((w - 0.5) * 2.0) + poe_sat(1.0 - poe_sat(w * 2.0));
	float k = mix(scale.x, scale.y, h.y) * max(poe_curvetex(over_life_multiplier, x), 0.0);
	particle_scale = what_to_scale ? particle_scale * k : particle_scale;
	vtx_pos = what_to_scale ? vtx_pos : vtx_pos * k;
}

// @graph   metadata/effects/spells/grd_zones/graphs/utility/grdzonefade_toscale.fxgraph
// @stage   VertexInit LocalTransform
// @slot    inout particle_scale VertexParticleScale
// @slot    inout vtx_pos VertexPosition
// @engine  random_seed RandomSeed
// @engine  synced_rs_attached SyncedRandomSeedAttached
// @engine  graph_id_hash GraphIDHash
// @engine  pass_id ParticleRenderPassID
// @engine  emit_seed ParticleEmitterSeed
// @engine  group_index ParticleGroupIndex
// @engine  timeline TimelineFloat
// @param   scale vec2 1.0,1.0 "Scale"
// @param   randomness_type int{Random,per Emitter,per Object,per Group,per Particle} Random "Randomness Type"
// @param   over_life_multiplier curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Over-Life Multiplier"
// @param   what_to_scale bool true "What to Scale"
// @status  unverified
void poeg_grdzonefade_toscale(inout vec3 particle_scale, inout vec3 vtx_pos, float random_seed,
		float synced_rs_attached, float graph_id_hash, uint pass_id, float emit_seed, uint group_index,
		float timeline, vec2 scale, int randomness_type, sampler2D over_life_multiplier, bool what_to_scale) {
	vec3 h = poe_hs(poeg_v01_seedsel(randomness_type, -1.7777, graph_id_hash, synced_rs_attached, random_seed, pass_id, emit_seed, group_index)); // PoE: -1.7777
	float k = mix(scale.x, scale.y, h.y) * max(poe_curvetex(over_life_multiplier, 1.0 - timeline), 0.0);
	particle_scale = what_to_scale ? particle_scale * k : particle_scale;
	vtx_pos = what_to_scale ? vtx_pos : vtx_pos * k;
}

// @graph   metadata/effects/spells/monsters_effects/act1_four/mudburrower/fxgraphs/volcanoparameters.fxgraph
// @stage   VertexInit
// @slot    out vtx_tmp1 VertexTmp1
// @status  unverified
void poeg_volcanoparameters(out vec4 vtx_tmp1) {
	float a = poe_sat(1.0); // PoE: 1.0
	float b = poe_sat(1.0); // PoE: 1.0
	float c = poe_sat(0.0); // PoE: ConstantFloat default 0
	vtx_tmp1 = vec4(poe_sat(b), c, b, a);
}

// @graph   metadata/effects/spells/monsters_effects/act2_four/perennialking/graphs/custom_vertexdisplacement.fxgraph
// @stage   WorldTransform LocalTransform
// @slot    inout vtx_pos VertexPosition
// @engine  time Time
// @engine  synced_rs SyncedRandomSeed
// @engine  node_id_hash NodeIDHash
// @param   noise_frequency vec2 4.0,6.0 "Noise_Frequency"
// @param   scrolling vec3 0.0,0.0,1.0 "Scrolling"
// @param   intensity vec2 6.0,8.0 "Intensity"
// @status  unverified
// WorldTransform is pass-through. The constant-1 spline (variance 0) samples to 1.
void poeg_custom_vertexdisplacement(inout vec3 vtx_pos, float time, float synced_rs, float node_id_hash,
		vec2 noise_frequency, vec3 scrolling, vec2 intensity) {
	vec3 h1 = poe_hs(vec3(synced_rs, 231.0, poe_nodeidhash(node_id_hash, 1.0))); // PoE: 231
	vec3 p = vtx_pos * 0.005 * mix(noise_frequency.x, noise_frequency.y, h1.x) + scrolling * time; // PoE: 0.005
	p += poe_hs(vec3(poe_nodeidhash(node_id_hash, 0.0), 2.0, synced_rs)) * 100.0; // PoE: 2, 100
	vec3 p0 = p + vec3(290.0, 0.0, 0.0); // PoE: 290
	vec3 p1 = p + vec3(0.0, 100.0, 0.0); // PoE: 100
	vec3 p2 = p + vec3(0.0, 0.0, 1900.0); // PoE: 1900
	vec3 n = vec3(poe_evolvingnoise21(p0.xy, p0.z), poe_evolvingnoise21(p1.xy, p1.z), poe_evolvingnoise21(p2.xy, p2.z));
	vec3 d = (n - 0.5) * 2.0 * mix(intensity.x, intensity.y, h1.z) * vec3(1.0); // PoE: (1,1,1)
	float sp = poe_sat(1.0 + (h1.y - 0.5) * 2.0 * 0.0); // SampleSpline5 const 1, variance 0
	vtx_pos += d * sp;
}

// ---------------------------------------------------------------- displacement_local_tlf
#ifndef POEG_V01_TLF_BODY
#define POEG_V01_TLF_BODY
// VertexDeform group body of displacement_local_tlf.
vec3 poeg_v01_tlf_body(vec3 p, vec3 hash01, vec3 hash02, float lifetime, float uv_mask, float scroll_time,
		vec2 frequency, vec3 scrolling, vec2 amplitude) {
	vec3 q = p * 0.01 * mix(frequency.x, frequency.y, hash01.y) + scrolling * scroll_time; // PoE: 0.01
	q += (hash02 - 0.5) * 2.0 * 100.0; // PoE: 100
	vec3 n = vec3(poe_perlinnoise31(q + vec3(3.215, -7.91, 4.36)), // PoE: (3.215,-7.91,4.36)
			poe_perlinnoise31(q + vec3(-1.2, 10.0, 7.0)), // PoE: (-1.2,10,7)
			poe_perlinnoise31(q + vec3(-5.2, 3.0, 1.0))); // PoE: (-5.2,3,1)
	vec3 d = (n - 0.5) * 2.0 * mix(amplitude.x, amplitude.y, hash01.x);
	return p + d * lifetime * uv_mask;
}
#endif

// @graph   metadata/effects/spells/monsters_effects/act4_four/siren/graphs/displacement_local_tlf.fxgraph
// @stage   VertexOutput LocalTransform
// @slot    inout vtx_pos VertexPosition
// @slot    inout vtx_normal VertexNormal
// @slot    inout vtx_tangent VertexTangent
// @slot    out vtx_binormal VertexBinormal
// @slot    in vtx_uv VertexUV
// @engine  time Time
// @engine  random_seed RandomSeed
// @engine  synced_rs_attached SyncedRandomSeedAttached
// @engine  graph_id_hash GraphIDHash
// @engine  pass_id ParticleRenderPassID
// @engine  emit_seed ParticleEmitterSeed
// @engine  group_index ParticleGroupIndex
// @engine  start_time StartTime
// @engine  timeline TimelineFloat
// @param   randomness_type int{Random,per Emitter,per Object,per Group,per Particle} Random "Randomness Type"
// @param   displacement_over_uvs curve 0.0,1.0,0.0,0.0;1.0,1.0,0.0,0.0 "Displacement Over UVs"
// @param   uv_coordinates bool false "UV Coordinates"
// @param   noise_offset_method int{Random,per Emitter,per Object,per Group,per Particle,No Offset} No Offset "Noise Offset Method"
// @param   scrolling_time int{Time,Lifetime} Time "Scrolling Time"
// @param   displacement_amplitude vec2 45.0,45.0 "Displacement Amplitude"
// @param   frequency vec2 1.0,1.0 "Frequency"
// @param   scrolling vec3 0.0,0.0,0.0 "Scrolling"
// @status  unverified
// "Noise Offset Method" No Offset is PoE value 100 (option index 5): SelectChannel3 gives (0,0,0),
// which is still hashed. VertexDeform eps input unconnected -> 0.1. Input binormal is rebuilt as
// cross(normal, tangent.xyz) * tangent.w; the input VertexBinormal is unreached.
// VertexOutput: FixZPrepassPrecision is a depth-prepass precision fix with no Godot equivalent
// (pass-through).
void poeg_displacement_local_tlf(inout vec3 vtx_pos, inout vec3 vtx_normal, inout vec4 vtx_tangent,
		out vec3 vtx_binormal, vec2 vtx_uv, float time, float random_seed, float synced_rs_attached,
		float graph_id_hash, uint pass_id, float emit_seed, uint group_index, float start_time,
		float timeline, int randomness_type, sampler2D displacement_over_uvs, bool uv_coordinates,
		int noise_offset_method, int scrolling_time, vec2 displacement_amplitude, vec2 frequency,
		vec3 scrolling) {
	// LocalTransform
	vec3 t = vtx_tangent.xyz;
	vec3 b = cross(vtx_normal, t) * vtx_tangent.w;
	vec3 n = vtx_normal;
	vec3 hash01 = poe_hs(poeg_v01_seedsel(randomness_type, -0.577, graph_id_hash, synced_rs_attached, random_seed, pass_id, emit_seed, group_index)); // PoE: -0.577
	float uv_mask = max(poe_curvetex(displacement_over_uvs, uv_coordinates ? vtx_uv.y : vtx_uv.x), 0.0);
	int off_idx = noise_offset_method == 5 ? 100 : noise_offset_method; // PoE: No Offset = 100
	vec3 hash02 = poe_hs(poeg_v01_seedsel(off_idx, 0.883, graph_id_hash, synced_rs_attached, random_seed, pass_id, emit_seed, group_index)); // PoE: 0.883
	float st = scrolling_time == 0 ? time - start_time : scrolling_time == 1 ? timeline : 0.0; // SelectChannel
	float eps = poe_vertexdeform_eps(0.0);
	vec3 p = vtx_pos;
	vec3 f0 = poeg_v01_tlf_body(p, hash01, hash02, timeline, uv_mask, st, frequency, scrolling, displacement_amplitude);
	vec3 fx = poeg_v01_tlf_body(p + vec3(eps, 0.0, 0.0), hash01, hash02, timeline, uv_mask, st, frequency, scrolling, displacement_amplitude);
	vec3 fy = poeg_v01_tlf_body(p + vec3(0.0, eps, 0.0), hash01, hash02, timeline, uv_mask, st, frequency, scrolling, displacement_amplitude);
	vec3 fz = poeg_v01_tlf_body(p + vec3(0.0, 0.0, eps), hash01, hash02, timeline, uv_mask, st, frequency, scrolling, displacement_amplitude);
	poe_vertexdeform_basis(f0, fx, fy, fz, eps, t, b, n);
	vtx_pos = f0;
	vtx_tangent.xyz = t;
	vtx_binormal = b;
	vtx_normal = n;
	// VertexOutput: FixZPrepassPrecision -> pass-through
}

#endif // POEG_VERTEX_01_INC
