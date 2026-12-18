// PoE graph port: texturing_08 (3 legacy graphs: channel_vibrance, particle_channel_vibrance, particle_lifetimetochannel).
// PoE space (cm, Z up). Callers convert. Every graph unverified.
// All three pick one material channel with a dropdown and write the result back to that channel only
// (every other channel passes through; the PixelInit pass-through roots of the particle graphs are no-ops).
// Float -> float3 links in the .fxgraph are HLSL splats; kept as vec3(x).
#ifndef POEG_TEXTURING_08_INC
#define POEG_TEXTURING_08_INC

#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"

// ------------------------------------------------------------------ helper nodes

// The PoE "Lifetime" group (also used by particles_01 as a batch-local helper).
// `type_idx` is the Godot dropdown index over the PoE options in file order:
//   Particle Duration, Emitter Duration, Emitter Duration (Once), At Spawn Time, Particle Age, Custom Data
// = PoE values 0, 1, 5, 2, 3, 4. out = SelectChannel(sel / 4) over
//   (SelectChannel(sel) over (ParticlePhase, ReadParticleEmitterData.emitter_phase, EmitterPhase slot,
//                              ParticlePhase * ParticleDuration / ReadParticleEmitterData.particle_duration),
//    SelectChannel(sel % 4) over (CustomData, saturate(emitter_time / emitter_duration), 0, 0), 0, 0).
#ifndef POE_NODE_LIFETIMEGROUP
#define POE_NODE_LIFETIMEGROUP
float poe_lifetimegroup(int type_idx, float particle_phase, float render_emitter_phase, float particle_duration,
		float particle_custom, float em_phase, float emitter_particle_duration, float emitter_time, float emitter_duration) {
	uint sel = uint(max(type_idx, 0));
	if (type_idx == 2) {
		sel = 5u;
	} else if (type_idx >= 3 && type_idx <= 5) {
		sel = uint(type_idx - 1);
	}
	vec4 x = vec4(particle_phase, em_phase, render_emitter_phase, poe_divide(particle_phase * particle_duration, emitter_particle_duration));
	vec4 y = vec4(particle_custom, clamp(poe_divide(emitter_time, emitter_duration), 0.0, 1.0), 0.0, 0.0);
	return poe_selectchannel(vec4(poe_selectchannel(x, sel), poe_selectchannel(y, sel % 4u), 0.0, 0.0), sel / 4u);
}
#endif

// ------------------------------------------------------------------ graphs

// @graph   legacy/graphs/17_04_2024/channel_vibrance.fxgraph
// @stage   Texturing
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @slot    inout ambient_occlusion Indirect.w
// @param   adjustment_curve curve 0,0,1,1;1,1,1,1 "Adjustment Curve"
// @param   channel_selection int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient_Occlusion} Albedo "Channel Selection"
// @param   vibrance_color color3 1.0,0.32457101345062256,0.32457101345062256 "Vibrance Color"
// @param   vibrance_rgb_multiplier color3 1.0,1.0,1.0 "Vibrance RGB Multiplier"
// @status  unverified
void poeg_channel_vibrance(inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color,
		inout float ambient_occlusion, sampler2D adjustment_curve, int channel_selection, vec3 vibrance_color,
		vec3 vibrance_rgb_multiplier) {
	// Selected channel as float3 (Zero when none matches); alpha/AO are float -> float3 splats.
	vec3 v = vec3(0.0);
	if (channel_selection == 0) { v = albedo.xyz; }
	if (channel_selection == 1) { v = vec3(albedo.w); }
	if (channel_selection == 2) { v = emissive; }
	if (channel_selection == 3) { v = subsurface; }
	if (channel_selection == 4) { v = specular_color; }
	if (channel_selection == 5) { v = vec3(ambient_occlusion); }
	float t = poe_curvetex(adjustment_curve, v.x);   // curve input outside 0..1 is clamped by poe_curvetex
	vec3 e = poe_vibrance(max(t, 0.0), vibrance_color) * vibrance_rgb_multiplier;
	float new_alpha = clamp(e.x, 0.0, 1.0);
	albedo = vec4(channel_selection == 0 ? e : albedo.xyz, channel_selection == 1 ? new_alpha : albedo.w);
	emissive = channel_selection == 2 ? e : emissive;
	subsurface = channel_selection == 3 ? e : subsurface;
	specular_color = channel_selection == 4 ? e : specular_color;
	ambient_occlusion = channel_selection == 5 ? e.x : ambient_occlusion;
}

// @graph   legacy/graphs/17_04_2024/particle_channel_vibrance.fxgraph
// @stage   PixelInit Texturing
// @slot    in particle_phase ParticlePhase
// @slot    in particle_custom CustomData
// @slot    in render_emitter_phase EmitterPhase
// @slot    in particle_duration ParticleDuration
// @slot    inout albedo AlbedoColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout specular_color SpecularColor
// @slot    inout ambient_occlusion Indirect.w
// @engine  em_phase EmitterPhase
// @engine  emitter_particle_duration EmitterParticleDuration
// @engine  emitter_time EmitterTime
// @engine  emitter_duration EmitterDuration
// @param   channel_selection int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient_Occlusion} Albedo "Channel Selection"
// @param   adjustment_curve curve 0,0,1,1;1,1,1,1 "Adjustment Curve"
// @param   vibrance_color color3 1.0,0.32457101345062256,0.32457101345062256 "Vibrance Color"
// @param   vibrance_rgb_multiplier color3 1.0,1.0,1.0 "Vibrance RGB Multiplier"
// @param   influence_overtime curve 0,1,0,0;1,1,0,0 "Influence Overtime"
// @param   lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @status  unverified
void poeg_particle_channel_vibrance(float particle_phase, float particle_custom, float render_emitter_phase,
		float particle_duration, inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular_color,
		inout float ambient_occlusion, float em_phase, float emitter_particle_duration, float emitter_time,
		float emitter_duration, int channel_selection, sampler2D adjustment_curve, vec3 vibrance_color,
		vec3 vibrance_rgb_multiplier, sampler2D influence_overtime, int lifetime_type) {
	vec3 v = vec3(0.0);
	if (channel_selection == 0) { v = albedo.xyz; }
	if (channel_selection == 1) { v = vec3(albedo.w); }
	if (channel_selection == 2) { v = emissive; }
	if (channel_selection == 3) { v = subsurface; }
	if (channel_selection == 4) { v = specular_color; }
	if (channel_selection == 5) { v = vec3(ambient_occlusion); }
	float t = poe_curvetex(adjustment_curve, v.x);
	vec3 e = poe_vibrance(max(t, 0.0), vibrance_color) * vibrance_rgb_multiplier;
	float life = poe_lifetimegroup(lifetime_type, particle_phase, render_emitter_phase, particle_duration,
			particle_custom, em_phase, emitter_particle_duration, emitter_time, emitter_duration);
	float influence = clamp(poe_curvetex(influence_overtime, life), 0.0, 1.0);
	vec3 r = mix(v, e, influence);
	float new_alpha = clamp(r.x, 0.0, 1.0);
	albedo = vec4(channel_selection == 0 ? r : albedo.xyz, channel_selection == 1 ? new_alpha : albedo.w);
	emissive = channel_selection == 2 ? r : emissive;
	subsurface = channel_selection == 3 ? r : subsurface;
	specular_color = channel_selection == 4 ? r : specular_color;
	ambient_occlusion = channel_selection == 5 ? r.x : ambient_occlusion;
}

// @graph   legacy/graphs/28_09_2024/particle_lifetimetochannel.fxgraph
// @stage   PixelInit Texturing
// @slot    in particle_phase ParticlePhase
// @slot    in particle_custom CustomData
// @slot    in render_emitter_phase EmitterPhase
// @slot    in particle_duration ParticleDuration
// @slot    inout albedo AlbedoColor
// @slot    inout glossiness Glossiness
// @slot    inout specular_color SpecularColor
// @slot    inout emissive EmissiveColor
// @slot    inout subsurface SubsurfaceColor
// @slot    inout ambient_occlusion Indirect.w
// @engine  em_phase EmitterPhase
// @engine  emitter_particle_duration EmitterParticleDuration
// @engine  emitter_time EmitterTime
// @engine  emitter_duration EmitterDuration
// @param   to_channel int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient_Occlusion,Glossiness} Albedo "To Channel"
// @param   lifetime_curve curve 0,1,0,-1;1,0,-1,0 "Lifetime Curve"
// @param   lifetime_type int{Particle_Duration,Emitter_Duration,Emitter_Duration_(Once),At_Spawn_Time,Particle_Age,Custom_Data} Particle_Duration "Lifetime Type"
// @param   operation int{Add,Subtract,Multiply,Override,Max,Min} Override "Operation"
// @status  unverified
void poeg_particle_lifetimetochannel(float particle_phase, float particle_custom, float render_emitter_phase,
		float particle_duration, inout vec4 albedo, inout float glossiness, inout vec3 specular_color,
		inout vec3 emissive, inout vec3 subsurface, inout float ambient_occlusion, float em_phase,
		float emitter_particle_duration, float emitter_time, float emitter_duration, int to_channel,
		sampler2D lifetime_curve, int lifetime_type, int operation) {
	vec3 v = vec3(0.0);
	if (to_channel == 0) { v = albedo.xyz; }
	if (to_channel == 1) { v = vec3(albedo.w); }
	if (to_channel == 2) { v = emissive; }
	if (to_channel == 3) { v = subsurface; }
	if (to_channel == 4) { v = specular_color; }
	if (to_channel == 5) { v = vec3(ambient_occlusion); }
	if (to_channel == 6) { v = vec3(glossiness); }
	float life = poe_lifetimegroup(lifetime_type, particle_phase, render_emitter_phase, particle_duration,
			particle_custom, em_phase, emitter_particle_duration, emitter_time, emitter_duration);
	vec3 c = vec3(poe_curvetex(lifetime_curve, life));
	vec3 r = vec3(0.0);
	if (operation == 0) { r = v + c; }
	if (operation == 1) { r = clamp(v - c, vec3(0.0), vec3(1.0)); }
	if (operation == 2) { r = v * c; }
	if (operation == 3) { r = c; }
	if (operation == 4) { r = max(v, c); }
	if (operation == 5) { r = min(v, c); }
	float new_alpha = clamp(r.x, 0.0, 1.0);
	albedo = vec4(to_channel == 0 ? r : albedo.xyz, to_channel == 1 ? new_alpha : albedo.w);
	glossiness = to_channel == 6 ? r.x : glossiness;
	specular_color = to_channel == 4 ? r : specular_color;
	emissive = to_channel == 2 ? r : emissive;
	subsurface = to_channel == 3 ? r : subsurface;
	ambient_occlusion = to_channel == 5 ? r.x : ambient_occlusion;
}

#endif
