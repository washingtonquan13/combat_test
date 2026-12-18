// PoE graph port: texturing_06 (28 graphs: trails, uvs, ice/lightning themes, windsource fades, misc spell graphs).
// PoE space (cm, Z up). Callers convert. Every graph unverified.
// Trail inputs (InputTrail* nodes in PixelInit) arrive as @engine params; the TrailXxx slot nodes just pass them on.
// Spline5 / SplineGrayscale tracks are curve params (sampler2D read with poe_curvetex). A Spline5's own
// variance (time_variance.w) is part of the track, not exposed in the graph: kept as a `// PoE:` constant.
#ifndef POEG_TEXTURING_06_INC
#define POEG_TEXTURING_06_INC

#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ------------------------------------------------------------------ helper nodes

// PoE SampleSpline5(track, saturate(time), random_seed): curve(t) + (seed - 0.5) * 2 * variance.
#ifndef POE_NODE_SAMPLESPLINE5
#define POE_NODE_SAMPLESPLINE5
float poe_samplespline5(sampler2D track, float variance, float t, float random_seed) {
	return poe_curvetex(track, clamp(t, 0.0, 1.0)) + (random_seed - 0.5) * 2.0 * variance;
}
#endif

// Shared trail width mask (alpha_trailwidth_mask / color_trailwidth_albedomulti), before the final saturate:
//   x = scale * uv_y + offset; m = x * (1 - x) * 4; m = invert ? 1 - m : m; m += (lum - 0.5) * lum_infl
//   return saturate(SmoothStep(ss.x, ss.y, m))
#ifndef POE_NODE_TRAILWIDTHMASK
#define POE_NODE_TRAILWIDTHMASK
float poe_trailwidthmask(vec2 ss, float mask_scale, float mask_offset, bool invert_mask, float lum_infl, float lum, float uv_y) {
	float x = mask_scale * uv_y + mask_offset;
	float m = (1.0 - x) * x * 4.0;
	float sel = invert_mask ? 1.0 - m : m;
	float s = sel + (lum - 0.5) * lum_infl;
	return clamp(poe_ss(ss.x, ss.y, s), 0.0, 1.0);
}
#endif

// ------------------------------------------------------------------ trails: alpha masks

// @graph   general/trails/alpha_traildistance_mask.fxgraph
// @stage   PixelInit Texturing
// @slot    inout albedo AlbedoColor
// @engine  trail_start_distance TrailStartDistance
// @param   distance_smoothstep vec2 0.0,0.0 "- Distance Smoothstep"
// @param   max_distance float 100.0 "Max Distance"
// @param   erosion_intensity float 0.0 "00. Erosion Intensity"
// @status  unverified
void poeg_alpha_traildistance_mask(inout vec4 albedo, float trail_start_distance, vec2 distance_smoothstep,
		float max_distance, float erosion_intensity) {
	// PoE: Epsilon = 1e-4
	float d = poe_divide(trail_start_distance, max(max_distance, 1e-4));
	float m = clamp(poe_ss(distance_smoothstep.x, distance_smoothstep.y, d), 0.0, 1.0);
	float a = albedo.w * m;
	float b = albedo.w - (1.0 - m);
	albedo.w = clamp(mix(a, b, erosion_intensity), 0.0, 1.0);
}

// @graph   general/trails/alpha_trailgradient_mask.fxgraph
// @stage   PixelInit Texturing
// @slot    inout albedo AlbedoColor
// @engine  trail_gradient TrailGradient
// @engine  random_seed RandomSeed
// @param   alpha_curve curve 0,0,0,5;0.2,1,0,0;0.8,1,0,0;1,0,-5,0 "00. Alpha Curve"
// @param   erosion_intensity float 0.0 "01. Erosion Intensity"
// @status  unverified
void poeg_alpha_trailgradient_mask(inout vec4 albedo, float trail_gradient, float random_seed,
		sampler2D alpha_curve, float erosion_intensity) {
	float c = poe_samplespline5(alpha_curve, 0.0 /* PoE: variance 0 */, trail_gradient, random_seed);
	float a = albedo.w * c;
	float b = clamp(albedo.w - (1.0 - c), 0.0, 1.0);
	albedo.w = mix(a, b, erosion_intensity);
}

// @graph   general/trails/alpha_trailphase_mask.fxgraph
// @stage   PixelInit Texturing
// @slot    inout albedo AlbedoColor
// @engine  trail_phase TrailPhase
// @engine  random_seed RandomSeed
// @param   alpha_curve curve 0,1,0,-1;1,0,-1,0 "00. Alpha Curve"
// @param   erosion_intensity float 0.0 "01. Erosion Intensity"
// @status  unverified
void poeg_alpha_trailphase_mask(inout vec4 albedo, float trail_phase, float random_seed,
		sampler2D alpha_curve, float erosion_intensity) {
	float c = poe_samplespline5(alpha_curve, 0.0 /* PoE: variance 0 */, trail_phase, random_seed);
	float a = albedo.w * c;
	float b = clamp(albedo.w - (1.0 - c), 0.0, 1.0);
	albedo.w = mix(a, b, erosion_intensity);
}

// @graph   general/trails/alpha_trailwidth_mask.fxgraph
// @stage   PixelInit Texturing
// @slot    inout albedo AlbedoColor
// @engine  trail_uv_standing_normalized TrailUVStandingNormalized
// @param   mask_smoothstep vec2 1.0,0.0 "00. Mask Smoothstep"
// @param   mask_scale float 1.0 "01. Mask Scale"
// @param   mask_offset float 0.0 "01. Mask Offset"
// @param   invert_mask bool false "- Invert Mask"
// @param   luminance_influence float 0.0 "02. Luminance Influence on Mask"
// @param   erosion_intensity float 0.0 "03. Erosion Intensity"
// @status  unverified
void poeg_alpha_trailwidth_mask(inout vec4 albedo, vec2 trail_uv_standing_normalized, vec2 mask_smoothstep,
		float mask_scale, float mask_offset, bool invert_mask, float luminance_influence, float erosion_intensity) {
	float m = poe_trailwidthmask(mask_smoothstep, mask_scale, mask_offset, invert_mask, luminance_influence,
			albedo.w, trail_uv_standing_normalized.y);
	float a = albedo.w * m;
	float b = albedo.w - (1.0 - m);
	albedo.w = clamp(mix(a, b, erosion_intensity), 0.0, 1.0);
}

// @graph   general/trails/alpha_trailwidth_mask_spline.fxgraph
// @stage   PixelInit Texturing
// @slot    inout albedo AlbedoColor
// @engine  trail_uv_standing_normalized TrailUVStandingNormalized
// @param   alpha_curve curve 0,0,0,2;0.5,1,2,-2;1,0,-2,0 "Alpha Curve"
// @param   erosion_intensity float 0.0 "03. Erosion Intensity"
// @status  unverified
void poeg_alpha_trailwidth_mask_spline(inout vec4 albedo, vec2 trail_uv_standing_normalized,
		sampler2D alpha_curve, float erosion_intensity) {
	float m = clamp(poe_curvetex(alpha_curve, trail_uv_standing_normalized.y), 0.0, 1.0);
	float a = albedo.w * m;
	float b = albedo.w - (1.0 - m);
	albedo.w = clamp(mix(a, b, erosion_intensity), 0.0, 1.0);
}

// @graph   general/trails/color_trailphase_albedomulti.fxgraph
// @stage   PixelInit Texturing_Calc
// @slot    inout albedo AlbedoColor
// @engine  trail_phase TrailPhase
// @engine  random_seed RandomSeed
// @param   controls curve 0,1,0,-1;1,0,-1,0 "00. Controls"
// @status  unverified
void poeg_color_trailphase_albedomulti(inout vec4 albedo, float trail_phase, float random_seed, sampler2D controls) {
	float c = max(poe_samplespline5(controls, 0.0 /* PoE: variance 0 (allow_variance in editor) */, trail_phase, random_seed), 0.0);
	albedo.xyz = albedo.xyz * c;
}

// @graph   general/trails/color_trailwidth_albedomulti.fxgraph
// @stage   PixelInit Texturing_Final
// @slot    inout albedo AlbedoColor
// @engine  trail_uv_standing_normalized TrailUVStandingNormalized
// @param   mask_smoothstep vec2 0.0,0.0 "00. Mask Smoothstep"
// @param   mask_scale float 1.0 "01. Mask Scale"
// @param   mask_offset float 0.0 "01. Mask Offset"
// @param   invert_mask bool false "- Invert Mask"
// @param   luminance_influence float 0.0 "02. Luminance Influence on Mask"
// @param   erosion_intensity float 0.0 "03. Erosion Intensity"
// @status  unverified
void poeg_color_trailwidth_albedomulti(inout vec4 albedo, vec2 trail_uv_standing_normalized, vec2 mask_smoothstep,
		float mask_scale, float mask_offset, bool invert_mask, float luminance_influence, float erosion_intensity) {
	float m = poe_trailwidthmask(mask_smoothstep, mask_scale, mask_offset, invert_mask, luminance_influence,
			albedo.w, trail_uv_standing_normalized.y);
	vec3 a = albedo.xyz * m;
	vec3 b = albedo.xyz - (1.0 - m);
	albedo.xyz = mix(a, b, erosion_intensity);
}

// ------------------------------------------------------------------ trails: samplers and trail data

// Trail sampler UV pick. PoE ConstantUInt "- UV Selection" values: 1 Moving (normalized + (0,-0.5)),
// 2 Moving Squared, 3 Standing (normalized + (0,-0.5)), 4 Standing Squared; anything else = Standing Squared.
// The graph nests SelectFloat2 (cond ? b : a): 3 -> standing_n, then 2 -> moving_sq, then 1 -> moving_n.
#ifndef POE_NODE_TRAILUVSELECT
#define POE_NODE_TRAILUVSELECT
vec2 poe_trailuvselect(uint sel, vec2 moving_n, vec2 moving_sq, vec2 standing_n, vec2 standing_sq) {
	vec2 half_off = vec2(0.0, -0.5); // PoE: ConstantFloat2 (0, -0.5)
	vec2 r = (sel == 3u) ? standing_n + half_off : standing_sq;
	r = (sel == 2u) ? moving_sq : r;
	r = (sel == 1u) ? moving_n + half_off : r;
	return r;
}
#endif

// Per-trail random offset. PoE: r = (random_seed - 0.5) * 2 * 400, splat to float2 (all three branches use
// the same splat); mode 0 No Randomness -> 0, 1 Random U & V, 2 Random U, 3 Random V -> (r, r).
#ifndef POE_NODE_TRAILRANDOFFSET
#define POE_NODE_TRAILRANDOFFSET
vec2 poe_trailrandoffset(uint mode, float random_seed) {
	float r = (random_seed - 0.5) * 2.0 * 400.0;
	vec2 v = (mode == 1u) ? vec2(r) : vec2(0.0);
	v = (mode == 2u) ? vec2(r) : v;
	v = (mode == 3u) ? vec2(r) : v;
	return v;
}
#endif

// Trail sampler UV transform: skew = uv.y * skewing (float splat added to both); * tile; + scroll term;
// + random offset; + UV offset; rotate by angle (PoE Rotate node = poe_rot2).
#ifndef POE_NODE_TRAILUVXFORM
#define POE_NODE_TRAILUVXFORM
vec2 poe_trailuvxform(vec2 uv, float skewing, vec2 tile, vec2 scroll_term, vec2 rand_off, vec2 uv_offset, float rotate_angle) {
	vec2 base = (uv + vec2(uv.y * skewing)) * tile;
	vec2 t = base + scroll_term + rand_off + uv_offset;
	return poe_rot2(rotate_angle, t);
}
#endif

// @graph   general/trails/trail_sampler.fxgraph
// @stage   PixelInit Texturing_Init
// @slot    out albedo AlbedoColor
// @slot    inout tbn_normal Normal
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @engine  trail_uv_moving_normalized TrailUVMovingNormalized
// @engine  trail_uv_moving_square TrailUVMovingSquare
// @engine  trail_uv_standing_normalized TrailUVStandingNormalized
// @engine  trail_uv_standing_square TrailUVStandingSquare
// @engine  time Time
// @engine  random_seed RandomSeed
// @param   texture_smoothstep vec2 0.0,0.0 "05. Texture Smoothstep"
// @texture mask_texture filter_linear_mipmap,repeat_enable "00. Mask Texture ( GRAYSCALE )"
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
// uv_selection: dropdown index 0..3 = PoE value 1..4. The three "... Offset per Trail" bools feed a branch with
// no output in the graph (SelectFloat2 root with no slot): accepted and unused.
void poeg_trail_sampler(out vec4 albedo, inout vec3 tbn_normal, out float glossiness, out vec3 specular_color,
		vec2 trail_uv_moving_normalized, vec2 trail_uv_moving_square, vec2 trail_uv_standing_normalized,
		vec2 trail_uv_standing_square, float time, float random_seed,
		vec2 texture_smoothstep, sampler2D mask_texture, float rotate_uv, int uv_selection, float texture_skewing,
		vec2 texture_tile, vec2 texture_scrolling, int uv_random_offset_per_trail, vec2 uv_offset,
		bool invert_luminance, float mask_solidness, bool uv_offset_per_trail, bool u_offset_per_trail,
		bool v_offset_per_trail) {
	vec2 uv = poe_trailuvselect(uint(uv_selection + 1), trail_uv_moving_normalized, trail_uv_moving_square,
			trail_uv_standing_normalized, trail_uv_standing_square);
	vec2 off = poe_trailrandoffset(uint(uv_random_offset_per_trail), random_seed);
	vec2 t = poe_trailuvxform(uv, texture_skewing, texture_tile, texture_scrolling * time, off, uv_offset,
			rotate_uv * 3.14159265359);
	float g = texture(mask_texture, t).x;
	float sel = invert_luminance ? 1.0 - g : g;
	float m = clamp(poe_ss(texture_smoothstep.x, texture_smoothstep.y, 1.0 * (sel + mask_solidness)), 0.0, 1.0);
	albedo = vec4(1.0, 1.0, 1.0, m);
	// PoE: TbnNormal passes InputTbnNormal through
	glossiness = 0.5;       // PoE: ConstantFloat 0.5
	specular_color = vec3(1.0); // PoE: ConstantFloat 1.0
}

// @graph   general/trails/trail_samplerpbr.fxgraph
// @stage   PixelInit Texturing_Init
// @slot    inout albedo AlbedoColor
// @slot    out tbn_normal Normal
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @slot    inout ambient_occlusion Indirect.w
// @engine  trail_uv_moving_normalized TrailUVMovingNormalized
// @engine  trail_uv_moving_square TrailUVMovingSquare
// @engine  trail_uv_standing_normalized TrailUVStandingNormalized
// @engine  trail_uv_standing_square TrailUVStandingSquare
// @engine  time Time
// @engine  random_seed RandomSeed
// @texture albedo_texture source_color,filter_linear_mipmap,repeat_enable "00. Albedo Texture"
// @param   rotate_uv float 0.0 "- Rotate UV"
// @param   uv_selection int{Moving,Moving_Squared,Standing,Standing_Squared} Moving "- UV Selection"
// @param   texture_skewing float 0.0 "04. Texture Skewing"
// @param   texture_tile vec2 1.0,1.0 "02. Texture Tile"
// @param   texture_scrolling vec2 0.0,0.0 "03. Texture Scrolling"
// @param   uv_random_offset_per_trail int{No_Randomness,Random_U_and_V,Random_U,Random_V} Random_U_and_V "- UV Random Offset per Trail"
// @param   uv_offset vec2 0.0,0.5 "- UV Offset"
// @texture normal_texture filter_linear_mipmap,repeat_enable "01. Normal Texture"
// @param   flip_normal_green bool false "PBR - Flip Normal Green Channel"
// @param   normal_intensity float 1.0 "PBR - Normal Intensity"
// @param   use_roughness bool false "PBR - Use Roughness"
// @param   uv_offset_per_trail bool false "- UV Offset per Trail"
// @param   u_offset_per_trail bool false "- U Offset per Trail"
// @param   v_offset_per_trail bool false "- V Offset per Trail"
// @status  unverified
// Differences from trail_sampler: the scroll term is frac(scrolling * time); the normal map also supplies
// glossiness (alpha, or 1 - alpha with Use Roughness) and ambient occlusion (blue, into Indirect.w).
// Parameter order follows the graph's node order (Normal Intensity sits between the flip and roughness bools).
void poeg_trail_samplerpbr(inout vec4 albedo, out vec3 tbn_normal, out float glossiness, out vec3 specular_color,
		inout float ambient_occlusion, vec2 trail_uv_moving_normalized, vec2 trail_uv_moving_square,
		vec2 trail_uv_standing_normalized, vec2 trail_uv_standing_square, float time, float random_seed,
		sampler2D albedo_texture, float rotate_uv, int uv_selection, float texture_skewing, vec2 texture_tile,
		vec2 texture_scrolling, int uv_random_offset_per_trail, vec2 uv_offset, sampler2D normal_texture,
		bool flip_normal_green, float normal_intensity, bool use_roughness, bool uv_offset_per_trail,
		bool u_offset_per_trail, bool v_offset_per_trail) {
	vec2 uv = poe_trailuvselect(uint(uv_selection + 1), trail_uv_moving_normalized, trail_uv_moving_square,
			trail_uv_standing_normalized, trail_uv_standing_square);
	vec2 off = poe_trailrandoffset(uint(uv_random_offset_per_trail), random_seed);
	vec2 t = poe_trailuvxform(uv, texture_skewing, texture_tile, fract(texture_scrolling * time), off, uv_offset,
			rotate_uv * 3.14159265359);
	albedo.xyz = texture(albedo_texture, t).xyz; // PoE: alpha stays InputAlbedoColor.w
	vec4 n = texture(normal_texture, t);
	tbn_normal = poe_normaltextotbn(n.x, flip_normal_green ? 1.0 - n.y : n.y, normal_intensity);
	glossiness = use_roughness ? 1.0 - n.w : n.w;
	specular_color = vec3(0.04); // PoE: ConstantFloat 0.04
	ambient_occlusion = n.z;
}

// ---- trail data -> channel (To Channel / Operation on Channel family)

// Channel read: 0 albedo.xyz, 1 albedo.w splat, 2 emissive, 3 subsurface, 4 specular, 5 ambient occlusion splat,
// 6 glossiness splat; anything else 0.
#ifndef POE_NODE_TRAILCHANNELREAD
#define POE_NODE_TRAILCHANNELREAD
vec3 poe_trailchannelread(uint ch, vec4 albedo, vec3 emissive, vec3 subsurface, vec3 specular_color,
		float ambient_occlusion, float glossiness) {
	vec3 r = vec3(0.0);
	r = (ch == 0u) ? albedo.xyz : r;
	r = (ch == 1u) ? vec3(albedo.w) : r;
	r = (ch == 2u) ? emissive : r;
	r = (ch == 3u) ? subsurface : r;
	r = (ch == 4u) ? specular_color : r;
	r = (ch == 5u) ? vec3(ambient_occlusion) : r;
	r = (ch == 6u) ? vec3(glossiness) : r;
	return r;
}
#endif

// Channel operation on sel (the channel) with v (the trail data value splat):
// 0 Add, 1 Subtract (sat), 2 Multiply, 3 Override, 4 Max, 5 Min, 6 Erosion, 7 Threshold, 8 Color Saturation,
// 9 Color Hue; anything else 0. scalar = "Operations Scalar", blend = Max(sample, 0).
#ifndef POE_NODE_TRAILCHANNELOP
#define POE_NODE_TRAILCHANNELOP
vec3 poe_trailchannelop(uint op, vec3 sel, vec3 v, float scalar, float blend) {
	vec3 r = vec3(0.0);
	r = (op == 0u) ? sel + v : r;
	r = (op == 1u) ? clamp(sel - v, vec3(0.0), vec3(1.0)) : r;
	r = (op == 2u) ? sel * v : r;
	r = (op == 3u) ? v : r;
	r = (op == 4u) ? max(sel, v) : r;
	r = (op == 5u) ? min(sel, v) : r;
	if (op == 6u) {
		vec3 a = sel * v;
		vec3 b = clamp(sel - (vec3(1.0) - v), vec3(0.0), vec3(1.0));
		r = mix(a, b, clamp(scalar, 0.0, 1.0));
	}
	if (op == 7u) {
		float st = clamp(scalar, 0.0, 1.0);
		r = vec3(poe_ss(v.x, st, sel.x), poe_ss(v.y, st, sel.y), poe_ss(v.z, st, sel.z));
	}
	if (op == 8u) {
		r = mix(sel, poe_remap_hue(sel, 0.0, scalar, 0.5), blend);
	}
	if (op == 9u) {
		float hue = 360.0 * clamp(scalar, -1.0, 1.0);
		r = mix(sel, poe_remap_hue(sel, hue, 0.5, 0.5), blend);
	}
	return r;
}
#endif

// @graph   general/trails/traildata_tochannel.fxgraph
// @stage   PixelInit Texturing
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @slot    inout glossiness Glossiness
// @slot    inout ambient_occlusion Indirect.w
// @engine  trail_phase TrailPhase
// @engine  trail_gradient TrailGradient
// @engine  trail_start_time TrailStartTime
// @engine  trail_uv_standing_normalized TrailUVStandingNormalized
// @param   to_channel int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient_Occlusion,Glossiness} Albedo "To Channel"
// @param   trail_data_spline_control curve 0,0,0,1;1,1,1,0 "Trail Data Spline Control"
// @param   total_trail_time float 1.0 "Total Trail Time"
// @param   trail_data int{Trail_Phase,Trail_Width,Trail_Gradient,Trail_Time} Trail_Phase "Trail Data"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color_Saturation,Color_Hue} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @status  unverified
void poeg_traildata_tochannel(inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color,
		inout float glossiness, inout float ambient_occlusion, float trail_phase, float trail_gradient,
		float trail_start_time, vec2 trail_uv_standing_normalized, int to_channel,
		sampler2D trail_data_spline_control, float total_trail_time, int trail_data, int operation_on_channel,
		float operations_scalar) {
	uint ch = uint(to_channel);
	vec3 sel = poe_trailchannelread(ch, albedo, emissive, subsurface, specular_color, ambient_occlusion, glossiness);
	// PoE SelectChannel: x phase, y width (standing uv.y), z gradient, w start time / total time
	vec4 td = vec4(trail_phase, trail_uv_standing_normalized.y, trail_gradient, poe_divide(trail_start_time, total_trail_time));
	float s = max(poe_curvetex(trail_data_spline_control, poe_selectchannel(td, uint(trail_data))), 0.0);
	vec3 res = poe_trailchannelop(uint(operation_on_channel), sel, vec3(s), operations_scalar, s);
	if (ch == 0u) { albedo.xyz = res; }
	if (ch == 1u) { albedo.w = res.x; }
	albedo.w = clamp(albedo.w, 0.0, 1.0); // PoE: alpha always goes through Saturate
	if (ch == 2u) { emissive = res; }
	if (ch == 3u) { subsurface = res; }
	if (ch == 4u) { specular_color = res; }
	if (ch == 5u) { ambient_occlusion = res.x; }
	if (ch == 6u) { glossiness = res.x; }
}

// ------------------------------------------------------------------ uvs: vertex-UV masks and collapse

// Vertex UV mask alpha. v1 = the selected UV component (or the polar term). PoE Length3 on a single float
// input is the HLSL float -> float3 splat, so length = sqrt(3) * |v1|.
// m = (len + move) * scale; band = 4 * m * (1 - m); invert -> 1 - band; ss = SmoothStep(band);
// alpha = Modulate ? SmoothStep(centre 1 - ss, steepness bias, alpha)
//       : Subtract ? alpha - sat(ss) : Add ? ss + alpha : alpha * ss.
#ifndef POE_NODE_VTXMASKALPHA
#define POE_NODE_VTXMASKALPHA
float poe_vtxmaskalpha(float v1, float mask_move, float mask_scale, bool invert_mask, vec2 mask_ss, bool add_mask,
		bool subtract_mask, float mod_bias, bool modulate_mask, float alpha) {
	float len3 = length(vec3(v1));
	float m1 = (len3 + mask_move) * mask_scale;
	float band = 4.0 * (m1 * (1.0 - m1));
	float ss0 = poe_ss(mask_ss.x, mask_ss.y, invert_mask ? 1.0 - band : band);
	float a = add_mask ? ss0 + alpha : alpha * ss0;
	a = subtract_mask ? alpha - clamp(ss0, 0.0, 1.0) : a;
	float ss1 = poe_ss(1.0 - ss0, mod_bias, alpha);
	return modulate_mask ? ss1 : a;
}
#endif

// @graph   general/uvs/vtx_u_mask.fxgraph
// @stage   VertexInit Texturing
// @slot    inout vtx_uv VertexUV
// @slot    inout albedo AlbedoColor
// @param   mask_smoothstep vec2 0.0,0.0 "03. Mask Smoothstep"
// @param   radiustopolar_mask bool false "- RadiusToPolar Mask"
// @param   u_mask_move float 0.0 "02. U Mask Move"
// @param   u_mask_scale float 1.0 "01. U Mask Scale"
// @param   invert_mask bool false "04. Invert Mask"
// @param   add_mask bool false "Add Mask"
// @param   subtract_mask bool false "Subtract Mask"
// @param   modulation_bias float 0.25 "05. Modulation Bias"
// @param   modulate_mask bool false "Modulate Mask"
// @status  unverified
// PoE: the Mask Smoothstep ConstantPixel2, U Mask Move and the bools have no stored value (0 / false).
void poeg_vtx_u_mask(inout vec2 vtx_uv, inout vec4 albedo, vec2 mask_smoothstep, bool radiustopolar_mask,
		float u_mask_move, float u_mask_scale, bool invert_mask, bool add_mask, bool subtract_mask,
		float modulation_bias, bool modulate_mask) {
	float v1 = radiustopolar_mask ? poe_polar(vtx_uv - vec2(0.5)).x : vtx_uv.x;
	albedo.w = poe_vtxmaskalpha(v1, u_mask_move, u_mask_scale, invert_mask, mask_smoothstep, add_mask,
			subtract_mask, modulation_bias, modulate_mask, albedo.w);
}

// @graph   general/uvs/vtx_v_mask.fxgraph
// @stage   VertexInit Texturing
// @slot    inout vtx_uv VertexUV
// @slot    inout albedo AlbedoColor
// @param   mask_smoothstep vec2 0.0,0.0 "03. Mask Smoothstep"
// @param   radiustopolar_mask bool false "- RadiusToPolar Mask"
// @param   v_mask_move float 0.0 "02. V Mask Move"
// @param   v_mask_scale float 1.0 "01. V Mask Scale"
// @param   invert_mask bool false "04. Invert Mask"
// @param   add_mask bool false "Add Mask"
// @param   subtract_mask bool false "Subtract Mask"
// @param   modulation_bias float 0.25 "05. Modulation Bias"
// @param   modulate_mask bool false "Modulate Mask"
// @status  unverified
// Same as vtx_u_mask but on the V component (polar angle term when RadiusToPolar is on).
void poeg_vtx_v_mask(inout vec2 vtx_uv, inout vec4 albedo, vec2 mask_smoothstep, bool radiustopolar_mask,
		float v_mask_move, float v_mask_scale, bool invert_mask, bool add_mask, bool subtract_mask,
		float modulation_bias, bool modulate_mask) {
	float v1 = radiustopolar_mask ? poe_polar(vtx_uv - vec2(0.5)).y : vtx_uv.y;
	albedo.w = poe_vtxmaskalpha(v1, v_mask_move, v_mask_scale, invert_mask, mask_smoothstep, add_mask,
			subtract_mask, modulation_bias, modulate_mask, albedo.w);
}

// @graph   general/uvs/collapse_uvs.fxgraph
// @stage   VertexInit UVSetup Texturing_Init
// @slot    inout vtx_uv VertexUV
// @slot    inout vtx_color VertexColor
// @slot    inout uv UV
// @slot    inout albedo AlbedoColor
// @param   alpha_range vec2 0.0,1.0 "00. Alpha  Range"
// @param   values_over_alpha vec2 0.0,1.0 "01. Values Over Alpha"
// @param   saturate_alpha_range bool false "- Saturate Alpha Range"
// @param   constant_collapse_intensity float 1.0 "- Constant Collapse Intensity"
// @param   use_constant_intensity bool false "- Use Constant Intensity"
// @param   collapse_bias float 1.0 "- Collapse Bias"
// @param   collapse_field vec2 1.0,0.725 "03. Collapse Field"
// @param   offset_scale float 1.0 "02. Offset Scale"
// @param   masking_smoothstep vec2 0.625,0.935 "04. Masking Smoothstep"
// @status  unverified
// PoE: the UV stage and the Texturing_Init stage share OneMinus#0 (1 - |uv - 0.5|, from the incoming UV); it is
// computed once here from the incoming uv. Both ScaleUVMaya nodes use pivot (0.5, 0.5).
// FitRange#0 stores in_min 1.0, in_max 1.25, out_min 1.0 and no out_max: PoE default 255 is kept.
void poeg_collapse_uvs(inout vec2 vtx_uv, inout vec4 vtx_color, inout vec2 uv, inout vec4 albedo, vec2 alpha_range,
		vec2 values_over_alpha, bool saturate_alpha_range, float constant_collapse_intensity,
		bool use_constant_intensity, float collapse_bias, vec2 collapse_field, float offset_scale,
		vec2 masking_smoothstep) {
	vec2 pivot = vec2(0.5);
	float one_minus = 1.0 - length(vec3(uv - vec2(0.5), 0.0));
	float field = clamp(poe_ss(collapse_field.x, collapse_field.y, clamp(1.0 * one_minus, 0.0, 1.0)), 0.0, 1.0);
	float div = alpha_range.y - alpha_range.x;
	float fit = (vtx_color.w - alpha_range.x) * (values_over_alpha.y - values_over_alpha.x) / (abs(div) > 0.0 ? div : 1.0) + values_over_alpha.x;
	float inten = saturate_alpha_range ? clamp(fit, 0.0, 1.0) : fit;
	inten = use_constant_intensity ? constant_collapse_intensity : inten;
	vec2 collapsed = (uv - pivot) * vec2(inten * collapse_bias) + pivot;
	vec2 mixed = mix(uv, collapsed, field);
	uv = (mixed - pivot) * vec2(offset_scale) + pivot;
	// Texturing_Init
	float f = (offset_scale - 1.0) * (255.0 - 1.0) / (abs(1.25 - 1.0) > 0.0 ? (1.25 - 1.0) : 1.0) + 1.0; // PoE: FitRange 1, 1.25 -> 1, 255
	float e = clamp(f, 1.0, 1.25); // PoE: Clamp(min 1.0, max 1.25)
	float k = clamp(poe_ss(masking_smoothstep.x, masking_smoothstep.y, one_minus), 0.0, 1.0);
	vec3 col = mix(vec3(0.0), vec3(pow(poe_luma(albedo.xyz), e)), k);
	albedo = vec4(col, albedo.w);
}

// ------------------------------------------------------------------ small fire / spell graphs

// @graph   spells/fire_flame_blast/fxgraph/flameblast_chargeintensity.fxgraph
// @stage   Texturing
// @slot    inout albedo AlbedoColor
// @param   intensity_curve curve 0,0,0,1;1,1,1,0 "Intensity Curve"
// @param   flameblast_charge float 0.0 "flameblastCharge"
// @status  unverified
// PoE: time input is DynamicFloat "flameblastCharge" (a driver-set value); the SampleSpline5 random_seed is
// unlinked (0) and the track variance is 0. The curve is linear 0 -> 1.
void poeg_flameblast_chargeintensity(inout vec4 albedo, sampler2D intensity_curve, float flameblast_charge) {
	float k = poe_samplespline5(intensity_curve, 0.0 /* PoE: variance 0 */, flameblast_charge, 0.0);
	albedo = vec4(albedo.xyz * k, albedo.w * k);
}

// @graph   spells/fire_incinerate/graphs/texturefrac.fxgraph
// @stage   PixelInit UVSetup Texturing
// @slot    inout uv UV
// @slot    inout albedo AlbedoColor
// @engine  particle_phase ParticlePhase
// @engine  node_id_hash NodeIDHash
// @engine  group_index ParticleGroupID
// @engine  emitter_seed ReadParticleEmitterData
// @texture noise_texture filter_linear_mipmap,repeat_enable "Noise_002_BC7.dds"
// @param   spline_curve curve 0,0,0,1;1,1,1,0 "(unnamed SplineGrayscale)"
// @status  unverified
// No custom parameters in the graph. noise_texture is the graph's InputTexture (Noise_002_BC7.dds). spline_curve
// is the unexposed SplineGrayscale (Smooth keys 0:0, 1:2); the curve texture holds 0..1 so the result is
// multiplied by 2 below. The PixelInit ParticlePhase root and the UV root are passthroughs.
// Hash33Stable position input = (float(group_index), node_id_hash, emitter_seed).
void poeg_texturefrac(inout vec2 uv, inout vec4 albedo, float particle_phase, float node_id_hash, uint group_index,
		float emitter_seed, sampler2D noise_texture, sampler2D spline_curve) {
	vec3 noise = poe_hs(vec3(float(group_index), node_id_hash, emitter_seed));
	float lum = mix(0.7, 1.0, noise.y); // PoE: ConstantFloat2 (0.7, 1.0)
	vec2 uvs = (uv * vec2(mix(0.125, 0.6, noise.x))) * vec2(3.0, 0.25);
	vec2 wob = vec2(((albedo.w - 0.5) * 2.0) * mix(0.05, 0.4, noise.z));
	float tex = texture(noise_texture, uvs + wob).x;
	float sp = poe_curvetex(spline_curve, particle_phase) * 2.0; // PoE: keys 0:0 1:2
	float f = fract(1.5 * (tex + sp));
	float bright = 1.25 * poe_ss(0.7, 0.6, f);
	albedo = vec4(mix(albedo.xyz, albedo.xyz * bright, lum), albedo.w);
}

// @graph   windsource/firesource/exponentialfade.fxgraph
// @stage   Texturing
// @slot    inout burn_intensity BurnIntensity
// @engine  wind_time WindEffectTime
// @status  unverified
void poeg_exponentialfade(inout float burn_intensity, float wind_time) {
	burn_intensity = burn_intensity * exp(-(wind_time * 0.5));
}

// @graph   windsource/firesource/fade.fxgraph
// @stage   Texturing
// @slot    inout burn_intensity BurnIntensity
// @engine  wind_fade WindEffectFade
// @status  unverified
void poeg_fade(inout float burn_intensity, float wind_fade) {
	burn_intensity = burn_intensity * wind_fade;
}

// @graph   windsource/firesource/spherical.fxgraph
// @stage   LocalTransform Texturing
// @slot    inout burn_vertex_position BurnVertexPosition
// @slot    inout burn_intensity BurnIntensity
// @engine  wind_size WindEffectSize
// @param   intensity float 0.5 "Intensity"
// @status  unverified
// Length3 gets (|pos.xy| / size, 0); Divide2 is the safe divide (0 where size is 0).
void poeg_spherical(inout vec3 burn_vertex_position, inout float burn_intensity, vec2 wind_size, float intensity) {
	vec2 q = abs(burn_vertex_position.xy);
	vec2 d = vec2(abs(wind_size.x) > 0.0 ? q.x / wind_size.x : 0.0, abs(wind_size.y) > 0.0 ? q.y / wind_size.y : 0.0);
	float len = length(vec3(d, 0.0));
	burn_intensity = burn_intensity * ((1.0 - clamp(len, 0.0, 1.0)) * intensity);
}

// ------------------------------------------------------------------ ice theme

// @graph   themes/ice/core_surfacedistance_glow.fxgraph
// @stage   PixelInit UVSetup Texturing
// @slot    inout uv2 UV2
// @slot    inout world_pos WorldPosition
// @slot    inout tbn_basis TbnBasis
// @slot    inout emissive EmissiveColor
// @slot    inout pixel_tmp1 PixelTmp1
// @engine  camera_pos CameraPosition
// @param   surface_distance_smoothstep vec2 0.0,0.0 "Surface Distance Smoothstep"
// @param   surface_distance float 0.5 "Surface Distance"
// @param   surface_distance_values_inverted bool false "Surface Distance Values"
// @param   translucency_influence float 0.0 "Translucency Influence"
// @param   geometry_height_mask curve 0,1,0,0;1,1,0,0 "Geometry Height Mask"
// @param   vibrance_range float 1.0 "Vibrance Range"
// @param   vibrance_color color3 0.3,0.656,1.0 "Vibrance Color"
// @param   effect_intensity float 1.0 "Effect Intensity"
// @param   use_muddled_uvs bool false "Use Muddled UVs"
// @status  unverified
// tbn_basis is a mat3 with columns tangent, bitangent, normal (PoE rows [0], [1], [2]). Surface Distance Values:
// false = Original, true = Inverted. Use Muddled UVs feeds only a root-less SelectFloat2 in the graph: unused.
// Smoothstep default has no stored value (0, 0). The PixelInit/UVSetup UV2, WorldPos and TbnBasis roots are
// passthroughs.
void poeg_core_surfacedistance_glow(inout vec2 uv2, inout vec3 world_pos, inout mat3 tbn_basis, inout vec3 emissive,
		inout vec4 pixel_tmp1, vec3 camera_pos, vec2 surface_distance_smoothstep, float surface_distance,
		bool surface_distance_values_inverted, float translucency_influence, sampler2D geometry_height_mask,
		float vibrance_range, vec3 vibrance_color, float effect_intensity, bool use_muddled_uvs) {
	mat3 fixed_basis = tbn_basis; // PoE FixNormalTBN: y is flipped
	fixed_basis[1] = -fixed_basis[1];
	vec3 view_dir = -normalize(camera_pos - world_pos); // PoE ViewDir
	float ray_scale = surface_distance / max(1e-7, -dot(fixed_basis[2], view_dir)); // PoE SubsurfaceUV ray_scale
	float dist = surface_distance_values_inverted ? 1.0 - ray_scale : ray_scale;
	float ss = poe_ss(surface_distance_smoothstep.x, surface_distance_smoothstep.y, dist);
	float m = ss * mix(1.0, pixel_tmp1.w, translucency_influence);
	m = m * poe_curvetex(geometry_height_mask, uv2.y);
	float val = clamp(m * vibrance_range, 0.0, 1.0);
	vec3 add = poe_vibrance(val, vibrance_color) * (vibrance_color * 4.0);
	emissive = mix(emissive, emissive + add, effect_intensity);
}

// @graph   themes/ice/surface_edgewear.fxgraph
// @stage   UVSetup Texturing
// @slot    inout uv UV
// @slot    inout albedo AlbedoColor
// @slot    inout tbn_normal Normal
// @slot    inout glossiness Glossiness
// @slot    inout specular_color SpecularColor
// @param   dust_lightness float 1.0 "Dust Lightness"
// @param   edge_wear_smoothstep vec2 1.0,0.55 "Edge Wear Smoothstep"
// @param   curvature_range vec2 1.0,1.0 "Curvature Range"
// @texture curvature_texture filter_linear_mipmap,repeat_enable "Curvature Texture"
// @param   curvature_blur float 0.0 "Curvature Blur"
// @param   edge_wear_intensity float 1.0 "Edge Wear Intensity"
// @texture scorch_grain_texture filter_linear_mipmap,repeat_enable "scorch_grain_BC7.dds"
// @status  unverified
// scorch_grain_texture is the graph's unexposed InputTexture (scorch_grain_BC7.dds), used as a normal map with
// intensity 4. The dust colour (0.35145, 0.35189, 0.355) is an unexposed constant scaled by Dust Lightness.
void poeg_surface_edgewear(inout vec2 uv, inout vec4 albedo, inout vec3 tbn_normal, inout float glossiness,
		inout vec3 specular_color, float dust_lightness, vec2 edge_wear_smoothstep, vec2 curvature_range,
		sampler2D curvature_texture, float curvature_blur, float edge_wear_intensity, sampler2D scorch_grain_texture) {
	float curv = textureLod(curvature_texture, uv, curvature_blur * 6.0).x;
	float v = min(glossiness, curvature_range.x) + min((curv - 0.5) * 2.0, curvature_range.y);
	float w = clamp(edge_wear_intensity * poe_ss(edge_wear_smoothstep.x, edge_wear_smoothstep.y, v), 0.0, 1.0);
	vec3 dust = vec3(0.35145002603530884, 0.3518875539302826, 0.35499998927116394) * dust_lightness;
	vec4 g = texture(scorch_grain_texture, uv);
	albedo = vec4(mix(albedo.xyz, dust, w), albedo.w);
	tbn_normal = mix(tbn_normal, poe_normaltextotbn(g.x, g.y, 4.0), w);
	glossiness = mix(glossiness, 0.0, w);
	specular_color = mix(specular_color, vec3(0.04), w);
}

// @graph   themes/ice/surface_init.fxgraph
// @stage   VertexInit LocalTransform WorldTransform_Final PixelInit Texturing_Init
// @slot    inout vtx_uv2 VertexUV2
// @slot    inout vtx_pos VertexPosition
// @slot    inout vtx_normal VertexNormal
// @slot    inout uv UV
// @slot    inout pixel_tmp1 PixelTmp1
// @slot    inout pixel_tmp2 PixelTmp2
// @slot    inout pixel_tmp3 PixelTmp3
// @slot    inout pixel_tmp4 PixelTmp4
// @slot    out albedo AlbedoColor
// @slot    out tbn_normal Normal
// @slot    out glossiness Glossiness
// @slot    inout specular_power SpecularPower
// @slot    out specular_color SpecularColor
// @slot    inout emissive EmissiveColor
// @slot    out ambient_occlusion Indirect.w
// @slot    inout subsurface SubsurfaceColor
// @slot    inout translucency Translucency
// @slot    out front_scattering FrontScattering
// @param   surface_expansion vec3 0.0,0.0,0.0 "Surface Expansion"
// @param   surface_size_adjustment float 1.0 "Surface Size Adjustment"
// @param   hide_geometry bool false "Hide Geometry"
// @param   surface_opacity_smoothstep vec2 0.0,1.0 "Surface Opacity Smoothstep"
// @texture colour_map filter_linear_mipmap,repeat_enable "Colour Map"
// @param   flip_surface_texture bool false "Flip Surface Texture"
// @texture normal_map filter_linear_mipmap,repeat_enable "Normal Map"
// @param   specular_intensity float 0.04 "Specular Intensity"
// @status  unverified
// The LocalTransform stage expands the vertex along its normal and scales; the WorldTransform_Final stage then
// zeroes xyz when Hide Geometry is set (one function applies both in that order; the w of the position is
// untouched). PixelTmp1 = vec4(opacity, old.x, old.y, old.z). IndirectColor.xyz and the other roots without
// logic are passthroughs.
void poeg_surface_init_ice(inout vec2 vtx_uv2, inout vec3 vtx_pos, inout vec3 vtx_normal, inout vec2 uv,
		inout vec4 pixel_tmp1, inout vec4 pixel_tmp2, inout vec4 pixel_tmp3, inout vec4 pixel_tmp4,
		out vec4 albedo, out vec3 tbn_normal, out float glossiness, inout float specular_power,
		out vec3 specular_color, inout vec3 emissive, out float ambient_occlusion, inout vec3 subsurface,
		inout float translucency, out float front_scattering, vec3 surface_expansion,
		float surface_size_adjustment, bool hide_geometry, vec2 surface_opacity_smoothstep, sampler2D colour_map,
		bool flip_surface_texture, sampler2D normal_map, float specular_intensity) {
	vtx_pos = (vtx_pos + vtx_normal * surface_expansion) * surface_size_adjustment;
	vtx_pos = hide_geometry ? vec3(0.0) : vtx_pos;
	float cw = texture(colour_map, uv).w;
	float ss = poe_ss(surface_opacity_smoothstep.x, surface_opacity_smoothstep.y, flip_surface_texture ? 1.0 - cw : cw);
	pixel_tmp1 = vec4(ss, pixel_tmp1.x, pixel_tmp1.y, pixel_tmp1.z);
	albedo = vec4(vec3(0.65 * ss), ss); // PoE: ConstantFloat 0.65
	vec4 n = texture(normal_map, uv);
	tbn_normal = poe_normaltextotbn(n.x, n.y, 1.0);
	glossiness = clamp(mix(n.w, 0.0, ss), 0.0, 1.0);
	specular_color = vec3(specular_intensity);
	ambient_occlusion = n.z;
	front_scattering = 1.0;
}

// ------------------------------------------------------------------ lightning theme

#ifndef POE_NODE_MAKELINE2
#define POE_NODE_MAKELINE2
// PoE MakeLine2: line through point0 and point1 evaluated at value.
float poe_makeline2(vec2 point0, vec2 point1, float value) {
	float m = (point1.y - point0.y) / max(1e-5, point1.x - point0.x);
	return (m * (value - point0.x)) + point0.y;
}
#endif

#ifndef POE_NODE_CHEAPSMOOTHSTEP
#define POE_NODE_CHEAPSMOOTHSTEP
// PoE CheapSmoothstep: the HLSL smoothstep(min, max, value).
float poe_cheapsmoothstep(float min_value, float max_value, float value) {
	float t = clamp((value - min_value) / (max_value - min_value), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}
#endif

// @graph   themes/lightning/alpha_travellingfade.fxgraph
// @stage   VertexInit Texturing
// @slot    inout vtx_uv VertexUV
// @slot    inout vtx_color VertexColor
// @slot    inout albedo AlbedoColor
// @param   mask_mode int{Fade,Fade_Invert,Mirror,Mirror_Invert} Mirror_Invert "Mask Mode"
// @param   fade_mask_smoothness_or_sharpness float 1.0 "Fade Mask Smoothness or Sharpness"
// @param   mirrored_mask_smoothness_or_sharpness vec2 1.0,1.0 "Mirrored Mask Smoothness or Sharpness"
// @param   uv_coordinate_v bool true "UV Coordinate"
// @param   lifetime_curve curve 0,1,0,-1;1,0,-1,0 "Lifetime Curve"
// @param   mask_range_width float 1.0 "Mask Range Width"
// @param   glow vec3 1.364995002746582,2.1623764038085938,25.0 "Glow"
// @param   glow_intensity float 0.0 "Glow Intensity"
// @param   glow_mask vec2 0.0,0.0 "Glow Mask"
// @param   glow_mask_offset float 0.0 "Glow Mask Offset"
// @status  unverified
// UV Coordinate: false = U, true = V. Mask Mode index = PoE value (Fade 0, Fade Invert 1, Mirror 2, Mirror Invert 3).
// Glow is an HDR value (z = 25), so it is a plain vec3, not a colour. The Glow Mask smoothstep has no stored
// default (0, 0); Glow Intensity and Glow Mask Offset no stored value (0).
void poeg_alpha_travellingfade(inout vec2 vtx_uv, inout vec4 vtx_color, inout vec4 albedo, int mask_mode,
		float fade_mask_smoothness_or_sharpness, vec2 mirrored_mask_smoothness_or_sharpness, bool uv_coordinate_v,
		sampler2D lifetime_curve, float mask_range_width, vec3 glow, float glow_intensity, vec2 glow_mask,
		float glow_mask_offset) {
	uint mode = uint(mask_mode);
	float s0 = ((mode % 2u) == 0u) ? 1.0 : 0.0;         // PoE: SelectFloat(Zero, One, mode % 2 == 0)
	float om = 1.0 - s0;                                  // PoE: OneMinus#0
	bool is_fade = (mode == 0u) || (mode == 1u);          // PoE: Or#0
	bool mirror = !is_fade;                               // PoE: Not#0
	float sf4 = mirror ? mirrored_mask_smoothness_or_sharpness.x : fade_mask_smoothness_or_sharpness;
	float sf5 = mirror ? mirrored_mask_smoothness_or_sharpness.y : 0.0;
	float add5 = 1.0 + sf4;
	float add9 = mask_range_width + sf4;
	float add11 = 1.0 + sf5;
	float sf1 = (mode < 2u) ? add9 : (add9 + add11);
	float uvc = uv_coordinate_v ? vtx_uv.y : vtx_uv.x;
	float mult0 = poe_curvetex(lifetime_curve, 1.0 - vtx_color.w) * sf1;
	float t = uvc + mult0;                                // PoE: Add#13
	float add12 = add5 + mask_range_width;
	float add6 = add12 + sf5;
	float l0 = clamp(poe_makeline2(vec2(1.0, s0), vec2(add5, om), t), 0.0, 1.0);
	float l1 = clamp(poe_makeline2(vec2(add12, om), vec2(add6, 1.0 - om), t), 0.0, 1.0) - om;
	float fade = poe_cheapsmoothstep(0.0, 1.0, l0 + l1);
	float a = clamp(albedo.w * fade, 0.0, 1.0);
	float t2 = (uvc + glow_mask_offset) + mult0;          // PoE: Add#14
	float g0 = clamp(poe_makeline2(vec2(1.0, s0), vec2(add5, om), t2), 0.0, 1.0);
	float g1 = clamp(poe_makeline2(vec2(add12, om), vec2(add6, 1.0 - om), t2), 0.0, 1.0) - om;
	float gss = poe_ss(glow_mask.x, glow_mask.y, poe_cheapsmoothstep(0.0, 1.0, g0 + g1));
	float galpha = is_fade ? 1.0 - gss : gss;
	vec3 rgb = mix(albedo.xyz, mix(albedo.xyz, glow, glow_intensity), galpha);
	albedo = vec4(rgb, a);
}

// ------------------------------------------------------------------ djinn water (screen-space refraction)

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

#ifndef POE_NODE_DEPTHPROJECTION
#define POE_NODE_DEPTHPROJECTION
// PoE DepthProjection: project world_pos to the screen and return the world point of the scene depth there.
vec3 poe_depthprojection(sampler2D dtex, mat4 view, mat4 proj, mat4 inv_proj, vec3 world_pos) {
	vec2 s = poe_project(proj, (view * vec4(world_pos, 1.0)).xyz);
	float d = texture(dtex, s).r;
	vec4 p = inv_proj * vec4(s * 2.0 - 1.0, d, 1.0);
	return (inverse(view) * vec4(p.xyz / p.w, 1.0)).xyz;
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

// @graph   spells/ascendancy_classes/disciple_of_the_djinns/djinn_water/graphs/mirror.fxgraph
// @stage   Texturing
// @slot    out connection_pixel ConnectionPixel
// @slot    inout world_pos WorldPosition
// @slot    inout uv UV
// @slot    inout albedo AlbedoColor
// @slot    inout tbn_normal Normal
// @slot    out emissive EmissiveColor
// @slot    inout tbn_basis TbnBasis
// @engine  camera_pos CameraPosition
// @engine  time Time
// @engine  depth_texture SceneDepth
// @engine  screen_texture ScreenTexture
// @engine  view View
// @engine  proj Projection
// @engine  inv_proj InvProjection
// @param   spline_colour_r curve 0,1,0,0;1,1,0,0 "Spline Colour (R)"
// @param   spline_colour_g curve 0,1,0,0;1,1,0,0 "Spline Colour (G)"
// @param   spline_colour_b curve 0,1,0,0;1,1,0,0 "Spline Colour (B)"
// @param   spline_colour_a curve 0,1,0,0;1,1,0,0 "Spline Colour (A)"
// @param   emissve_spline curve 0,1,0,0;1,1,0,0 "Emissve Spline"
// @texture emissive_tex_noise filter_linear_mipmap,repeat_enable "Emissive Tex Noise"
// @param   sss_mask_tile vec2 4.0,1.0 "SSS Mask Tile"
// @status  unverified-partial
// TODO(port): ScreenspaceRaycast is engine code (adaptive stepping): poe_screenspaceraycast is a plain 32 step
// march. DepthDistance's implicit discard (negative distance) is omitted. Positions are passed as given (no
// PoE cm to Godot metre conversion). Colour spline is four curves; SampleSplineColour returns raw R G B A with no
// alpha multiply, only xyz is used (spline_colour_a unused). Noise31 position = vec3(Add2#6.xy, 0).
// connection_pixel: HDR node, constant 0. The unused Add of the input emissive does not exist in the graph:
// emissive is replaced.
void poeg_mirror(out float connection_pixel, inout vec3 world_pos, inout vec2 uv, inout vec4 albedo,
		inout vec3 tbn_normal, out vec3 emissive, inout mat3 tbn_basis, vec3 camera_pos, float time,
		sampler2D depth_texture, sampler2D screen_texture, mat4 view, mat4 proj, mat4 inv_proj,
		sampler2D spline_colour_r, sampler2D spline_colour_g, sampler2D spline_colour_b, sampler2D spline_colour_a,
		sampler2D emissve_spline, sampler2D emissive_tex_noise, vec2 sss_mask_tile) {
	connection_pixel = 0.0; // PoE: HDR connection
	albedo = vec4(vec3(0.0), albedo.w); // PoE: xyz from ConstantFloat2#6.x = 0.0
	vec3 view_dir = -normalize(camera_pos - world_pos); // PoE ViewDir
	vec3 surf_n = tbn_basis * tbn_normal; // PoE Transform: mul(normal, basis), basis rows T B N = columns here
	vec3 ray_dir = poe_getrefracteddir(view_dir, surf_n, 1.0, max(1e-3, 0.8 + 1.0));
	vec3 hit = poe_screenspaceraycast(depth_texture, view, proj, inv_proj, world_pos, ray_dir);
	vec3 start = poe_depthprojection(depth_texture, view, proj, inv_proj, world_pos);
	vec3 disp = poe_readdispersedgbuffercolor(screen_texture, depth_texture, view, proj, inv_proj, start, hit,
			ray_dir, 0.0989999994635582);
	vec3 vpos = (view * vec4(world_pos, 1.0)).xyz;
	float dd = poe_depth_distance_cm(depth_texture, poe_project(proj, vpos), inv_proj, vpos);
	float s = clamp(poe_divide(dd, 20.0), 0.0, 1.0); // PoE: ConstantPixel 20.0
	// SSS colour
	vec2 uv_tile = uv * sss_mask_tile;
	vec3 fb1 = tbn_basis[1];
	vec3 fixed_b = -fb1; // PoE FixNormalTBN: y flipped
	float ray_scale = (4.0 * 2.0) / max(1e-7, -dot(tbn_basis[2], ray_dir)); // PoE: MultiplyConst3 (2,1.5,1)*4 -> .x
	vec2 sub_uv = uv_tile + vec2(dot(tbn_basis[0], ray_dir), dot(fixed_b, ray_dir)) * ray_scale;
	vec2 tex_uv = sub_uv * vec2(0.05) + time * vec2(0.0, 0.05);
	vec2 np = tbn_normal.xy * 35.0 + (uv_tile * 4.0 + time * vec2(0.1, 0.5));
	float lod = mix(0.0, 8.0, poe_ss(1.0, 0.15, poe_noise31(vec3(np, 0.0))));
	float g = textureLod(emissive_tex_noise, tex_uv, lod).x;
	float t = poe_curvetex(emissve_spline, g);
	vec3 col = vec3(poe_curvetex(spline_colour_r, t), poe_curvetex(spline_colour_g, t), poe_curvetex(spline_colour_b, t));
	emissive = disp * (1.0 - s) + s * col;
}

// @graph   spells/ascendancy_classes/disciple_of_the_djinns/djinn_water/graphs/mirrornormals.fxgraph
// @stage   UVSetup WorldTransform Texturing
// @slot    inout world_pos WorldPosition
// @slot    inout uv UV
// @slot    inout tbn_normal Normal
// @slot    out glossiness Glossiness
// @slot    out specular_color SpecularColor
// @slot    inout emissive EmissiveColor
// @engine  random_seed RandomSeed
// @param   normal_uv_multi vec2 4.0,4.0 "Normal UV Multi"
// @param   normal_uv_multi_2 float 4.0 "Normal UV Multi 2"
// @param   normal_multi float 5.0 "Normal Multi"
// @param   normal_2_uv_multi float 2.0 "Normal 2 UV Multi"
// @param   sheen_lerp vec2 0.8,0.8 "sheen lerp"
// @texture bloodflow_normal_tex filter_linear_mipmap,repeat_enable "bloodFlow_NormalAoGloss_BC7.dds"
// @texture tip_wave_normal_tex filter_linear_mipmap,repeat_enable "tip_wave_normal_BC7.dds"
// @status  unverified
// FitRange nodes store 3 values (in_min, in_max, out_min); out_max keeps the PoE default 255, so the random
// seed offset saturates to 1 and the distance fade saturates quickly. The vertex position and normal roots
// at WorldTransform are passthroughs. CombineTbnNormals scale1 = scale2 = 1 (defaults).
void poeg_mirrornormals(inout vec3 world_pos, inout vec2 uv, inout vec3 tbn_normal, out float glossiness,
		out vec3 specular_color, inout vec3 emissive, float random_seed, vec2 normal_uv_multi,
		float normal_uv_multi_2, float normal_multi, float normal_2_uv_multi, vec2 sheen_lerp,
		sampler2D bloodflow_normal_tex, sampler2D tip_wave_normal_tex) {
	float r = clamp((random_seed - 1.0) * (255.0 - 1.0) / (-1.0 - 1.0) + 1.0, 0.0, 1.0);
	vec2 base = vec2(r) + uv * normal_uv_multi;
	vec4 n1 = texture(bloodflow_normal_tex, base * normal_uv_multi_2);
	vec3 tbn1 = poe_normaltextotbn(n1.x, n1.y, normal_multi);
	vec4 n2 = texture(tip_wave_normal_tex, base * normal_2_uv_multi);
	float lum = poe_luma(n2.xyz);
	float dist_fit = clamp((length(world_pos) - 500.0) * (255.0 - 0.0) / (5.0 - 500.0) + 0.0, 0.0, 1.0);
	float ss3 = poe_ss(0.6990000009536743, 1.0, 2.0 * lum);
	float scale = poe_ss(ss3, 0.44999998807907104, dist_fit);
	vec3 tbn2 = poe_normaltextotbn(n2.x, n2.y, scale);
	tbn_normal = poe_combinetbnnormals(tbn1, tbn2, 1.0, 1.0);
	glossiness = mix(sheen_lerp.x, sheen_lerp.y, poe_ss(0.6159999966621399, 0.5550000071525574, n1.w));
	specular_color = vec3(0.04);
	emissive = emissive + vec3(scale);
}

// ------------------------------------------------------------------ curses pulse sphere

// @graph   spells/curses_02/apply/fxgraph/custom_pulse_sphere.fxgraph
// @stage   UVSetup Texturing
// @slot    inout pixel_tmp5 PixelTmp5
// @slot    in world_pos WorldPosition
// @slot    inout albedo AlbedoColor
// @slot    in tbn_normal Normal
// @slot    inout specular_color SpecularColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @engine  time Time
// @engine  start_time StartTime
// @engine  random_seed RandomSeed
// @engine  node_id_hash NodeIDHash
// @engine  model Model
// @param   muddle_data int{Disabled,Read_for_this_Graph_Only} Disabled "Muddle Data"
// @param   channel_to_affect int{Albedo,Alpha,Emissive,Subsurface,Specular} Albedo "Channel to Affect"
// @param   mask_shape curve 0,1,0,-1;1,0,-1,0 "Mask Shape"
// @param   mask_local_position vec3 0.0,0.0,0.0 "Mask Local Position"
// @param   mask_dimensions vec3 1.0,1.0,1.0 "Mask Dimensions"
// @param   mask_radius float 100.0 "Mask Radius"
// @param   pulse_curve curve 0,0,0,1;1,1,1,0 "Pulse Curve"
// @param   pulse_duration float 0.20000000298023224 "Pulse Duration"
// @param   material_normals_influence vec2 0.0,0.0 "Material Normals Influence"
// @param   randomness_type bool false "Randomness Type"
// @param   mask_ramp float 1.0 "Mask Ramp"
// @param   muddle_edges_preservation vec2 0.0,0.0 "Muddle Edges Preservation"
// @param   muddle_intensity vec2 0.0,0.0 "Muddle Intensity"
// @param   pulse_alpha curve 0,1,0,-1;1,0,-1,0 "Pulse Alpha"
// @param   normals_erosion vec2 0.0,0.0 "Normals Erosion"
// @param   mask_values bool false "Mask Values"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color_Saturation,Color_Hue} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @status  unverified
// TODO(port): the mask value is reused by every operation (splat float to vec3). The PixelTmp5 root rebuilds the
// input from identical components (both muddle branches read pixel_tmp5.xy), so it is a passthrough.
// PoE StartTime = max(tool_time, start_time): engine input start_time. ObjectTransform = model.
// randomness_type true reads the global synced_seed uniform.
void poeg_custom_pulse_sphere(inout vec4 pixel_tmp5, vec3 world_pos, inout vec4 albedo, vec3 tbn_normal,
		inout vec3 specular_color, inout vec3 emissive, inout vec3 subsurface, float time, float start_time,
		float random_seed, float node_id_hash, mat4 model, int muddle_data, int channel_to_affect,
		sampler2D mask_shape, vec3 mask_local_position, vec3 mask_dimensions, float mask_radius,
		sampler2D pulse_curve, float pulse_duration, vec2 material_normals_influence, bool randomness_type,
		float mask_ramp, vec2 muddle_edges_preservation, vec2 muddle_intensity, sampler2D pulse_alpha,
		vec2 normals_erosion, bool mask_values, int operation_on_channel, float operations_scalar) {
	// current channel value
	vec3 cur = vec3(0.0);
	if (channel_to_affect == 0) { cur = albedo.xyz; }
	else if (channel_to_affect == 1) { cur = vec3(albedo.w); }
	else if (channel_to_affect == 2) { cur = emissive; }
	else if (channel_to_affect == 3) { cur = subsurface; }
	else { cur = specular_color; }

	vec3 noise = poe_hs(vec3(node_id_hash, node_id_hash, randomness_type ? synced_seed : random_seed));
	float pt = clamp((time - start_time) / pulse_duration, 0.0, 1.0);
	float pulse_c = poe_samplespline5(pulse_curve, 0.0 /* PoE: variance 0 */, pt, 0.0);
	float pulse_a = poe_samplespline5(pulse_alpha, 0.0 /* PoE: variance 0 */, pt, 0.0);

	// object space distance (length of the scaled local offset)
	vec3 scl = vec3(length(model[0].xyz), length(model[1].xyz), length(model[2].xyz));
	vec3 inv_s = 1.0 / max(abs(scl), vec3(1e-4)); // PoE: Epsilon = 1e-4
	vec3 m3 = mask_dimensions * (inv_s * inv_s);
	vec3 d = world_pos - (model * vec4(mask_local_position, 1.0)).xyz;
	vec3 dl = vec3(dot(d, (model * vec4(m3.x, 0.0, 0.0, 0.0)).xyz),
			dot(d, (model * vec4(0.0, m3.y, 0.0, 0.0)).xyz),
			dot(d, (model * vec4(0.0, 0.0, m3.z, 0.0)).xyz));
	float dist = poe_divide(sqrt(dot(dl, dl)), mask_radius * pulse_c);

	float lum_n = poe_luma(tbn_normal);
	float base = dist + mix(material_normals_influence.x, material_normals_influence.y, noise.x) * ((lum_n - 0.5) * 2.0);
	float ramp = poe_power(base, mask_ramp);

	// muddle
	vec2 md = muddle_data == 1 ? pixel_tmp5.xy : vec2(0.0);
	vec2 l0 = mix((md - 0.5) * 2.0, md, muddle_edges_preservation.x);
	vec2 l1 = mix(l0, md - 1.0, muddle_edges_preservation.y);
	float muddle = max(l1.x, l1.y) * mix(muddle_intensity.x, muddle_intensity.y, noise.y);
	float mask_t = ramp + muddle;

	float mask_v = poe_curvetex(mask_shape, clamp(mask_t, 0.0, 1.0)) * pulse_a;
	float erosion = clamp(-((poe_luma(vec3(tbn_normal.xy, 0.0)) - 0.5) * 2.0
			* mix(normals_erosion.x, normals_erosion.y, noise.z)), 0.0, 1.0);
	float mv = mask_v - erosion;
	float m = mask_values ? max(mv, 0.0) : clamp(mv, 0.0, 1.0);

	vec3 r = vec3(0.0);
	float sc = clamp(operations_scalar, 0.0, 1.0);
	if (operation_on_channel == 0) { r = cur + m; }
	else if (operation_on_channel == 1) { r = clamp(cur - m, 0.0, 1.0); }
	else if (operation_on_channel == 2) { r = cur * m; }
	else if (operation_on_channel == 3) { r = vec3(m); }
	else if (operation_on_channel == 4) { r = max(cur, vec3(m)); }
	else if (operation_on_channel == 5) { r = min(cur, vec3(m)); }
	else if (operation_on_channel == 6) { r = mix(cur * m, clamp(cur - (1.0 - m), 0.0, 1.0), sc); }
	else if (operation_on_channel == 7) {
		r = vec3(poe_ss(m, sc, cur.x), poe_ss(m, sc, cur.y), poe_ss(m, sc, cur.z));
	}
	else if (operation_on_channel == 8) { r = mix(cur, poe_remap_hue(cur, 0.0, operations_scalar, 0.5), m); }
	else { r = mix(cur, poe_remap_hue(cur, operations_scalar * 360.0, 0.5, 0.5), m); }

	if (channel_to_affect == 0) { albedo.xyz = r; }
	else if (channel_to_affect == 1) { albedo.w = clamp(r.x, 0.0, 1.0); }
	else if (channel_to_affect == 2) { emissive = r; }
	else if (channel_to_affect == 3) { subsurface = r; }
	else { specular_color = r; }
	albedo.w = clamp(albedo.w, 0.0, 1.0);
}

// ------------------------------------------------------------------ grd zones

// @graph   spells/grd_zones/graphs/utility/grdzone_conversionmask_tochannel.fxgraph
// @stage   PixelInit Texturing
// @slot    in pixel_tmp2 PixelTmp2
// @slot    inout albedo AlbedoColor
// @slot    inout glossiness Glossiness
// @slot    inout specular_color SpecularColor
// @slot    inout emissive EmissiveColor
// @slot    inout ambient_occlusion Indirect.w
// @slot    inout subsurface SubsurfaceColor
// @param   to_channel int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient_Occlusion,Glossiness} Albedo "To Channel"
// @param   conversion_mask_remap curve 0,0,0,1;1,1,1,0 "Conversion Mask Remap"
// @param   operation_on_channel int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color_Saturation,Color_Hue} Override "Operation on Channel"
// @param   operations_scalar float 0.0 "Operations Scalar"
// @status  unverified
// The PixelTmp2 root is a passthrough. The conversion mask is max(remap(pixel_tmp2.x), 0) splat to vec3.
// Remap curve keys are smoothed in PoE (ACURVE Smoo); a linear default is used here.
void poeg_grdzone_conversionmask_tochannel(vec4 pixel_tmp2, inout vec4 albedo, inout float glossiness,
		inout vec3 specular_color, inout vec3 emissive, inout float ambient_occlusion, inout vec3 subsurface,
		int to_channel, sampler2D conversion_mask_remap, int operation_on_channel, float operations_scalar) {
	vec3 cur = vec3(0.0);
	if (to_channel == 0) { cur = albedo.xyz; }
	else if (to_channel == 1) { cur = vec3(albedo.w); }
	else if (to_channel == 2) { cur = emissive; }
	else if (to_channel == 3) { cur = subsurface; }
	else if (to_channel == 4) { cur = specular_color; }
	else if (to_channel == 5) { cur = vec3(ambient_occlusion); }
	else { cur = vec3(glossiness); }

	float mk = max(poe_curvetex(conversion_mask_remap, clamp(pixel_tmp2.x, 0.0, 1.0)), 0.0);
	vec3 m = vec3(mk);
	float sc = clamp(operations_scalar, 0.0, 1.0);
	vec3 r = vec3(0.0);
	if (operation_on_channel == 0) { r = cur + m; }
	else if (operation_on_channel == 1) { r = clamp(cur - m, 0.0, 1.0); }
	else if (operation_on_channel == 2) { r = cur * m; }
	else if (operation_on_channel == 3) { r = m; }
	else if (operation_on_channel == 4) { r = max(cur, m); }
	else if (operation_on_channel == 5) { r = min(cur, m); }
	else if (operation_on_channel == 6) { r = mix(cur * m, clamp(cur - (1.0 - m), 0.0, 1.0), sc); }
	else if (operation_on_channel == 7) {
		r = vec3(poe_ss(m.x, sc, cur.x), poe_ss(m.y, sc, cur.y), poe_ss(m.z, sc, cur.z));
	}
	else if (operation_on_channel == 8) { r = mix(cur, poe_remap_hue(cur, 0.0, operations_scalar, 0.5), mk); }
	else { r = mix(cur, poe_remap_hue(cur, clamp(operations_scalar, -1.0, 1.0) * 360.0, 0.5, 0.5), mk); }

	if (to_channel == 0) { albedo.xyz = r; }
	else if (to_channel == 1) { albedo.w = clamp(r.x, 0.0, 1.0); }
	else if (to_channel == 2) { emissive = r; }
	else if (to_channel == 3) { subsurface = r; }
	else if (to_channel == 4) { specular_color = r; }
	else if (to_channel == 5) { ambient_occlusion = r.x; }
	else { glossiness = r.x; }
	albedo.w = clamp(albedo.w, 0.0, 1.0);
}

#endif // POEG_TEXTURING_06_INC
