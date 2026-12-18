// PoE graph port, batch prelight_02 (13 graphs). Lab/reference only: PoE-derived shader code never ships.
// Include after poe_nodes.gdshaderinc. Spec: REGISTRY.md (header v1), PORT_BRIEF.md.
//
// Conventions used in this batch:
//  * mat4 engine inputs (attached_bind_transform, attached_object_transform, object_transform) are
//    assumed to be supplied by the engine already arranged for GLSL `M * v` (PoE HLSL mul(v, M) row form).
//  * mat3 tbn_basis has columns T, B, N, so tangent->world is `tbn_basis * v` and world->tangent is
//    `transpose(tbn_basis) * v` (HLSL mul(v, M) with rows T, B, N).
//  * Graphs that have both a vertex-stage and a pixel-stage part are collapsed into one function that
//    runs both parts in order (the caller feeds the vertex-stage slots as plain values).
#ifndef POEG_PRELIGHT_02_INC
#define POEG_PRELIGHT_02_INC

#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"
#include "res://tools/poe_lib/poe_water.gdshaderinc"

// ---------------------------------------------------------------- new nodes

// HashUToF: clamp(uintBitsToFloat((x >> 9) | 0x3f800000) - 1, 0, 1).
#ifndef POE_NODE_HASHUTOF
#define POE_NODE_HASHUTOF
float poe_hashutof(uint x) {
	return clamp(uintBitsToFloat((x >> 9u) | 0x3f800000u) - 1.0, 0.0, 1.0);
}
#endif

// HashU11 (Wellons triple32-style integer hash used by the PoE hash nodes).
#ifndef POE_NODE_HASHU11
#define POE_NODE_HASHU11
uint poe_hashu11(uint x) {
	x ^= x >> 17u; x *= 0xed5ad4bbu;
	x ^= x >> 11u; x *= 0xac4c1b51u;
	x ^= x >> 15u; x *= 0x31848babu;
	x ^= x >> 14u;
	return x;
}
#endif

// SyncedRandomSeed = HashUToF(uint(synced_seed)); synced_seed is the global uniform.
#ifndef POE_NODE_SYNCED
#define POE_NODE_SYNCED
float poe_synced() { return poe_hashutof(uint(max(synced_seed, 0.0))); }
#endif

// Dither: discard when alpha < fract(bayer16(pixel) + seed + 1e-3). Pixel stages only.
#ifndef POE_NODE_BAYER16
#define POE_NODE_BAYER16
float poe_bayer16(uvec2 p) {
	const uint m[16] = uint[16](0u, 8u, 2u, 10u, 12u, 4u, 14u, 6u, 3u, 11u, 1u, 9u, 15u, 7u, 13u, 5u);
	return (float(m[(p.x % 4u) + (p.y % 4u) * 4u]) + 0.5) / 16.0;
}
#endif

#ifndef POE_NODE_DITHER_PASS
#define POE_NODE_DITHER_PASS
bool poe_dither_pass(float alpha, vec2 pixel, float seed) {
	return !(alpha < fract(poe_bayer16(uvec2(pixel)) + seed + 1e-3));
}
#endif

// RandomDirectionInCone(direction, cone_size, seed).
#ifndef POE_NODE_RANDDIRINCONE
#define POE_NODE_RANDDIRINCONE
vec3 poe_randdirincone(vec3 dir, float cone_size, vec2 seed) {
	float tau = 6.28318530718;
	float cone = clamp(cone_size, 0.0, tau);
	float sigma = clamp(seed.x, 0.0, 1.0) * tau;
	float alpha = clamp(seed.y, 0.0, 1.0) * cone;
	vec3 sa = normalize(dir);
	vec3 aa = vec3(1.0, 0.0, 0.0);
	if (abs(dot(sa, aa)) + 1e-3 > 1.0) aa = vec3(0.0, 1.0, 0.0);
	aa = cross(sa, cross(aa, sa));
	vec4 q = poe_qmul(poe_quat(sigma, sa), poe_quat(alpha, aa));
	return length(dir) < 1e-4 ? vec3(0.0) : poe_qrot(q, dir);
}
#endif

// Decompose4x4(m): translation = row 3, scale = row lengths, rotation quaternion (negative determinant flips x scale).
// Under the engine-supplies-M-for-GLSL convention the PoE rows are the columns of m.
#ifndef POE_NODE_DECOMPOSE4X4
#define POE_NODE_DECOMPOSE4X4
void poe_decompose4x4(mat4 m, out vec3 pos, out vec4 rot, out vec3 scl) {
	pos = m[3].xyz;
	vec3 r0 = m[0].xyz; vec3 r1 = m[1].xyz; vec3 r2 = m[2].xyz;
	scl = vec3(length(r0), length(r1), length(r2));
	if (dot(cross(r0, r1), r2) < 0.0) scl.x = -scl.x;
	r0 /= (abs(scl.x) > 1e-8 ? scl.x : 1.0);
	r1 /= max(scl.y, 1e-8);
	r2 /= max(scl.z, 1e-8);
	float tr = r0.x + r1.y + r2.z;
	if (tr > 0.0) {
		float s = sqrt(tr + 1.0) * 2.0;
		rot = vec4((r1.z - r2.y) / s, (r2.x - r0.z) / s, (r0.y - r1.x) / s, 0.25 * s);
	} else if (r0.x > r1.y && r0.x > r2.z) {
		float s = sqrt(1.0 + r0.x - r1.y - r2.z) * 2.0;
		rot = vec4(0.25 * s, (r1.x + r0.y) / s, (r2.x + r0.z) / s, (r1.z - r2.y) / s);
	} else if (r1.y > r2.z) {
		float s = sqrt(1.0 + r1.y - r0.x - r2.z) * 2.0;
		rot = vec4((r1.x + r0.y) / s, 0.25 * s, (r2.y + r1.z) / s, (r2.x - r0.z) / s);
	} else {
		float s = sqrt(1.0 + r2.z - r0.x - r1.y) * 2.0;
		rot = vec4((r2.x + r0.z) / s, (r2.y + r1.z) / s, 0.25 * s, (r0.y - r1.x) / s);
	}
}
#endif

// Shared channel-operation chain of the custom_prelight_* graphs (op 0..9 on channel value C by mask m).
#ifndef POE_NODE_PL2_OP
#define POE_NODE_PL2_OP
vec3 poe_pl2_op(vec3 c, float m, int op, float sc) {
	vec3 mm = vec3(m);
	if (op == 0) return c + mm;
	if (op == 1) return poe_sat3(c - mm);
	if (op == 2) return c * m;
	if (op == 3) return mm;
	if (op == 4) return max(c, mm);
	if (op == 5) return min(c, mm);
	if (op == 6) return mix(c * m, poe_sat3(c - (1.0 - mm)), poe_sat(sc));
	if (op == 7) return vec3(poe_ss(m, poe_sat(sc), c.x), poe_ss(m, poe_sat(sc), c.y), poe_ss(m, poe_sat(sc), c.z));
	if (op == 8) return mix(c, poe_remap_hue(c, 0.0, sc, 0.5), m);
	if (op == 9) return mix(c, poe_remap_hue(c, sc * 360.0, 0.5, 0.5), m);
	return vec3(0.0);
}
#endif

#ifndef POE_NODE_PL2_PICK
#define POE_NODE_PL2_PICK
// Channel pick: 0 albedo.rgb, 1 alpha, 2 emissive, 3 subsurface, 4 specular, else 0.
vec3 poe_pl2_pick(int ch, vec4 albedo, vec3 emissive, vec3 subsurface, vec3 spec) {
	if (ch == 0) return albedo.rgb;
	if (ch == 1) return vec3(albedo.a);
	if (ch == 2) return emissive;
	if (ch == 3) return subsurface;
	if (ch == 4) return spec;
	return vec3(0.0);
}
#endif

// ---------------------------------------------------------------- graphs

// @graph   general/runes/utility/runedraw_darkedges.fxgraph
// @stage   UVSetup Texturing PreLighting_Final
// @slot    in uv UV
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @engine  time Time
// @engine  vtx_color VertexColor
// @param   blur_smoothstep vec2 0.125,0.975 "01. Blur Smoothstep"
// @texture rune_mask source_color,filter_linear_mipmap,repeat_enable "- Rune Mask"
// @param   flip_u bool false "- Flip U"
// @param   flip_v bool false "- Flip V"
// @param   uv_rotate_move vec3 0.0,0.0,0.0 "- UV Rotate & Move"
// @param   uv_pivot_fix vec2 0.5,0.5 "- UV Pivot Fix"
// @param   muddle_scroll_freq vec3 0.0,1.0,6.0 "04. Muddle Scroll & Frequency"
// @param   muddle_intensity float 1.0 "05. Muddle Intensity"
// @texture muddle_tex filter_linear_mipmap,repeat_enable "03. Muddle Texture"
// @param   edge_blur vec2 4.0,1.0 "00. Outer & Inner Edge Blur"
// @param   fade_start_range vec2 0.2,0.7 "- FADE STAGE When to Start Range"
// @param   fade_start float 0.5 "- FADE STAGE When to Start"
// @param   blur_color color3 0.0,0.0,0.0 "02. Blur Color"
// @param   glow_fix_threshold vec2 0.5,1.0 "- Glow Alpha Fix Threshold"
// @param   glow_fix bool true "- Glow Alpha Fix"
// @status  unverified
void poeg_runedraw_darkedges(vec2 uv, inout vec4 albedo, inout vec3 emissive, float time, vec4 vtx_color,
		vec2 blur_smoothstep, sampler2D rune_mask, bool flip_u, bool flip_v, vec3 uv_rotate_move,
		vec2 uv_pivot_fix, vec3 muddle_scroll_freq, float muddle_intensity, sampler2D muddle_tex,
		vec2 edge_blur, vec2 fade_start_range, float fade_start, vec3 blur_color,
		vec2 glow_fix_threshold, bool glow_fix) {
	vec2 ss = poe_sat2(blur_smoothstep);
	vec2 flip = vec2(mix(1.0, -1.0, float(flip_u)), mix(1.0, -1.0, float(flip_v)));
	vec2 uvr = poe_rot2(uv_rotate_move.x * 6.28318977355957, uv - uv_pivot_fix) + uv_pivot_fix; // RotateUV pivot
	vec2 uv2 = flip * uvr + vec2(uv_rotate_move.y, uv_rotate_move.z);
	vec2 muddled = poe_muddletex(muddle_tex, false, uv2, muddle_scroll_freq.z, muddle_scroll_freq.xy,
			muddle_intensity * 0.01, 0.0, time);
	float m1 = textureLod(rune_mask, muddled, edge_blur.x).x;
	float inv = 1.0 - m1;
	float f = fade_start;
	float v = vtx_color.w;
	float fa = poe_sat(poe_fit(v, clamp(fade_start_range.x, 0.0, f), f, 0.0, 1.0));
	float fb = poe_sat(poe_fit(v, clamp(fade_start_range.y, f, 1.0), f, 0.0, 1.0));
	float fl = poe_sat(poe_fit(v, f, f + 0.01, 0.0, 1.0));
	float ex = mix(fa, fb, fl);
	float pw = pow(max(abs(inv), 1e-7), ex);
	float l0 = mix(1.0, 0.0, pw);
	float m2 = textureLod(rune_mask, uv2, edge_blur.y).x;
	float l1 = mix(l0, 0.0, m2);
	float s = poe_sat(poe_ss(ss.x, ss.y, l1));
	albedo.a = mix(albedo.a, 1.0, s);
	albedo.rgb = mix(albedo.rgb, blur_color, s);
	emissive = mix(emissive, vec3(0.0), poe_ss(glow_fix_threshold.x, glow_fix_threshold.y, inv) * float(glow_fix));
}

// @graph   general/softalphaparticle_prelight.fxgraph
// @stage   PreLighting
// @slot    in world_pos WorldPosition
// @slot    in view_pos ViewPosition
// @slot    inout albedo AlbedoColor
// @engine  depth_texture SceneDepth
// @engine  screen_uv ScreenUV
// @engine  inv_proj InvProjection
// @param   distance_center_steepness vec2 0.0,0.0 "Distance Center & Steepness"
// @param   distance float 20.0 "Distance"
// @status  unverified
void poeg_softalphaparticle_prelight(vec3 world_pos, vec3 view_pos, inout vec4 albedo,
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

// @graph   general/uvwater.fxgraph
// @stage   VertexInit UVSetup Texturing PreLighting
// @slot    inout albedo AlbedoColor
// @slot    inout glossiness Glossiness
// @slot    inout specular_color SpecularColor
// @param   water_uv_color_open color4 0.1,0.19,0.22,0.01 "water_uv_color_open"
// @param   wind_intensity float 1.0 "wind_intensity"
// @param   freq_mult float 1.0 "freq_mult"
// @param   caustics_mult float 1.0 "caustics_mult"
// @param   time_mult float 1.0 "time_mult"
// @status  unverified-partial
void poeg_uvwater(inout vec4 albedo, inout float glossiness, inout vec3 specular_color,
		vec4 water_uv_color_open, float wind_intensity, float freq_mult, float caustics_mult, float time_mult) {
	// Real graph (legacy uvwater path in renderer/water.ffx):
	//   state  = GetTotalWaveSurfaceUV(uv, world_pos, tangent, binormal, normal, camera, time, freq_mult, time_mult, props)
	//   albedo = BuildWaterRefraction(state, gbuffer_depth, 1e3, props)
	// -> poe_water_surface_uv + poe_water_build_refraction. Those need engine data this slot signature does not
	// carry: mesh UV/TBN/world position + time (surface_tex wind waves, uses freq_mult/time_mult), and the
	// screen/depth textures, projection/view matrices, camera and lighting (refraction, SSR, caustics_mult).
	// See tools/poe_lib/lab_graphs/poe_water.gdshader for the full path. Here only the parts computable from
	// the material params run: the props, the medium colour and the foam-free surface data. freq_mult,
	// time_mult and caustics_mult stay unused (they only feed the engine-data paths above).
	// unverified-partial: needs uv, TBN, world pos, time, screen/depth textures, matrices, lighting.
	PoeWaterProps props = poe_water_init_props(water_uv_color_open, wind_intensity, caustics_mult, 1.33, 0.1, 1.0, 0.0);
	PoeWaterGlobals g;
	g.water_color_terrain = water_uv_color_open; // unverified-partial: pass uniform; unused at ground_water_ratio 0
	g.wind_direction = vec2(1.0, 0.0);
	g.wind_speed = 1.0;
	g.directionness = 0.0;
	g.swell_intensity = 0.0;
	g.swell_height = 0.0;
	g.swell_angle = 0.0;
	g.swell_period = 1.0;
	g.flow_intensity = 0.0;
	g.flow_foam = 0.0;
	g.sum_longitude = 1.0;
	g.shoreline_aabb = vec4(0.0, 0.0, 1.0, 1.0);
	g.flowmap_aabb = vec4(0.0, 0.0, 1.0, 1.0);
	g.subsurface_scattering = 0.0; // unverified-partial: pass uniform
	g.debug = false;
	// flat surface: curvature 0, open water (ground_water_ratio 0), no foam
	PoeWaterMediumColor med = poe_water_medium_color(0.0, 0.0, props, g);
	PoeWaterSurfaceData surf = poe_water_surface_data(med, vec4(0.0), props);
	// The water's absorbed colour (what refraction fades towards with depth) is the subsurface term of the
	// medium colour; with no engine lighting it stands in for the lit absorb colour.
	albedo = vec4(surf.subsurface, max(albedo.a, 1.0 - water_uv_color_open.a));
	glossiness = surf.glossiness;
	// PoE's reflection is the Fresnel term inside BuildWaterRefraction, not the specular slot.
	specular_color = vec3(0.0);
}

// @graph   skillsconversion/skillvisual_hueshift.fxgraph
// @stage   PreLighting_Final
// @slot    inout albedo AlbedoColor
// @slot    inout specular_color SpecularColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    in particle_phase ParticlePhase
// @slot    in particle_custom CustomData
// @slot    in emitter_phase EmitterPhase
// @slot    in particle_duration ParticleDuration
// @param   emitter_time float 0.0 "Emitter Time"
// @param   emitter_duration float 1.0 "Emitter Duration"
// @param   channel_selection int{Albedo Color,Specular Color,Emissive Color,Subsurface Color} Albedo Color "Channel Selection"
// @param   hue_saturation vec2 0.0,1.0 "Hue & Saturation"
// @param   alpha_adjustment curve 0,1,0,0;1,1,0,0 "Alpha Adjustment"
// @param   brightness_adjustment float 1.0 "Brightness Adjustment"
// @param   skillconversion_ctrl float 0.0 "skillConversion_01_CTRLs"
// @param   lifetime_influence curve 0,1,0,0;1,1,0,0 "Lifetime Influence"
// @param   lifetime_type int{Particle Duration,Emitter Duration,At Spawn Time,Particle Age,Custom Data,Emitter Duration (Once)} Particle Duration "Lifetime Type"
// @param   custom_data_multiplier float 1.0 "CustomData Multiplier"
// @status  unverified-partial
void poeg_skillvisual_hueshift(inout vec4 albedo, inout vec3 specular_color, inout vec3 emissive,
		inout vec3 subsurface, float particle_phase, float particle_custom, float emitter_phase,
		float particle_duration, float emitter_time, float emitter_duration, int channel_selection,
		vec2 hue_saturation, sampler2D alpha_adjustment, float brightness_adjustment,
		float skillconversion_ctrl, sampler2D lifetime_influence, int lifetime_type,
		float custom_data_multiplier) {
	// Lifetime value per "Lifetime Type" (dropdown order: PoE ids 0,1,5,2,3,4 mapped to indices 0..5 here).
	// TODO(port): the exact PoE id->source mapping (Emitter Duration vs Once, Particle Age, At Spawn Time) is
	// approximated: Particle Duration -> particle_phase, Emitter Duration -> emitter_phase, Emitter Duration (Once) ->
	// sat(emitter_time / emitter_duration), At Spawn Time -> 0, Particle Age -> particle_phase * particle_duration,
	// Custom Data -> particle_custom * multiplier.
	float life = 0.0;
	if (lifetime_type == 0) life = particle_phase;
	else if (lifetime_type == 1) life = emitter_phase;
	else if (lifetime_type == 2) life = 0.0;
	else if (lifetime_type == 3) life = particle_phase * particle_duration;
	else if (lifetime_type == 4) life = particle_custom * custom_data_multiplier;
	else life = poe_sat(emitter_time / max(emitter_duration, 1e-6));
	vec3 c = channel_selection == 0 ? albedo.rgb : (channel_selection == 1 ? specular_color : (channel_selection == 2 ? emissive : subsurface));
	vec3 hs = poe_remap_hue(c, hue_saturation.x, hue_saturation.y * 0.5, 0.5);
	vec3 l0 = mix(c, hs, poe_sat(poe_curvetex(alpha_adjustment, poe_sat(albedo.a))));
	vec3 l1 = mix(c, l0 * brightness_adjustment, poe_sat(skillconversion_ctrl));
	vec3 l2 = mix(c, l1, poe_sat(poe_curvetex(lifetime_influence, poe_sat(life))));
	if (channel_selection == 0) albedo.rgb = l2;
	else if (channel_selection == 1) specular_color = l2;
	else if (channel_selection == 2) emissive = l2;
	else subsurface = l2;
}

// @graph   spells/monsters_effects/act4_four/captainroth/graph/emissive_mult_tlp.fxgraph
// @stage   PreLighting_Final
// @slot    inout emissive EmissiveColor
// @param   glow float 1.0 "Timeline Float"
// @status  unverified
void poeg_emissive_mult_tlp(inout vec3 emissive, float glow) {
	emissive *= glow;
}

// @graph   spells/curses_02/marks/graphs/custom_vtx_fresnelglow.fxgraph
// @stage   VertexInit PreLighting_Final
// @slot    inout albedo AlbedoColor
// @slot    in glossiness Glossiness
// @slot    in vtx_pos VertexPosition
// @slot    in vtx_normal VertexNormal
// @engine  camera_pos CameraPosition
// @param   tex_smoothstep vec2 0.5,0.25 "Tex smoothstep"
// @param   smoothstep_ab vec2 0.0,0.0 "03. Smoothstep"
// @param   intensity float 1.0 "05. Intensity"
// @param   glow_color color3 1.0,1.0,1.0 "04. Color"
// @param   fresnel_exponent float 0.1 "01. Fresnel Exponent"
// @param   invert_fresnel bool false "02. Invert Fresnel"
// @status  unverified
void poeg_custom_vtx_fresnelglow(inout vec4 albedo, float glossiness, vec3 vtx_pos, vec3 vtx_normal,
		vec3 camera_pos, vec2 tex_smoothstep, vec2 smoothstep_ab, float intensity, vec3 glow_color,
		float fresnel_exponent, bool invert_fresnel) {
	// The vertex stage (fresnel) and pixel stage (albedo add) are collapsed into one function;
	// vtx_pos / vtx_normal are taken as world-space values, as the PoE graph feeds them straight to FresnelFactor.
	float f = poe_fresnel(camera_pos, vtx_pos, vtx_normal);
	float p = pow(max(abs(f), 1e-7), fresnel_exponent);
	float fade = invert_fresnel ? 1.0 - p : p;
	albedo.rgb += poe_ss(tex_smoothstep.x, tex_smoothstep.y, glossiness) * (poe_ss(smoothstep_ab.x, smoothstep_ab.y, fade) * intensity * glow_color);
}

// @graph   spells/curses_02/marks/graphs/custom_prelight_sphere.fxgraph
// @stage   UVSetup PreLighting_Calc
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @slot    in tbn_normal Normal
// @slot    in vtx_pos VertexPosition
// @slot    in pixel_tmp1 PixelTmp1
// @slot    in pixel_tmp2 PixelTmp2
// @slot    in pixel_tmp3 PixelTmp3
// @slot    in pixel_tmp4 PixelTmp4
// @slot    in pixel_tmp5 PixelTmp5
// @engine  node_id_hash NodeIDHash
// @engine  actor_visual_size ActorVisualSize
// @engine  attached_bind_transform AttachedBindTransform
// @param   muddle_data int{Disabled,Read for this Graph Only} Disabled "Muddle Data"
// @param   channel int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param   shape_curve curve 0,1,0,0;1,0,0,0 "Sphere Mask Shape"
// @param   muddle_edges vec2 0.0,0.0 "Muddle Edges Preservation"
// @param   muddle_intensity vec2 0.0,0.0 "Muddle Intensity"
// @param   object_self bool false "Object Reference"
// @param   gameplay_override int{Temporary 01,Temporary 02,Temporary 03,Temporary 04,None} None "Gameplay Override"
// @param   mask_offset vec3 0.0,0.0,0.0 "Mask Position Offset"
// @param   actor_height_offset bool false "ActorHeight offsets Mask Position"
// @param   mask_dims vec3 1.0,1.0,1.0 "Mask Dimensions"
// @param   effects_size bool false "EffectsSize affects Mask Radius"
// @param   radius float 100.0 "Sphere Mask Radius"
// @param   normals_influence vec2 0.0,0.0 "Material Normals Influence"
// @param   ramp float 1.0 "Sphere Mask Ramp"
// @param   anim_curve curve 0,0,0,0;1,1,0,0 "Animation Time Control Curve"
// @param   move_mask bool false "Animation Method"
// @param   read_anim bool false "Read Animation"
// @param   anim_steepness float 0.55 "Steepness for Animation"
// @param   bypass_bounds bool true "Mask Boundaries"
// @param   unbound bool false "Mask Values"
// @param   operation int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color Saturation,Color Hue} Override "Operation on Channel"
// @param   op_scalar float 0.0 "Operations Scalar"
// @status  unverified
void poeg_custom_prelight_sphere(inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface,
		inout vec3 specular_color, vec3 tbn_normal, vec3 vtx_pos, vec4 pixel_tmp1, vec4 pixel_tmp2,
		vec4 pixel_tmp3, vec4 pixel_tmp4, vec4 pixel_tmp5, float node_id_hash, vec2 actor_visual_size,
		mat4 attached_bind_transform, int muddle_data, int channel, sampler2D shape_curve, vec2 muddle_edges,
		vec2 muddle_intensity, bool object_self, int gameplay_override, vec3 mask_offset,
		bool actor_height_offset, vec3 mask_dims, bool effects_size, float radius, vec2 normals_influence,
		float ramp, sampler2D anim_curve, bool move_mask, bool read_anim, float anim_steepness,
		bool bypass_bounds, bool unbound, int operation, float op_scalar) {
	vec3 hh = poe_hs(vec3(node_id_hash, node_id_hash, poe_synced()));
	vec2 s = muddle_data == 1 ? pixel_tmp5.xy : vec2(0.0);
	vec2 m0 = (s - 0.5) * 2.0;
	vec2 v = mix(mix(m0, s, muddle_edges.x), s - 1.0, muddle_edges.y);
	float muddle = max(v.x, v.y) * mix(muddle_intensity.x, muddle_intensity.y, hh.z);
	vec3 vp = object_self ? vtx_pos : (attached_bind_transform * vec4(vtx_pos, 1.0)).xyz;
	vec3 sel = gameplay_override == 0 ? pixel_tmp1.xyz : (gameplay_override == 1 ? pixel_tmp2.xyz :
			(gameplay_override == 2 ? pixel_tmp3.xyz : (gameplay_override == 3 ? pixel_tmp4.xyz : vec3(0.0))));
	// INFERRED: the ActorHeight term shifts the mask centre along PoE up (z) by -actor height.
	vec3 off = mask_offset + vec3(0.0, 0.0, actor_height_offset ? -actor_visual_size.x : 0.0);
	vec3 pl = (vp - (sel + off)) * mask_dims;
	if (effects_size && actor_visual_size.y > 0.0) pl /= actor_visual_size.y;
	float ratio = length(pl) / max(radius, 1e-4) + mix(normals_influence.x, normals_influence.y, hh.y) * ((poe_luma(tbn_normal) - 0.5) * 2.0);
	float p = pow(max(abs(ratio), 1e-7), ramp);
	float t = muddle + p;
	float anim = poe_curvetex(anim_curve, poe_sat(pixel_tmp5.w));
	float t_anim = move_mask ? t + poe_fit(anim, 0.0, 1.0, 1.0, -1.0) : t;
	// Curve input is clamped to 0..1 (sat) before the lookup.
	float s3 = poe_curvetex(shape_curve, poe_sat(read_anim ? t_anim : t));
	float ss3 = poe_ss(1.0 - s3, anim_steepness, anim);
	float m_raw = !read_anim ? s3 : (move_mask ? s3 : (bypass_bounds ? ss3 : ss3 * s3));
	float m = unbound ? max(m_raw, 0.0) : poe_sat(m_raw);
	vec3 r = poe_pl2_op(poe_pl2_pick(channel, albedo, emissive, subsurface, specular_color), m, operation, op_scalar);
	if (channel == 0) albedo.rgb = r;
	else if (channel == 1) albedo.a = poe_sat(r.x);
	else if (channel == 2) emissive = r;
	else if (channel == 3) subsurface = r;
	else if (channel == 4) specular_color = r;
}

// @graph   spells/curses_02/marks/graphs/custom_prelight_texture.fxgraph
// @stage   VertexInit UVSetup PreLighting_Calc
// @slot    in uv UV
// @slot    in vtx_uv VertexUV
// @slot    in world_pos WorldPosition
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @slot    in tbn_normal Normal
// @slot    in pixel_tmp5 PixelTmp5
// @engine  time Time
// @engine  start_time StartTime
// @engine  node_id_hash NodeIDHash
// @engine  vtx_uv2 VertexUV2
// @engine  model_translation ModelTranslation
// @param   muddle_data int{Disabled,Read for this Graph Only} Disabled "Muddle Data"
// @param   channel int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param   texture_remap curve 0,0,0,0;1,1,0,0 "Texture Remap"
// @texture grayscale_tex filter_linear_mipmap,repeat_enable "Grayscale Texture"
// @param   uv_rotation vec2 0.0,0.0 "UV Rotation"
// @param   synchronized bool false "Randomness Type"
// @param   uv_type int{Pixel UVs,Vertex UVs,World UVs,World UVs Locked to Object,Secondary UVs} Pixel UVs "UV Type"
// @param   uv_tiling vec4 1.0,1.0,1.0,1.0 "UV Tiling"
// @param   uv_scrolling vec4 0.0,0.0,0.0,0.0 "UV Scrolling"
// @param   scroll_time int{Time Looping,Time Once,Animation Graph} Time Looping "UV Scrolling Time Function"
// @param   anim_curve curve 0,0,0,0;1,1,0,0 "Animation Time Control Curve"
// @param   normals_influence vec2 0.0,0.0 "Material Normals Influence"
// @param   uv_offset vec4 0.0,0.0,0.0,0.0 "UV Offset"
// @param   muddle_intensity vec2 0.0,0.0 "Muddle Intensity"
// @param   tex_channel int{Red Channel,Green Channel,Blue Channel,Alpha Channel} Red Channel "Texture Channel"
// @param   move_mask bool false "Animation Method"
// @param   read_anim bool false "Read Animation"
// @param   anim_steepness float 0.55 "Steepness for Animation"
// @param   normals_erosion vec2 0.0,0.0 "Normals Erosion"
// @param   unbound bool true "Texture Remap Values"
// @param   operation int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color Saturation,Color Hue} Override "Operation on Channel"
// @param   op_scalar float 0.0 "Operations Scalar"
// @status  unverified
void poeg_custom_prelight_texture(vec2 uv, vec2 vtx_uv, vec3 world_pos, inout vec4 albedo, inout vec3 emissive,
		inout vec3 subsurface, inout vec3 specular_color, vec3 tbn_normal, vec4 pixel_tmp5, float time,
		float start_time, float node_id_hash, vec2 vtx_uv2, vec3 model_translation, int muddle_data, int channel,
		sampler2D texture_remap, sampler2D grayscale_tex, vec2 uv_rotation, bool synchronized, int uv_type,
		vec4 uv_tiling, vec4 uv_scrolling, int scroll_time, sampler2D anim_curve, vec2 normals_influence,
		vec4 uv_offset, vec2 muddle_intensity, int tex_channel, bool move_mask, bool read_anim,
		float anim_steepness, vec2 normals_erosion, bool unbound, int operation, float op_scalar) {
	float synced = poe_synced();
	float sel = synchronized ? 1.0 : node_id_hash;
	vec3 h0 = poe_hs(vec3(2.0, synced, sel));
	vec3 h1 = poe_hs(vec3(sel, 0.0, synced));
	vec2 base = uv_type == 0 ? uv - 0.5 : (uv_type == 1 ? vtx_uv - 0.5 : (uv_type == 2 ? world_pos.xy * 0.0024 :
			(uv_type == 3 ? (world_pos - model_translation).xy * 0.0024 : vtx_uv2)));
	vec2 tiling = vec2(mix(uv_tiling.x, uv_tiling.y, h0.x), mix(uv_tiling.z, uv_tiling.w, h0.z));
	float anim = poe_curvetex(anim_curve, poe_sat(pixel_tmp5.w));
	float tf = scroll_time == 2 ? anim : (scroll_time == 1 ? poe_sat(time - start_time) : time);
	vec2 scroll = vec2(mix(uv_scrolling.x, uv_scrolling.y, h0.y), mix(uv_scrolling.z, uv_scrolling.w, h0.x)) * tf;
	vec2 rot_uv = poe_rot2(mix(uv_rotation.x, uv_rotation.y, h0.z), base * tiling + scroll);
	vec2 msrc = muddle_data == 1 ? pixel_tmp5.xy : vec2(0.0);
	vec2 muv = rot_uv + 0.5 + tbn_normal.xy * mix(normals_influence.x, normals_influence.y, h0.z)
			+ vec2(mix(uv_offset.x, uv_offset.y, h1.y), mix(uv_offset.z, uv_offset.w, h1.z))
			+ ((msrc - 0.5) * 2.0) * mix(muddle_intensity.x, muddle_intensity.y, h1.x);
	vec4 tc = texture(grayscale_tex, muv);
	float tex = tex_channel == 0 ? tc.x : (tex_channel == 1 ? tc.y : (tex_channel == 2 ? tc.z : tc.w));
	float time_in = (read_anim && move_mask) ? tex + poe_fit(anim, 0.0, 1.0, -1.0, 1.0) : tex;
	// Curve input is clamped to 0..1 (sat) before the lookup.
	float s0 = poe_curvetex(texture_remap, poe_sat(time_in));
	float ss3 = poe_ss(1.0 - s0, anim_steepness, anim);
	float m_pre = !read_anim ? s0 : (move_mask ? s0 : ss3);
	float ero = poe_sat(-(((poe_luma(vec3(tbn_normal.xy, 0.0)) - 0.5) * 2.0) * mix(normals_erosion.x, normals_erosion.y, h1.z)));
	float m_raw = m_pre - ero;
	float m = unbound ? max(m_raw, 0.0) : poe_sat(m_raw);
	vec3 r = poe_pl2_op(poe_pl2_pick(channel, albedo, emissive, subsurface, specular_color), m, operation, op_scalar);
	if (channel == 0) albedo.rgb = r;
	else if (channel == 1) albedo.a = poe_sat(r.x);
	else if (channel == 2) emissive = r;
	else if (channel == 3) subsurface = r;
	else if (channel == 4) specular_color = r;
}

// @graph   spells/curses_02/marks/graphs/custom_vtx_mask_texture_multi.fxgraph
// @stage   WorldTransform PreLighting_Final
// @slot    in vtx_uv VertexUV
// @slot    in vtx_pos VertexPosition
// @slot    in vtx_tmp5 VertexTmp5
// @slot    inout vtx_tmp6 VertexTmp6
// @slot    inout albedo AlbedoColor
// @slot    inout specular_color SpecularColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @engine  time Time
// @engine  start_time StartTime
// @engine  node_id_hash NodeIDHash
// @engine  vtx_uv2 VertexUV2
// @engine  model Model
// @param   texture_remap curve 0,0,0,0;1,1,0,0 "Texture Remap"
// @texture grayscale_tex filter_linear_mipmap,repeat_enable "Grayscale Texture"
// @param   uv_rotation vec2 0.0,0.0 "UV Rotation"
// @param   synchronized bool false "Randomness Type"
// @param   uv_type int{Vertex UVs,World UVs,World UVs Locked to Object,Secondary UVs} Vertex UVs "UV Type"
// @param   uv_tiling vec4 1.0,1.0,1.0,1.0 "UV Tiling"
// @param   uv_scrolling vec4 0.0,0.0,0.0,0.0 "UV Scrolling"
// @param   scroll_time int{Time Looping,Time Once,Animation Graph} Time Looping "UV Scrolling Time Function"
// @param   anim_curve curve 0,0,0,0;1,1,0,0 "Animation Time Control Curve"
// @param   uv_offset vec4 0.0,0.0,0.0,0.0 "UV Offset"
// @param   tex_channel int{Red Channel,Green Channel,Blue Channel,Alpha Channel} Red Channel "Texture Channel"
// @param   move_mask bool false "Animation Method"
// @param   read_anim bool false "Read Animation"
// @param   anim_steepness float 0.55 "Steepness for Animation"
// @param   debug_mask bool false "DEBUG MASK"
// @param   mask_channel int{Temp6 - X,Temp6 - Y,Temp6 - Z,Temp6 - W} Temp6 - X "Mask Channel"
// @status  unverified-partial
void poeg_custom_vtx_mask_texture_multi(vec2 vtx_uv, vec3 vtx_pos, vec4 vtx_tmp5, inout vec4 vtx_tmp6,
		inout vec4 albedo, inout vec3 specular_color, inout vec3 emissive, inout vec3 subsurface,
		float time, float start_time, float node_id_hash, vec2 vtx_uv2, mat4 model, sampler2D texture_remap,
		sampler2D grayscale_tex, vec2 uv_rotation, bool synchronized, int uv_type, vec4 uv_tiling,
		vec4 uv_scrolling, int scroll_time, sampler2D anim_curve, vec4 uv_offset, int tex_channel,
		bool move_mask, bool read_anim, float anim_steepness, bool debug_mask, int mask_channel) {
	float synced = poe_synced();
	float sel = synchronized ? 1.0 : node_id_hash;
	vec3 h0 = poe_hs(vec3(2.0, synced, sel));
	vec3 h1 = poe_hs(vec3(sel, 0.0, synced));
	// TODO(port): world-UV branches transform vtx_pos by the model matrix; "locked to object" feeds vec4(0)
	// through the same transform in the PoE graph (kept: yields the object origin, scaled 0.01).
	vec2 base = uv_type == 0 ? vtx_uv - 0.5 : (uv_type == 1 ? (model * vec4(vtx_pos, 1.0)).xy * 0.01 :
			(uv_type == 2 ? (model * vec4(0.0)).xy * 0.01 : vtx_uv2));
	vec2 tiling = vec2(mix(uv_tiling.x, uv_tiling.y, h0.x), mix(uv_tiling.z, uv_tiling.w, h0.z));
	float anim = poe_curvetex(anim_curve, poe_sat(vtx_tmp5.w));
	float tf = scroll_time == 2 ? anim : (scroll_time == 1 ? poe_sat(time - start_time) : time);
	vec2 scroll = vec2(mix(uv_scrolling.x, uv_scrolling.y, h0.y), mix(uv_scrolling.z, uv_scrolling.w, h0.x)) * tf;
	vec2 rot_uv = poe_rot2(mix(uv_rotation.x, uv_rotation.y, h0.z), base * tiling + scroll);
	vec2 muv = rot_uv + 0.5 + vec2(mix(uv_offset.x, uv_offset.y, h1.y), mix(uv_offset.z, uv_offset.w, h1.z));
	vec4 tc = textureLod(grayscale_tex, muv, 0.0);
	float tex = tex_channel == 0 ? tc.x : (tex_channel == 1 ? tc.y : (tex_channel == 2 ? tc.z : tc.w));
	float time_in = (read_anim && move_mask) ? tex + poe_fit(anim, 0.0, 1.0, -1.0, 1.0) : tex;
	float s0 = poe_curvetex(texture_remap, poe_sat(time_in));
	float ss3 = poe_ss(1.0 - s0, anim_steepness, anim);
	float mask = !read_anim ? s0 : (move_mask ? s0 : ss3);
	vtx_tmp6 = vec4(mask * vtx_tmp6.x, vtx_tmp6.yzw);
	// Pixel stage debug view is gated on IsTool(), which is false in game builds.
	bool dbg = debug_mask && false;
	albedo.a = dbg ? 1.0 : albedo.a;
	albedo.rgb = dbg ? vec3(0.0) : albedo.rgb;
	specular_color = dbg ? vec3(0.0) : specular_color;
	emissive = dbg ? vec3(poe_sat(mask)) : emissive;
	subsurface = dbg ? vec3(0.0) : subsurface;
	// PoE: SetChannel(index = Mask Channel, value = sat(mask)) is a dangling root with no consumer (dead code).
	vec4 dead = vtx_tmp6;
	if (mask_channel == 0) dead.x = poe_sat(mask); else if (mask_channel == 1) dead.y = poe_sat(mask);
	else if (mask_channel == 2) dead.z = poe_sat(mask); else dead.w = poe_sat(mask);
}

// @graph   spells/monsters_effects/act2_four/serpentclanboss/graph/innermaterial_local.fxgraph
// @stage   UVSetup Texturing PreLighting_Calc
// @slot    in uv UV
// @slot    inout albedo AlbedoColor
// @slot    inout glossiness Glossiness
// @slot    inout specular_color SpecularColor
// @slot    inout ambient_occlusion Indirect.w
// @slot    in pixel_tmp1 PixelTmp1
// @slot    in pixel_tmp5 PixelTmp5
// @slot    inout world_normal WorldNormal
// @engine  time Time
// @engine  tbn_basis TbnBasis
// @param   muddle_data int{Disabled,Read for this Graph Only} Disabled "Muddle Data"
// @texture normal_tex filter_linear_mipmap,repeat_enable "Normal Texture"
// @param   uv_rotation vec2 0.0,0.0 "UV Rotation"
// @param   uv_collapse vec2 0.0,0.0 "UV Collapse"
// @param   radial bool false "UV Axis"
// @param   uv_tiling vec2 1.0,1.0 "UV TIling"
// @param   uv_tiling_mult vec2 1.0,1.0 "UV Tiling Multiplier"
// @param   uv_scrolling vec4 0.0,0.0,0.0,0.0 "UV Scrolling"
// @param   muddle_intensity vec2 0.0,0.0 "Muddle Intensity"
// @param   glossiness_mult float 1.0 "Glossiness Multiplier"
// @param   ao_power float 1.0 "Ambient Occlusion Power"
// @param   normal_intensity float 1.0 "Normal Intensity"
// @param   metal_color color3 0.9565,0.9736,1.0 "Metallic Specular Color"
// @texture albedo_tex source_color,filter_linear_mipmap,repeat_enable "Albedo Texture"
// @param   albedo_as_specular bool false "Albedo Texture as Specular"
// @param   metallic bool false "Material Type"
// @status  unverified
void poeg_innermaterial_local_graph(vec2 uv, inout vec4 albedo, inout float glossiness, inout vec3 specular_color,
		inout float ambient_occlusion, vec4 pixel_tmp1, vec4 pixel_tmp5, inout vec3 world_normal, float time,
		mat3 tbn_basis, int muddle_data, sampler2D normal_tex, vec2 uv_rotation, vec2 uv_collapse, bool radial,
		vec2 uv_tiling, vec2 uv_tiling_mult, vec4 uv_scrolling, vec2 muddle_intensity, float glossiness_mult,
		float ao_power, float normal_intensity, vec3 metal_color, sampler2D albedo_tex, bool albedo_as_specular,
		bool metallic) {
	float v = pixel_tmp1.x; // variance: the lerp alpha for every Lerp(.x, .y) pair below
	vec2 s = muddle_data == 1 ? pixel_tmp5.xy : vec2(0.0);
	vec2 c = uv - 0.5;
	vec2 c2 = c * pow(max(abs(length(c)), 1e-7), mix(uv_collapse.x, uv_collapse.y, v));
	vec2 b = radial ? poe_polar(c2) : c2;
	vec2 ux = b * (uv_tiling * mix(uv_tiling_mult.x, uv_tiling_mult.y, v))
			+ vec2(mix(uv_scrolling.x, uv_scrolling.y, v), mix(uv_scrolling.z, uv_scrolling.w, v)) * time;
	vec2 fuv = poe_rot2(mix(uv_rotation.x, uv_rotation.y, v), ux) + 0.5 + ((s - 0.5) * 2.0) * mix(muddle_intensity.x, muddle_intensity.y, v);
	vec4 tn = texture(normal_tex, fuv);
	vec4 at = texture(albedo_tex, fuv);
	glossiness = mix(glossiness, tn.w * glossiness_mult, v);
	ambient_occlusion = mix(ambient_occlusion, pow(max(abs(tn.z), 1e-7), ao_power), v);
	vec3 n1 = tbn_basis * poe_normaltextotbn(tn.x, tn.y, normal_intensity * v);
	world_normal = poe_combineworldnormals(world_normal, n1, 1.0 - v, 1.0, tbn_basis);
	specular_color = metallic ? (albedo_as_specular ? at.rgb : metal_color) : vec3(0.04);
	albedo.rgb = mix(albedo.rgb, metallic ? vec3(0.0) : at.rgb, v);
}

// @graph   spells/monsters_effects/act4_four/greatwhiteone/graphs/volcanomaterial.fxgraph
// @stage   VertexInit UVSetup Texturing_Init Texturing PreLighting
// @slot    in world_pos WorldPosition
// @slot    in uv UV
// @slot    in vtx_tmp1 VertexTmp1
// @slot    in vtx_tmp2 VertexTmp2
// @slot    in particle_phase ParticlePhase
// @slot    inout albedo AlbedoColor
// @slot    inout tbn_normal Normal
// @slot    out specular_color SpecularColor
// @slot    inout world_normal WorldNormal
// @engine  node_id_hash NodeIDHash
// @engine  tbn_basis TbnBasis
// @engine  tile_ground_texture TileGroundTexture
// @engine  tile_ground_normal TileGroundNormal
// @engine  tile_ground_tiling TileGroundTiling
// @engine  ground_scalemove_uv GroundScaleMoveUV
// @param   value_over_duration curve 0,1,0,0;1,1,0,0 "ValueOverDuration"
// @param   ground_colour_r curve 0,1,0,0;1,1,0,0 "Ground Colour"
// @param   ground_colour_g curve 0,1,0,0;1,1,0,0 "Ground Colour"
// @param   ground_colour_b curve 0,1,0,0;1,1,0,0 "Ground Colour"
// @param   ground_colour_a curve 0,1,0,0;1,1,0,0 "Ground Colour"
// @param   crack_alpha_curve curve 0,0,0,0;0.125,0,0,0;0.125,0,0,0;1,1,0,0 "Crack AlphaCurve"
// @param   ground_colour_curve curve 0,0,0,0;1,1,0,0 "Ground ColourCurve"
// @param   ground_colour_add float 0.116 "Ground ColourAdd"
// @texture crack_clr source_color,filter_linear_mipmap,repeat_enable "InputTexture#0"
// @texture crack_nrm filter_linear_mipmap,repeat_enable "InputTexture#1"
// @status  unverified-partial
void poeg_volcanomaterial(vec3 world_pos, vec2 uv, vec4 vtx_tmp1, vec4 vtx_tmp2, float particle_phase,
		inout vec4 albedo, inout vec3 tbn_normal, out vec3 specular_color, inout vec3 world_normal,
		float node_id_hash, mat3 tbn_basis, sampler2D tile_ground_texture, sampler2D tile_ground_normal,
		float tile_ground_tiling, vec4 ground_scalemove_uv, sampler2D value_over_duration,
		sampler2D ground_colour_r, sampler2D ground_colour_g, sampler2D ground_colour_b, sampler2D ground_colour_a,
		sampler2D crack_alpha_curve, sampler2D ground_colour_curve, float ground_colour_add,
		sampler2D crack_clr, sampler2D crack_nrm) {
	// TODO(port): engine ground textures (tile_ground_*) are assumed raw samplers; the ground normal is read as .xy.
	// TODO(port): PLOOKUP_T multiplier/limit of the colour lookup are not exposed; 1.0 / 1e6 assumed.
	// The unnamed identity splines (SplineGrayscale#0/#1/#3) are inlined as sat().
	vec2 guv = poe_tilegrounduvs(world_pos, true, vec2(tile_ground_tiling), ground_scalemove_uv);
	vec4 gt = texture(tile_ground_texture, guv);
	vec4 gn = texture(tile_ground_normal, guv);
	float m16 = vtx_tmp1.x * (1.0 - poe_curvetex(value_over_duration, poe_sat(particle_phase)));
	float p0 = pow(max(abs(m16), 1e-7), 0.2);
	vec3 gtn = (poe_normaltextotbn(gn.x, gn.y, mix(1.0, 4.0, m16))) * poe_getgroundtbn();
	float lum2 = (poe_luma(gtn) - 0.5) * 2.0;
	float thr = vtx_tmp2.x + lum2 * mix(0.75, 0.07999999821186066, p0);
	float val = mix(1.0, 0.0, p0);
#ifndef POE_PARTICLES
	if (step(val, thr) < 1.0) discard; // AlphaTest, threshold 1
#endif
	float st1 = step(0.2, m16);
	vec3 hh = poe_hs(vec3(node_id_hash, poe_synced(), node_id_hash));
	float ang = (hh.y - 0.5) * 2.0 * 6.28318530718;
	vec2 cuv = poe_rot2(ang, uv - 0.5) + 0.5;
	float clr = texture(crack_clr, cuv).x;
	float ss12 = poe_ss(0.75, 0.8100000023841858, (1.0 - clr) + poe_sat(vtx_tmp1.z) * vtx_tmp2.x);
	float c6 = poe_curvetex(ground_colour_curve, poe_sat(vtx_tmp2.x + ground_colour_add * lum2));
	float l23 = mix(ss12, c6, st1);
	float cr = poe_curvetex(crack_alpha_curve, poe_sat(clr));
	vec3 crack_col = PLOOKUP_T(ground_colour_r, ground_colour_g, ground_colour_b, ground_colour_a, cr, 1.0, 1e6);
	albedo.rgb = mix(gt.rgb, crack_col, poe_sat(l23));
	float cv0 = poe_sat(m16);
	float s1 = mix(mix(0.25, 1.0, cv0), 1.0, st1);
	float s2 = mix(mix(0.05000000074505806, 0.10000000149011612, cv0), mix(0.15000000596046448, 0.5, vtx_tmp1.y), st1);
	vec4 cn = texture(crack_nrm, cuv);
	float sc5 = mix(0.0, 4.0, poe_sat(poe_ss(1.0 - vtx_tmp2.x, 0.75, m16)));
	tbn_normal = poe_combinetbnnormals(tbn_normal, poe_normaltextotbn(cn.x, cn.y, sc5), s1, s2);
	specular_color = vec3(0.04);
	float sc_w = mix(1.0, mix(0.8999999761581421, 2.0, vtx_tmp1.y), m16);
	vec3 wn1 = (poe_normaltextotbn(gn.x, gn.y, sc_w)) * poe_getgroundtbn();
	world_normal = poe_combineworldnormals(world_normal, wn1, 0.10000000149011612, 2.0, tbn_basis);
}

// @graph   spells/ascendancy_classes/disciple_of_the_djinns/main/graphs/djinncoinfade_main.fxgraph
// @stage   VertexInit UVSetup PreLighting Texturing_Final WorldTransform LocalTransform
// @slot    in uv UV
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout translucency Translucency
// @slot    inout front_scattering FrontScattering
// @slot    inout vtx_pos VertexPosition
// @slot    out vtx_pos_local VertexPosition
// @engine  node_id_hash NodeIDHash
// @engine  start_time StartTime
// @engine  pixel_pos PixelPos
// @engine  attached_object_transform AttachedObjectTransform
// @engine  object_transform ObjectTransform
// @param   timeline float 0.0 "djinn_EmergeFade_CTRLs"
// @param   dyn_float float 1.0 "djinnFade_CTRLs"
// @param   dyn_float3 vec3 0.0,0.0,0.0 "djinnCoin_pos_CTRLs"
// @texture noise_tex filter_linear_mipmap,repeat_enable "InputTexture#0"
// @param   spline_rot curve 0,1,0,0;0.7,0,0,0;1,0,0,0 "SplineGrayscale#0"
// @param   spline_pos curve 0,0,0,0;0.12,0.6,0,0;1,1,0,0 "SplineGrayscale#2"
// @param   spline_fade curve 0,0,0,0;1,1,0,0 "SplineGrayscale#3"
// @status  unverified-partial
void poeg_djinncoinfade_main(vec2 uv, inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface,
		inout float translucency, inout float front_scattering, inout vec3 vtx_pos, out vec3 vtx_pos_local,
		float node_id_hash, float start_time, vec2 pixel_pos, mat4 attached_object_transform, mat4 object_transform,
		float timeline, float dyn_float, vec3 dyn_float3, sampler2D noise_tex,
		sampler2D spline_rot, sampler2D spline_pos, sampler2D spline_fade) {
	// TODO(port): vertex (local + world transform) and pixel stages are collapsed into one function; the local-space
	// result is returned in vtx_pos_local and the world-space one in vtx_pos. EvolvingNoise23 is now the shared node
	// (poe_evolvingnoise23). ConstantFloat3#12 has no value in the .fxgraph and is taken as 0. mat4 convention assumed M * v.
	float tl = poe_sat(timeline);
	float synced = poe_synced();
	vec3 apos; vec4 arot; vec3 ascl;
	poe_decompose4x4(attached_object_transform, apos, arot, ascl);
	vec3 tfd = poe_qrot(arot, vtx_pos * ascl) + apos;
	float fitt = poe_fit(timeline, 0.0, 0.5, -0.25, 0.25); // PoE: FitRange {0.5; -0.25; 0.25}
	vec3 d7 = tfd * 0.005 + vec3(fitt) + poe_hs(vec3(start_time, synced, 0.5));
	vec3 d4 = d7 + vec3(290.0, 0.0, 0.0);
	vec3 en = poe_evolvingnoise23(d4.xy, d4.z);
	vec3 a10 = vec3(0.0, 0.0, -120.0) + 25.0 * ((en - 0.5) * 2.0);
	vec3 t4 = (object_transform * vec4(a10, 1.0)).xyz;
	float s3 = poe_sat(poe_curvetex(spline_rot, tl));
	float pn1 = poe_perlinnoise31(d7 + vec3(0.0, 100.0, 0.0));
	float ang1 = ((pn1 - 0.5) * 2.0 * 34.906585693359375) * s3;
	float ang2 = ((pn1 - 0.5) * 2.0 * 15.707962989807129) * s3;
	vec3 axis1 = (object_transform * vec4(0.0, 0.0, 1.0, 0.0)).xyz;
	vec3 axis2 = poe_randdirincone(vec3(-0.078, -0.794, 1.0), 6.28318530718,
			vec2(poe_perlinnoise31(d4), poe_perlinnoise31(d7 + vec3(0.0, 0.0, 1900.0))));
	vec4 q = poe_qmul(poe_quat(ang1, axis1), poe_quat(ang2, axis2));
	vec3 a12 = poe_qrot(q, tfd - t4) + t4 + s3 * vec3(0.0);
	vec4 iq = vec4(-arot.xyz, arot.w);
	vtx_pos_local = poe_qrot(iq, a12 - apos) * (vec3(1.0) / ascl);
	float sc = poe_sat(poe_curvetex(spline_pos, tl));
	vtx_pos = (vtx_pos - dyn_float3) * poe_sat3(vec3(mix(0.45, 1.0, sc))) + dyn_float3;
	float noise = texture(noise_tex, uv * 0.4).x;
	float c = 1.0 - noise;
	float ss0 = poe_ss(c, 0.715, 0.6);
	float ss1 = poe_ss(c, 0.675, 0.385);
	float ss2 = poe_ss(c, 0.7, dyn_float);
	float sp = poe_curvetex(spline_fade, tl);
	albedo.rgb = mix(vec3(0.10751956701278687, 0.10239999741315842, 0.12800000607967377) * ss0, albedo.rgb, sp);
	albedo.a *= ss2;
	emissive = mix(emissive + vec3(0.053759779781103134, 0.05119999870657921, 0.06400000303983688) * ss1, emissive, sp);
	subsurface = mix(vec3(0.2150391787290573, 0.20479999482631683, 0.25600001215934753) * ss0, subsurface, sp);
	translucency = mix(25.0, translucency, sp);
	front_scattering = mix(1.0, front_scattering, sp);
#ifndef POE_PARTICLES
	if (!poe_dither_pass(ss2, pixel_pos, poe_hs(vec3(synced, node_id_hash, 6.748000144958496)).z)) discard;
#endif
}

// @graph   spells/curses_02/fxgraph/rune_engrave.fxgraph
// @stage   UVSetup PreLighting Texturing_Init
// @slot    in uv UV
// @slot    in world_pos WorldPosition
// @slot    in particle_phase ParticlePhase
// @slot    inout albedo AlbedoColor
// @slot    out tbn_normal Normal
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @slot    inout emissive EmissiveColor
// @slot    out ambient_occlusion Indirect.w
// @slot    inout world_normal WorldNormal
// @engine  random_seed RandomSeed
// @engine  node_id_hash NodeIDHash
// @engine  tbn_basis TbnBasis
// @engine  tile_ground_texture TileGroundTexture
// @engine  tile_ground_specular TileGroundSpecular
// @engine  tile_ground_normal TileGroundNormal
// @engine  tile_ground_tiling TileGroundTiling
// @engine  ground_scalemove_uv GroundScaleMoveUV
// @param   main_depth float -10.0 "Main Depth"
// @param   inner_glow bool false "Inner Glow"
// @param   ambient_occlusion_pow float 1.0 "Ambient Occlusion"
// @texture rune_tex filter_linear,repeat_disable "Rune Texture"
// @param   curvature curve 0,0,0,0;1,1,0,0 "Curvature"
// @param   chiseling float 0.5 "Chiseling"
// @param   hand_shake vec2 0.25,0.55 "Major & Minor Hand-shake"
// @param   discontinuity vec2 0.65,0.45 "Major & Minor Discontinuity"
// @texture reveal_tex filter_linear,repeat_enable "Reveal Texture"
// @param   reveal_curve curve 0,0,0,0;1,1,0,0 "Reveal Curve"
// @texture mud_tex filter_linear_mipmap,repeat_enable "InputTexture#3"
// @status  unverified-partial
void poeg_rune_engrave(vec2 uv, vec3 world_pos, float particle_phase, inout vec4 albedo, out vec3 tbn_normal,
		out float glossiness, out vec3 specular_color, inout vec3 emissive, out float ambient_occlusion,
		inout vec3 world_normal, float random_seed, float node_id_hash, mat3 tbn_basis,
		sampler2D tile_ground_texture, sampler2D tile_ground_specular, sampler2D tile_ground_normal,
		float tile_ground_tiling, vec4 ground_scalemove_uv,
		float main_depth, bool inner_glow, float ambient_occlusion_pow, sampler2D rune_tex, sampler2D curvature,
		float chiseling, vec2 hand_shake, vec2 discontinuity, sampler2D reveal_tex, sampler2D reveal_curve,
		sampler2D mud_tex) {
	// TODO(port): FieldGroup is an engine built-in (height field + gradient). Here the height is evaluated by the
	// graph's own height subgraph and the gradient is a forward finite difference in uv (eps = 1e-4).
	// ConstantFloat#4 is unlisted in the .fxgraph and taken as 0. CombineGroundNormals is approximated with
	// poe_combineworldnormals.
	vec3 hh = poe_hs(vec3(random_seed, poe_synced(), node_id_hash));
	vec3 m1 = world_pos * 0.0075;
	float eps = 1e-4;
	float h0 = 0.0, hu = 0.0, hv = 0.0;
	for (int k = 0; k < 3; k++) {
		vec2 suv = uv + (k == 1 ? vec2(eps, 0.0) : (k == 2 ? vec2(0.0, eps) : vec2(0.0)));
		vec3 n1 = (poe_evolvingnoise23(m1.xy, m1.z) - 0.5) * 2.0;
		vec3 m2 = m1 * 21.0;
		vec3 n2 = (poe_evolvingnoise23(m2.xy, m2.z) - 0.5) * 2.0;
		vec2 uv2 = suv + n1.xy * 0.02 * hand_shake.x + n2.xy * 0.005 * hand_shake.y;
		float tex = texture(rune_tex, uv2).x;
		float d0 = tex - 0.0;
		vec3 m3 = m1 * 3.0;
		vec3 n3 = (poe_evolvingnoise23(m3.xy, m3.z + hh.x * 9.0) - 0.5) * 2.0;
		vec3 m4 = m1 * 9.0;
		vec3 n4 = (poe_evolvingnoise23(m4.xy, m4.z + hh.y * 43287.0) - 0.5) * 2.0;
		float sub1 = d0 - poe_sat(d0) * (poe_luma(n3) * discontinuity.x);
		float sub2 = sub1 - poe_sat(d0) * (poe_luma(n4) * discontinuity.y);
		float reveal = poe_sat(poe_ss(1.0 - texture(reveal_tex, uv2).x, 0.8, poe_curvetex(reveal_curve, poe_sat(particle_phase))));
		float value = poe_curvetex(curvature, poe_sat(sub2 * reveal));
		float h = poe_rampnorm(value, chiseling);
		if (k == 0) h0 = h; else if (k == 1) hu = h; else hv = h;
	}
	vec2 field_grad = vec2(hu - h0, hv - h0) / eps;
	float hsat = poe_sat(h0);
	float res = step(0.001, hsat);
#ifndef POE_PARTICLES
	if (res < 0.1) discard; // AlphaTest
#endif
	vec2 guv = poe_tilegrounduvs(world_pos, true, vec2(tile_ground_tiling), ground_scalemove_uv);
	vec4 gt = texture(tile_ground_texture, guv);
	vec4 gs = texture(tile_ground_specular, guv);
	vec4 gn = texture(tile_ground_normal, guv); // xy normal, z ambient occlusion, w glossiness
	vec4 mt = texture(mud_tex, guv * 0.75);
	float d = poe_ss(0.35, 0.65, hsat);
	albedo = vec4(mix(gt.rgb, gt.rgb * 0.55, d), poe_sat(res * 100.0));
	tbn_normal = poe_gradtonormalyfix(field_grad * main_depth);
	glossiness = mix(gn.w, mt.w, d);
	specular_color = mix(gs.rgb, vec3(0.04), d);
	emissive = inner_glow ? vec3(hsat) : emissive;
	ambient_occlusion = mix(gn.z, pow(max(abs(mt.z), 1e-7), ambient_occlusion_pow), d);
	vec3 wn0 = mix(world_normal, (poe_normaltextotbn(mt.x, mt.y, 1.5) * poe_getgroundtbn()), d);
	vec3 wn1 = (poe_normaltextotbn(gn.x, gn.y, mix(0.5, 2.0, 1.0 - d))) * poe_getgroundtbn();
	world_normal = poe_combineworldnormals(wn0, wn1, mix(1.0, 1.75, d), mix(1.0, 0.5, d), tbn_basis);
}

#endif
