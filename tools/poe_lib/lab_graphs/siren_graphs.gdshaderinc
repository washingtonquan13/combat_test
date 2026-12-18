// STAGING (siren_orb lab): PoE2 graphs used by tools/water_lab/siren_orb render shaders
// (siren_additive, siren_distort, siren_ground, siren_ring, siren_water.gdshaderinc),
// one poeg_* function per .fxgraph, poe_graphs.gdshaderinc convention (slots first as
// inout, then engine inputs, then custom_parameters in .fxgraph file order).
// Lab/reference only. Requires poe_nodes.gdshaderinc and siren_common.gdshaderinc first
// (siren_field_splash, siren_grad_to_normal, siren_fresnel_fade, siren_scene_depth,
// siren_noise3 are called from here).
//
// Bodies are the lab's maths moved verbatim (the lab output must stay bit-identical);
// where the lab differs from the graph JSON the lab maths is kept and the comment says so.
// Where one graph is used with two bit-different lab forms, the second form is a
// suffixed variant (_rodrigues, _nohue, _static, _emissive) of the same graph.
// Paths are relative to metadata/effects/graphs/general/.
// Positions are Godot metres (view space unless a comment says otherwise).
// No screen derivatives in here: callers take dFdx / dFdy and pass them in.

#ifndef POEG_LAB_SIREN
#define POEG_LAB_SIREN

// ---------------------------------------------------------------- NODE (for poe_nodes)

// NODE (for poe_nodes): RemapHueHelper as RGBMult_*_HDR drives it at its defaults (hue
// 1 deg, saturation x2 = 1, brightness 0): Rodrigues rotation about the grey axis with
// PoE's pi 3.1425. Not poe_remap_hue: the angle is formed as 3.1425 / 180 and the
// identity lerp / brightness add are skipped, so the bits differ.
vec3 poe_rgbmult_hue1(vec3 c) {
	float ang = 3.1425 / 180.0;
	vec3 k = vec3(0.57735);
	float ca = cos(ang);
	return c * ca + cross(k, c) * sin(ang) + k * dot(k, c) * (1.0 - ca);
}

// NODE (for poe_nodes): SampleFlipbookOnce2 (effects.ffx flipbook_uvs) as
// FlipbookRandomPick uses it, 2x2 sheet: frame = trunc(seed x 4) (whole frame, no blend),
// uv = frac(uv) / 2 + cell, explicit gradients (gx, gy = derivatives of uv / 2: no seam).
vec4 poe_flipbook_pick2x2(sampler2D tex, vec2 uv, float seed, vec2 gx, vec2 gy) {
	float fi = clamp(floor(seed * 4.0), 0.0, 3.0);
	vec2 off = vec2(fract((fi + 0.5) / 2.0) - 0.25, floor((fi + 0.5) / 2.0) / 2.0);
	return textureGrad(tex, fract(uv) * 0.5 + off, gx, gy);
}

// ---------------------------------------------------------------- VertexInit / LocalTransform

// vertexoperations/utility/fx_cyl_ctrls.fxgraph  @VertexInit, LocalTransform
//   h = |pos.y|; v = (h, 1 - h) x MaskInt; mask = sat(sum(v + MaskMove));
//   xz = lerp(xz, (1 + RHS.x) lerp(ind, ind x Bottom, v.y) xz, mask), ind = 1 + Individual;
//   y *= 1 + RHS.y.
// Deviations: the normal fix-up (inverse scale on the normal, lerped by mask) is lab-only
// (the graph has no normal output); "- Enable Mask for Height Scale" is not implemented.
void poeg_fx_cyl_ctrls(inout vec3 vtx_pos, inout vec3 vtx_normal, vec2 radius_and_height_scale,
		vec2 individual_multiplier, vec2 bottom_multiplier, vec2 top_bottom_mask_intensity,
		vec2 top_bottom_mask_move) {
	float hn = abs(vtx_pos.y);
	vec2 vv = vec2(hn, 1.0 - hn) * top_bottom_mask_intensity;
	vec2 mm = vv + top_bottom_mask_move;
	float mk = clamp(mm.x + mm.y, 0.0, 1.0);
	vec2 ind = vec2(1.0) + individual_multiplier;
	vec2 sc = (1.0 + radius_and_height_scale.x) * mix(ind, ind * bottom_multiplier, vv.y);
	vtx_pos.xz = mix(vtx_pos.xz, vtx_pos.xz * sc, mk);
	vtx_pos.y *= 1.0 + radius_and_height_scale.y;
	vec3 ns = vec3(1.0 / max(sc.x, 1e-3), 1.0 / max(1.0 + radius_and_height_scale.y, 1e-3), 1.0 / max(sc.y, 1e-3));
	vtx_normal = normalize(mix(vtx_normal, vtx_normal * ns, mk));
}

// vertexoperations/vtx_posrotoffset.fxgraph  @LocalTransform
//   pos = Rotate(pos, Rotation Offset) + Translation Offset
// Deviation: rotation offsets not taken (0 in every siren mat); the translation is one
// vec3 (local metres) in place of the three Translation Offset X / Y / Z CPs.
void poeg_vtx_posrotoffset(inout vec3 vtx_pos, vec3 translation_offset) {
	vtx_pos = vtx_pos + translation_offset;
}

// muddlepos.fxgraph  @LocalTransform
//   s = sin(world_cm x freq + T x speed); pos += lerp(s, (s.x + s.y + s.z) N, align) x intensity
// MuddlePos CP (Muddle3) packed as (freq, speed, intensity cm, align). The offset is
// computed in world cm and brought back to local metres (x 0.01, inverse model).
void poeg_muddlepos(inout vec3 vtx_pos, vec3 vtx_normal, mat4 model, mat3 model_inv, float t, vec4 muddle3) {
	vec3 wcm = (model * vec4(vtx_pos, 1.0)).xyz * 100.0;
	vec3 sn = sin(wcm * muddle3.x + t * muddle3.y);
	vec3 wn = normalize(mat3(model) * vtx_normal);
	vec3 off = mix(sn, (sn.x + sn.y + sn.z) * wn, muddle3.w) * muddle3.z * 0.01;
	vtx_pos += model_inv * off;
}

// vertexoperations/utility/vtx_meshparticlerampscale.fxgraph  @LocalTransform, WorldTransform
//   r = SS(0.5, 0.5)(1 - V); pos *= (lerp(Xmin, Xmax, r), lerp(Ymin, Ymax, r), lerp(Zmin, Zmax, r))
// Deviation: CPs hardcoded at the tailsplash_02 values (V mask, inverted, SS (0.5, 0.5),
// X (0, 1), Y (0.5, 1), Z (1, 1) with Z written as 1.0); no ground lock.
void poeg_vtx_meshparticlerampscale(inout vec3 vtx_pos, vec2 vtx_uv) {
	float r = poe_ss(0.5, 0.5, 1.0 - vtx_uv.y);
	vtx_pos *= vec3(mix(0.0, 1.0, r), mix(0.5, 1.0, r), 1.0);
}

// ---------------------------------------------------------------- WorldTransform (UV)

// scalemoveuv.fxgraph  @WorldTransform
//   uv = uv x UV_tiling + UV_move x T
// (evaluated per pixel in the lab)
void poeg_scalemoveuv(inout vec2 uv, float t, vec2 uv_mv, vec2 uv_tiling) {
	uv = uv * uv_tiling + uv_mv * t;
}

// scalemoveuv.fxgraph  @WorldTransform, UV_move 0
//   uv = uv x UV_tiling (the lab has no move term: kept without a + 0 x T)
void poeg_scalemoveuv_static(inout vec2 uv, vec2 uv_tiling) {
	uv = uv * uv_tiling;
}

// projectiveuvs.fxgraph  @WorldTransform
//   uv = world.xy (PoE cm) x scale  ->  world.xz (m) x 0.4 for scale 0.004
void poeg_projectiveuvs(out vec2 uv, vec3 world_pos, float scale) {
	uv = world_pos.xz * scale;
}

// ---------------------------------------------------------------- UVSetup

// particlerandomseed/perparticle_umove.fxgraph  @UVSetup
//   uv.x += lerp(Min, Max, SS(Steepness)(hash))
// Deviations: the hash is the caller's own per-particle fract hash; Variance Steepness
// (0, 0) read as linear (no SS); Force Integers off.
void poeg_perparticle_umove(inout vec2 uv, float hash, vec2 min_max_variance) {
	uv.x = uv.x + min_max_variance.x + hash * (min_max_variance.y - min_max_variance.x);
}

// particlerandomseed/perparticle_vmove.fxgraph  @UVSetup
//   uv.y += lerp(Min, Max, SS(Steepness)(hash))
// Deviations: as perparticle_umove.
void poeg_perparticle_vmove(inout vec2 uv, float hash, vec2 min_max_variance) {
	uv.y = uv.y + min_max_variance.x + hash * (min_max_variance.y - min_max_variance.x);
}

// muddletex.fxgraph  @UVSetup
//   uv += (tex(uv x freq + T x scroll).rg - 0.5) x intensity
// The MuddleTex CP is the (texture, frequency, scroll, intensity) group. FromVertexVariance
// read as 0; texture srgb false in every siren mat.
void poeg_muddletex(inout vec2 uv, float t, sampler2D muddletex, float muddletex_frequency,
		vec2 muddletex_scroll, float muddletex_intensity) {
	uv = uv + (texture(muddletex, uv * muddletex_frequency + t * muddletex_scroll).rg - 0.5) * muddletex_intensity;
}

// muddletex_byalpha.fxgraph (root)  @VertexInit, UVSetup
//   uv = lerp(Muddle(uv), uv, lerp(p, 1 - p, Reverse)),  p = vc.w ^ FadeIn_Curve
// Deviation: the fade weight lerp(p, 1 - p, Reverse) is computed by the caller (the lab
// skips pow(x, 1) and the Reverse lerp, which are not bit-exact).
void poeg_muddletex_byalpha(inout vec2 uv, float t, sampler2D muddletex, float muddletex_frequency,
		vec2 muddletex_scroll, float muddletex_intensity, float fade) {
	uv = mix(uv + (texture(muddletex, uv * muddletex_frequency + t * muddletex_scroll).rg - 0.5) * muddletex_intensity, uv, fade);
}

// muddletex_bylifetime.fxgraph  @PixelInit, UVSetup
//   uv = lerp(Muddle(uv), uv, lerp(p, 1 - p, Reverse)),  p = phase ^ FadeIn_Curve
// Deviation: as muddletex_byalpha (fade weight from the caller).
void poeg_muddletex_bylifetime(inout vec2 uv, float t, sampler2D muddletex, float muddletex_frequency,
		vec2 muddletex_scroll, float muddletex_intensity, float fade) {
	uv = mix(uv + (texture(muddletex, uv * muddletex_frequency + t * muddletex_scroll).rg - 0.5) * muddletex_intensity, uv, fade);
}

// uvs/muddletex_byalpha.fxgraph  @VertexInit, UVSetup
//   uv += (flow(uv x freq).rg - 0.5) x lerp(Range.x, Range.y, vc.w)
// Deviations: scroll 0, mip / random offset / alpha power curve not taken (lab form:
// intensity = FitRange(vc.w; 0..1 -> values over range) directly).
void poeg_muddletex_byalpha_uvs(inout vec2 uv, float vtx_alpha, sampler2D flowmap, float frequency,
		vec2 alpha_values_over_range) {
	uv = uv + (texture(flowmap, uv * frequency).rg - 0.5) * mix(alpha_values_over_range.x, alpha_values_over_range.y, vtx_alpha);
}

// uvs/collapse_uvs.fxgraph  @VertexInit, UVSetup (UVSetup part; Texturing_Init part below)
//   f = sat(1 - |uv - 0.5|); k = FitRange(vc.w; 0..1 -> ValuesOverAlpha);
//   uv = lerp(uv, (uv - 0.5) k + 0.5, sat(SS(1, 0.725)(f)))
// collapse_field carries f to poeg_collapse_uvs_texinit.
// Deviation: Alpha Range / Saturate / Constant Intensity / Bias / masking SS at the lab
// constants (SS (1, 0.725) hardcoded).
void poeg_collapse_uvs(inout vec2 uv, out float collapse_field, float vtx_alpha, vec2 values_over_alpha) {
	collapse_field = clamp(1.0 - length(uv - 0.5), 0.0, 1.0);
	float k = mix(values_over_alpha.x, values_over_alpha.y, vtx_alpha);
	uv = mix(uv, (uv - 0.5) * k + 0.5, clamp(poe_ss(1.0, 0.725, collapse_field), 0.0, 1.0));
}

// zbias.fxgraph  @UVSetup (+ PixelOutput_Calc depth)
//   pos += DepthChange x 100 cm x normalize(cam - pos); depth = Project(pos).z
// View space (camera at 0); view_pos becomes the moved point, depth the custom depth.
// Deviation (NOT IN SOURCE): the step is capped short of the camera (poe_zbias_pos).
void poeg_zbias(inout vec3 view_pos, out float depth, mat4 proj, float depth_change) {
	view_pos = poe_zbias_pos(view_pos, depth_change);
	depth = poe_depth(proj, view_pos);
}

// contactrenderprojectivedecal.fxgraph  @UVSetup (UVSetup part; Texturing_Final part below)
//   WorldPos = DepthProjection(pos); uv += (ViewDir x dot(proj - pos, ViewDir)) . (T, B),
//   T, B, N = GetScreenspaceCotangentFrame(pos, uv); decal_fade = 1 - sat(|d . N| / Fade dist)
// View space; scene_depth is the raw depth-buffer value (the caller skips the node when
// nothing is behind); dpx/dpy = d(view_pos), dux/duy = d(uv). fade_dist in metres.
void poeg_contactrenderprojectivedecal(inout vec2 uv, out float decal_fade, vec3 view_pos, vec2 screen_uv,
		float scene_depth, mat4 inv_proj, vec3 dpx, vec3 dpy, vec2 dux, vec2 duy, float fade_dist) {
	vec4 sp = inv_proj * vec4(screen_uv * 2.0 - 1.0, scene_depth, 1.0);
	vec3 proj = sp.xyz / sp.w;
	vec3 n = cross(dpx, dpy);
	float nn = max(dot(n, n), 1e-20);
	vec3 p2 = cross(dpy, n);
	vec3 p1 = cross(n, dpx);
	vec3 tt = (p2 * dux.x + p1 * duy.x) / nn;
	vec3 bb = (p2 * dux.y + p1 * duy.y) / nn;
	vec3 vd = normalize(view_pos);
	vec3 d = vd * dot(proj - view_pos, vd);
	uv += vec2(dot(d, tt), dot(d, bb));
	decal_fade = 1.0 - clamp(abs(dot(d, n * inversesqrt(nn))) / fade_dist, 0.0, 1.0);
}

// ---------------------------------------------------------------- Texturing_Init

// basiccolour.fxgraph  @VertexInit, Texturing_Init
//   albedo = tex(uv) x VertexColor
// srgb is the texture's sRGB flag in the .mat (not a graph CP). Omitted CP: specular_exponent.
void poeg_basiccolour(inout vec4 albedo, vec2 uv, vec4 vtx_color, sampler2D base_color_texture, bool srgb) {
	vec4 tx = texture(base_color_texture, uv);
	albedo = srgb ? vec4(poe_srgb(tx.rgb), tx.a) * vtx_color : tx * vtx_color;
}

// basiccolourwithchormaabb.fxgraph  @VertexInit, Texturing_Init
//   albedo = tex(uv) x vc; emissive = SampleDispersedTexture(R at uv, G at uv + d.x, B at uv + d.y)
// Slot srgb true (decoded). Deviations: vertex colour rgb not applied (1 in the mat);
// omitted CP specular_exponent.
void poeg_basiccolourwithchormaabb(inout vec4 albedo, inout vec3 emissive, vec2 uv, float vtx_alpha,
		sampler2D base_color_texture, vec2 uv_dispersion) {
	vec4 c0 = texture(base_color_texture, uv);
	albedo = vec4(poe_srgb(c0.rgb), c0.a * vtx_alpha);
	emissive = poe_srgb(vec3(texture(base_color_texture, uv).r, texture(base_color_texture, uv + vec2(uv_dispersion.x)).g,
			texture(base_color_texture, uv + vec2(uv_dispersion.y)).b));
}

// flipbookrandompick_dielectricspecglossbn.fxgraph  @Texturing_Init
//   one whole 2x2 flipbook frame per particle seed for AlbedoTransparency (srgb) and
//   NormalGlossAO; albedo.rgb = colour. normal_gloss_ao is returned raw (the caller wires
//   AO / gloss / normal). uv_ddx / uv_ddy = derivatives of uv / 2.
// Deviations: Flipbook_Size fixed at 2x2; Sharpness / OcclusionPower / UseRoughness not
// taken; albedo.a untouched (the lab replaces it right after with FieldSplash).
void poeg_flipbookrandompick_dielectricspecglossbn(inout vec4 albedo, out vec4 normal_gloss_ao, vec2 uv,
		float random_seed, vec2 uv_ddx, vec2 uv_ddy, sampler2D normalglossao_tex, sampler2D albedotransparency_tex) {
	vec4 c = poe_flipbook_pick2x2(albedotransparency_tex, uv, random_seed, uv_ddx, uv_ddy);
	normal_gloss_ao = poe_flipbook_pick2x2(normalglossao_tex, uv, random_seed, uv_ddx, uv_ddy);
	albedo.rgb = poe_srgb(c.rgb);
}

// fieldsplash.fxgraph  @Texturing_Init
//   s = FieldSplash(field, addmask)(uv x scale + move x T); albedo.a = sat(s.x x WATER DENSITY);
//   TbnNormal = GradToNormalYFix(s.yz x FIELD HEIGHT); translucency = (1 - s.x) x 100
// tbn_normal is tangent space. Texture sizes are lab extras (texel maths in
// siren_field_splash). Deviations: SSS COLOR / FRONT_SCATTERING not written (both siren
// users override or set them themselves); SSS TRANSLUCENCY fixed at 100.
void poeg_fieldsplash(inout vec4 albedo, out vec3 tbn_normal, out float translucency, vec2 uv, float t,
		sampler2D fld_tex, vec2 fld_tex_size, vec2 fld_uv_scale, vec2 fld_uv_move, float fld_alpha_multi,
		sampler2D addmask_static, vec2 addmask_static_size, float fld_height, float water_density) {
	vec3 sph = siren_field_splash(fld_tex, fld_tex_size, addmask_static, addmask_static_size, uv,
			fld_uv_scale, fld_uv_move, t, fld_alpha_multi);
	albedo.a = clamp(sph.x * water_density, 0.0, 1.0);
	tbn_normal = siren_grad_to_normal(sph.yz * fld_height);
	translucency = (1.0 - sph.x) * 100.0;
}

// pbr_utility/fxlit_init.fxgraph  @Texturing_Init (+ FogStage_Calc)
//   albedo.rgb = Albedo Override; gloss = Base Glossiness; emissive = Emissive Override;
//   subsurface = SSS Override; translucency = SSS Translucency; front scattering 1
// Deviations: Subsurface RGB Translucency and the Indirect Light multipliers not taken;
// front scattering written as 1.0 (lab).
void poeg_fxlit_init(inout vec4 albedo, inout vec3 emissive, inout float glossiness, inout vec3 subsurface,
		inout float translucency, inout float front_scattering, vec3 albedo_color_override, float base_glossiness,
		vec3 emissive_color_override, vec3 subsurface_color_override, float subsurface_translucency) {
	albedo.rgb = albedo_color_override;
	glossiness = base_glossiness;
	emissive = emissive_color_override;
	subsurface = subsurface_color_override;
	translucency = subsurface_translucency;
	front_scattering = 1.0;
}

// luminancealphasmoothstep2.fxgraph  @VertexInit, Texturing_Init
//   L = lum(tex lod); s = SS(sat(1 - 0.5 L^2), 0.5)(vc.a); albedo = (tex.rgb, L) x s
// Deviations: 2.FadeCenter / 3.FadeSteepness at the lab constants (0.5, 0.5); vertex
// colour rgb not applied (1 in the mat).
void poeg_luminancealphasmoothstep2(inout vec4 albedo, vec2 uv, float vtx_alpha, sampler2D albedo_texture, float lod) {
	vec3 m = textureLod(albedo_texture, uv, lod).rgb;
	float L = poe_luma(m);
	float s = poe_ss(clamp(1.0 - L * L * 0.5, 0.0, 1.0), 0.5, vtx_alpha);
	albedo = vec4(m * s, L * s);
}

// uvs/collapse_uvs.fxgraph  @Texturing_Init part
//   rgb = lum(rgb) ^ 1 x sat(SS(0.625, 0.935)(f))   (exponent clamp(FitRange(1; 0..1 -> 1.25..1)) = 1)
// Deviation: lab constants (SS (0.625, 0.935), exponent 1 dropped).
void poeg_collapse_uvs_texinit(inout vec4 albedo, float collapse_field) {
	albedo.rgb = vec3(poe_luma(albedo.rgb) * clamp(poe_ss(0.625, 0.935, collapse_field), 0.0, 1.0));
}

// alphaoperations/mask_albedoluminance.fxgraph  @VertexInit, Texturing_Init
//   a = sat(SS(centre, steep)(lum(rgb)) ^ Power) x a,  centre = FitRange(vc.w; Center Curve Ranges)
// Deviation: lum(rgb) read as albedo.r (the lab's rgb is already a grey from
// Collapse_UVs and it uses that value directly); Add / Subtract / inversion not taken.
void poeg_mask_albedoluminance(inout vec4 albedo, float vtx_alpha, float luminance_steepness,
		vec2 center_curve_ranges, float albedo_luminance_power) {
	float centre = mix(center_curve_ranges.x, center_curve_ranges.y, vtx_alpha);
	albedo.a = clamp(pow(max(poe_ss(centre, luminance_steepness, albedo.r), 0.0), albedo_luminance_power), 0.0, 1.0) * albedo.a;
}

// alphaoperations/mask_height.fxgraph  @VertexInit, Texturing_Init
//   a *= SS(Smoothstep)(sat((Height - local.y) / Feather))
// Deviations: invert / add / subtract not taken; feather floored at 1e-3 (lab).
void poeg_mask_height(inout vec4 albedo, float vtx_local_y, vec2 mask_smoothstep, vec2 height_feather) {
	float hm = clamp((height_feather.x - vtx_local_y) / max(height_feather.y, 1e-3), 0.0, 1.0);
	albedo.a *= poe_ss(mask_smoothstep.x, mask_smoothstep.y, hm);
}

// alphaoperations/mask_lumatex.fxgraph  @VertexInit, UVSetup, Texturing_Init
//   a *= max(luma(uv x tile + T x scroll + muddle), 0) ^ Power
// Deviation: tile (3, 1), scroll (0.1, 0.5) and the muddle (uv x 1.4 + T x (-0.1, -0.5),
// intensity 0.5) hardcoded at the water_impact values; add / subtract not taken.
void poeg_mask_lumatex(inout vec4 albedo, vec2 vtx_uv, float t, sampler2D luma_texture, sampler2D muddle_tex,
		float luma_texture_power) {
	vec2 lm = (texture(muddle_tex, vtx_uv * 1.4 + vec2(-0.1, -0.5) * t).rg - 0.5) * 0.5;
	float l = texture(luma_texture, vtx_uv * vec2(3.0, 1.0) + vec2(0.1, 0.5) * t + lm).r;
	albedo.a *= pow(max(l, 0.0), luma_texture_power);
}

// ---------------------------------------------------------------- Texturing

// luminancealpha.fxgraph  @Texturing
//   a = sat(SS(Center, Steepness)(a x lum(rgb)))
// Omitted CP: FitToAlphaTestRange (off).
void poeg_luminancealpha(inout vec4 albedo, float curve_steepness, float curve_center) {
	albedo.a = clamp(poe_ss(curve_center, curve_steepness, albedo.a * poe_luma(albedo.rgb)), 0.0, 1.0);
}

// colorcorrection/rgbmult_albedo_hdr.fxgraph  @Texturing (+ PixelOutput)
//   rgb = RemapHue(Mult x rgb x Intensity, hue 1, sat FitRange(Saturation; 0..1 -> .5..1), bright .5)
void poeg_rgbmult_albedo_hdr(inout vec4 albedo, float saturation, vec3 albedo_multiplier, float final_intensity) {
	albedo.rgb = poe_remap_hue(albedo_multiplier * albedo.rgb * final_intensity, 1.0, 0.5 + saturation * 0.5, 0.5);
}

// colorcorrection/rgbmult_albedo_hdr.fxgraph  @Texturing   (siren_additive form)
//   rgb = RemapHue(rgb x Mult x Intensity) at hue 1 / sat 0 / bright .5 = 1 deg Rodrigues turn
// Deviation: the additive lab's poe_rgbmult_hue1 (bit-different from poe_remap_hue);
// Saturation fixed at 0.
void poeg_rgbmult_albedo_hdr_rodrigues(inout vec4 albedo, vec3 albedo_multiplier, float final_intensity) {
	albedo.rgb = poe_rgbmult_hue1(albedo.rgb * albedo_multiplier * final_intensity);
}

// colorcorrection/rgbmult_albedo_hdr.fxgraph  @Texturing   (siren_water form)
//   rgb = rgb x Mult x Intensity
// Deviation: the water lab skips the 1 deg hue turn (RemapHue) entirely.
void poeg_rgbmult_albedo_hdr_nohue(inout vec4 albedo, vec3 albedo_multiplier, float final_intensity) {
	albedo.rgb = albedo.rgb * albedo_multiplier * final_intensity;
}

// colorcorrection/rgbmult_emissive_hdr.fxgraph  @Texturing   (siren_water form)
//   emissive = emissive x Mult x Intensity
// Deviation: the 1 deg hue turn is skipped (lab).
void poeg_rgbmult_emissive_hdr_nohue(inout vec3 emissive, vec3 emissive_multiplier, float final_intensity) {
	emissive = emissive * emissive_multiplier * final_intensity;
}

// addalbedocoltoemissive.fxgraph  @Texturing
//   emissive += albedo.rgb
void poeg_addalbedocoltoemissive(inout vec3 emissive, vec4 albedo) {
	emissive += albedo.rgb;
}

// darkentex_byalpha.fxgraph  @Texturing
//   rgb *= clamp(pow(Intensity x vc.a, FadeCurve), ClampMin, ClampMax)
// Deviation: FadeCurve 2 and clamps (0, 1) hardcoded (lab); Invert Alpha Value off.
void poeg_darkentex_byalpha(inout vec4 albedo, float vtx_alpha, float intensity) {
	albedo.rgb *= clamp(pow(intensity * vtx_alpha, 2.0), 0.0, 1.0);
}

// uvs/vtx_v_mask.fxgraph  @VertexInit, Texturing
//   a *= SS(Mask Smoothstep)(4 x v (1 - v)),  v = (V + move) x scale (move 0, scale 1)
// Deviation: Mask Smoothstep (0, 0) is taken as identity (no SS), as the lab does.
void poeg_vtx_v_mask(inout vec4 albedo, float vtx_v, vec2 mask_smoothstep) {
	float m = 4.0 * vtx_v * (1.0 - vtx_v);
	albedo.a *= mask_smoothstep == vec2(0.0) ? m : poe_ss(mask_smoothstep.x, mask_smoothstep.y, m);
}

// multiplytexalpha.fxgraph  @VertexInit, Texturing
//   a *= mask(vertex uv).a
// Deviation: the rgb x scale part is not applied (scale 1 in the mat).
void poeg_multiplytexalpha(inout vec4 albedo, vec2 vtx_uv, sampler2D mask_tex) {
	albedo.a *= texture(mask_tex, vtx_uv).a;
}

// masks/mask_fresnelstatic.fxgraph  @VertexInit, PixelInit, UVSetup, Texturing  (Alpha, Multiply)
//   a *= Shape(|N.V|)
// mask_shape 0: [0:0 Flat, 1:1 Linear] read as linear: |N.V|            (siren_distort blur)
// mask_shape 1: [0:1 Flat, end:0 Flat]: 1 - smoothstep(0, end, |N.V|)   (siren_water shells)
// Deviations: splines as the lab reads them; muddle / erosion / normals influence not taken.
void poeg_mask_fresnelstatic(inout vec4 albedo, vec3 view, vec3 normal, int mask_shape, float ramp_end) {
	if (mask_shape == 0) {
		albedo.a *= abs(dot(normal, view));
	} else {
		albedo.a *= 1.0 - smoothstep(0.0, max(ramp_end, 1e-3), abs(dot(normal, view)));
	}
}

// masks/mask_fresnelstatic.fxgraph  @Texturing  (Emissive, Override)
//   emissive = sat(Spline[0:1 Flat, end:0 Smooth](|V.N|) - erosion),
//   erosion = sat(-(lum(tbn.xy, z) - 0.5) x 2 x Normals Erosion)
// Deviation: spline evaluated as the cubic Hermite with zero slopes (lab).
void poeg_mask_fresnelstatic_emissive(inout vec3 emissive, vec3 view, vec3 normal, vec2 tbn_xy,
		float ramp_end, float lum_z, float normals_erosion) {
	float rx = clamp(abs(dot(view, normal)) / max(ramp_end, 1e-3), 0.0, 1.0);
	float sp = 2.0 * rx * rx * rx - 3.0 * rx * rx + 1.0;
	float lum = dot(vec3(tbn_xy, lum_z), vec3(0.299, 0.587, 0.114));
	float er = clamp(-((lum - 0.5) * 2.0 * normals_erosion), 0.0, 1.0);
	emissive = vec3(clamp(sp - er, 0.0, 1.0));
}

// masks/mask_texturestatic.fxgraph  @Texturing  (Subsurface, Multiply, World UVs)
//   subsurface *= tex(world.xy x 0.0024 / cm x tiling + 0.5).r   (srgb true)
// world_uv_scale = 0.24 x tiling in m (0.96 for tiling 4). Deviation: only this channel /
// UV type; no rotation / scroll / muddle.
void poeg_mask_texturestatic(inout vec3 subsurface, vec3 world_pos, sampler2D mask_texture, float world_uv_scale) {
	float n = poe_srgb(texture(mask_texture, world_pos.xz * world_uv_scale + 0.5).rgb).r;
	subsurface *= n;
}

// masks/mask_texturestatic_atlas.fxgraph  @Texturing  (Alpha, Multiply)
//   a *= tex((vertex uv + cell) / 2).a, cell = (n mod 2, floor(n / 2)), n = floor(4 h)
// Deviation: 2x2 atlas fixed; h is the caller's per-particle hash.
void poeg_mask_texturestatic_atlas(inout vec4 albedo, vec2 vtx_uv, float hash, sampler2D mask_texture) {
	float n = floor(hash * 4.0);
	vec2 cell = vec2(mod(n, 2.0), floor(n / 2.0));
	albedo.a *= texture(mask_texture, (vtx_uv + cell) * 0.5).a;
}

// masks/mask_uvs_static.fxgraph  @Texturing  (Alpha, Radial)
//   a *= Shape(|2 (uv - 0.5)|), shape A[0:1 1:0] linear
void poeg_mask_uvs_static(inout vec4 albedo, vec2 vtx_uv) {
	albedo.a *= clamp(1.0 - length(2.0 * (vtx_uv - 0.5)), 0.0, 1.0);
}

// channels/channeltochannel.fxgraph  @Texturing  (Subsurface -> Emissive, Override)
//   emissive = Curve(subsurface), curve A[0:0 Flat, end:1 Linear] = u^2, u = sat(x / end)
void poeg_channeltochannel(inout vec3 emissive, vec3 subsurface, float curve_end) {
	vec3 u = clamp(subsurface / curve_end, 0.0, 1.0);
	emissive = u * u;
}

// colorcorrection/sss_coloroverride.fxgraph  @Texturing
//   subsurface = Color x Final Intensity; translucency = TF.x; front scattering = TF.y
void poeg_sss_coloroverride(inout vec3 subsurface, inout float translucency, inout float front_scattering,
		vec3 color, float final_intensity, vec2 sss_translucency_frontscattering) {
	subsurface = color * final_intensity;
	translucency = sss_translucency_frontscattering.x;
	front_scattering = sss_translucency_frontscattering.y;
}

// shimmer.fxgraph  @Texturing
//   v = RGBToTbn(albedo.xy) x albedo.w; albedo = (max(v, 0), max(-v, 0))
// Deviation: writes the signed v into albedo.xy (zw 0): the lab's float target holds
// xy - zw directly (internalonly.ffx buffer write).
void poeg_shimmer(inout vec4 albedo) {
	albedo = vec4((albedo.rg * 2.0 - 1.0) * albedo.a, 0.0, 0.0);
}

// ---------------------------------------------------------------- Texturing_Final

// addmask_texfinal.fxgraph  @VertexInit, Texturing_Final
//   a *= SS(Mask_Tex_SS)(sat(mask(RotateUV(uv) + Offset).channel))
// The caller passes the rotated vertex uv. Deviation: saturate_channel false drops the
// sat (siren_additive lab); R channel only.
void poeg_addmask_texfinal(inout vec4 albedo, vec2 vtx_uv, vec2 mask_tex_ss, sampler2D mask_tex, bool saturate_channel) {
	float r = texture(mask_tex, vtx_uv).r;
	albedo.a *= poe_ss(mask_tex_ss.x, mask_tex_ss.y, saturate_channel ? clamp(r, 0.0, 1.0) : r);
}

// addmaskscalemoveuv_texfinal.fxgraph  @VertexInit, Texturing_Final
//   a = sat(a x mask(vertex uv x ScaleUV).r)
// Omitted CPs: rotation, move, random seed (unset); R channel only.
void poeg_addmaskscalemoveuv_texfinal(inout vec4 albedo, vec2 vtx_uv, vec2 mask_tex_scaleuv, sampler2D mask_tex) {
	albedo.a = clamp(albedo.a * texture(mask_tex, vtx_uv * mask_tex_scaleuv).r, 0.0, 1.0);
}

// fadealphafromvertalpha_texfinal.fxgraph  @VertexInit, Texturing_Final
//   a *= sat(SS(Noise31(world cm x tiling), Steepness)(vc.w))
// Deviation: Noise_Tiling 1 dropped (no x 1).
void poeg_fadealphafromvertalpha_texfinal(inout vec4 albedo, vec3 world_pos, float vtx_alpha, float steepness) {
	albedo.a *= clamp(poe_ss(siren_noise3(world_pos * 100.0), steepness, vtx_alpha), 0.0, 1.0);
}

// fadealpha_noisetex_texfinal.fxgraph  @Texturing_Final
//   a = sat(a x (noise(uv x Scale).r + 1) x vc.a)
// Omitted CP: MoveUV_NoiseTex (0).
void poeg_fadealpha_noisetex_texfinal(inout vec4 albedo, vec2 vtx_uv, float vtx_alpha, sampler2D fadealpha_noise_tex,
		vec2 scaleuv_noisetex) {
	float nz = texture(fadealpha_noise_tex, vtx_uv * scaleuv_noisetex).r;
	albedo.a = clamp(albedo.a * (nz + 1.0) * vtx_alpha, 0.0, 1.0);
}

// contactrenderprojectivedecal.fxgraph  @Texturing_Final part
//   a *= decal_fade (rgb untouched: not premultiplied)
void poeg_contactrenderprojectivedecal_texfinal(inout vec4 albedo, float decal_fade) {
	albedo.a *= decal_fade;
}

// normaldetail_tex.fxgraph  @UVSetup, Texturing_Final
//   n2 = NormalTexToTbn(tex(uv x Tiling + T x Scroll)); xy = n.xy + n2.xy; z = sqrt(max(1 - |xy|^2, 0))
// tbn_normal is tangent space. Omitted CPs: Normal_Tex_Flip_G (off), Normal_Scales (1, 1).
void poeg_normaldetail_tex(inout vec3 tbn_normal, vec2 uv, float t, vec2 texture_tiling, vec2 texture_scroll,
		sampler2D normal_tex) {
	vec2 dxy = texture(normal_tex, uv * texture_tiling + texture_scroll * t).xy * 2.0 - 1.0;
	vec3 n2 = vec3(dxy, sqrt(max(1.0 - dot(dxy, dxy), 0.0)));
	vec2 cxy = tbn_normal.xy + n2.xy;
	tbn_normal = vec3(cxy, sqrt(max(1.0 - dot(cxy, cxy), 0.0)));
}

// softalphaparticle.fxgraph  @Texturing
//   a = sat(SS(0, 0)(DepthDistance / Distance)) x a
// depth_distance in metres (caller discards behind). Deviation: SS (0, 0) read as linear;
// Distance floored at 1e-4 (lab).
void poeg_softalphaparticle(inout vec4 albedo, float depth_distance, float distance_m) {
	albedo.a *= clamp(depth_distance / max(distance_m, 1e-4), 0.0, 1.0);
}

// ---------------------------------------------------------------- PreLighting

// softalphaparticle_prelight.fxgraph  @PreLighting
//   a x= sat(SS(0, 0)(depth gap / Distance))
// Deviation: SS (0, 0) read as linear; the gap is the view-axis depth difference (scene z
// - pixel z), not the radial DepthDistance.
void poeg_softalphaparticle_prelight(inout vec4 albedo, vec3 view_pos, vec2 screen_uv, mat4 inv_proj,
		sampler2D depth_texture, float distance_m) {
	float scene_z = siren_scene_depth(depth_texture, screen_uv, inv_proj);
	albedo.a *= clamp((scene_z + view_pos.z) / distance_m, 0.0, 1.0);
}

// fresnelfade.fxgraph  @PreLighting
//   a = sat(a x (1 - pow(clamp(pow(sat(1 - N.V), 5)), FresnelFade) x Intensity))
// Deviations: InvertMask off, FresnelFactor 5 (siren_fresnel_fade).
void poeg_fresnelfade(inout vec4 albedo, float n_dot_v, float fresnelfade_intensity, float fresnelfade) {
	albedo.a = siren_fresnel_fade(albedo.a, n_dot_v, fresnelfade, fresnelfade_intensity);
}

// alpha_smoothstep_prelight.fxgraph (root)  @PreLighting
//   a = Saturate(SS(Center, Steepness)(a))
// Deviation: no saturate on the output (the lab clamps around the call where it does).
void poeg_alpha_smoothstep_prelight(inout vec4 albedo, float steepness_value, float center_value) {
	albedo.a = poe_ss(center_value, steepness_value, albedo.a);
}

// colorcorrection/rgbmult_albedo_hdr_prelight.fxgraph  @PreLighting (+ PixelOutput)
//   rgb = 1 deg Rodrigues turn (rgb x Mult x Intensity)
// Deviation: poe_rgbmult_hue1 (additive lab); Saturation fixed at 0.
void poeg_rgbmult_albedo_hdr_prelight(inout vec4 albedo, vec3 albedo_multiplier, float final_intensity) {
	albedo.rgb = poe_rgbmult_hue1(albedo.rgb * albedo_multiplier * final_intensity);
}

// colorcorrection/rgbmult_emissive_hdr_prelight.fxgraph  @PreLighting (+ PixelOutput)
//   emissive = 1 deg Rodrigues turn (emissive x Mult x Intensity)
// Deviation: poe_rgbmult_hue1 (additive lab); Saturation fixed at 0.
void poeg_rgbmult_emissive_hdr_prelight(inout vec3 emissive, vec3 emissive_multiplier, float final_intensity) {
	emissive = poe_rgbmult_hue1(emissive * emissive_multiplier * final_intensity);
}

// colorcorrection/rgbmult_emissive_hdr_prelight.fxgraph  @PreLighting   (siren_water form)
//   emissive = emissive x Mult x Intensity
// Deviation: the 1 deg hue turn is skipped (lab).
void poeg_rgbmult_emissive_hdr_prelight_nohue(inout vec3 emissive, vec3 emissive_multiplier, float final_intensity) {
	emissive = emissive * emissive_multiplier * final_intensity;
}

// addgrittyness_albedo.fxgraph  @VertexInit, UVSetup, PreLighting
//   g = SS(Map SS)(lum(srgb(map(uv x Tile)))); rgb *= sat(max(g, 0) ^ Affect Albedo Power)
// Omitted CPs: alpha paths ("08" off, "10" off), world space, scroll 0, seed, invert, final x1.
void poeg_addgrittyness_albedo(inout vec4 albedo, vec2 uv, vec2 map_smoothstep, vec2 map_tile,
		sampler2D gritty_luma_map, float affect_albedo_power) {
	float g = poe_ss(map_smoothstep.x, map_smoothstep.y, poe_luma(poe_srgb(texture(gritty_luma_map, uv * map_tile).rgb)));
	albedo.rgb *= clamp(pow(max(g, 0.0), affect_albedo_power), 0.0, 1.0);
}

// addgrittyness_albedo_tex.fxgraph  @VertexInit, UVSetup, Texturing
//   g = lum(map(uv x Tile + T x Scroll)); rgb *= sat(SS(Map SS)(g) ^ Affect Albedo Power)
// Map srgb false. Deviations: no max(., 0) before pow (lab); seed intensity 0; alpha paths off.
void poeg_addgrittyness_albedo_tex(inout vec4 albedo, vec2 uv, float t, vec2 map_smoothstep, float map_tile,
		vec2 map_scroll, sampler2D gritty_luma_map, float affect_albedo_power) {
	float g = poe_luma(texture(gritty_luma_map, uv * map_tile + map_scroll * t).rgb);
	albedo.rgb *= clamp(pow(poe_ss(map_smoothstep.x, map_smoothstep.y, g), affect_albedo_power), 0.0, 1.0);
}

// colorcorrection/albedoadd_tex.fxgraph  @VertexInit, UVSetup, PreLighting
//   uv' = muddle_on ? uv + (muddle(uv x f + T x scroll).rg - 0.5) x I : uv   (07 = (f, I, scroll))
//   s = SS(Texture SS)(tex lod(uv', Mip).r x Texture Intensity)
//       x (Add Tex By Alpha ? sat(FitRange(sat(vc.w); 0.15..1 -> 0..1)) : 1)
//   rgb = lerp(rgb, (rgb + ColorMulti.rgb) x ColorMulti.w, s)
// Deviations: the 0.15 alpha range is hardcoded; Tile 1; the saturate on s is applied only
// when Add Tex By Alpha is off (the ring lab has none, the ground lab has it);
// muddle_on false skips the (inert) muddle read.
void poeg_albedoadd_tex(inout vec4 albedo, vec2 uv, float vtx_alpha, float t, vec4 color_multi,
		vec2 texture_smoothstep, sampler2D luma_tex, vec4 muddle_frequency_intensity_scroll, sampler2D muddle_texture,
		bool muddle_on, float mip_level, float texture_intensity, bool add_tex_by_alpha) {
	vec2 tuv = uv;
	if (muddle_on) {
		tuv = uv + (texture(muddle_texture, uv * muddle_frequency_intensity_scroll.x
				+ muddle_frequency_intensity_scroll.zw * t).rg - 0.5) * muddle_frequency_intensity_scroll.y;
	}
	float s = poe_ss(texture_smoothstep.x, texture_smoothstep.y, textureLod(luma_tex, tuv, mip_level).r * texture_intensity);
	if (add_tex_by_alpha) {
		s *= clamp((clamp(vtx_alpha, 0.0, 1.0) - 0.15) / 0.85, 0.0, 1.0);
	} else {
		s = clamp(s, 0.0, 1.0);
	}
	albedo.rgb = mix(albedo.rgb, (albedo.rgb + color_multi.rgb) * color_multi.w, s);
}

// postfx/blur_worldnormals.fxgraph  @VertexInit, UVSetup, PreLighting  (channel 3)
//   k = N x Intensity(cm) x albedo.w; BlurOffset = (Project(p) - Project(p + k)) / 0.05
// View space; returns the screen delta (the post pass multiplies by 0.05 again) and the
// projected pixel (screen_pos) for the caller's y-direction match.
// Omitted CP: Direction Offset (0).
void poeg_blur_worldnormals(out vec2 blur_offset, out vec2 screen_pos, vec3 view_pos, vec3 view_normal,
		float alpha, mat4 proj, float blur_intensity_cm) {
	vec4 c0 = proj * vec4(view_pos, 1.0);
	vec4 c1 = proj * vec4(view_pos + view_normal * (-blur_intensity_cm * 0.01) * alpha, 1.0);
	screen_pos = c0.xy / c0.w * 0.5 + 0.5;
	blur_offset = screen_pos - (c1.xy / c1.w * 0.5 + 0.5);
}

// ---------------------------------------------------------------- PreLighting_Final

// alphaoperations/alphafade_bias.fxgraph  @VertexInit, PreLighting_Final
//   a = SS(sat(FitRange(vc.a; 0..1 -> Values Over Range)), Threshold)(sat(a))
// Omitted CP: 00. Alpha Range (0..1).
void poeg_alphafade_bias(inout vec4 albedo, float vtx_alpha, vec2 values_over_range, float threshold) {
	float cbias = clamp(mix(values_over_range.x, values_over_range.y, vtx_alpha), 0.0, 1.0);
	albedo.a = poe_ss(cbias, threshold, clamp(albedo.a, 0.0, 1.0));
}

#endif
