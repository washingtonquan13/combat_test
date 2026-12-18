// STAGING (hydrosphere lab): PoE2 general graphs used by tools/water_lab/hydrosphere/shaders,
// one poeg_* function per .fxgraph, poe_graphs.gdshaderinc convention (slots first, then engine
// inputs, then custom_parameters in .fxgraph file order; CPs left at the graph default in every
// hydro mat are folded into the body and listed as "Folded").
// Lab/reference only. Requires poe_nodes.gdshaderinc first.
//
// Bodies are the lab's maths moved verbatim (the lab output must stay bit-identical); where the
// lab differs from the graph JSON the lab maths is kept and the comment says so (DEVIATION).
// Paths are relative to metadata/effects/graphs/general/.
// Positions are Godot metres unless a name ends in _cm (PoE units).

#ifndef POEG_LAB_HYDROSPHERE
#define POEG_LAB_HYDROSPHERE

// ---------------------------------------------------------------- NODE (for poe_nodes)

// PoE "Power": pow(max(abs(base), 1e-7), exp).
float poe_pow(float b, float e) {
	return pow(max(abs(b), 1e-7), e);
}

// PoE "ScaleUVMaya" with a pivot input: the pivot is in Maya UV space, so real_pivot = (p.x, 1 - p.y).
// (poe_scale_uv_maya in poe_nodes is the fixed-pivot (0, 1) case.)
vec2 poe_scale_uv_maya_pivot(vec2 uv, vec2 scale, vec2 pivot) {
	vec2 rp = vec2(pivot.x, 1.0 - pivot.y);
	return (uv - rp) * scale + rp;
}

// PoE "NormalTexToTbn": xy = (2 x (x, y) - 1) x scale, z = sqrt(max(1 - dot(xy, xy), 0)).
vec3 poe_normal_tex_to_tbn(float x, float y, float scale) {
	vec2 xy = (2.0 * vec2(x, y) - 1.0) * scale;
	return vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0)));
}

// PoE "CombineTbnNormals": xy = n1.xy x s1 + n2.xy x s2, z rebuilt as in NormalTexToTbn.
vec3 poe_combine_tbn_normals(vec3 n1, vec3 n2, float s1, float s2) {
	vec2 xy = n1.xy * s1 + n2.xy * s2;
	return vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0)));
}

// ---------------------------------------------------------------- WorldTransform

// heightterrainproject.fxgraph  @WorldTransform, Texturing_Calc
//   world_pos = lerp(TerrainHeightMap(pos) + FitRange(Offset; 0..1 -> 0..-1) cm, pos, walkability spline)
// Lab: no colliders -> lerp alpha 0 (projected point); terrain height is the flat floor height.
// `offset_m` is Offset already converted: the scalar FitRange(Offset) cm added to every PoE axis,
// mapped to Godot metres (PoE z is height, negative up), e.g. Offset 1 -> (-0.01, 0.01, -0.01).
// Folded: Map Resolution, Walkability Fade, Walkability Fade Distance.
void poeg_heightterrainproject(inout vec3 world_pos, float terrain_height, vec3 offset_m) {
	world_pos = vec3(world_pos.x, terrain_height, world_pos.z) + offset_m;
}

// projectiveuvs.fxgraph  @WorldTransform
//   uv = scale x world_pos.xy (PoE cm). INFERRED: PoE world xy -> Godot xz.
void poeg_projectiveuvs(out vec2 uv, vec2 world_xy_cm, float scale) {
	uv = scale * world_xy_cm;
}

// vertexoperations/vtx_displacementfield.fxgraph  @WorldTransform
//   fuv = world.xy (cm) / (freq x 1000) + (seed - 0.5) x 2 x 100;
//   offset = (2 x flowmap(fuv).rgb - 1) x turbulence x 100 (cm), mapped PoE -> Godot (poe_p2g, x0.01).
// Folded: 03. Turbulence Speed, 01. Flowmap Scrolling (unset = 0), 04. Alpha Power, 05. Invert Alpha Value,
// - Turbulence By Alpha (off). `world_offset` is returned so the caller can move its view-space VERTEX.
void poeg_vtx_displacementfield(inout vec3 world_pos, out vec3 world_offset, float random_seed,
		sampler2D flowmap, float flowmap_frequency, vec3 xyz_turbulence_intensity) {
	vec2 poe_xy = world_pos.xz * 100.0;
	vec2 fuv = poe_xy / (flowmap_frequency * 1000.0) + (random_seed - 0.5) * 2.0 * 100.0;
	vec3 fd = (2.0 * textureLod(flowmap, fuv, 0.0).rgb - 1.0) * xyz_turbulence_intensity * 100.0;
	world_offset = poe_p2g(fd);
	world_pos += world_offset;
}

// ---------------------------------------------------------------- UVSetup

// uvs/uv_ctrls.fxgraph  @UVSetup
//   uv = ScaleUVMaya(uv, FitRange(p.xy; 0..1 -> 1..2), Pivot Fix) + p.zw
void poeg_uv_ctrls(inout vec2 uv, vec4 scale_move_uv, vec2 pivot_fix) {
	vec2 sc = vec2(poe_fit(scale_move_uv.x, 0.0, 1.0, 1.0, 2.0), poe_fit(scale_move_uv.y, 0.0, 1.0, 1.0, 2.0));
	uv = poe_scale_uv_maya_pivot(uv, sc, pivot_fix) + scale_move_uv.zw;
}

// uvs/scroll_uvs.fxgraph  @VertexInit, UVSetup
//   uv += time x speed. Folded: Scroll Over: time (default), Over Alpha - Power.
void poeg_scroll_uvs(inout vec2 uv, float time, vec2 scrolling_speed) {
	uv += time * scrolling_speed;
}

// muddle.fxgraph  @UVSetup
//   uv += (sin(u x freq + speed.x x t), cos(v x freq + speed.y x t)) x intensity / max(1e-7, freq)
// muddle_params = Muddle (uv_scale.xy = speed, frequency, intensity).
void poeg_muddle(inout vec2 uv, float time, vec4 muddle_params) {
	uv = poe_muddle(uv, muddle_params.z, muddle_params.xy, muddle_params.w, time);
}

// muddletex.fxgraph  @UVSetup
//   uv += (tex(uv x freq + t x scroll + variance).rg - 0.5) x intensity. INFERRED: unlinked variance 0, linear tex.
// muddletex_params = MuddleTex (frequency, scroll.xy, intensity).
void poeg_muddletex(inout vec2 uv, float time, sampler2D muddle_texture, vec4 muddletex_params) {
	uv = poe_muddletex(muddle_texture, false, uv, muddletex_params.x, muddletex_params.yz, muddletex_params.w, 0.0, time);
}

// muddletex2.fxgraph  @UVSetup
//   uv += (tex(uv x f1 + t x s1).rg - 0.5) x i1 + (tex(uv x f2 + t x s2).rg - 0.5) x i2
// MuddleTex2 = params1, params2, each (frequency, scroll.xy, intensity).
void poeg_muddletex2(inout vec2 uv, float time, sampler2D muddle_texture, vec4 muddletex2_params1, vec4 muddletex2_params2) {
	vec2 m1 = texture(muddle_texture, uv * muddletex2_params1.x + time * muddletex2_params1.yz).rg;
	vec2 m2 = texture(muddle_texture, uv * muddletex2_params2.x + time * muddletex2_params2.yz).rg;
	uv = uv + (m1 - 0.5) * muddletex2_params1.w + (m2 - 0.5) * muddletex2_params2.w;
}

// uvs/muddletex_byalpha.fxgraph  @VertexInit, UVSetup
//   k = FitRange(sat(FitRange(Power(sat(a), curve); alpha_range -> 0..1)); 0..1 -> values_over_range)
//   uv += (flow.SampleLod(uv x freq + scroll x t, 0).xy - 0.5) x k x u_v_intensity
// Folded: - Sample from Vertex UV off, - Random UV Per Particle off, 00. Mip Level 0.
// DEVIATION (lab): the inner FitRange uses 0..1 directly; alpha_range is the graph default (0, 1) in every hydro mat
// and is applied here as the lab did (constant 0..1).
void poeg_muddletex_byalpha(inout vec2 uv, float time, float vertex_alpha, sampler2D flow_map, vec3 scroll_xy_frequency,
		float alpha_power_curve, vec2 alpha_values_over_range, vec2 u_v_intensity) {
	float p = clamp(poe_fit(poe_pow(clamp(vertex_alpha, 0.0, 1.0), alpha_power_curve), 0.0, 1.0, 0.0, 1.0), 0.0, 1.0);
	float k = poe_fit(p, 0.0, 1.0, alpha_values_over_range.x, alpha_values_over_range.y);
	uv = uv + (textureLod(flow_map, uv * scroll_xy_frequency.z + scroll_xy_frequency.xy * time, 0.0).xy - 0.5) * k * u_v_intensity;
}

// uvs/collapse_uvs.fxgraph  @UVSetup part (the graph also runs at VertexInit and Texturing_Init)
//   r = length(uv - 0.5); w = sat(SS(1, 0.725)(sat(1 x (1 - r))));
//   s = FitRange(vc.a; 0..1 -> Values Over Alpha) x Collapse Bias 1;
//   uv = ScaleUVMaya(lerp(uv, ScaleUVMaya(uv, s, (0.5, 0.5)), w), Offset Scale, (0.5, 0.5))
// Folded: 00. Alpha Range (0, 1), - Saturate Alpha Range off, - Use Constant Intensity off, - Collapse Bias 1,
// 03. Collapse Field (1, 0.725). INFERRED: Length3 of a float2 pads z with 0 (2D length).
void poeg_collapse_uvs_uvsetup(inout vec2 uv, float vertex_alpha, vec2 values_over_alpha, float offset_scale) {
	float w = clamp(poe_ss(1.0, 0.725, clamp(1.0 * (1.0 - length(uv - 0.5)), 0.0, 1.0)), 0.0, 1.0);
	float s = poe_fit(vertex_alpha, 0.0, 1.0, values_over_alpha.x, values_over_alpha.y) * 1.0;
	vec2 l = mix(uv, poe_scale_uv_maya_pivot(uv, vec2(s), vec2(0.5)), w);
	uv = poe_scale_uv_maya_pivot(l, vec2(offset_scale), vec2(0.5));
}

// ---------------------------------------------------------------- Texturing_Init

// basiccolour.fxgraph  @VertexInit, Texturing_Init
//   albedo = base_color_texture(uv) x vertex colour. Folded: specular_exponent (no maths on the lab path).
void poeg_basiccolour(out vec4 albedo, vec2 uv, vec4 vertex_color, sampler2D base_color_texture) {
	albedo = texture(base_color_texture, uv) * vertex_color;
}

// uvs/collapse_uvs.fxgraph  @Texturing_Init part (alpha untouched)
//   rgb = lerp(0, Power(Luminance(rgb), clamp(FitRange(Offset Scale; 0..1 -> 1.25..1), 1, 1.25)),
//              sat(SS(0.625, 0.935)(1 - length(vertex_uv - 0.5))))
// `vertex_uv` = the UV that entered the UVSetup part (pre-collapse). Folded: 04. Masking Smoothstep (0.625, 0.935).
void poeg_collapse_uvs_texturing_init(inout vec4 albedo, vec2 vertex_uv, float offset_scale) {
	float field = 1.0 - length(vertex_uv - 0.5);
	float e = clamp(poe_fit(offset_scale, 0.0, 1.0, 1.25, 1.0), 1.0, 1.25);
	float m = clamp(poe_ss(0.625, 0.935, field), 0.0, 1.0);
	albedo.rgb = mix(vec3(0.0), vec3(poe_pow(poe_luma(albedo.rgb), e)), m);
}

// alphaoperations/mask_albedoluminance.fxgraph  @VertexInit, Texturing_Init
//   centre = FitRange(vc.a; ranges.xy -> ranges.zw) (Center Curve By Alpha);
//   a *= sat(Power(SS(centre, smoothstep.y)(Luminance(rgb)), power))
// Folded: - Center Curve By Alpha on (every hydro use), By Alpha Saturated off, Use Inverted Luminance off,
// 02. Add / 03. Subtract off. luminance_smoothstep.x is replaced by the by-alpha centre.
void poeg_mask_albedoluminance(inout vec4 albedo, float vertex_alpha, vec2 luminance_smoothstep, vec4 center_curve_ranges,
		float albedo_luminance_power) {
	float centre = poe_fit(vertex_alpha, center_curve_ranges.x, center_curve_ranges.y, center_curve_ranges.z, center_curve_ranges.w);
	albedo.a *= clamp(poe_pow(poe_ss(centre, luminance_smoothstep.y, poe_luma(albedo.rgb)), albedo_luminance_power), 0.0, 1.0);
}

// alphaoperations/mask_lumatex.fxgraph  @VertexInit, UVSetup, Texturing_Init
//   luv = uv x tile + t x scroll; luv = MuddleTex(luv + seed offset; muddle); a *= sat(Power(Luminance(luma(luv).rgb), power))
// `uv` is the caller's choice per "00. Original UV or Vertex Local UV" / "00. World Space UV".
// muddle_tex = 05. Muddle Tex (frequency, scroll.xy, intensity). INFERRED: unlinked variance 0, linear tex.
// Lab: a muddle intensity of 0 (node default) skips the muddle (identity). Folded: 06. Add / 07. Subtract off.
// `random_seed_offset` = (seed) x Particle Random Seed Intensity, already multiplied.
void poeg_mask_lumatex(inout vec4 albedo, vec2 uv, float time, sampler2D luma_texture, vec2 luma_texture_tile,
		vec2 luma_texture_scroll, sampler2D muddle_texture, vec4 muddle_tex, float random_seed_offset, float luma_texture_power) {
	vec2 luv = uv * luma_texture_tile + time * luma_texture_scroll;
	if (muddle_tex.w != 0.0) {
		luv = poe_muddletex(muddle_texture, false, luv + random_seed_offset, muddle_tex.x, muddle_tex.yz, muddle_tex.w, 0.0, time);
	}
	albedo.a *= clamp(poe_pow(poe_luma(texture(luma_texture, luv).rgb), luma_texture_power), 0.0, 1.0);
}

// alphaoperations/mask_radial.fxgraph  @VertexInit, Texturing_Init
//   ground projection: in = sin(0.01 x freq / ModelOrigin.scale x length((world - origin).xy (cm) + 100 x move.xy));
//   a *= SS(centre, steepness)(in). No remap, no clamp.
// Only the "00. Use Ground Projection" on path is implemented (the only hydro use). PoE ground plane xy -> Godot xz.
// Folded: Time Speed/Power/Inverse/Start & End, Radius By Time, Reverse Mask, Add, Subtract (off).
void poeg_mask_radial(inout vec4 albedo, vec2 world_xz, vec2 model_origin_xz, float model_scale,
		vec2 radial_mask_center_steepness, float radial_frequency, vec3 move_mask) {
	float dist_cm = length((world_xz - model_origin_xz) * 100.0 + 100.0 * move_mask.xy);
	float rad_in = sin(0.01 * radial_frequency / model_scale * dist_cm);
	albedo.a *= poe_ss(radial_mask_center_steepness.x, radial_mask_center_steepness.y, rad_in);
}

// ---------------------------------------------------------------- Texturing

// shimmer.fxgraph  @Texturing
//   m = RGBToTbn(albedo.xy) x albedo.w = (2 x albedo.xy - 1) x albedo.w, written to the shimmer buffer.
// DEVIATION (lab): the graph splits m into albedo.xy = max(m, 0), albedo.zw = max(-m, 0); the lab keeps the signed
// offset and returns it (the lab has no shimmer buffer; the caller shifts its screen read by it).
void poeg_shimmer(vec4 albedo, out vec2 shimmer) {
	shimmer = (2.0 * albedo.xy - 1.0) * albedo.w;
}

// uvs/vtx_v_mask.fxgraph  @VertexInit, Texturing
//   y = (|V| + move) x scale; a *= SS(c, s)((y x (1 - y)) x 4)
// Folded: - RadiusToPolar Mask, 04. Invert Mask, Add/Subtract/Modulate Mask off (05. Modulation Bias unused).
// `lab_saturate` = the trail lab's form: NOT IN SOURCE sat() around the SmoothStep, with (4 x y) x (1 - y).
void poeg_vtx_v_mask(inout vec4 albedo, vec2 vertex_uv, vec2 mask_smoothstep, float v_mask_move, float v_mask_scale,
		bool lab_saturate) {
	float y = (abs(vertex_uv.y) + v_mask_move) * v_mask_scale;
	if (lab_saturate) {
		albedo.a *= clamp(poe_ss(mask_smoothstep.x, mask_smoothstep.y, 4.0 * y * (1.0 - y)), 0.0, 1.0);
	} else {
		albedo.a *= poe_ss(mask_smoothstep.x, mask_smoothstep.y, 4.0 * (y * (1.0 - y)));
	}
}

// colorcorrection/rgbmult_albedo_hdr.fxgraph  @Texturing  (02. Saturation at its default 0)
//   rgb = RemapHueInput(tint x rgb x FinalIntensity, hue 1, sat FitRange(0; 0..1 -> 0.5..1) = 0.5, bright 0.5)
// RemapHueHelper: angle = hue / 180 x 3.1425 (PoE's pi), Rodrigues turn about the grey axis, + (2 x bright - 1),
// lerp(Rec.601 luma, c, 2 x sat). `albedo_multiplier` is the mat's sRGB-flagged value.
// Lab form kept verbatim (saturation default folded as literals); see poeg_rgbmult_albedo_hdr_sat for the CP form.
void poeg_rgbmult_albedo_hdr(inout vec4 albedo, vec3 albedo_multiplier, float final_intensity) {
	vec3 c = poe_srgb(albedo_multiplier) * albedo.rgb * final_intensity;
	float ang = (1.0 / 180.0) * 3.1425;
	vec3 k = vec3(0.57735);
	float ca = cos(ang);
	vec3 h = c * ca + cross(k, c) * sin(ang) + k * dot(k, c) * (1.0 - ca);
	vec3 b = h + (0.5 * 2.0 - 1.0);
	float i = dot(b, vec3(0.299, 0.587, 0.114));
	albedo.rgb = mix(vec3(i), b, 0.5 * 2.0);
}

// colorcorrection/rgbmult_albedo_hdr.fxgraph  @Texturing  (with "02. Saturation" set)
//   rgb = RemapHueInput(tint x rgb x FinalIntensity, hue 1, sat FitRange(clamp(Saturation, -1, 1); 0..1 -> 0.5..1), 0.5)
// Variant of the same graph: the lab used poe_remap_hue for the saturation case, kept as a separate body.
void poeg_rgbmult_albedo_hdr_sat(inout vec4 albedo, float saturation, vec3 albedo_multiplier, float final_intensity) {
	vec3 c = poe_srgb(albedo_multiplier) * albedo.rgb * final_intensity;
	albedo.rgb = poe_remap_hue(c, 1.0, poe_fit(clamp(saturation, -1.0, 1.0), 0.0, 1.0, 0.5, 1.0), 0.5);
}

// col_remap.fxgraph  @UVSetup, Texturing
//   L = Luminance(rgb); col = lerp(mid, shadow, SS(0.45, 0.25)(FitRange(L; shadow_range..midtone_range -> 1..0)));
//   rgb = lerp(col, highlight, SS(1.06, 0.17)(FitRange(L; highlight_range..1 -> 0..1))). FitRange not saturated.
// The SmoothStep constants are hard-coded in the graph. Folded: grayScaleImage / importTexture (off: input = L).
void poeg_col_remap(inout vec4 albedo, vec3 midtone_color, vec3 shadow_color, float shadow_range, float midtone_range,
		vec3 highlight_color, float highlight_range) {
	float lum = poe_luma(albedo.rgb);
	vec3 col = mix(midtone_color, shadow_color, poe_ss(0.45, 0.25, poe_fit(lum, shadow_range, midtone_range, 1.0, 0.0)));
	albedo.rgb = mix(col, highlight_color, poe_ss(1.06, 0.17, poe_fit(lum, highlight_range, 1.0, 0.0, 1.0)));
}

// softalphaparticle.fxgraph  @Texturing
//   a *= sat(SS(c, s)(DepthDistance / Distance)). The caller computes DepthDistance (metres) and discards when < 0.
// `fade_distance` = Distance in metres (PoE cm x 0.01; default 20 cm = 0.2).
void poeg_softalphaparticle(inout vec4 albedo, float depth_distance, vec2 distance_center_steepness, float fade_distance) {
	albedo.a *= clamp(poe_ss(distance_center_steepness.x, distance_center_steepness.y, depth_distance / fade_distance), 0.0, 1.0);
}

// darkentex.fxgraph  @Texturing
//   rgb = scale x rgb
void poeg_darkentex(inout vec4 albedo, float scale) {
	albedo.rgb *= scale;
}

// ---------------------------------------------------------------- Texturing_Final

// alphaoperations/mask_inputchannel.fxgraph  @VertexInit, Texturing_Final
//   a *= sat(Power(SS(c, s)(Luminance(rgb)), power))
// Folded: - Center Curve By Alpha, - Mask From AO, - Invert Channel Mask, 02. Add, 03. Subtract (off).
void poeg_mask_inputchannel(inout vec4 albedo, vec2 luminance_smoothstep, float albedo_luminance_power) {
	albedo.a *= clamp(poe_pow(poe_ss(luminance_smoothstep.x, luminance_smoothstep.y, poe_luma(albedo.rgb)), albedo_luminance_power), 0.0, 1.0);
}

// normaldetail_tex.fxgraph  @UVSetup, Texturing_Final
//   d = normal_tex(uv x tiling + scroll x t); tbn = CombineTbnNormals(tbn, NormalTexToTbn(d.x, d.y), scales.x, scales.y)
// Folded: Normal_Tex_Flip_G false.
void poeg_normaldetail_tex(inout vec3 tbn_normal, vec2 uv, float time, vec2 texture_tiling, vec2 texture_scroll,
		sampler2D normal_tex, vec2 normal_scales) {
	vec4 dn = texture(normal_tex, uv * texture_tiling + texture_scroll * time);
	tbn_normal = poe_combine_tbn_normals(tbn_normal, poe_normal_tex_to_tbn(dn.x, dn.y, 1.0), normal_scales.x, normal_scales.y);
}

// ---------------------------------------------------------------- PreLighting

// addgrittyness_albedo.fxgraph  @VertexInit, UVSetup, PreLighting
//   base = map_in_world_space ? world.xy (cm) x 0.001 : uv;  g = SS(c, s)(Luminance(map(base x tile + t x scroll).rgb));
//   rgb = rgb x sat(Power(g, affect_albedo_power)) x final;  if affect_albedo_alpha: a *= sat(Power(g, alpha_power))
// Folded: - Use Vertex UV off, - Particle Random Seed Intensity 0, - Invert Texture off, 10. Grittyness by Alpha off
// (11/12 unused), 06. Affect Albedo RGB on.
// `lab_saturate`: DEVIATION (lab) sat(g) after the SmoothStep; the graph has no saturate there.
void poeg_addgrittyness_albedo(inout vec4 albedo, vec2 uv, vec2 world_xy_cm, float time, vec2 map_smoothstep,
		bool map_in_world_space, vec2 map_tile, vec2 map_scroll, sampler2D gritty_luma_map, float affect_alpha_power,
		bool affect_albedo_alpha, float affect_albedo_power, float final_multiplier, bool lab_saturate) {
	vec2 base = map_in_world_space ? world_xy_cm * 0.001 : uv;
	float g = poe_ss(map_smoothstep.x, map_smoothstep.y, poe_luma(texture(gritty_luma_map, base * map_tile + time * map_scroll).rgb));
	if (lab_saturate) {
		g = clamp(g, 0.0, 1.0);
	}
	albedo.rgb = albedo.rgb * clamp(poe_pow(g, affect_albedo_power), 0.0, 1.0) * final_multiplier;
	if (affect_albedo_alpha) {
		albedo.a *= clamp(poe_pow(g, affect_alpha_power), 0.0, 1.0);
	}
}

// colorcorrection/albedomulti_tex.fxgraph  @PreLighting
//   tuv = MuddleTex(uv x tile.xy + tile.zw x t; freq, scroll (= -tile.zw when Muddle Scroll from Texture Scroll), intensity);
//   sel = intensity x Luma.SampleLod(tuv, 0).x; rgb = lerp(rgb, rgb x cm.rgb x cm.w, SS(c, s)(sel))
// muddle_frequency_intensity_scroll = (frequency, intensity, scroll.xy). color_multi is sRGB-flagged (rgb only).
// INFERRED: unlinked muddle variance 0. Folded: 01. Mip Level 0, OneMinus MaskTex off, 09. Alpha Mask off,
// 11. Multi Tex By Alpha off (12-14 unused), - Add to Emissive off.
void poeg_albedomulti_tex(inout vec4 albedo, vec2 uv, float time, vec4 color_multi, vec2 texture_smoothstep,
		sampler2D luma_tex, vec4 tile_scroll, vec4 muddle_frequency_intensity_scroll, bool muddle_scroll_from_texture_scroll,
		sampler2D muddle_texture, float texture_intensity) {
	vec2 tuv = uv * tile_scroll.xy + tile_scroll.zw * time;
	vec2 mscroll = muddle_scroll_from_texture_scroll ? -tile_scroll.zw : muddle_frequency_intensity_scroll.zw;
	tuv = poe_muddletex(muddle_texture, false, tuv, muddle_frequency_intensity_scroll.x, mscroll, muddle_frequency_intensity_scroll.y, 0.0, time);
	float sel = texture_intensity * textureLod(luma_tex, tuv, 0.0).x;
	float am = poe_ss(texture_smoothstep.x, texture_smoothstep.y, sel);
	vec4 cm = vec4(poe_srgb(color_multi.rgb), color_multi.w);
	albedo.rgb = mix(albedo.rgb, albedo.rgb * cm.xyz * cm.w, am);
}

// colorcorrection/albedoadd_tex.fxgraph  @VertexInit, UVSetup, PreLighting
//   tuv = MuddleTex(uv x tile.xy + tile.zw x t; freq, scroll (= -tile.zw when from texture scroll), intensity);
//   sel = intensity x Luma.SampleLod(tuv, 0).x;  [alpha mask: sel = lerp(0, sel, SS(ams)(1 - a))]
//   A = SS(c, s)(sel) x [sat(FitRange(sat(Power(vc.a, alpha_power)); alpha_range -> values_over_range)) when by alpha]
//   rgb = lerp(rgb, (rgb + cm.rgb) x cm.w, A)
// muddle_frequency_intensity_scroll = (frequency, intensity, scroll.xy). color_multi is sRGB-flagged (rgb only).
// INFERRED: unlinked muddle variance 0. Folded: - Use Vertex UV, - Use World UV, - Texture Random Offset off,
// 01. Mip Level 0, - Add to Emissive off.
// Split form (Godot: one sampler parameter may not see textures with different filter/repeat/hint
// settings across calls, so a material using this graph twice with differently-hinted Luma textures
// samples outside): poeg_albedoadd_tex_uv gives the Luma sample UV, the caller samples
// textureLod(luma, tuv, 0).x, and poeg_albedoadd_tex_apply does the rest.
vec2 poeg_albedoadd_tex_uv(vec2 uv, float time, vec4 tile_scroll, vec4 muddle_frequency_intensity_scroll,
		bool muddle_scroll_from_texture_scroll, sampler2D muddle_texture) {
	vec2 tuv = uv * tile_scroll.xy + tile_scroll.zw * time;
	vec2 mscroll = muddle_scroll_from_texture_scroll ? -tile_scroll.zw : muddle_frequency_intensity_scroll.zw;
	return poe_muddletex(muddle_texture, false, tuv, muddle_frequency_intensity_scroll.x, mscroll, muddle_frequency_intensity_scroll.y, 0.0, time);
}
void poeg_albedoadd_tex_apply(inout vec4 albedo, float luma_sample, float vertex_alpha, vec4 color_multi,
		vec2 texture_smoothstep, float texture_intensity, vec2 alpha_mask_smoothstep, bool alpha_mask,
		float alpha_power, vec2 alpha_range, vec2 alpha_values_over_range, bool add_tex_by_alpha) {
	float sel = texture_intensity * luma_sample;
	if (alpha_mask) {
		sel = mix(0.0, sel, poe_ss(alpha_mask_smoothstep.x, alpha_mask_smoothstep.y, 1.0 - albedo.a));
	}
	float by_a = 1.0;
	if (add_tex_by_alpha) {
		by_a = clamp(poe_fit(clamp(poe_pow(vertex_alpha, alpha_power), 0.0, 1.0), alpha_range.x, alpha_range.y,
				alpha_values_over_range.x, alpha_values_over_range.y), 0.0, 1.0);
	}
	float am = poe_ss(texture_smoothstep.x, texture_smoothstep.y, sel) * by_a;
	vec4 cm = vec4(poe_srgb(color_multi.rgb), color_multi.w);
	albedo.rgb = mix(albedo.rgb, (albedo.rgb + cm.xyz) * cm.w, am);
}
void poeg_albedoadd_tex(inout vec4 albedo, vec2 uv, float time, float vertex_alpha, vec4 color_multi,
		vec2 texture_smoothstep, sampler2D luma_tex, vec4 tile_scroll, vec4 muddle_frequency_intensity_scroll,
		bool muddle_scroll_from_texture_scroll, sampler2D muddle_texture, float texture_intensity,
		vec2 alpha_mask_smoothstep, bool alpha_mask, float alpha_power, vec2 alpha_range, vec2 alpha_values_over_range,
		bool add_tex_by_alpha) {
	vec2 tuv = poeg_albedoadd_tex_uv(uv, time, tile_scroll, muddle_frequency_intensity_scroll,
			muddle_scroll_from_texture_scroll, muddle_texture);
	poeg_albedoadd_tex_apply(albedo, textureLod(luma_tex, tuv, 0.0).x, vertex_alpha, color_multi, texture_smoothstep,
			texture_intensity, alpha_mask_smoothstep, alpha_mask, alpha_power, alpha_range, alpha_values_over_range,
			add_tex_by_alpha);
}

// fresnel_emissive_multi.fxgraph  @PreLighting
//   F = clamp(pow(sat(1 - dot(v, n)), 5), 1e-5, 1 - 1e-5); emissive *= SS(c, s)(1 - F^exponent)
// v = normalize(camera - pos). Folded: 07. Final Intensity 1, 03. Inverse Fresnel Factor 1, 04. Use Time 0
// (05/06 unused).
void poeg_fresnel_emissive_multi(inout vec3 emissive, vec3 world_normal, vec3 view_dir, vec2 fresnel_center_steepness,
		float fresnel_exponent) {
	float f = clamp(pow(clamp(1.0 - dot(view_dir, world_normal), 0.0, 1.0), 5.0), 1e-5, 1.0 - 1e-5);
	emissive = emissive * poe_ss(fresnel_center_steepness.x, fresnel_center_steepness.y, 1.0 - pow(f, fresnel_exponent));
}

// ---------------------------------------------------------------- PreLighting_Final

// alphaoperations/alphafade_bias.fxgraph  @VertexInit, PreLighting_Final
//   a = SS(sat(FitRange(vc.a; alpha_range -> values_over_range)), threshold)(a)
void poeg_alphafade_bias(inout vec4 albedo, float vertex_alpha, vec2 alpha_range, vec2 values_over_range, float threshold) {
	albedo.a = poe_ss(clamp(poe_fit(vertex_alpha, alpha_range.x, alpha_range.y, values_over_range.x, values_over_range.y), 0.0, 1.0), threshold, albedo.a);
}

// colorcorrection/hueshift_master.fxgraph  @PreLighting_Final  (albedo channel)
//   rgb = RemapHue(hue x 360, FitRange(clamp(sat, -1, 1); 0..1 -> 0.5..1), 0.5)
// Folded: specular / emissive / subsurface hue 0 and saturation 0 (identity on those slots; not computed).
void poeg_hueshift_master(inout vec4 albedo, float saturation_albedo, float hue_shift_albedo) {
	albedo.rgb = poe_remap_hue(albedo.rgb, hue_shift_albedo * 360.0, poe_fit(clamp(saturation_albedo, -1.0, 1.0), 0.0, 1.0, 0.5, 1.0), 0.5);
}

// ---------------------------------------------------------------- PixelOutput_Calc

// zbias.fxgraph  @UVSetup, PixelOutput_Calc
//   pos += normalize(camera - pos) x 100 x DepthChange (cm), written to the depth.
// Lab: works in view space (camera at the origin); `depth_change` in metres (= DepthChange). NOT IN SOURCE: the
// step is capped short of the camera (poe_zbias_pos). `view_pos` is moved; the caller keeps its VERTEX.
void poeg_zbias(inout vec3 view_pos, out float custom_depth, mat4 projection, float depth_change) {
	view_pos = poe_zbias_pos(view_pos, depth_change);
	custom_depth = poe_depth(projection, view_pos);
}

#endif
