// STAGING (sorcerer_beam lab): PoE2 graphs used by tools/holy_lab/sorcerer_beam/shaders,
// one poeg_* function per .fxgraph, poe_graphs.gdshaderinc convention (slots first as
// inout, then engine inputs, then custom_parameters in .fxgraph file order).
// Lab/reference only. Requires poe_nodes.gdshaderinc first.
//
// Bodies are the lab's maths moved verbatim (the lab output must stay bit-identical);
// where the lab differs from the graph JSON the lab maths is kept and the comment says so.
// Paths are relative to metadata/effects/graphs/general/ unless they start with graphs/.
// Spline CPs are passed as the PCURVE_U uniform array (vec4 name[10]).
// Positions are Godot metres unless a comment says PoE cm (the vertex graphs here run on
// PoE local cm, as the lab's placement code hands them over).
// node_id_hash: PoE NodeIDHash is not available; the lab passes its node_hash constant.
// Colour slots: albedo (vec4, a = alpha) and emissive (vec3). A graph whose Channel CP can
// pick either slot takes both.

#ifndef POEG_LAB_SORCERER_BEAM
#define POEG_LAB_SORCERER_BEAM

// ---------------------------------------------------------------- NODE (for poe_nodes)

// PoE ScaleUVMaya with a "- Pivot Fix" value: real pivot (pivot.x, 1 - pivot.y).
// Same body as hydrosphere_graphs' node of this name.
vec2 poe_scale_uv_maya_pivot(vec2 uv, vec2 scale, vec2 pivot) {
	vec2 rp = vec2(pivot.x, 1.0 - pivot.y);
	return (uv - rp) * scale + rp;
}

// ---------------------------------------------------------------- vertex (PoE local cm)

// vertexoperations/utility/fx_cyl_ctrls.fxgraph  @VertexInit, LocalTransform
//   z0 = |z|; s2 = (z0 / 100, 1 - z0 / 100) sat2(TBI); s3 = s2 + TBM; r = RH.x + 1
//   p7 = xy (IM + 1); p8 = p7 BM; xy = lerp(xy, r lerp(p7, p8, s2.y), sat(s3.x + s3.y)); z *= RH.y + 1
// Folded CP: Enable Mask for Height. The 100 cm height is the lab's literal.
void poeg_fx_cyl_ctrls(inout vec3 vtx_pos, vec2 radius_height_scale, vec2 individual_multiplier,
		vec2 bottom_multiplier, vec2 top_bottom_mask_intensity, vec2 top_bottom_mask_move) {
	float z0 = abs(vtx_pos.z);
	vec2 s2 = vec2(z0 / 100.0, 1.0 - z0 / 100.0) * poe_sat2(top_bottom_mask_intensity);
	vec2 s3 = s2 + top_bottom_mask_move;
	float r = radius_height_scale.x + 1.0;
	vec2 p7 = vtx_pos.xy * (individual_multiplier + 1.0);
	vec2 p8 = p7 * bottom_multiplier;
	vtx_pos.xy = mix(vtx_pos.xy, r * mix(p7, p8, s2.y), poe_sat(s3.x + s3.y));
	vtx_pos.z = vtx_pos.z * (radius_height_scale.y + 1.0);
}

// vertexoperations/utility/fx_ring_ctrls.fxgraph  @LocalTransform
//   L = len(xy) 0.01; m3 = SS(0, .8)(1 - sat(L)); e = pow(sat(VC.w), AlphaPower)
//   f7 = fit(sat(fit(e, C.x..C.y -> 0..1)), 0..1 -> C.z..C.w); pos = lerp(pos, pos (f7, f7, 1), sat(m3))
// Radius by Alpha on. INFERRED (lab): the CP-to-term mapping (Alpha Power -> pow, Alpha CTRLs ->
// the two fits); the 0.01 radius scale and the SS(0, .8) are the lab's literals (00. Radius and
// the remaining CPs are not parameters here).
void poeg_fx_ring_ctrls(inout vec3 vtx_pos, float vtx_alpha, float alpha_power, vec4 alpha_ctrls) {
	float l = length(vtx_pos.xy) * 0.01;
	float m3 = poe_ss(0.0, 0.8, 1.0 - poe_sat(l));
	float e = pow(poe_sat(vtx_alpha), alpha_power);
	float f7 = poe_fit(poe_sat(poe_fit(e, alpha_ctrls.x, alpha_ctrls.y, 0.0, 1.0)), 0.0, 1.0, alpha_ctrls.z, alpha_ctrls.w);
	vtx_pos = mix(vtx_pos, vtx_pos * vec3(f7, f7, 1.0), poe_sat(m3));
}

// vertexoperations/vtx_posrotoffset.fxgraph  @LocalTransform
//   h = Hash33Stable(SyncedRandomSeed, NodeIDHash, seed)
//   r = (lerp(RX, h.x), lerp(RY, h.y), lerp(RZ, h.z)); t = (lerp(TX, h.z), lerp(TY, h.x), lerp(TZ, h.y))
//   pos = Rot3(x, Rot3(y, Rot3(z, pos + t))); n = Rot3(x, Rot3(y, Rot3(z, n)))
void poeg_vtx_posrotoffset(inout vec3 vtx_pos, inout vec3 vtx_normal, float random_seed, float node_id_hash,
		vec2 rotation_x, vec2 rotation_y, vec2 rotation_z, vec2 translation_x, vec2 translation_y,
		vec2 translation_z) {
	vec3 h = poe_hs(vec3(synced_seed, node_id_hash, random_seed));
	vec3 r = vec3(mix(rotation_x.x, rotation_x.y, h.x), mix(rotation_y.x, rotation_y.y, h.y), mix(rotation_z.x, rotation_z.y, h.z));
	vec3 t = vec3(mix(translation_x.x, translation_x.y, h.z), mix(translation_y.x, translation_y.y, h.x), mix(translation_z.x, translation_z.y, h.y));
	vtx_pos = poe_rot3(vec3(r.x, 0.0, 0.0), poe_rot3(vec3(0.0, r.y, 0.0), poe_rot3(vec3(0.0, 0.0, r.z), vtx_pos + t)));
	vtx_normal = poe_rot3(vec3(r.x, 0.0, 0.0), poe_rot3(vec3(0.0, r.y, 0.0), poe_rot3(vec3(0.0, 0.0, r.z), vtx_normal)));
}

// ---------------------------------------------------------------- UVSetup

// uvs/uv_polarcoordinates.fxgraph  @UVSetup
//   uv = Polar(uv - .5)
void poeg_uv_polarcoordinates(inout vec2 uv) {
	uv = poe_polar(uv - 0.5);
}

// uvs/uv_ctrls.fxgraph  @UVSetup
//   uv = ScaleUVMaya(uv, S.xy + 1, pivot fix) + S.zw
// Deviation (lab): scale written S.xy + 1 (hydrosphere writes fit(S, 0..1 -> 1..2), the same map).
void poeg_uv_ctrls(inout vec2 uv, vec4 scale_move_uv, vec2 pivot_fix) {
	uv = poe_scale_uv_maya_pivot(uv, scale_move_uv.xy + 1.0, pivot_fix) + scale_move_uv.zw;
}

// particlerandomseed/perparticle_umove.fxgraph  @UVSetup
//   u = fit(SS(VS)(Hash33Stable(seed, NodeIDHash, NodeIDHash).x), 0..1 -> MinMax) + u
// Folded CP: Force Integers (0).
void poeg_perparticle_umove(inout vec2 uv, float random_seed, float node_id_hash, vec2 variance_steepness,
		vec2 min_max_variance) {
	float hu = poe_hs(vec3(random_seed, node_id_hash, node_id_hash)).x;
	uv.x = poe_fit(poe_ss(variance_steepness.x, variance_steepness.y, hu), 0.0, 1.0, min_max_variance.x, min_max_variance.y) + uv.x;
}

// particlerandomseed/perparticle_vmove.fxgraph  @UVSetup
//   v = v + fit(SS(VS)(Hash33Stable(NodeIDHash, seed, NodeIDHash).y), 0..1 -> MinMax)
// Folded CP: Force Integers (0).
void poeg_perparticle_vmove(inout vec2 uv, float random_seed, float node_id_hash, vec2 variance_steepness,
		vec2 min_max_variance) {
	float hv = poe_hs(vec3(node_id_hash, random_seed, node_id_hash)).y;
	uv.y = uv.y + poe_fit(poe_ss(variance_steepness.x, variance_steepness.y, hv), 0.0, 1.0, min_max_variance.x, min_max_variance.y);
}

// uvs/v_scale_byalpha.fxgraph  @UVSetup
//   f1 = fit(VC.w, AR.y..AR.x -> 0..1); v = v - 0 + fit(sat(f1), 0..1 -> V.y..V.x)   (01. Move on)
// Folded CPs: 00. Flip V, V Pivot Fix, 01. Move (the "- 0" is the lab's unflipped pivot term).
void poeg_v_scale_byalpha(inout vec2 uv, float vtx_alpha, vec2 alpha_range_v, vec2 v_values_over_alpha) {
	float f1 = poe_fit(vtx_alpha, alpha_range_v.y, alpha_range_v.x, 0.0, 1.0);
	float f2 = poe_fit(poe_sat(f1), 0.0, 1.0, v_values_over_alpha.y, v_values_over_alpha.x);
	uv = vec2(uv.x, uv.y - 0.0 + f2);
}

// uvs/scroll_uvs.fxgraph  @VertexInit, UVSetup
//   uv = uv + time Speed
// Scroll Over / Over Alpha - Power are folded into the time argument (the caller passes
// Time, or pow(VC.w, power) for "Scroll Over: alpha").
void poeg_scroll_uvs(inout vec2 uv, float time, vec2 scrolling_speed) {
	uv = uv + time * scrolling_speed;
}

// rotateuv.fxgraph  @UVSetup
//   uv = Rotate(uv, Radians + T AngleTime)
// Folded CP: AngleOffset (None in the mat).
void poeg_rotateuv(inout vec2 uv, float time, float rotateuv_radians, float angle_time) {
	uv = poe_rotate_uv(uv, rotateuv_radians + time * angle_time);
}

// muddle.fxgraph  @UVSetup
//   uv = Muddle(uv, Muddle.z freq, Muddle.xy speed, Muddle.w intensity, T)
void poeg_muddle(inout vec2 uv, float time, vec4 muddle_params) {
	uv = poe_muddle(uv, muddle_params.z, muddle_params.xy, muddle_params.w, time);
}

// muddletex.fxgraph  @UVSetup
//   uv = MuddleTex(tex, uv, freq, scroll, intensity, variance, T)
// The MuddleTex CP is passed as its parts (texture + srgb flag, frequency, scroll, intensity).
// INFERRED (lab): no variance input -> random_seed 0.
void poeg_muddletex(inout vec2 uv, float time, float random_seed, sampler2D muddle_texture, bool srgb,
		float frequency, vec2 scroll, float intensity) {
	uv = poe_muddletex(muddle_texture, srgb, uv, frequency, scroll, intensity, random_seed, time);
}

// muddletex_byalpha.fxgraph  @VertexInit, UVSetup
//   e = pow(VC.w, FadeIn); uv = lerp(MuddleTex(uv), uv, lerp(e, 1 - e, Reverse))
// MuddleTex CP passed as its parts. NOT IN SOURCE: max(VC.w, 0) before pow.
void poeg_muddletex_byalpha(inout vec2 uv, float time, float vtx_alpha, float random_seed,
		sampler2D muddle_texture, bool srgb, float frequency, vec2 scroll, float intensity, float fadein_curve,
		float reverse) {
	vec2 muddled = poe_muddletex(muddle_texture, srgb, uv, frequency, scroll, intensity, random_seed, time);
	float e = pow(max(vtx_alpha, 0.0), fadein_curve);
	uv = mix(muddled, uv, mix(e, 1.0 - e, reverse));
}

// zbias.fxgraph  @UVSetup, PixelOutput_Calc
//   pos moves DepthChange toward the camera; depth = Project(pos).z
// View space (camera at 0); view_pos becomes the moved position, custom_depth is for the
// caller's DEPTH write. Same body as hydrosphere_graphs (caster_proj's differs).
void poeg_zbias(inout vec3 view_pos, out float custom_depth, mat4 projection, float depth_change) {
	view_pos = poe_zbias_pos(view_pos, depth_change);
	custom_depth = poe_depth(projection, view_pos);
}

// ---------------------------------------------------------------- Texturing_Init

// basiccolour.fxgraph  @VertexInit, Texturing_Init
//   albedo = tex(uv) VertexColor
// srgb is the texture's sRGB flag in the .mat. Omitted CP: specular_exponent.
void poeg_basiccolour(out vec4 albedo, vec2 uv, vec4 vtx_color, sampler2D base_color_texture, bool srgb) {
	vec4 tx = texture(base_color_texture, uv);
	vec3 c = tx.rgb;
	if (srgb) c = poe_srgb(c);
	albedo = vec4(c, tx.a) * vtx_color;
}

// basiccolour_clamp.fxgraph  @VertexInit, Texturing_Init
//   albedo = tex(uv) VertexColor, SamplerLinearClamp
// The clamp lives in the caller's sampler uniform (repeat_disable). Omitted CP: specular_exponent.
void poeg_basiccolour_clamp(out vec4 albedo, vec2 uv, vec4 vtx_color, sampler2D base_color_texture, bool srgb) {
	vec4 tx = texture(base_color_texture, uv);
	vec3 c = tx.rgb;
	if (srgb) c = poe_srgb(c);
	albedo = vec4(c, tx.a) * vtx_color;
}

// samplers/basic_colournovtxdata.fxgraph  @Animation, Texturing_Init, UVSetup_Final
//   albedo = (tex.rgb, lerp(tex.a, tex.a VC.w, VTX Alpha Influence))
// Omitted CPs: Specular Power, Specular Intensity.
void poeg_basic_colournovtxdata(out vec4 albedo, vec2 uv, vec4 vtx_color, sampler2D base_texture,
		float vtx_alpha_influence) {
	vec4 tx = texture(base_texture, uv);
	albedo = vec4(tx.rgb, mix(tx.a, tx.a * vtx_color.w, vtx_alpha_influence));
}

// basiccolourdispersion.fxgraph  @Texturing_Init
//   albedo = (Dispersed(tex, uv, Dispersion, Lod).rgb, 1) VertexColor
// srgb: the slot is srgb false in the graph; the hit_sphere lab decodes (kept).
void poeg_basiccolourdispersion(out vec4 albedo, vec2 uv, vec4 vtx_color, sampler2D base_color_texture, bool srgb,
		vec2 dispersion, float lod) {
	vec4 d = poe_dispersed(base_color_texture, uv, dispersion, lod);
	vec3 c = d.rgb;
	if (srgb) c = poe_srgb(c);
	albedo = vec4(c, 1.0) * vtx_color;
}

// flipbookrandompick_basic.fxgraph  @Texturing_Init
//   frame = trunc(seed size^2) / (size^2 - 1); albedo = SampleFlipbookOnce2(tex, uv, frame, size) VertexColor
// Deviation (lab): the frame maths is the lab's size-2 literals (4, 3), not derived from
// flipbook_size. Omitted CP: specular_exponent.
void poeg_flipbookrandompick_basic(out vec4 albedo, vec2 uv, vec4 vtx_color, float random_seed,
		sampler2D base_color_texture, float flipbook_size) {
	albedo = poe_flipbook(base_color_texture, uv, trunc(random_seed * 4.0) / 3.0, vec2(flipbook_size)) * vtx_color;
}

// luminancealphasmoothstep2.fxgraph  @Texturing_Init
//   t = tex lod(uv, Lod); l = luma(t); c = sat(1 - l l FadeCenter); albedo = (t.rgb VC.rgb, l) SS(c, FadeSteepness)(VC.w)
// srgb: the slot is srgb false in the graph; the ball_explosion lab decodes (kept).
void poeg_luminancealphasmoothstep2(out vec4 albedo, vec2 uv, vec4 vtx_color, sampler2D albedo_texture, bool srgb,
		float lod, float fade_center, float fade_steepness) {
	vec4 tx = textureLod(albedo_texture, uv, lod);
	vec3 c3 = tx.rgb;
	if (srgb) c3 = poe_srgb(c3);
	float l = poe_luma(c3);
	float c = poe_sat(1.0 - l * l * fade_center);
	albedo = vec4(c3 * vtx_color.rgb, l) * poe_ss(c, fade_steepness, vtx_color.w);
}

// alphaoperations/mask_lumatex.fxgraph  @VertexInit, Texturing_Init, UVSetup
//   muv = MuddleTex(uv Tile + T Scroll); m = tex(muv + (seed - .5) 2 SI); a = a sat(pow(luma(m), Power))
// Folded CPs: 00. Original UV / World Space UV (uv is passed), 06. Add, 07. Subtract (None).
// The 05. Muddle Tex CP is passed as its parts. NOT IN SOURCE: max(luma, 0) before pow.
void poeg_mask_lumatex(inout vec4 albedo, vec2 uv, float time, float random_seed, sampler2D luma_texture,
		vec2 tile, vec2 scroll, sampler2D muddle_texture, bool muddle_srgb, float muddle_frequency,
		vec2 muddle_scroll, float muddle_intensity, float particle_random_seed_intensity, float luma_power) {
	vec2 muv = poe_muddletex(muddle_texture, muddle_srgb, uv * tile + time * scroll, muddle_frequency,
			muddle_scroll, muddle_intensity, random_seed, time);
	vec4 m = texture(luma_texture, muv + (random_seed - 0.5) * 2.0 * particle_random_seed_intensity);
	albedo.a = albedo.a * poe_sat(pow(max(poe_luma(m.rgb), 0.0), luma_power));
}

// ---------------------------------------------------------------- Texturing

// luminancealpha.fxgraph  @Texturing
//   a = sat(SS(Center, Steepness)(a luma(rgb)))
// Folded CP: FitToAlphaTestRange (0).
void poeg_luminancealpha(inout vec4 albedo, float curve_steepness, float curve_center) {
	albedo.a = poe_sat(poe_ss(curve_center, curve_steepness, albedo.a * poe_luma(albedo.rgb)));
}

// col_rgb_mult.fxgraph  @Texturing
//   rgb = Col_RGB_Mult rgb Multiplier
void poeg_col_rgb_mult(inout vec4 albedo, vec3 col_rgb, float multiplier) {
	albedo.rgb = col_rgb * albedo.rgb * multiplier;
}

// addgrittyness_albedo_tex.fxgraph  @Texturing
//   s = SS(MapSS)(luma(tex(uv Tile + T Scroll + (seed - .5) 2 SI)))
//   ap = By Alpha ? fit(fit(VC.w, AR.x..AR.y -> 0..1), 0..1 -> MM.x..MM.y) : AlphaPower
//   a = a sat(pow(s, ap)) (Affect Albedo Alpha); rgb = rgb sat(pow(s, AlbedoPower)) (Affect Albedo RGB); rgb *= Final
// Folded CPs: Use Vertex UV / World Space (uv is passed). srgb is the map slot's flag.
// NOT IN SOURCE: max(s, 0) before pow.
void poeg_addgrittyness_albedo_tex(inout vec4 albedo, vec2 uv, float time, float random_seed, float vtx_alpha,
		vec2 map_smoothstep, vec2 map_tile, vec2 map_scroll, float particle_random_seed_intensity,
		sampler2D gritty_luma_map, bool srgb, float affect_alpha_power, vec2 alpha_value_range,
		vec2 max_min_over_alpha, bool grittyness_by_alpha, bool affect_albedo_alpha, float affect_albedo_power,
		bool affect_albedo_rgb, float final_multiplier) {
	vec3 c = texture(gritty_luma_map, uv * map_tile + time * map_scroll + (random_seed - 0.5) * 2.0 * particle_random_seed_intensity).rgb;
	if (srgb) c = poe_srgb(c);
	float s = max(poe_ss(map_smoothstep.x, map_smoothstep.y, poe_luma(c)), 0.0);
	float ap = grittyness_by_alpha
			? poe_fit(poe_fit(vtx_alpha, alpha_value_range.x, alpha_value_range.y, 0.0, 1.0), 0.0, 1.0, max_min_over_alpha.x, max_min_over_alpha.y)
			: affect_alpha_power;
	if (affect_albedo_alpha) albedo.a = albedo.a * poe_sat(pow(s, ap));
	if (affect_albedo_rgb) albedo.rgb = albedo.rgb * poe_sat(pow(s, affect_albedo_power));
	albedo.rgb *= final_multiplier;
}

// addmask.fxgraph  @Texturing
//   a = sat(a tex(Rotate(uv, RotateUV)).g)
// Use_G on in the mat; Use_R / Use_B / Use_A / Alpha Test Range folded. srgb is the slot's flag.
void poeg_addmask(inout vec4 albedo, vec2 uv, float rotateuv_radians, sampler2D mask_texture, bool srgb) {
	vec3 c = texture(mask_texture, poe_rotate_uv(uv, rotateuv_radians)).rgb;
	if (srgb) c = poe_srgb(c);
	albedo.a = poe_sat(albedo.a * c.g);
}

// masks/mask_fresnelstatic.fxgraph  @Texturing
//   x = pow(dot(normalize(wp - cam), N), Ramp); rgb = rgb sat(Shape(x) - 0); a = sat(a)
// Specialised to the main_beam mat: Channel to Affect albedo rgb, op 2, no muddle, Fresnel TBN off.
// Deviation (lab): rgb channel only (other channels / operations not implemented).
void poeg_mask_fresnelstatic(inout vec4 albedo, vec3 world_pos, vec3 world_normal, vec3 camera_pos,
		vec4 mask_shape[10], float fresnel_ramp) {
	float fx = pow(dot(normalize(world_pos - camera_pos), normalize(world_normal)), fresnel_ramp);
	albedo.rgb = albedo.rgb * poe_sat(PCURVE(mask_shape, fx) - poe_sat(-0.0));
	albedo.a = poe_sat(albedo.a);
}

// masks/mask_uvs_static.fxgraph  @Texturing
//   mm = md MI; type 0: x = (VertexUV + mm).x; type 1: .y; type 2: length((VertexUV - .5) 2) + luma(mm)
//   m = sat(Shape(pow(sat(x), Ramp)) - 0); Channel 2 (emissive): EM = EM m, else a = sat(a m)
// Specialised: op 2, normals terms 0, offset / scale 0 / 1, UV Selection = VertexUV. muddle_data
// is the resolved md: (Tmp5 - .5) 2 when Muddle Data is on, vec2(-1) when off.
void poeg_mask_uvs_static(inout vec4 albedo, inout vec3 emissive, vec2 vtx_uv, vec2 muddle_data,
		int channel_to_affect, vec4 mask_shape[10], float muddle_intensity, int mask_type, float mask_ramp) {
	vec2 mm = muddle_data * muddle_intensity;
	float x;
	if (mask_type == 2) x = length((vtx_uv - 0.5) * 2.0) + poe_luma(vec3(mm, 0.0));
	else x = mask_type == 1 ? (vtx_uv + mm).y : (vtx_uv + mm).x;
	float m = poe_sat(PCURVE(mask_shape, pow(poe_sat(x), mask_ramp)) - poe_sat(-0.0));
	if (channel_to_affect == 2) {
		emissive = emissive * m;
	} else {
		albedo.a = poe_sat(albedo.a * m);
	}
}

// masks/mask_animated_particle.fxgraph  @Texturing
//   x = type 2 ? length((VertexUV - .5) 2) : VertexUV.x
//   m = sat(Shape(pow(x, Ramp) + (Anim(phase) - .5) 2) - 0)
//   Channel 2 (emissive): EM = EM m; else a = sat(lerp(a m, sat(a - (1 - m)), sat(Scalar)))
// Specialised: offset / scale 0 / 1, CustomData Multiplier 1; particle_phase is the lifetime read.
// Deviation (lab): the alpha path always takes the erode lerp; operation_on_channel is not read
// (lab uses are op 2 and op 6; with Scalar 0 the lerp is the plain multiply).
void poeg_mask_animated_particle(inout vec4 albedo, inout vec3 emissive, vec2 vtx_uv, float particle_phase,
		int channel_to_affect, vec4 mask_shape[10], int mask_type, float mask_ramp, vec4 animation_control[10],
		int operation_on_channel, float operations_scalar) {
	float x = mask_type == 2 ? length((vtx_uv - 0.5) * 2.0) : vtx_uv.x;
	float m = poe_sat(PCURVE(mask_shape, pow(x, mask_ramp) + (PCURVE(animation_control, particle_phase) - 0.5) * 2.0) - poe_sat(-0.0));
	if (channel_to_affect == 2) {
		emissive = emissive * m;
	} else {
		albedo.a = poe_sat(mix(albedo.a * m, poe_sat(albedo.a - (1.0 - m)), poe_sat(operations_scalar)));
	}
}

// masks/mask_texturestatic.fxgraph  @Texturing
//   h = Hash33Stable(GraphIDHash + SyncedRandomSeed, RandomSeed, pass id)
//   uv' = MaskUV(uv - .5, h, tiling, scroll, offset, T) + md MI; s = tex lod 0 (uv').r
//   m = max(Remap(s) - 0, 0); Channel 2 (emissive): EM = EM m, a = sat(a); else a = sat(a m)
// Specialised: Texture Channel R through the remap curve, op 2, lod 0, rotation / collapse 0,
// tiling multiplier 1. GraphIDHash / pass id are poe_nid stand-ins.
// Deviation (lab): hashed_uv is a lab flag, not a CP. false = the beamhit lab's plain path
// uv' = (uv - .5) tile.xy + .5 (no hash, scroll, offset or muddle).
void poeg_mask_texturestatic(inout vec4 albedo, inout vec3 emissive, vec2 uv, float time, float random_seed,
		bool hashed_uv, vec2 muddle_data, int channel_to_affect, sampler2D mask_texture, vec4 uv_tiling,
		vec4 uv_scrolling, vec4 uv_offset, float muddle_intensity, vec4 texture_remap[10]) {
	float s;
	if (hashed_uv) {
		vec3 h = poe_hs(vec3(poe_nid(11.0) + synced_seed, random_seed, poe_nid(12.0)));
		vec2 muv = poe_mask_uv(uv - 0.5, h, uv_tiling, vec2(1.0), uv_scrolling, uv_offset, vec2(0.0), time) + muddle_data * muddle_intensity;
		s = textureLod(mask_texture, muv, 0.0).r;
	} else {
		s = textureLod(mask_texture, (uv - 0.5) * uv_tiling.xy + 0.5, 0.0).r;
	}
	float m = max(PCURVE(texture_remap, s) - poe_sat(-0.0), 0.0);
	if (channel_to_affect == 2) {
		emissive = emissive * m;
		albedo.a = poe_sat(albedo.a);
	} else {
		albedo.a = poe_sat(albedo.a * m);
	}
}

// channels/channeltochannel.fxgraph  @Texturing
//   c = Curve(a); To 1 (alpha): op 2: a = sat(a max(c, 0)), else a = sat(max(c, 0))
//   To 0 (albedo rgb): rgb = max(c, 0), a = sat(a); To 2 (emissive): EM = max(c, 0), a = sat(a)
// Deviations (lab): From Channel is always alpha (from_channel is not read); Operation is only
// read for the alpha target; Operations Scalar not applied.
void poeg_channeltochannel(inout vec4 albedo, inout vec3 emissive, int to_channel, vec4 adjustment_curve[10],
		int from_channel, int operation) {
	if (to_channel == 1) {
		if (operation == 2) {
			albedo.a = poe_sat(albedo.a * max(PCURVE(adjustment_curve, albedo.a), 0.0));
		} else {
			albedo.a = poe_sat(max(PCURVE(adjustment_curve, albedo.a), 0.0));
		}
	} else if (to_channel == 2) {
		emissive = max(vec3(PCURVE(adjustment_curve, albedo.a)), 0.0);
		albedo.a = poe_sat(albedo.a);
	} else {
		albedo.rgb = max(vec3(PCURVE(adjustment_curve, albedo.a)), 0.0);
		albedo.a = poe_sat(albedo.a);
	}
}

// channels/channel_lookupcolor.fxgraph  @Texturing
//   Channel 2 (emissive): EM = Lookup(EM.x); else rgb = Lookup(r), a = sat(a)
//   Lookup(x) = min(RGB(x) max(A(x), 0) Mult, HDR Limiter)
// The Color Look Up SplineColour CP is passed as its four channel curves.
// Deviation (lab): the emissive path has no trailing a = sat(a).
void poeg_channel_lookupcolor(inout vec4 albedo, inout vec3 emissive, vec4 color_look_up_r[10],
		vec4 color_look_up_g[10], vec4 color_look_up_b[10], vec4 color_look_up_a[10], int channel_selection,
		float final_color_multiplier, float hdr_limiter) {
	if (channel_selection == 2) {
		emissive = PLOOKUP(color_look_up_r, color_look_up_g, color_look_up_b, color_look_up_a, emissive.x, final_color_multiplier, hdr_limiter);
	} else {
		albedo.rgb = PLOOKUP(color_look_up_r, color_look_up_g, color_look_up_b, color_look_up_a, albedo.r, final_color_multiplier, hdr_limiter);
		albedo.a = poe_sat(albedo.a);
	}
}

// softalphaparticle.fxgraph  @Texturing
//   a = Soft(DepthDistance(pos), Distance) a
// view_pos: the (ZBias-moved) view-space position; depth_texture: the scene depth.
// Deviation (lab): poe_soft's fixed fade stands in for the Distance Center & Steepness CP.
void poeg_softalphaparticle(inout vec4 albedo, vec3 view_pos, vec2 screen_uv, mat4 inv_proj,
		sampler2D depth_texture, float distance_cm) {
	albedo.a = poe_soft(depth_texture, screen_uv, inv_proj, view_pos, distance_cm) * albedo.a;
}

// shimmer.fxgraph  @Texturing
//   v = RGBToTbn(albedo.xy) a; albedo = (max(v, 0), max(-v, 0))
// INFERRED (lab): RGBToTbn(rgb) = rgb 2 - 1.
void poeg_shimmer(inout vec4 albedo) {
	vec2 tbn = albedo.xy * 2.0 - 1.0;
	albedo = vec4(max(tbn * albedo.w, 0.0), max(-(tbn * albedo.w), 0.0));
}

// uvs/vtx_u_mask.fxgraph  @VertexInit, Texturing
//   r = RadiusToPolar ? Polar(VertexUV - .5).x : VertexUV.x; m = 4 r (1 - r)
//   a = a SS(MaskSS)(Invert ? 1 - m : m)
// Folded CPs: 02. Move (0), 01. Scale (1), Add / Subtract / Bias / Modulate (None).
void poeg_vtx_u_mask(inout vec4 albedo, vec2 vertex_uv, vec2 mask_smoothstep, bool radius_to_polar,
		bool invert_mask) {
	float r = radius_to_polar ? poe_polar(vertex_uv - 0.5).x : vertex_uv.x;
	float m3 = 4.0 * (r * (1.0 - r));
	albedo.a = albedo.a * poe_ss(mask_smoothstep.x, mask_smoothstep.y, invert_mask ? 1.0 - m3 : m3);
}

// colorcorrection/albedomulti_byalpha.fxgraph  @Texturing
//   f1 = fit(pow(sat(VC.w), Power), Range -> 0..1); rgb = rgb (sat(fit(sat(f1), 0..1 -> Values)) Boost)
// Folded CPs: Alpha Channel Influence, Multiply with Alpha (None).
void poeg_albedomulti_byalpha(inout vec4 albedo, float vtx_alpha, float alpha_power, vec2 range_start_end,
		vec2 values_over_range, float final_value_boost) {
	float f1 = poe_fit(pow(poe_sat(vtx_alpha), alpha_power), range_start_end.x, range_start_end.y, 0.0, 1.0);
	float f2 = poe_fit(poe_sat(f1), 0.0, 1.0, values_over_range.x, values_over_range.y);
	albedo.rgb = albedo.rgb * (poe_sat(f2) * final_value_boost);
}

// colorcorrection/rgbmult_albedo_hdr.fxgraph  @Texturing
//   rgb = RemapHue(1 deg, .5, .5)(Mult rgb Intensity)
// Deviation (lab): 02. Saturation is not read (RemapHue gets the lab's .5).
void poeg_rgbmult_albedo_hdr(inout vec4 albedo, vec3 albedo_multiplier, float final_intensity) {
	albedo.rgb = poe_remap_hue(albedo_multiplier * albedo.rgb * final_intensity, 1.0, 0.5, 0.5);
}

// ---------------------------------------------------------------- Texturing_Final

// particlerandomseed/perparticle_alphamulti.fxgraph  @Texturing_Final
//   a = a fit(SS(VS)(seed), 0..1 -> MinMax)
void poeg_perparticle_alphamulti(inout vec4 albedo, float random_seed, vec2 variance_steepness,
		vec2 min_max_variance) {
	albedo.a = albedo.a * poe_fit(poe_ss(variance_steepness.x, variance_steepness.y, random_seed), 0.0, 1.0, min_max_variance.x, min_max_variance.y);
}

// alphaoperations/alpha_multiply.fxgraph  @Texturing_Final
//   a = sat(a Intensity)
void poeg_alpha_multiply(inout vec4 albedo, float intensity) {
	albedo.a = poe_sat(albedo.a * intensity);
}

// shimmermulti.fxgraph  @Texturing_Final
//   albedo = albedo Multi IndividualCTRLs
void poeg_shimmermulti(inout vec4 albedo, float shimmer_multi, vec4 individual_ctrls) {
	albedo = albedo * shimmer_multi * individual_ctrls;
}

// ---------------------------------------------------------------- PreLighting

// glowalpha.fxgraph  @PreLighting
//   EM = EM + I (SS(GlowSS)(sat(lerp(1, 1 - a, Angle))) RGB)
void poeg_glowalpha(inout vec4 albedo, inout vec3 emissive, float glow_intensity, vec2 glow_smoothstep,
		float angle, vec3 glow_rgb) {
	float g0 = mix(1.0, 1.0 - albedo.a, angle);
	emissive = emissive + glow_intensity * (poe_ss(glow_smoothstep.x, glow_smoothstep.y, poe_sat(g0)) * glow_rgb);
}

// fresnelfade.fxgraph  @PreLighting
//   a = sat(a (1 - pow(Fresnel, FresnelFactor) I))
// Folded CP: InvertMask (None).
void poeg_fresnelfade(inout vec4 albedo, vec3 camera_pos, vec3 world_pos, vec3 world_normal,
		float fresnelfade_intensity, float fresnel_factor) {
	albedo.a = poe_sat(albedo.a * (1.0 - pow(poe_fresnel(camera_pos, world_pos, world_normal), fresnel_factor) * fresnelfade_intensity));
}

// fadecenter_byalpha.fxgraph  @PreLighting
//   e = pow(VC.w, FadeIn); d = dot(normalize(cam - wp), N); a = SS(Center, Steepness)(sat(lerp(1, 1 - d, (1 - e) Scale)) a)
void poeg_fadecenter_byalpha(inout vec4 albedo, float vtx_alpha, vec3 camera_pos, vec3 world_pos,
		vec3 world_normal, float steepness, float center, float fadein_curve, float scale) {
	float e = pow(vtx_alpha, fadein_curve);
	float dv = dot(normalize(camera_pos - world_pos), world_normal);
	float f3 = mix(1.0, 1.0 - dv, (1.0 - e) * scale);
	albedo.a = poe_ss(center, steepness, poe_sat(f3) * albedo.a);
}

// softalphaparticle_prelight.fxgraph  @PreLighting
//   a = Soft(DepthDistance(pos), Distance) a   (as softalphaparticle)
void poeg_softalphaparticle_prelight(inout vec4 albedo, vec3 view_pos, vec2 screen_uv, mat4 inv_proj,
		sampler2D depth_texture, float distance_cm) {
	albedo.a = poe_soft(depth_texture, screen_uv, inv_proj, view_pos, distance_cm) * albedo.a;
}

// emissive_mult_prelight.fxgraph  @PreLighting
//   EM = EM Emissive_Mult
void poeg_emissive_mult_prelight(inout vec3 emissive, float emissive_mult) {
	emissive = emissive * emissive_mult;
}

// alpha_smoothstep_prelight.fxgraph  @PreLighting
//   a = sat(SS(Center, Steepness)(a))
void poeg_alpha_smoothstep_prelight(inout vec4 albedo, float steepness_value, float center_value) {
	albedo.a = poe_sat(poe_ss(center_value, steepness_value, albedo.a));
}

// colorcorrection/rgbmult_albedo_hdr_prelight.fxgraph  @PreLighting
//   rgb = RemapHue(1 deg, .5, .5)(Mult rgb Intensity)   (as rgbmult_albedo_hdr)
// Deviation (lab): Saturation is not read.
void poeg_rgbmult_albedo_hdr_prelight(inout vec4 albedo, vec3 albedo_multiplier, float final_intensity) {
	albedo.rgb = poe_remap_hue(albedo_multiplier * albedo.rgb * final_intensity, 1.0, 0.5, 0.5);
}

// colorcorrection/albedohueshift_fromalpha_prelight.fxgraph  @PreLighting
//   rgb = lerp(rgb, RemapHue(Hue 360, Sat, .5)(rgb), SS(MaskSS)(1 - a))
// Folded CPs: Time Speed / Over Time, Invert Alpha (on: 1 - a), Invert Luminance, Use Luminance.
void poeg_albedohueshift_fromalpha_prelight(inout vec4 albedo, float hue_shift_value, float saturation,
		vec2 alpha_mask_smoothstep) {
	albedo.rgb = mix(albedo.rgb, poe_remap_hue(albedo.rgb, hue_shift_value * 360.0, saturation, 0.5),
			poe_ss(alpha_mask_smoothstep.x, alpha_mask_smoothstep.y, 1.0 - albedo.a));
}

// colorcorrection/vibrance_albedo_prelight.fxgraph  @PreLighting
//   rgb = Vibrance(luma(rgb) Range, Hue) Boost Intensity
void poeg_vibrance_albedo_prelight(inout vec4 albedo, float vibrance_range, vec3 hue, vec3 rgb_channel_boost,
		float intensity) {
	albedo.rgb = poe_vibrance(poe_luma(albedo.rgb) * vibrance_range, hue) * rgb_channel_boost * intensity;
}

// colorcorrection/emissivemulti_fromalpha_prelight.fxgraph  @PreLighting
//   k = SS(MaskSS)(Invert ? 1 - pow(a, Power) : pow(a, Power)); EM = lerp(EM, EM Intensity, k)
void poeg_emissivemulti_fromalpha_prelight(inout vec4 albedo, inout vec3 emissive, float intensity,
		vec2 alpha_mask_smoothstep, float alpha_power, bool invert_alpha) {
	float k = poe_ss(alpha_mask_smoothstep.x, alpha_mask_smoothstep.y,
			invert_alpha ? 1.0 - pow(albedo.a, alpha_power) : pow(albedo.a, alpha_power));
	emissive = mix(emissive, emissive * intensity, k);
}

// addgrittyness_albedo.fxgraph  @PreLighting
//   as addgrittyness_albedo_tex
// Folded CP: Invert Texture (None).
void poeg_addgrittyness_albedo(inout vec4 albedo, vec2 uv, float time, float random_seed, float vtx_alpha,
		vec2 map_smoothstep, vec2 map_tile, vec2 map_scroll, float particle_random_seed_intensity,
		sampler2D gritty_luma_map, bool srgb, float affect_alpha_power, vec2 alpha_value_range,
		vec2 max_min_over_alpha, bool grittyness_by_alpha, bool affect_albedo_alpha, float affect_albedo_power,
		bool affect_albedo_rgb, float final_multiplier) {
	poeg_addgrittyness_albedo_tex(albedo, uv, time, random_seed, vtx_alpha, map_smoothstep, map_tile, map_scroll,
			particle_random_seed_intensity, gritty_luma_map, srgb, affect_alpha_power, alpha_value_range,
			max_min_over_alpha, grittyness_by_alpha, affect_albedo_alpha, affect_albedo_power, affect_albedo_rgb,
			final_multiplier);
}

// postfx/blur_ribbonparticles.fxgraph  @VertexInit, UVSetup, PreLighting
//   off = Axis I VC.w; blur = (Project(wp) - Project(wp + off a)) / .05
// Blur Axis = ribbon tangent at the lab's 0.5 m; Channel to Affect Blur folded.
// blur_offset is the lab's distortion output.
void poeg_blur_ribbonparticles(out vec2 blur_offset, vec4 albedo, vec4 vtx_color, vec3 ribbon_tangent,
		vec3 world_pos, mat4 proj, mat4 view, float blur_intensity) {
	vec3 ax = poe_safe_norm(ribbon_tangent) * 0.5;
	vec3 off = ax * blur_intensity * vtx_color.w;
	vec3 wp2 = world_pos + off * albedo.a;
	blur_offset = (poe_project_world(proj, view, world_pos)
			- poe_project_world(proj, view, wp2)) / 0.05000000074505806;
}

// postfx/blur_sphere2.fxgraph  @PreLighting
//   d1 = sat(DepthDistance .002); d3 = -dot(normalize(wp - cam), N); d5 = (1 - Curve(sat(1 - d3))) I a
//   blur = d1 d5 (Project(wp) - Project(pivot)) 4
// blur_curve stands in for the graph's internal spline (lab uniform, not a CP); pivot_pos stands
// in for Blur_Point_Offset; Non_particle folded.
void poeg_blur_sphere2(out vec2 blur_offset, vec4 albedo, vec3 view_pos, vec2 screen_uv, mat4 inv_proj,
		sampler2D depth_texture, vec3 world_pos, vec3 world_normal, vec3 camera_pos, vec3 pivot_pos, mat4 proj,
		mat4 view, vec4 blur_curve[10], float blur_intensity) {
	float d1 = poe_sat(poe_depth_distance_cm(depth_texture, screen_uv, inv_proj, view_pos) * 0.002);
	float d3 = -dot(normalize(world_pos - camera_pos), normalize(world_normal));
	float d4 = PCURVE(blur_curve, poe_sat(1.0 - d3));
	float d5 = (1.0 - d4) * blur_intensity * albedo.w;
	vec2 d8 = (poe_project_world(proj, view, world_pos)
			- poe_project_world(proj, view, pivot_pos)) * 4.0;
	blur_offset = d1 * d5 * d8;
}

// ---------------------------------------------------------------- PreLighting_Final

// darkentex_prelight.fxgraph  @PreLighting_Final
//   rgb = Scale rgb
void poeg_darkentex_prelight(inout vec4 albedo, float scale) {
	albedo.rgb = scale * albedo.rgb;
}

#endif
