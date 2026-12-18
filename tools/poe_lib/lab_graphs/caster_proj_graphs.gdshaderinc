// STAGING (caster_proj lab): PoE2 graphs used by tools/holy_lab/caster_proj/shaders,
// one poeg_* function per .fxgraph, poe_graphs.gdshaderinc convention (slots first as
// inout, then engine inputs, then custom_parameters in .fxgraph file order).
// Lab/reference only. Requires poe_nodes.gdshaderinc first.
//
// Bodies are the lab's maths moved verbatim (the lab output must stay bit-identical);
// where the lab differs from the graph JSON the lab maths is kept and the comment says so.
// Paths are relative to metadata/effects/graphs/general/ unless they start with graphs/.
// Spline CPs are passed as the PCURVE_U uniform array (vec4 name[10]).
// Positions are Godot metres unless a comment says PoE cm.

#ifndef POEG_LAB_CASTER_PROJ
#define POEG_LAB_CASTER_PROJ

// ---------------------------------------------------------------- vertex

// trails/vtx_trailphase_scale.fxgraph  @VertexInit, LocalTransform
//   vtx_pos = max(ScaleCurve(phase), 0) * (vtx_pos - pivot) + pivot
// Omitted CPs: Stick to Trail, Frequency, Center Variance Pivot, Variance Curve,
// 01. Pivot Control ([0:0 1:0] in every caster_proj mat: pivot offset and noise drop out).
void poeg_vtx_trailphase_scale(inout vec3 vtx_pos, vec3 trail_pivot, float trail_phase, vec4 scale_curve[10]) {
	vtx_pos = max(PCURVE(scale_curve, trail_phase), 0.0) * (vtx_pos - trail_pivot) + trail_pivot;
}

// trails/vtx_trailphase_variancescale.fxgraph  @VertexInit, LocalTransform
//   n = Noise31(uvsq.x * freq + seed * 10, seed * 10, seed); vtx_pos = (1 + n * VarianceCurve(phase)) * (vtx_pos - pivot) + pivot
// Omitted CPs: Stick to Trail, Center Variance Pivot, Side Flip, Side, Inherit (unset in the mats).
void poeg_vtx_trailphase_variancescale(inout vec3 vtx_pos, vec3 trail_pivot, vec2 trail_uv_standing_square,
		float trail_phase, float random_seed, float variance_frequency, vec4 variance_curve[10]) {
	float n = poe_vn(vec3(trail_uv_standing_square.x * variance_frequency + random_seed * 10.0, random_seed * 10.0, random_seed));
	vtx_pos = (1.0 + n * PCURVE(variance_curve, trail_phase)) * (vtx_pos - trail_pivot) + trail_pivot;
}

// trails/vtx_curlnoise.fxgraph  @VertexInit, LocalTransform  (PoE frame, cm)
//   amp = lerp(Amplitude, h0.y); freq = lerp(NoiseFrequency, h0.x)
//   p = freq * pos * .01 + Scrolling * T + (h5 - .5) * 200
//   pos += amp * 100 * (Noise31(p + h7 offsets) - .5) * 2 * Damp(phase)
// Deviations: Damp is [0:0 1:1] in every mat, applied as the phase itself; X/Y/Z Axis Bias
// (1) and Center to Pivot are not applied; Randomness Type unset.
void poeg_vtx_curlnoise(inout vec3 vtx_pos, float trail_phase, float random_seed, float t,
		vec2 amplitude, vec2 noise_frequency, vec3 noise_scrolling) {
	vec3 h0 = poe_hs(vec3(random_seed, poe_nid(6.0), poe_nid(5.0)));
	float amp = mix(amplitude.x, amplitude.y, h0.y);
	float freq = mix(noise_frequency.x, noise_frequency.y, h0.x);
	vec3 pp = poe_g2p(vtx_pos);
	vec3 p = freq * (pp * 0.01) + noise_scrolling * t;
	vec3 h5 = poe_hs(vec3(poe_nid(3.0), poe_nid(4.0), random_seed));
	p += (h5 - 0.5) * 200.0;
	vec3 h7 = poe_hs(vec3(random_seed, poe_nid(7.0), synced_seed));
	vec3 n = vec3(poe_vn(p + vec3(h7.x * 95.0, 0.0, 0.0)),
			poe_vn(p + vec3(0.0, h7.y * 115.0, 0.0)),
			poe_vn(p + vec3(0.0, 0.0, h7.z * 100.0)));
	vec3 d = amp * 100.0 * ((n - 0.5) * 2.0) * trail_phase;
	vtx_pos = poe_p2g(pp + d);
}

// trails/vtx_trailphase_displacement.fxgraph  @VertexInit, LocalTransform  (PoE frame, cm)
//   q = uvsq * (Frequency, 0) + Scrolling * T + seed
//   n = (N31((q, 0) + (125, 65, -75)), N31(+ (35, -45, 155)), N31(+ (-100, 50, -25))) - .5
//   pos += (normalize(n * 2) * Curve(phase) + XYZ Offset) * 100
// Deviation: X/Y/Z Offset are [0:0 1:0] in the mat and kept as the literal vec3(0.0).
void poeg_vtx_trailphase_displacement(inout vec3 vtx_pos, vec2 trail_uv_standing_square, float trail_phase,
		float random_seed, float t, float randomness_frequency, vec2 randomness_scrolling, vec4 randomness_curve[10]) {
	vec2 q = trail_uv_standing_square * vec2(randomness_frequency, 0.0) + randomness_scrolling * t + random_seed;
	vec3 n = vec3(poe_vn(vec3(q, 0.0) + vec3(125.0, 65.0, -75.0)),
			poe_vn(vec3(q, 0.0) + vec3(35.0, -45.0, 155.0)),
			poe_vn(vec3(q, 0.0) + vec3(-100.0, 50.0, -25.0))) - 0.5;
	vec3 d = (normalize(n * 2.0) * PCURVE(randomness_curve, trail_phase) + vec3(0.0)) * 100.0;
	vtx_pos = poe_p2g(poe_g2p(vtx_pos) + d);
}

// themes/lightning/vtx_boltdisplacement.fxgraph  @VertexInit, LocalTransform  (PoE local frame)
//   uvb = meshUV * FlowFreq * sqrt(scale.y) + (0, pow(vc.w, FlowAlongBoltPower) * FlowAlongBoltSpeed)
//   sgn = floor(Noise33(seed) * 2) * 2 - 1
//   ang = RGBToTbn(tex lod Mip) * (XYZ * sgn * Global) * 3.14 * sat(scale.y) * sat(4 v (1 - v) + sat(1 - CapEnds))
//   vtx_pos = Rotate3(ang, vtx_pos)
// Deviations: Per Particle Offset and Reverse Flow unset (not applied); Amplitude Scales by
// Beam Length is applied as sat(scale.y). model_scale = ModelTransformDecompose().scale
// in PoE axis order (lab: holy_model_scale_poe). Noise33 = poe_hash33 (INFERRED).
void poeg_vtx_boltdisplacement(inout vec3 vtx_pos, vec2 mesh_uv, vec4 vtx_color, float random_seed, vec3 model_scale,
		sampler2D flow_map, float flow_map_frequency, float flow_along_bolt_power, float flow_along_bolt_speed,
		float flow_map_mip, vec3 xyz_amplitude, float global_amplitude, float cap_ends) {
	vec2 uvb = mesh_uv * flow_map_frequency * sqrt(model_scale.y) + vec2(0.0, pow(vtx_color.a, flow_along_bolt_power) * flow_along_bolt_speed);
	vec3 flow = textureLod(flow_map, uvb, flow_map_mip).rgb;
	vec3 n33 = poe_hash33(vec3(random_seed));
	vec3 sgn = floor(n33 * 2.0) * 2.0 - 1.0;
	vec3 ang = (flow * 2.0 - 1.0) * (xyz_amplitude * sgn * global_amplitude) * 3.14 * poe_sat(model_scale.y);
	ang *= poe_sat(4.0 * mesh_uv.y * (1.0 - mesh_uv.y) + poe_sat(1.0 - cap_ends));
	vtx_pos = poe_p2g_dir(poe_rot3(ang, poe_g2p_dir(vtx_pos)));
}

// vertexoperations/vtx_displacementfield.fxgraph  @WorldTransform  (PoE world cm)
//   uv = Rot(T * Speed * 6.28, Scrolling * T + pos.xy / (Frequency * 1000)) + (seed - .5) * 2 * 100
//   pos = lerp(pos, pos + RGBToTbn(Flowmap lod 0) * XYZ * 100, lerp(1, 1 - pow(vc.w, AlphaPower), 0))
// Deviation: Invert Alpha Value / Turbulence By Alpha are unset in the mat; the lab's
// resolved lerp weight (lerp(1, 1 - pow(...), 0)) is kept literally, those CPs are not parameters.
void poeg_vtx_displacementfield(inout vec3 world_pos, vec4 vtx_color, float random_seed, float t,
		sampler2D flowmap, float turbulence_speed, vec2 flowmap_scrolling, float flowmap_frequency,
		vec3 xyz_turbulence_intensity, float alpha_power) {
	vec3 pp = poe_g2p(world_pos);
	vec2 fuv = poe_rot2(t * turbulence_speed * 6.28000020980835, flowmap_scrolling * t + pp.xy / (flowmap_frequency * 1000.0))
			+ (random_seed - 0.5) * 2.0 * 100.0;
	vec3 ft = textureLod(flowmap, fuv, 0.0).rgb;
	vec3 moved = (ft * 2.0 - 1.0) * xyz_turbulence_intensity * 100.0 + pp;
	pp = mix(pp, moved, mix(1.0, 1.0 - pow(vtx_color.a, alpha_power), 0.0));
	world_pos = poe_p2g(pp);
}

// themes/lightning/vtx_jacobsladder.fxgraph  @VertexInit, WorldTransform  (PoE world z, cm)
//   h3 = pow(vc.w, HeatFieldCurve); amp = -(sat(URV.y + sat(1 - AmpVar)) * Amp) * sat(1 - frac(h3))
//   k = SS(sat(1 - frac(h3)), sat(URV.z * (0 - 0) + 0))(meshUV.y)
//   z += amp * 4 k (1 - k) * sat(sqrt(scale.y))
// Deviations: Time Function / Time Speed / Horizontal Wave Field Variance / Beam Length
// Factor are unset in the mat; the lab's resolved constants (0 - 0, + 0) are kept literally.
// UniqueRandomValue = poe_hash33(seed) (INFERRED).
void poeg_vtx_jacobsladder(inout vec3 world_pos, vec2 mesh_uv, vec4 vtx_color, float random_seed, vec3 model_scale,
		float amplitude_variance, float amplitude, float heat_field_curve) {
	vec3 urv = poe_hash33(vec3(random_seed));
	float h3 = pow(vtx_color.a, heat_field_curve);
	float amp = -(poe_sat(urv.y + poe_sat(1.0 - amplitude_variance)) * amplitude) * poe_sat(1.0 - fract(h3));
	float st = poe_sat(urv.z * (0.0 - 0.0) + 0.0);
	float k = poe_ss(poe_sat(1.0 - fract(h3)), st, mesh_uv.y);
	vec3 pp = poe_g2p(world_pos);
	pp.z += amp * (4.0 * k * (1.0 - k)) * poe_sat(sqrt(model_scale.y));
	world_pos = poe_p2g(pp);
}

// cameradepthbias.fxgraph  @WorldTransform_Final
//   world_pos += normalize(cam - world_pos) * Bias cm
void poeg_cameradepthbias(inout vec3 world_pos, vec3 camera_pos, float camera_distance_bias) {
	world_pos = world_pos + normalize(camera_pos - world_pos) * camera_distance_bias * 0.01;
}

// ---------------------------------------------------------------- PixelInit

// themes/lightning/selector_particlerandomseed.fxgraph  @PixelInit
//   PixelTmp1.w = HS(NodeID1, seed, NodeID0).y
void poeg_selector_particlerandomseed(inout vec4 pixel_tmp1, float random_seed) {
	pixel_tmp1.w = poe_hs(vec3(poe_nid(41.0), random_seed, poe_nid(40.0))).y;
}

// themes/lightning/lightning_flicker.fxgraph  @VertexInit, PixelInit
//   h = HS(seed, NodeID1, NodeID0); s = T * lerp(Speed, h.y) + vc.w
//   PixelTmp1.z = sat(SS(.55, .95)(Noise31(s + h.z, s + h.x, h.z)) * Curve(1 - vc.w))
void poeg_lightning_flicker(inout vec4 pixel_tmp1, vec4 vtx_color, float random_seed, float t,
		vec2 flickering_frequency_speed, vec4 flickering_curve[10]) {
	vec3 hf = poe_hs(vec3(random_seed, poe_nid(91.0), poe_nid(90.0)));
	float s = t * mix(flickering_frequency_speed.x, flickering_frequency_speed.y, hf.y) + vtx_color.a;
	float fn = poe_vn(vec3(s + hf.z, s + hf.x, hf.z));
	pixel_tmp1.z = poe_sat(poe_ss(0.55, 0.95, fn) * PCURVE(flickering_curve, 1.0 - vtx_color.a));
}

// fields/liquid/animation/animation_particletime.fxgraph  @VertexInit, PixelInit
//   PixelTmp5.w = LifetimeCurve(ParticlePhase)
// Omitted CPs: Lifetime Type, CustomData Multiplier (unset).
void poeg_animation_particletime(inout vec4 pixel_tmp5, float particle_phase, vec4 lifetime_curve_ctrl[10]) {
	pixel_tmp5.w = PCURVE(lifetime_curve_ctrl, particle_phase);
}

// ---------------------------------------------------------------- UVSetup

// trails/trail_uvselect.fxgraph  @PixelInit, UVSetup
//   UV Selection 3 (TrailUVStandingNormalized):
//   uv = Rot(r pi, Scroll) * T + Rot(r pi, (uvn + (0, -.5)) * Tile + O),  O = (seed - .5) * 2 * 400 if RandomOffset
// Deviations: only UV Selection 3 is implemented; Texture Skewing and UV Offset are not
// applied (unset in the mats); the 400 random-offset range is the lab constant.
void poeg_trail_uvselect(inout vec2 uv, vec2 trail_uv_standing_normalized, float random_seed, float t,
		float rotate_uv, vec2 texture_scrolling, vec2 texture_tile, bool uv_random_offset_per_trail) {
	float o = uv_random_offset_per_trail ? (random_seed - 0.5) * 2.0 * 400.0 : 0.0;
	vec2 a = trail_uv_standing_normalized + vec2(0.0, -0.5);
	uv = poe_rot2(rotate_uv * POE_PI, texture_scrolling) * t + poe_rot2(rotate_uv * POE_PI, a * texture_tile + o);
}

// uvs/uv_ctrls.fxgraph  @UVSetup
//   uv = ScaleUVMaya(uv, FitRange(xy; 0..1 -> 1..2) = 1 + xy) + zw
// Omitted CP: Pivot Fix (unset).
void poeg_uv_ctrls(inout vec2 uv, vec4 scale_move_uv) {
	uv = poe_scale_uv_maya(uv, 1.0 + scale_move_uv.xy) + scale_move_uv.zw;
}

// muddletex_byalpha.fxgraph (root copy, the one the mat references)  @VertexInit, UVSetup
//   mud = uv + (tex(uv * freq + scroll * T).rg - .5) * intensity
//   uv = lerp(mud, uv, lerp(f, 1 - f, Reverse)),  f = pow(vc.w, FadeIn_Curve)
// The MuddleTex CP is the (texture, frequency, scroll, intensity) group.
// INFERRED: FromVertexVariance adds nothing (no variance in this emitter).
void poeg_muddletex_byalpha(inout vec2 uv, vec4 vtx_color, float t, sampler2D muddletex,
		float muddletex_frequency, vec2 muddletex_scroll, float muddletex_intensity, float fadein_curve, float reverse) {
	vec2 mud = uv + (texture(muddletex, uv * muddletex_frequency + muddletex_scroll * t).rg - 0.5) * muddletex_intensity;
	float mf = pow(vtx_color.a, fadein_curve);
	uv = mix(mud, uv, mix(mf, 1.0 - mf, reverse));
}

// particlerandomseed/perparticle_vmove.fxgraph  @UVSetup
//   f = lerp(MinMax, SS(Steepness)(HS(NodeID0, seed, NodeID1).y)); uv.y += lerp(f, trunc(f), ForceIntegers)
void poeg_perparticle_vmove(inout vec2 uv, float random_seed, vec2 variance_steepness, vec2 min_max_variance,
		float force_integers) {
	float hv = poe_hs(vec3(poe_nid(50.0), random_seed, poe_nid(51.0))).y;
	float f = mix(min_max_variance.x, min_max_variance.y, poe_ss(variance_steepness.x, variance_steepness.y, hv));
	uv.y += mix(f, trunc(f), force_integers);
}

// themes/lightning/uv_randomflipv.fxgraph  @UVSetup_Calc
//   uv.y = lerp(uv.y, 1 - uv.y, sat(floor(seed * 2)))
void poeg_uv_randomflipv(inout vec2 uv, float random_seed) {
	uv.y = mix(uv.y, 1.0 - uv.y, poe_sat(floor(random_seed * 2.0)));
}

// zbias.fxgraph  @UVSetup (+ PixelOutput_Calc depth)
//   pos += DepthChange * 100 cm * normalize(cam - pos); depth = Project(pos).z
// View space (camera at 0); view_pos becomes the moved position, depth the custom depth
// for the caller's DEPTH write.
// Deviation (NOT IN SOURCE, siren precedent): the step is capped short of the camera.
void poeg_zbias(inout vec3 view_pos, out float depth, mat4 proj, float depth_change) {
	float vlen = length(view_pos);
	view_pos = view_pos - view_pos / max(vlen, 1e-6) * min(depth_change, max(vlen - 0.01, 0.0));
	vec4 zc = proj * vec4(view_pos, 1.0);
	depth = clamp(zc.z / zc.w, 0.0, 1.0);
}

// ---------------------------------------------------------------- Texturing_Init

// basiccolour.fxgraph  @VertexInit, Texturing_Init
//   albedo = tex(uv) * VertexColor
// srgb is the texture's sRGB flag in the .mat (not a graph CP). Omitted CP: specular_exponent.
void poeg_basiccolour(inout vec4 albedo, vec2 uv, vec4 vtx_color, sampler2D base_color_texture, bool srgb) {
	vec4 tx = texture(base_color_texture, uv);
	albedo = srgb ? vec4(poe_srgb(tx.rgb), tx.a) * vtx_color : tx * vtx_color;
}

// basiccolourlod.fxgraph  @Texturing_Init
//   albedo = tex lod(uv, Lod) * VertexColor
// srgb is the texture's sRGB flag in the .mat (not a graph CP).
void poeg_basiccolourlod(inout vec4 albedo, vec2 uv, vec4 vtx_color, float lod, sampler2D base_color_texture, bool srgb) {
	vec4 tx = textureLod(base_color_texture, uv, lod);
	albedo = srgb ? vec4(poe_srgb(tx.rgb), tx.a) * vtx_color : tx * vtx_color;
}

// ---------------------------------------------------------------- Texturing

// luminancealpha.fxgraph  @Texturing
//   a = sat(SS(Center, Steepness)(a * lum(rgb)))
// Omitted CP: FitToAlphaTestRange (unset).
void poeg_luminancealpha(inout vec4 albedo, float curve_steepness, float curve_center) {
	albedo.w = poe_sat(poe_ss(curve_center, curve_steepness, albedo.w * poe_luma(albedo.rgb)));
}

// trails/alpha_trailphase_mask.fxgraph  @PixelInit, Texturing
//   c = AlphaCurve(phase); a = lerp(a * c, sat(a - (1 - c)), Erosion)   (no outer saturate)
void poeg_alpha_trailphase_mask(inout vec4 albedo, float trail_phase, vec4 alpha_curve[10], float erosion_intensity) {
	float c = PCURVE(alpha_curve, trail_phase);
	albedo.w = mix(albedo.w * c, poe_sat(albedo.w - (1.0 - c)), erosion_intensity);
}

// trails/alpha_trailwidth_mask.fxgraph  @PixelInit, Texturing
//   m = 4 (1 - y) y; s = sat(SS(Smoothstep.x, Smoothstep.y)(m)); a = sat(lerp(a s, a - (1 - s), Erosion))
// Omitted CPs: Mask Scale (1), Mask Offset, Invert Mask, Luminance Influence (unset).
void poeg_alpha_trailwidth_mask(inout vec4 albedo, vec2 trail_uv_standing_normalized, vec2 mask_smoothstep, float erosion) {
	float y = trail_uv_standing_normalized.y;
	float m = 4.0 * (1.0 - y) * y;
	float s = poe_sat(poe_ss(mask_smoothstep.x, mask_smoothstep.y, m));
	albedo.w = poe_sat(poe_erode(albedo.w, s, erosion));
}

// trails/alpha_trailwidth_mask_spline.fxgraph  @PixelInit, Texturing
//   s = sat(AlphaCurve(uvn.y)); a = sat(lerp(a s, a - (1 - s), Erosion))
void poeg_alpha_trailwidth_mask_spline(inout vec4 albedo, vec2 trail_uv_standing_normalized, vec4 alpha_curve[10],
		float erosion_intensity) {
	float s = poe_sat(PCURVE(alpha_curve, trail_uv_standing_normalized.y));
	albedo.w = poe_sat(poe_erode(albedo.w, s, erosion_intensity));
}

// trails/alpha_traildistance_mask.fxgraph  @PixelInit, Texturing
//   s = sat(SS(Smoothstep.x, Smoothstep.y)(dist / MaxDistance)); a = sat(lerp(a s, a - (1 - s), Erosion))
// Deviation: the graph's max(dist, eps) guard is not applied.
void poeg_alpha_traildistance_mask(inout vec4 albedo, float trail_start_distance, vec2 distance_smoothstep,
		float max_distance, float erosion) {
	float s = poe_sat(poe_ss(distance_smoothstep.x, distance_smoothstep.y, trail_start_distance / max_distance));
	albedo.w = poe_sat(poe_erode(albedo.w, s, erosion));
}

// trails/alpha_trailgradient_mask.fxgraph  @PixelInit, Texturing
//   g = AlphaCurve(uvn.x); a = lerp(a * g, sat(a - (1 - g)), Erosion)
// INFERRED: TrailGradient = TrailUVStandingNormalized.x (0 tip .. 1 tail).
void poeg_alpha_trailgradient_mask(inout vec4 albedo, vec2 trail_uv_standing_normalized, vec4 alpha_curve[10], float erosion) {
	float g = PCURVE(alpha_curve, trail_uv_standing_normalized.x);
	albedo.w = mix(albedo.w * g, poe_sat(albedo.w - (1.0 - g)), erosion);
}

// masks/mask_texturestatic.fxgraph  @VertexInit, VertexOutput, PixelInit, UVSetup, Texturing
//   base = uv - .5 (UV Type 0) | WorldPos_cm.xy * .0024 (UV Type 2)
//   h = HS(NodeIDHash(node_key) + SyncedSeed, seed, NodeIDHash(100))
//   r = Remap(tex lod Mip (MaskUV(base, h, Tiling, TilingMult, Scrolling, Offset, Rotation)).r)
//   affect 1 (alpha), op 3 (replace): a = sat(max(r, 0))
//   affect 1 (alpha), op 1 (subtract): a = sat(sat(a - max(r, 0)))
//   affect 2 (emissive), op 3:         emissive = max(r, 0); a = sat(a)
//   affect 0 (albedo), op 2 (multiply): rgb *= max(r, 0); a = sat(a)
// node_key picks the instance's NodeIDHash (lab: 7, 3, 4, 9 per mat).
// Deviations: only the four combinations above are implemented (affect 1 with any other op
// replaces; affect 0 with any other op multiplies). Muddle, Randomness Type, UV Collapse/Axis,
// Normals influence/erosion, Texture Channel (r), Remap Values, Operations Scalar not applied.
void poeg_mask_texturestatic(inout vec4 albedo, inout vec3 emissive, vec2 uv, vec3 world_pos, float random_seed,
		float node_key, float t, int channel_to_affect, sampler2D mask_texture, vec2 uv_rotation, int uv_type,
		vec4 uv_tiling, vec2 uv_tiling_multiplier, vec4 uv_scrolling, vec4 uv_offset, float texture_mip,
		vec4 texture_remap[10], int operation_on_channel) {
	vec2 base = uv_type == 2 ? poe_g2p(world_pos).xy * 0.0024 : uv - 0.5;
	vec3 h = poe_hs(vec3(poe_nid(node_key) + synced_seed, random_seed, poe_nid(100.0)));
	vec2 muv = poe_mask_uv(base, h, uv_tiling, uv_tiling_multiplier, uv_scrolling, uv_offset, uv_rotation, t);
	float r = PCURVE(texture_remap, textureLod(mask_texture, muv, texture_mip).r);
	if (channel_to_affect == 1) {
		if (operation_on_channel == 1) {
			albedo.w = poe_sat(poe_sat(albedo.w - max(r, 0.0)));
		} else {
			albedo.w = poe_sat(max(r, 0.0));
		}
	} else if (channel_to_affect == 2) {
		emissive = vec3(max(r, 0.0));
		albedo.w = poe_sat(albedo.w);
	} else {
		albedo.rgb *= max(r, 0.0);
		albedo.w = poe_sat(albedo.w);
	}
}

// masks/mask_texturestatic_atlas.fxgraph  @VertexInit, VertexOutput, PixelInit, UVSetup, Texturing
//   h1 = HS(NodeID1, seed, NodeID0); uv = Rot(0, (uv - .5) * lerp(Tiling) + lerp(Scrolling) * T) + .5
//   frame = mod(N * HS(seed, NodeID3, NodeID2).x, N), N = frames.x * frames.y
//   auv = uv / frames + cell(frame); a = sat(max(Remap(tex lod Mip (auv).r), 0))   (affect 1, replace)
// Deviations: only Channel to Affect 1 / replace is implemented; UV Rotation and UV Offset
// are 0 in the mat and kept as the lab literals; muddle/normals/collapse CPs not applied.
void poeg_mask_texturestatic_atlas(inout vec4 albedo, vec2 uv, float random_seed, float t, sampler2D mask_texture,
		vec4 uv_tiling, vec4 uv_scrolling, vec2 number_of_frames, float texture_mip, vec4 texture_remap[10]) {
	vec3 h1 = poe_hs(vec3(poe_nid(61.0), random_seed, poe_nid(60.0)));
	vec2 tile = vec2(mix(uv_tiling.x, uv_tiling.y, h1.x), mix(uv_tiling.z, uv_tiling.w, h1.z));
	vec2 scr = vec2(mix(uv_scrolling.x, uv_scrolling.y, h1.y), mix(uv_scrolling.z, uv_scrolling.w, h1.x)) * t;
	vec2 uv18 = poe_rot2(0.0, (uv - 0.5) * tile + scr) + 0.5;
	vec3 h19 = poe_hs(vec3(random_seed, poe_nid(63.0), poe_nid(62.0)));
	vec2 nf = max(round(number_of_frames), vec2(1.0));
	float fr = mod(nf.x * nf.y * h19.x, nf.x * nf.y);
	vec2 auv = (uv18 + vec2(0.0)) * (1.0 / nf) + vec2(floor(mod(fr, nf.x)) / nf.x, floor(fr / nf.y) / nf.y);
	albedo.w = poe_sat(max(PCURVE(texture_remap, textureLod(mask_texture, auv, texture_mip).r), 0.0));
}

// masks/mask_dispersedtexturestatic.fxgraph  @VertexInit, VertexOutput, PixelInit, UVSetup, Texturing
//   h1 = HS(NodeID1, seed, NodeID0); duv = MaskUV(uv - .5, h1.yxz, Tiling, 1, Scrolling, 0, 0)
//   c = (tex(duv).r, tex(duv + D * .5).g, tex(duv + D).b)   (lod Mip)
//   emissive += max(Remap(c), 0); a = sat(a)   (affect 2, add)
// INFERRED: SampleDispersedTexture = the three offset taps above.
// Deviations: only Channel to Affect 2 (emissive add) is implemented; Dispersion Scroll,
// Muddle Dispersion Intensity, rotation/offset (0) and the other muddle/normals CPs not applied.
void poeg_mask_dispersedtexturestatic(inout vec4 albedo, inout vec3 emissive, vec2 uv, float random_seed, float t,
		vec4 texture_remap[10], sampler2D mask_texture, vec4 uv_tiling, vec4 uv_scrolling, vec2 texture_dispersion,
		float texture_mip) {
	vec3 h1 = poe_hs(vec3(poe_nid(12.1), random_seed, poe_nid(12.0)));
	vec2 duv = poe_mask_uv(uv - 0.5, h1.yxz, uv_tiling, vec2(1.0), uv_scrolling, vec4(0.0), vec2(0.0), t);
	vec2 dsp = texture_dispersion;
	vec3 dc = vec3(textureLod(mask_texture, duv, texture_mip).r, textureLod(mask_texture, duv + dsp * 0.5, texture_mip).g,
			textureLod(mask_texture, duv + dsp, texture_mip).b);
	vec3 dr = vec3(PCURVE(texture_remap, dc.r), PCURVE(texture_remap, dc.g), PCURVE(texture_remap, dc.b));
	emissive += max(dr, vec3(0.0));
	albedo.w = poe_sat(albedo.w);   // sat(Luminance(scalar)) = sat(a)
}

// effectspacks/local/pxl_mask_texture.fxgraph  @VertexInit, PixelInit, UVSetup, Texturing
//   h = HS(NodeIDHash4, 1 - 1, SyncedSeed); puv = MaskUV(uv - .5, h, Tiling, 1, Scrolling, Offset, Rotation)
//   c = 1 - Remap(srgb(tex lod 0 (puv)).r); a = sat(max(SS(c, Steepness)(AnimCurve(PixelTmp5.w)) - 0, 0))
// Channel to Affect 1 (alpha replace) only. The grayscale texture is sampled as sRGB (texture flag).
// INFERRED (lab): its UV block is the MASK_TextureStatic one.
// Deviations: Randomness Type / UV Type / Time Function / Material Normals / Muddle /
// Animation Method / Read Animation / Normals Erosion / Remap Values / Operation CPs not
// applied; the lab's resolved "- 0" and hash input "1 - 1" are kept literally.
void poeg_pxl_mask_texture(inout vec4 albedo, vec4 pixel_tmp5, vec2 uv, float t, vec4 texture_remap[10],
		sampler2D grayscale_texture, vec2 uv_rotation, vec4 uv_tiling, vec4 uv_scrolling,
		vec4 animation_time_control_curve[10], vec4 uv_offset, float steepness_for_animation) {
	vec3 hp = poe_hs(vec3(poe_nid(46.0), 1.0 - 1.0, synced_seed));
	vec2 puv = poe_mask_uv(uv - 0.5, hp, uv_tiling, vec2(1.0), uv_scrolling, uv_offset, uv_rotation, t);
	float pc = 1.0 - PCURVE(texture_remap, poe_srgb(textureLod(grayscale_texture, puv, 0.0).rgb).r);
	albedo.w = poe_sat(max(poe_ss(pc, steepness_for_animation, PCURVE(animation_time_control_curve, pixel_tmp5.w)) - 0.0, 0.0));
}

// masks/mask_fresnelstatic.fxgraph  @VertexInit, PixelInit, UVSetup, Texturing
//   d = dot(normalize(wp - cam), N); m = sat(Shape(pow(d, Ramp)) - 0); a = sat(a * m)   (Operation 2)
// INFERRED (lab): pow of a negative base is NaN in HLSL and saturates to 0 -> d > 0 test.
// Deviations: only alpha / multiply is implemented; Fresnel TBN, muddle and the other CPs not applied.
void poeg_mask_fresnelstatic(inout vec4 albedo, vec3 world_pos, vec3 world_normal, vec3 camera_pos,
		vec4 mask_shape[10], float fresnel_ramp) {
	float d = dot(normalize(world_pos - camera_pos), normalize(world_normal));
	float fm = d > 0.0 ? poe_sat(PCURVE(mask_shape, pow(d, fresnel_ramp)) - 0.0) : 0.0;
	albedo.w = poe_sat(albedo.w * fm);
}

// masks/mask_uvs_static.fxgraph  @VertexInit ... Texturing
//   Mask Type 2 (radial): r = sat(len(2 uv - 1)); m = sat(Shape(pow(r, Ramp)) - 0)
//   Operation 6: a = sat(lerp(a m, sat(a - (1 - m)), Scalar))
// Deviations: only Mask Type 2, alpha, Operation 6 are implemented (Operations Scalar used as
// the erosion lerp weight, INFERRED); UV Selection / muddle / normals / adjustments not applied.
void poeg_mask_uvs_static(inout vec4 albedo, vec2 uv, vec4 mask_shape[10], float mask_ramp, float operations_scalar) {
	float r = poe_sat(length(uv * 2.0 - 1.0));
	float m = poe_sat(PCURVE(mask_shape, pow(r, mask_ramp)) - 0.0);
	albedo.w = poe_sat(mix(albedo.w * m, poe_sat(albedo.w - (1.0 - m)), operations_scalar));
}

// channels/channeltochannel.fxgraph  @Texturing
//   c = max(AdjustmentCurve(a), 0)   (From Channel 1 = alpha)
//   To 0 (albedo rgb): rgb = c | To 2 (emissive), Operation 3: emissive = c | Operation 2: emissive *= c
//   a = sat(a)
// Deviations: only From Channel 1 (alpha) is implemented (from_channel is not read);
// Operations Scalar not applied.
void poeg_channeltochannel(inout vec4 albedo, inout vec3 emissive, int to_channel, vec4 adjustment_curve[10],
		int from_channel, int operation) {
	vec3 c = max(vec3(PCURVE(adjustment_curve, albedo.w)), vec3(0.0));
	if (to_channel == 2) {
		if (operation == 2) {
			emissive *= c;
		} else {
			emissive = c;
		}
	} else {
		albedo.rgb = c;
	}
	albedo.w = poe_sat(albedo.w);
}

// graphs/gpuparticles/render/pxl/channel_randomness.fxgraph  @Texturing
//   h = HS(seed, NodeIDHash(node_key) + SyncedSeed, NodeIDHash(100))
//   emissive *= lerp(Value.x, Value.y, SS(0, 0)(h.z)); a = sat(a)
// Deviations: only Channel to Affect 2 / Operation 2 (emissive multiply) is implemented, so
// those two CPs are not parameters; Randomness Balance / Type (unset) resolve to SS(0, 0) and
// the hash above. The trailing a = sat(a) is in the graph; light_proj_trail_02 (lab) omitted
// it, harmless there because ChannelToChannel saturated a right before (clamp is idempotent).
void poeg_channel_randomness(inout vec4 albedo, inout vec3 emissive, float random_seed, float node_key,
		vec2 randomness_value) {
	vec3 h = poe_hs(vec3(random_seed, poe_nid(node_key) + synced_seed, poe_nid(100.0)));
	emissive *= mix(randomness_value.x, randomness_value.y, poe_ss(0.0, 0.0, h.z));
	albedo.w = poe_sat(albedo.w);
}

// channels/channel_lookupcolor.fxgraph  @Texturing
//   Channel Selection 2: emissive = min(RGB(emissive.x) * max(A(emissive.x), 0) * Mult, Limiter)
//   otherwise (0 / unset): albedo.rgb = min(RGB(albedo.x) * max(A(albedo.x), 0) * Mult, Limiter)
//   a = sat(a)
// The Color Look Up RGB SplineColour CP is passed as its four channel curves.
// The trailing a = sat(a) is in the graph; light_proj_trail_02 and light_imp_core_01 (lab)
// omitted it, harmless there because ChannelToChannel saturated a before and nothing in
// between changes a (clamp is idempotent).
void poeg_channel_lookupcolor(inout vec4 albedo, inout vec3 emissive, vec4 color_look_up_r[10], vec4 color_look_up_g[10],
		vec4 color_look_up_b[10], vec4 color_look_up_a[10], int channel_selection, float final_color_multiplier,
		float hdr_limiter) {
	if (channel_selection == 2) {
		emissive = PLOOKUP(color_look_up_r, color_look_up_g, color_look_up_b, color_look_up_a, emissive.x, final_color_multiplier, hdr_limiter);
	} else {
		albedo.rgb = PLOOKUP(color_look_up_r, color_look_up_g, color_look_up_b, color_look_up_a, albedo.x, final_color_multiplier, hdr_limiter);
	}
	albedo.w = poe_sat(albedo.w);
}

// particlerandomseed/perparticle_albedomulti_tex.fxgraph  @Texturing
//   rgb *= lerp(MinMax, SS(Steepness)(seed))
void poeg_perparticle_albedomulti_tex(inout vec4 albedo, float random_seed, vec2 variance_steepness, vec2 min_max_variance) {
	albedo.rgb *= mix(min_max_variance.x, min_max_variance.y, poe_ss(variance_steepness.x, variance_steepness.y, random_seed));
}

// colorcorrection/albedosaturation.fxgraph  @Texturing
//   rgb = RemapHue(rgb, hue 0, sat FitRange(Target; 0..1 -> 0..0.5), bright .5)
// (lab passed the resolved 0.0; Target * 0.5 with Target 0 is the same +0.0.)
void poeg_albedosaturation(inout vec4 albedo, float target_saturation) {
	albedo.rgb = poe_remap_hue(albedo.rgb, 0.0, target_saturation * 0.5, 0.5);
}

// colorcorrection/rgbmult_albedo_hdr.fxgraph  @Texturing (+ PixelOutput)
//   rgb = RemapHue(Mult * rgb * Intensity, hue 1, sat FitRange(Saturation; 0..1 -> .5..1), bright .5)
// (lab passed the resolved 0.5; 0.5 + Saturation * 0.5 with Saturation 0 is exactly 0.5.)
void poeg_rgbmult_albedo_hdr(inout vec4 albedo, float saturation, vec3 albedo_multiplier, float final_intensity) {
	albedo.rgb = poe_remap_hue(albedo_multiplier * albedo.rgb * final_intensity, 1.0, 0.5 + saturation * 0.5, 0.5);
}

// darkentex.fxgraph  @Texturing
//   rgb *= scale
void poeg_darkentex(inout vec4 albedo, float scale) {
	albedo.rgb *= scale;
}

// softalphaparticle.fxgraph  @Texturing
//   a = sat(SS(CenterSteepness)(DepthDistance(pos) / Distance)) * a
// view_pos: the (ZBias-moved) view-space position; depth_texture: the scene depth.
void poeg_softalphaparticle(inout vec4 albedo, vec3 view_pos, vec2 screen_uv, mat4 inv_proj, sampler2D depth_texture,
		vec2 distance_center_steepness, float distance_cm) {
	float dd = poe_depth_distance_cm(depth_texture, screen_uv, inv_proj, view_pos);
	albedo.w = poe_sat(poe_ss(distance_center_steepness.x, distance_center_steepness.y, dd / distance_cm)) * albedo.w;
}

// shimmer.fxgraph  @Texturing
//   v = RGBToTbn(albedo.xy) * a; albedo = (max(v, 0), max(-v, 0))
void poeg_shimmer(inout vec4 albedo) {
	vec2 v = (albedo.xy * 2.0 - 1.0) * albedo.w;
	albedo = vec4(max(v, vec2(0.0)), max(-v, vec2(0.0)));
}

// themes/lightning/lightning_main.fxgraph  @UVSetup, Texturing_Init, Texturing
//   t = tex(uv); a4 = t.x - (1 - sat(pow(vc.w, Decay))); a5 = sat(a4) - tmp1.x
//   a = sat(sat(SS(0, Steep.x)(sat(a5))) * sat(t.x - tmp1.y - tmp1.z))
//   albedo = (Vibrance(sat(a (1 - Steep.y) + Steep.y), Color) * Color * 100, a)
// ($0 atlas UV and $1 frame index are computed but unused in the source.)
// Omitted CP: AlphaTest Threshold (0: clip(a - 0) never discards, a >= 0).
void poeg_lightning_main(inout vec4 albedo, vec4 pixel_tmp1, vec2 uv, vec4 vtx_color, vec2 steepness_vibrance_range,
		sampler2D lightning_texture, float lightning_decay_power, vec3 lightning_color) {
	vec4 t2 = texture(lightning_texture, uv);
	float p3 = pow(vtx_color.a, lightning_decay_power);
	float a4 = t2.x - (1.0 - poe_sat(p3));
	float a5 = poe_sat(a4) - pixel_tmp1.x;
	float a6 = poe_ss(0.0, steepness_vibrance_range.x, poe_sat(a5));
	float a7 = t2.x - pixel_tmp1.y - pixel_tmp1.z;
	float a = poe_sat(poe_sat(a6) * poe_sat(a7));
	float vv = poe_sat(a * (1.0 - steepness_vibrance_range.y) + steepness_vibrance_range.y);
	vec3 rgb = poe_vibrance(vv, lightning_color) * (lightning_color * 100.0);
	albedo = vec4(rgb, a);
}

// graphs/gpuparticles/render/lifetime/alpha_lifetime_mask_texturing.fxgraph  @Texturing
//   l = max(Curve(phase), 0); a = sat(lerp(a l, a - (1 - l), Erosion))
// Omitted CPs: Lifetime Type, CustomData Multiplier (unset).
void poeg_alpha_lifetime_mask_texturing(inout vec4 albedo, float particle_phase, vec4 alpha_mask_curve[10],
		float erosion_intensity) {
	float l = max(PCURVE(alpha_mask_curve, particle_phase), 0.0);
	albedo.w = poe_sat(mix(albedo.w * l, albedo.w - (1.0 - l), erosion_intensity));
}

// graphs/gpuparticles/render/lifetime/color_lifetime_albedomulti_texturing.fxgraph  @Texturing
//   c = max(Curve(phase), 0); rgb = lerp(rgb c, sat(rgb - (1 - c)), Erosion)
// Omitted CPs: Lifetime Type, CustomData Multiplier (unset).
void poeg_color_lifetime_albedomulti_texturing(inout vec4 albedo, float particle_phase, vec4 albedo_multiplier_curve[10],
		float erosion_intensity) {
	float c = max(PCURVE(albedo_multiplier_curve, particle_phase), 0.0);
	albedo.rgb = mix(albedo.rgb * c, poe_sat3(albedo.rgb - (1.0 - c)), erosion_intensity);
}

// trails/color_trailphase_albedomulti_tex.fxgraph  @Texturing
//   rgb *= max(Controls(phase), 0)
void poeg_color_trailphase_albedomulti_tex(inout vec4 albedo, float trail_phase, vec4 controls[10]) {
	albedo.rgb *= max(PCURVE(controls, trail_phase), 0.0);
}

// trails/color_trailphase_emissivemulti_tex.fxgraph  @Texturing
//   emissive *= max(Controls(phase), 0)
void poeg_color_trailphase_emissivemulti_tex(inout vec3 emissive, float trail_phase, vec4 controls[10]) {
	emissive *= max(PCURVE(controls, trail_phase), 0.0);
}

// ---------------------------------------------------------------- Texturing_Calc

// trails/color_trailphase_emissivemulti.fxgraph  @Texturing_Calc
//   emissive *= max(Controls(phase), 0)
void poeg_color_trailphase_emissivemulti(inout vec3 emissive, float trail_phase, vec4 controls[10]) {
	emissive *= max(PCURVE(controls, trail_phase), 0.0);
}

// ---------------------------------------------------------------- Texturing_Final

// alphaoperations/alpha_multiply.fxgraph  @Texturing_Final
//   a = sat(a * Intensity)
void poeg_alpha_multiply(inout vec4 albedo, float intensity) {
	albedo.w = poe_sat(albedo.w * intensity);
}

// colorcorrection/vibrance_albedo.fxgraph  @Texturing_Final
//   rgb = Vibrance(lum(rgb) * Range, Hue) * Boost * Intensity
void poeg_vibrance_albedo(inout vec4 albedo, float vibrance_range, vec3 hue, vec3 rgb_channel_boost, float intensity) {
	albedo.rgb = poe_vibrance(poe_luma(albedo.rgb) * vibrance_range, hue) * rgb_channel_boost * intensity;
}

// shimmermulti.fxgraph  @Texturing_Final
//   albedo *= Multi * CTRLs
void poeg_shimmermulti(inout vec4 albedo, float shimmer_multi, vec4 individual_ctrls) {
	albedo = albedo * shimmer_multi * individual_ctrls;
}

// ---------------------------------------------------------------- PreLighting

// darkentex_byalphaprelight.fxgraph  @PreLighting
//   rgb *= clamp(pow(Intensity * vc.w, FadeCurve), ClampMin, ClampMax)
// Omitted CPs: Use Input Alpha?, Invert Alpha Value (unset).
void poeg_darkentex_byalphaprelight(inout vec4 albedo, vec4 vtx_color, float clamp_min, float clamp_max,
		float intensity, float fade_curve) {
	albedo.rgb *= clamp(pow(intensity * vtx_color.a, fade_curve), clamp_min, clamp_max);
}

// graphs/gpuparticles/render/lifetime/alpha_lifetime_mask_prelight.fxgraph  @PreLighting
//   l = max(Curve(phase), 0); a = sat(lerp(a l, a - (1 - l), Erosion))
// Omitted CPs: Lifetime Type, CustomData Multiplier (unset).
void poeg_alpha_lifetime_mask_prelight(inout vec4 albedo, float particle_phase, vec4 alpha_mask_curve[10],
		float erosion_intensity) {
	float l = max(PCURVE(alpha_mask_curve, particle_phase), 0.0);
	albedo.w = poe_sat(mix(albedo.w * l, albedo.w - (1.0 - l), erosion_intensity));
}

// trails/postfx_trailphase_blur.fxgraph  @PixelInit, UVSetup, PreLighting
//   k = sat(a) * TBN * Intensity.x cm * sat(BlurPhase(phase))
//   blur_offset = Project(p) - Project(p + k)   (screen delta)
// Deviations: the graph does BlurOffset += (...) / 0.05; the lab stores the plain screen
// delta (the siren post multiplies by 0.05 again) and assigns instead of adding (the slot
// starts at 0). Only Intensity.x (TBN x = trail tangent) is applied; Affects Blur not applied.
// The screen-space y-sign fix (dFdx/dFdy) stays with the caller (lab glue, not graph maths).
void poeg_postfx_trailphase_blur(inout vec2 blur_offset, vec4 albedo, vec3 trail_tangent, vec3 view_pos, mat4 proj,
		mat4 view, float trail_phase, vec3 blur_intensity_xyz, vec4 blur_phase[10]) {
	vec3 kw = trail_tangent * blur_intensity_xyz.x * 0.01 * poe_sat(albedo.w) * poe_sat(PCURVE(blur_phase, trail_phase));
	vec2 p0 = poe_project(proj, view_pos);
	blur_offset = p0 - poe_project(proj, view_pos + mat3(view) * kw);
}

// ---------------------------------------------------------------- PreLighting_Final

// darkentex_prelight.fxgraph  @PreLighting_Final
//   rgb *= scale
void poeg_darkentex_prelight(inout vec4 albedo, float scale) {
	albedo.rgb *= scale;
}

#endif
