// PoE graph port, batch prelight_03 (3 graphs, siren). Lab/reference only: PoE-derived shader code never ships.
// Include after poe_nodes.gdshaderinc. Spec: REGISTRY.md (header v1), PORT_BRIEF.md.
//
// Conventions (same as prelight_01/02):
//  * object_transform is assumed supplied already arranged for GLSL `M * v` (PoE mul(v, M) row form).
//  * ModelTransformDecompose.scale.x = length of the world matrix x basis = length(model[0].xyz).
//  * PoE Float -> Float3 links broadcast the scalar (Alpha, AO, Glossiness channels).
#ifndef POEG_PRELIGHT_03_INC
#define POEG_PRELIGHT_03_INC

#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ---------------------------------------------------------------- channeltochannel_prelight
// Copies/combines one material channel (From) into another (To) through a grayscale curve.
// Channel ids: 0 Albedo, 1 Alpha, 2 Emissive, 3 Subsurface, 4 Specular, 5 Ambient Occlusion, 6 Glossiness.
// Operation ids: 0 Add, 1 Subtract (saturated), 2 Multiply, 3 Override, 4 Max, 5 Min.
// The graph's IndirectColor.xyz is passed through unchanged (only .w = ambient_occlusion is a slot).
// Curve input (a channel value) outside 0..1 is clamped by poe_curvetex; the PoE LUT time is assumed to clamp too.
// @graph   metadata/effects/spells/monsters_effects/act4_four/siren/graphs/channeltochannel_prelight.fxgraph
// @stage   PreLighting
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @slot    inout glossiness Glossiness
// @slot    inout ambient_occlusion Indirect.w
// @param   to_channel int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient Occlusion,Glossiness} Albedo "To Channel"
// @param   adjustment_curve curve 0,0,0,0;1,1,0,0 "Adjustment Curve"
// @param   from_channel int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient Occlusion,Glossiness} Albedo "From Channel"
// @param   operation int{Add,Subtract,Multiply,Override,Max,Min} Override "Operation"
// @status  unverified
void poeg_channeltochannel_prelight(inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface,
		inout vec3 specular_color, inout float glossiness, inout float ambient_occlusion,
		int to_channel, sampler2D adjustment_curve, int from_channel, int operation) {
	// destination channel's current value (Dummy3#9, selected by To Channel; default 0)
	vec3 dst = vec3(0.0);
	if (to_channel == 0) dst = albedo.rgb;
	if (to_channel == 1) dst = vec3(albedo.a);
	if (to_channel == 2) dst = emissive;
	if (to_channel == 3) dst = subsurface;
	if (to_channel == 4) dst = specular_color;
	if (to_channel == 5) dst = vec3(ambient_occlusion);
	if (to_channel == 6) dst = vec3(glossiness);

	// source channel (Dummy3#12, selected by From Channel; default 0)
	vec3 src_in = vec3(0.0);
	if (from_channel == 0) src_in = albedo.rgb;
	if (from_channel == 1) src_in = vec3(albedo.a);
	if (from_channel == 2) src_in = emissive;
	if (from_channel == 3) src_in = subsurface;
	if (from_channel == 4) src_in = specular_color;
	if (from_channel == 5) src_in = vec3(ambient_occlusion);
	if (from_channel == 6) src_in = vec3(glossiness);

	// per-component curve, then Max3(., 0)
	vec3 adj = vec3(poe_curvetex(adjustment_curve, src_in.x), poe_curvetex(adjustment_curve, src_in.y),
			poe_curvetex(adjustment_curve, src_in.z));
	vec3 src = max(adj, vec3(0.0));

	// operation chain (Dummy3#10; default 0)
	vec3 res = vec3(0.0);
	if (operation == 0) res = dst + src;
	if (operation == 1) res = clamp(dst - src, vec3(0.0), vec3(1.0));
	if (operation == 2) res = dst * src;
	if (operation == 3) res = src;
	if (operation == 4) res = max(dst, src);
	if (operation == 5) res = min(dst, src);

	// write back only the destination channel
	vec3 alb_rgb = to_channel == 0 ? res : albedo.rgb;
	float alb_a = clamp(to_channel == 1 ? res.x : albedo.a, 0.0, 1.0);
	albedo = vec4(alb_rgb, alb_a);
	emissive = to_channel == 2 ? res : emissive;
	subsurface = to_channel == 3 ? res : subsurface;
	specular_color = to_channel == 4 ? res : specular_color;
	ambient_occlusion = to_channel == 5 ? res.x : ambient_occlusion;
	glossiness = to_channel == 6 ? res.x : glossiness;
}

// ---------------------------------------------------------------- sb_sphere_mask2
// Growing sphere alpha mask with a scrolling noise erosion. TimelineFloat "SB_Stonified_Phase" is a dynamic
// parameter (param below). StartTime = max(tool_time, start_time): start_time is taken as that value.
// @graph   metadata/effects/spells/monsters_effects/act4_four/siren/graphs/death_bwd_01/sb_sphere_mask2.fxgraph
// @stage   PreLighting
// @slot    in world_pos WorldPosition
// @slot    in uv UV
// @slot    inout albedo AlbedoColor
// @engine  time Time
// @engine  start_time StartTime
// @engine  model Model
// @engine  object_transform ObjectTransform
// @param   time_mult float 1.0 "TimeMult"
// @param   time_pow float 0.0 "TimePow"
// @param   sb_stonified_phase float 0.0 "SB_Stonified_Phase"
// @param   disregard_time bool false "DisregardTime"
// @param   mask_point_origin vec3 0.0,0.0,100.0 "Mask_Point_Origin"
// @param   mask_radius float 1200.0 "Mask_Radius"
// @param   noisemask_contrast vec2 0.5,0.2 "NoiseMask_Contrast"
// @texture noisemask_tex filter_linear_mipmap,repeat_enable "NoiseMask_Tex"
// @param   noisemask_uv_tiling vec2 12.0,6.0 "NoiseMask_UV_Tiling"
// @param   noisemask_uv_move vec2 0.0,0.05 "NoiseMask_UV_Move"
// @param   invert_noisemask bool false "Invert_NoiseMask"
// @param   invert_mask bool false "InvertMask"
// @status  unverified
void poeg_sb_sphere_mask2(vec3 world_pos, vec2 uv, inout vec4 albedo, float time, float start_time, mat4 model,
		mat4 object_transform, float time_mult, float time_pow, float sb_stonified_phase, bool disregard_time,
		vec3 mask_point_origin, float mask_radius, vec2 noisemask_contrast, sampler2D noisemask_tex,
		vec2 noisemask_uv_tiling, vec2 noisemask_uv_move, bool invert_noisemask, bool invert_mask) {
	float t_pow = poe_power((time - start_time) * time_mult, time_pow);
	float s2 = clamp(disregard_time ? sb_stonified_phase : t_pow, 0.0, 1.0);
	float steep = poe_power(s2, 2.0); // PoE: exp 2.0
	vec3 origin = (object_transform * vec4(mask_point_origin, 1.0)).xyz;
	float model_scale_x = length(model[0].xyz);
	float denom = model_scale_x * (s2 * mask_radius + 0.001); // PoE: + 0.001
	float d = poe_divide(length(world_pos - origin), denom);
	float sat4 = clamp(poe_ss(1.0, steep, d), 0.0, 1.0); // PoE: center 1.0
	float n = texture(noisemask_tex, uv * noisemask_uv_tiling + time * noisemask_uv_move).x;
	float nsel = invert_noisemask ? 1.0 - n : n;
	float ss4 = poe_ss(noisemask_contrast.x, noisemask_contrast.y, (1.0 - sat4) * nsel);
	float sat6 = clamp(sat4 - ss4, 0.0, 1.0);
	float m = mix(sat6, 1.0 - sat6, invert_mask ? 1.0 : 0.0);
	albedo.a = clamp(albedo.a * m, 0.0, 1.0);
}

// ---------------------------------------------------------------- sphere_mask3
// Static sphere alpha mask (feathered) multiplied by a scrolling noise texture's red channel.
// @graph   metadata/effects/spells/monsters_effects/act4_four/siren/graphs/water_wall_mirror/sphere_mask3.fxgraph
// @stage   PreLighting
// @slot    in world_pos WorldPosition
// @slot    in uv UV
// @slot    inout albedo AlbedoColor
// @engine  time Time
// @engine  model Model
// @engine  object_transform ObjectTransform
// @param   mask_feathering vec2 0.5,0.5 "02.Mask_Feathering"
// @param   point_origin vec3 0.0,0.0,0.0 "01.Point_Origin"
// @param   mask_radius float 500.0 "02.Mask_Radius"
// @param   invert_mask bool false "04.InvertMask"
// @param   noisemask_uv_tiling vec2 1.0,1.0 "08.NoiseMask_UV_Tiling"
// @param   noisemask_uv_move vec2 0.0,0.0 "09.NoiseMask_UV_Move"
// @texture noisemask_tex filter_linear_mipmap,repeat_enable "07.NoiseMask"
// @status  unverified
void poeg_sphere_mask3(vec3 world_pos, vec2 uv, inout vec4 albedo, float time, mat4 model, mat4 object_transform,
		vec2 mask_feathering, vec3 point_origin, float mask_radius, bool invert_mask, vec2 noisemask_uv_tiling,
		vec2 noisemask_uv_move, sampler2D noisemask_tex) {
	vec3 origin = (object_transform * vec4(point_origin, 1.0)).xyz;
	float model_scale_x = length(model[0].xyz);
	float d = poe_divide(length(world_pos - origin), model_scale_x * mask_radius);
	float ss = poe_ss(mask_feathering.x, mask_feathering.y, d);
	float sphere = clamp(invert_mask ? 1.0 - ss : ss, 0.0, 1.0);
	float n = texture(noisemask_tex, uv * noisemask_uv_tiling + time * noisemask_uv_move).x;
	albedo.a = albedo.a * (sphere * n);
}

#endif
