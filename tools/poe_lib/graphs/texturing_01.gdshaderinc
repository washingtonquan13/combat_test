// Batch texturing_01: 52 PoE2 texturing graphs ported to one function each.
// Include after poe_nodes.gdshaderinc. All graphs are unverified.
#ifndef POEG_TEXTURING_01_INC
#define POEG_TEXTURING_01_INC

// ---- Local nodes (not in poe_nodes) ----
#ifndef POE_NODE_POWER
#define POE_NODE_POWER
float poe_power(float b, float e) { return pow(max(abs(b), 1e-7), e); }
#endif
#ifndef POE_NODE_DIVIDE
#define POE_NODE_DIVIDE
float poe_divide(float a, float b) { return abs(b) > 0.0 ? a / b : 0.0; }
#endif
// Channel read/write used by the channel graphs. ch: 0 Albedo, 1 Alpha, 2 Emissive,
// 3 Subsurface, 4 Specular, 5 Ambient Occlusion, 6 Glossiness. Scalars read as vec3(x).
#ifndef POE_NODE_CHANNELGET
#define POE_NODE_CHANNELGET
vec3 poe_channelget(int ch, vec4 albedo, vec3 emissive, vec3 subsurface, vec3 specular, float ao, float gloss) {
	if (ch == 0) return albedo.rgb;
	if (ch == 1) return vec3(albedo.a);
	if (ch == 2) return emissive;
	if (ch == 3) return subsurface;
	if (ch == 4) return specular;
	if (ch == 5) return vec3(ao);
	if (ch == 6) return vec3(gloss);
	return vec3(0.0);
}
#endif
// Generic per-channel op shared by channeltochannel / animation_tochannel.
// a = current target value, b = adjusted source value, op as in the PoE dropdown.
#ifndef POE_NODE_CHANNELOP
#define POE_NODE_CHANNELOP
vec3 poe_channelop(int op, vec3 a, vec3 b, float scalar) {
	vec3 r = b;
	if (op == 0) r = a + b;
	else if (op == 1) r = clamp(a - b, vec3(0.0), vec3(1.0));
	else if (op == 2) r = a * b;
	else if (op == 3) r = b;
	else if (op == 4) r = max(a, b);
	else if (op == 5) r = min(a, b);
	else if (op == 6) r = mix(a * b, clamp(a - (1.0 - b), vec3(0.0), vec3(1.0)), poe_sat(scalar));
	else if (op == 7) r = vec3(poe_ss(b.x, poe_sat(scalar), b.x), poe_ss(b.y, poe_sat(scalar), b.y), poe_ss(b.z, poe_sat(scalar), b.z));
	else if (op == 8) r = mix(a, poe_remap_hue(a, 0.0, scalar, 0.5), b.x);
	else if (op == 9) r = mix(a, poe_remap_hue(a, 360.0 * clamp(scalar, -1.0, 1.0), 0.5, 0.5), b.x);
	return r;
}
#endif

// ======================================================================
// @graph metadata/art/particles/monster_particles/act3_four/liquidelemental/textures/blueish/refrac_balls.fxgraph
// @stage Texturing_Init
// @slot inout albedo AlbedoColor
// @slot inout specular_power SpecularPower
// @slot inout specular_color SpecularColor
// @engine vtx_color VertexColor
// @param specular_exponent float 5.0 "specular_exponent"
// @status unverified
void poeg_refrac_balls(inout vec4 albedo, inout float specular_power, inout vec3 specular_color, vec4 vtx_color, float specular_exponent) {
	albedo = vec4(1.0, 1.0, 1.0, 0.0) * vtx_color; // PoE: Multiply4(One xyz, Zero w; vertex color)
	specular_power = specular_exponent;
	specular_color = vec3(0.0);
}

// @graph general/addalbedocoltoemissive.fxgraph
// @stage Texturing
// @slot in albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @status unverified
void poeg_addalbedocoltoemissive(vec4 albedo, inout vec3 emissive) {
	emissive += albedo.rgb;
}

// @graph general/addgrittyness_albedo_tex.fxgraph
// @stage VertexInit UVSetup Texturing
// @slot in uv UV
// @slot in vtx_uv VertexUV
// @slot in world_pos WorldPosition
// @slot inout albedo AlbedoColor
// @engine time Time
// @engine vtx_color VertexColor
// @engine random_seed RandomSeed
// @param map_smoothstep vec2 0.5,0.5 "05. Map SmoothStep"
// @param use_vertex_uv bool false "- Use Vertex UV"
// @param map_world_space bool false "02. Map in World Space"
// @param map_tile vec2 1,1 "03. Map Tile"
// @param map_scroll vec2 0,0 "04. Map Scroll"
// @param seed_intensity float 0.0 "- Particle Random Seed Intensity"
// @texture gritty_tex filter_linear_mipmap,repeat_enable,source_color "01. Gritty Luma Map"
// @param affect_alpha_power float 0.35 "09. Affect Alpha Power"
// @param alpha_value_range vec2 1,0 "11. Alpha Value Range"
// @param grit_over_alpha vec2 1,0 "12. Max & Min Grittyness Over Alpha"
// @param grit_by_alpha bool false "10. Grittyness by Alpha"
// @param affect_albedo_alpha bool false "08. Affect Albedo Alpha"
// @param affect_albedo_power float 0.35 "07. Affect Albedo Power"
// @param affect_albedo_rgb bool true "06. Affect Albedo RGB"
// @param final_multiplier float 1.0 "- Final Multiplier"
// @status unverified
void poeg_addgrittyness_albedo_tex(vec2 uv, vec2 vtx_uv, vec3 world_pos, inout vec4 albedo, float time, vec4 vtx_color, float random_seed,
		vec2 map_smoothstep, bool use_vertex_uv, bool map_world_space, vec2 map_tile, vec2 map_scroll, float seed_intensity,
		sampler2D gritty_tex, float affect_alpha_power, vec2 alpha_value_range, vec2 grit_over_alpha, bool grit_by_alpha,
		bool affect_albedo_alpha, float affect_albedo_power, bool affect_albedo_rgb, float final_multiplier) {
	vec2 buv = use_vertex_uv ? vtx_uv : uv;
	if (map_world_space) buv = world_pos.xy * 0.001;
	vec2 guv = buv * map_tile + time * map_scroll + (random_seed - 0.5) * 2.0 * seed_intensity;
	float lum = poe_luma(texture(gritty_tex, guv).rgb);
	float ss = poe_ss(map_smoothstep.x, map_smoothstep.y, lum);
	float e_rgb = affect_albedo_power;
	float e_a = affect_alpha_power;
	if (grit_by_alpha) {
		float t = poe_fit(vtx_color.a, alpha_value_range.x, alpha_value_range.y, 0.0, 1.0);
		float e = poe_fit(t, 0.0, 1.0, grit_over_alpha.x, grit_over_alpha.y);
		e_rgb = e;
		e_a = e;
	}
	vec3 rgb = albedo.rgb;
	if (affect_albedo_rgb) rgb = rgb * poe_sat(pow(ss, e_rgb));
	float a = albedo.a;
	if (affect_albedo_alpha) a = a * poe_sat(pow(ss, e_a));
	albedo = vec4(rgb * final_multiplier, a);
}

// @graph general/addmask_texfinal.fxgraph
// @stage VertexInit Texturing_Final
// @slot in vtx_uv VertexUV
// @slot inout albedo AlbedoColor
// @param mask_tex_ss vec2 0.5,0 "Mask_Tex_SS"
// @param rotate_uv float 0.0 "RotateUV(Radians)"
// @param offset_uv vec2 0,0 "OffsetUV"
// @texture mask_tex filter_linear_mipmap,repeat_enable "Mask_tex"
// @param use_r float 0.0 "Use_R_channel"
// @param use_g float 0.0 "Use_G_channel"
// @param use_b float 0.0 "Use_B_channel"
// @param use_a float 0.0 "Use_A_channel"
// @param use_alpha_test_range float 0.0 "Use Alpha Test Range"
// @status unverified
void poeg_addmask_texfinal(vec2 vtx_uv, inout vec4 albedo, vec2 mask_tex_ss, float rotate_uv, vec2 offset_uv, sampler2D mask_tex,
		float use_r, float use_g, float use_b, float use_a, float use_alpha_test_range) {
	vec2 uv = poe_rotate_uv(vtx_uv, rotate_uv) + offset_uv;
	vec4 s = texture(mask_tex, uv);
	float m = mix(0.0, s.x, use_r);
	m = mix(m, s.y, use_g);
	m = mix(m, s.z, use_b);
	m = mix(m, s.w, use_a);
	float m2 = mix(m, poe_fit(m, 0.0, 1.0, 0.5, 1.0), use_alpha_test_range);
	albedo.a = albedo.a * poe_ss(mask_tex_ss.x, mask_tex_ss.y, poe_sat(m2));
}

// @graph general/addmaskmuddletex.fxgraph
// @stage VertexInit Texturing
// @slot in vtx_uv VertexUV
// @slot inout albedo AlbedoColor
// @engine uv2 VertexVariance
// @param muddle_tex_variance float 0.0 "MuddleTexVariance"
// @texture mask_tex filter_linear_mipmap,repeat_enable "Mask_tex"
// @param use_r float 0.0 "Use_R_channel"
// @param use_g float 0.0 "Use_G_channel"
// @param use_b float 0.0 "Use_B_channel"
// @param use_a float 0.0 "Use_A_channel"
// @param use_alpha_test_range float 0.0 "Use Alpha Test Range"
// @status unverified-partial
// TODO(port): the MuddleTex node has its own texture/freq/scroll/intensity uniforms that
// were not exposed here (muddle params dropped); the muddle step is skipped and the base
// vertex UV is sampled directly. Re-check against the graph before trusting.
void poeg_addmaskmuddletex(vec2 vtx_uv, inout vec4 albedo, vec2 uv2, float muddle_tex_variance, sampler2D mask_tex,
		float use_r, float use_g, float use_b, float use_a, float use_alpha_test_range) {
	vec4 s = texture(mask_tex, vtx_uv);
	float m = mix(0.0, s.x, use_r);
	m = mix(m, s.y, use_g);
	m = mix(m, s.z, use_b);
	m = mix(m, s.w, use_a);
	float m2 = mix(m, poe_fit(m, 0.0, 1.0, 0.5, 1.0), use_alpha_test_range);
	albedo.a = poe_sat(albedo.a * m2);
}

// @graph general/addmaskmuddletexbyalpha.fxgraph
// @stage VertexInit Texturing
// @slot in vtx_uv VertexUV
// @slot inout albedo AlbedoColor
// @engine vtx_color VertexColor
// @param rotate_uv float 0.0 "RotateUV"
// @param muddle_tex_variance float 0.0 "MuddleTexVariance"
// @param alpha_pwr float 1.0 "Alpha PWR"
// @param inverse_alpha float 0.0 "Inverse Alpha"
// @texture mask_tex filter_linear_mipmap,repeat_enable "Mask_tex"
// @param use_r float 0.0 "Use_R_channel"
// @param use_g float 0.0 "Use_G_channel"
// @param use_b float 0.0 "Use_B_channel"
// @param use_a float 0.0 "Use_A_channel"
// @param use_alpha_test_range float 0.0 "Use Alpha Test Range"
// @status unverified-partial
// TODO(port): the muddled UV branch needs the MuddleTex node's own uniforms, not exposed;
// the muddled UV is replaced by the plain rotated UV, so the blend by alpha is a no-op.
void poeg_addmaskmuddletexbyalpha(vec2 vtx_uv, inout vec4 albedo, vec4 vtx_color, float rotate_uv, float muddle_tex_variance,
		float alpha_pwr, float inverse_alpha, sampler2D mask_tex, float use_r, float use_g, float use_b, float use_a, float use_alpha_test_range) {
	vec2 uv = poe_rotate_uv(vtx_uv, rotate_uv);
	vec4 s = texture(mask_tex, uv);
	float m = mix(0.0, s.x, use_r);
	m = mix(m, s.y, use_g);
	m = mix(m, s.z, use_b);
	m = mix(m, s.w, use_a);
	float m2 = mix(m, poe_fit(m, 0.0, 1.0, 0.5, 1.0), use_alpha_test_range);
	albedo.a = poe_sat(albedo.a * m2);
}

// @graph general/addmaskscalemoveuv_texfinal.fxgraph
// @stage VertexInit Texturing_Final
// @slot in vtx_uv VertexUV
// @slot inout albedo AlbedoColor
// @engine time Time
// @engine random_seed RandomSeed
// @param rotate_uv float 0.0 "RotateUV"
// @param mask_scale_uv vec2 1,1 "Mask_tex_ScaleUV"
// @param mask_scale_uv_move vec2 0,0 "Mask_tex_ScaleUV_Move"
// @param random_seed_multi float 1.0 "Use_RandomSeed_Multi(0-1)"
// @param use_random_seed bool false "Use_RandomSeed"
// @texture mask_tex filter_linear_mipmap,repeat_enable "Mask_tex"
// @param use_r float 0.0 "Use_R_channel"
// @param use_g float 0.0 "Use_G_channel"
// @param use_b float 0.0 "Use_B_channel"
// @param use_a float 0.0 "Use_A_channel"
// @status unverified
void poeg_addmaskscalemoveuv_texfinal(vec2 vtx_uv, inout vec4 albedo, float time, float random_seed, float rotate_uv, vec2 mask_scale_uv,
		vec2 mask_scale_uv_move, float random_seed_multi, bool use_random_seed, sampler2D mask_tex,
		float use_r, float use_g, float use_b, float use_a) {
	vec2 uv = poe_rotate_uv(vtx_uv, rotate_uv) * mask_scale_uv + time * mask_scale_uv_move;
	if (use_random_seed) uv += poe_sat(random_seed * random_seed_multi);
	vec4 s = texture(mask_tex, uv);
	float m = mix(0.0, s.x, use_r);
	m = mix(m, s.y, use_g);
	m = mix(m, s.z, use_b);
	m = mix(m, s.w, use_a);
	albedo.a = poe_sat(albedo.a * m);
}

// @graph general/alpha_smoothstep.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @param steepness_value float 0.0 "Steepness_value"
// @param center_value float 0.5 "Center_value"
// @status unverified
void poeg_alpha_smoothstep(inout vec4 albedo, float steepness_value, float center_value) {
	albedo.a = poe_sat(poe_ss(center_value, steepness_value, albedo.a));
}

// @graph general/alphaoperations/alpha_multiply.fxgraph
// @stage Texturing_Final
// @slot inout albedo AlbedoColor
// @param intensity float 1.0 "Intensity"
// @status unverified
void poeg_alpha_multiply(inout vec4 albedo, float intensity) {
	albedo.a = poe_sat(albedo.a * intensity);
}

// @graph general/alphaoperations/alpha_smoothstepfade.fxgraph
// @stage VertexInit Texturing
// @slot inout albedo AlbedoColor
// @engine vtx_color VertexColor
// @param threshold float 0.0 "02. Threshold"
// @param steepness float 0.65 "01. Steepness"
// @status unverified
void poeg_alpha_smoothstepfade(inout vec4 albedo, vec4 vtx_color, float threshold, float steepness) {
	float omv = 1.0 - vtx_color.a;
	albedo.a = poe_ss(omv, threshold * omv + steepness, albedo.a);
}

// @graph general/alphaoperations/mask_albedoluminance.fxgraph
// @stage VertexInit Texturing_Init
// @slot inout albedo AlbedoColor
// @engine vtx_color VertexColor
// @param luminance_smoothstep vec2 0.5,0.5 "00. Luminance Smoothstep"
// @param center_by_alpha_saturated bool false "- Center Curve By Alpha Saturated"
// @param center_by_alpha bool false "- Center Curve By Alpha"
// @param use_inverted_luminance bool false "- Use Inverted Luminance"
// @param luminance_power float 0.3 "01. Albedo Luminance Power"
// @param op_add bool false "02. Add"
// @param op_subtract bool false "03. Subtract"
// @status unverified
// TODO(port): the "- Center Curve Ranges" FitRange is an identity (0..1 -> 0..1) constant
// in the graph and is not a custom parameter; kept inline.
void poeg_mask_albedoluminance(inout vec4 albedo, vec4 vtx_color, vec2 luminance_smoothstep, bool center_by_alpha_saturated,
		bool center_by_alpha, bool use_inverted_luminance, float luminance_power, bool op_add, bool op_subtract) {
	float center = luminance_smoothstep.x;
	if (center_by_alpha) {
		float c = poe_fit(vtx_color.a, 0.0, 1.0, 0.0, 1.0);
		center = center_by_alpha_saturated ? poe_sat(c) : c;
	}
	float lum = poe_luma(albedo.rgb);
	if (use_inverted_luminance) lum = 1.0 - lum;
	float m = poe_sat(pow(poe_ss(center, luminance_smoothstep.y, lum), luminance_power));
	float a = albedo.a;
	albedo.a = op_subtract ? a - m : (op_add ? m + a : a * m);
}

// @graph general/alphaoperations/mask_height.fxgraph
// @stage VertexInit Texturing_Init
// @slot in vtx_pos VertexPosition
// @slot inout albedo AlbedoColor
// @param mask_smoothstep vec2 1,0.55 "02. Mask Smoothstep"
// @param mask_height_feather vec2 1,0.5 "00. Mask Height & Feather"
// @param invert_mask bool false "01. Invert Mask"
// @param op_add bool false "Add"
// @param op_subtract bool false "Subtract"
// @status unverified
void poeg_mask_height(vec3 vtx_pos, inout vec4 albedo, vec2 mask_smoothstep, vec2 mask_height_feather, bool invert_mask, bool op_add, bool op_subtract) {
	float h = poe_sat(poe_divide(vtx_pos.z - (mask_height_feather.x * -100.0), mask_height_feather.y * 100.0));
	if (invert_mask) h = 1.0 - h;
	float s = poe_ss(mask_smoothstep.x, mask_smoothstep.y, h);
	float a = albedo.a;
	albedo.a = op_subtract ? poe_sat(a - s) : (op_add ? a + s : a * s);
}

// @graph general/alphaoperations/mask_lumatex.fxgraph
// @stage VertexInit UVSetup Texturing_Init
// @slot in uv UV
// @slot in vtx_uv VertexUV
// @slot in world_pos WorldPosition
// @slot inout albedo AlbedoColor
// @engine time Time
// @engine random_seed RandomSeed
// @engine uv2 VertexVariance
// @texture luma_tex filter_linear_mipmap,repeat_enable "01. Luma Texture"
// @param use_vertex_uv bool false "00. Original UV or Vertex Local UV"
// @param world_space_uv bool false "00. World Space UV"
// @param luma_tile vec2 1,1 "03. Luma Texture Tile"
// @param luma_scroll vec2 0,0 "04. Luma Texture Scroll"
// @texture muddle_tex filter_linear_mipmap,repeat_enable "05. Muddle Tex"
// @param muddle_freq float 1.0 "05. Muddle Tex freq"
// @param muddle_scroll vec2 -0.1,0 "05. Muddle Tex scroll"
// @param muddle_intensity float 0.0 "05. Muddle Tex intensity"
// @param seed_intensity float 0.0 "- Particle Random Seed Intensity"
// @param luma_power float 1.0 "02. Luma Texture Power"
// @param op_add bool false "06. Add"
// @param op_subtract bool false "07. Subtract"
// @status unverified
void poeg_mask_lumatex(vec2 uv, vec2 vtx_uv, vec3 world_pos, inout vec4 albedo, float time, float random_seed, vec2 uv2,
		sampler2D luma_tex, bool use_vertex_uv, bool world_space_uv, vec2 luma_tile, vec2 luma_scroll,
		sampler2D muddle_tex, float muddle_freq, vec2 muddle_scroll, float muddle_intensity,
		float seed_intensity, float luma_power, bool op_add, bool op_subtract) {
	vec2 buv = use_vertex_uv ? vtx_uv : uv;
	if (world_space_uv) buv = world_pos.xy * 0.001;
	vec2 luv = buv * luma_tile + time * luma_scroll;
	luv = poe_muddletex(muddle_tex, false, luv, muddle_freq, muddle_scroll, muddle_intensity, uv2.x, time);
	luv += (random_seed - 0.5) * 2.0 * seed_intensity;
	float lum = poe_luma(texture(luma_tex, luv).rgb);
	float m = poe_sat(pow(lum, luma_power));
	float a = albedo.a;
	albedo.a = op_subtract ? a - m : (op_add ? a + m : a * m);
}

// @graph general/alphaoperations/mask_luminance.fxgraph
// @stage VertexInit Texturing_Init
// @slot inout albedo AlbedoColor
// @engine vtx_color VertexColor
// @param invert_luminance bool false "- Invert Luminance"
// @param fade_power vec2 1,1 "01. Fade In & Fade Out Power"
// @param disable_fade_in bool false "- Disable Fade-In"
// @param fade_range vec2 -1,0 "00. Fade Range"
// @status unverified
void poeg_mask_luminance(inout vec4 albedo, vec4 vtx_color, bool invert_luminance, vec2 fade_power, bool disable_fade_in, vec2 fade_range) {
	float lum = poe_luma(albedo.rgb);
	if (invert_luminance) lum = 1.0 - lum;
	float fade = disable_fade_in ? pow(vtx_color.a, fade_power.y)
			: poe_sat(4.0 * pow(vtx_color.a, fade_power.y) * pow(1.0 - vtx_color.a, fade_power.x));
	float add = poe_fit(fade, 0.0, 1.0, fade_range.x, fade_range.y);
	albedo.a = albedo.a * (lum + add);
}

// @graph general/alphaoperations/mask_radial.fxgraph
// @stage VertexInit Texturing_Init
// @slot in vtx_pos VertexPosition
// @slot in world_pos WorldPosition
// @slot inout albedo AlbedoColor
// @engine time Time
// @engine model_origin ModelOrigin
// @engine model_scale ModelScale
// @param radial_center_steepness vec2 0.45,0.7 "02. Radial Mask Center & Steepness"
// @param time_speed float 0.5 "06. Time Speed"
// @param time_power float 1.0 "07. Time Power"
// @param inverse_time bool false "08. Inverse Time"
// @param time_start_end vec2 2.5,0 "09. Time Start & End Values"
// @param radius_by_time bool false "05. Radius By Time"
// @param radial_frequency float 1.0 "01. Radial Frequency"
// @param use_ground_projection bool false "00. Use Ground Projection"
// @param move_mask vec3 0,0,0 "04. Move Mask ( X Y Z )"
// @param reverse_mask bool false "03. Reverse Mask"
// @param op_add bool false "Add"
// @param op_subtract bool false "Subtract"
// @status unverified-partial
// TODO(port): StartTime is taken as max(tool_time, start_time); in game only `time` is known,
// so the time-driven radius assumes the effect started at time 0. model_origin/model_scale are
// new engine inputs (world transform translation and x-axis scale).
void poeg_mask_radial(vec3 vtx_pos, vec3 world_pos, inout vec4 albedo, float time, vec3 model_origin, float model_scale,
		vec2 radial_center_steepness, float time_speed, float time_power, bool inverse_time, vec2 time_start_end, bool radius_by_time,
		float radial_frequency, bool use_ground_projection, vec3 move_mask, bool reverse_mask, bool op_add, bool op_subtract) {
	float center = radial_center_steepness.x;
	if (radius_by_time) {
		float t = poe_sat(pow(time * time_speed, time_power));
		if (inverse_time) t = 1.0 - t;
		center = poe_fit(t, 0.0, 1.0, time_start_end.x, time_start_end.y);
	}
	float freq = use_ground_projection ? 0.01 * radial_frequency / model_scale : 0.01 * radial_frequency;
	float dist = use_ground_projection ? length((world_pos - model_origin).xy + move_mask.xy * 100.0)
			: length(vtx_pos + move_mask * 100.0);
	float m = poe_ss(center, radial_center_steepness.y, sin(freq * dist));
	if (reverse_mask) m = 1.0 - m;
	float a = albedo.a;
	albedo.a = op_subtract ? a - m : (op_add ? a + m : a * m);
}

// @graph general/alphaoperations/mask_uvscroll.fxgraph
// @stage VertexInit PixelInit Texturing_Init
// @slot in uv UV
// @slot in vtx_uv VertexUV
// @slot inout albedo AlbedoColor
// @engine vtx_color VertexColor
// @param mask_range vec2 0,0 "03. Mask Range"
// @param reverse_direction bool true "- Reverse Direction"
// @param alpha_power float 1.0 "00. Alpha Power"
// @param use_vertex_uv bool false "- Use Vertex UV"
// @param polar_coordinates bool false "- Polar Coordinates UVs"
// @param u_or_v_mask bool false "- U or V Mask"
// @param erosion_range vec2 -1,1 "02. Erosion Range"
// @param erosion_intensity float 0.0 "01. Erosion Intensity"
// @status unverified
void poeg_mask_uvscroll(vec2 uv, vec2 vtx_uv, inout vec4 albedo, vec4 vtx_color, vec2 mask_range, bool reverse_direction, float alpha_power,
		bool use_vertex_uv, bool polar_coordinates, bool u_or_v_mask, vec2 erosion_range, float erosion_intensity) {
	vec2 c = use_vertex_uv ? vtx_uv : uv;
	if (polar_coordinates) c = poe_polar(c - 0.5);
	float cc = u_or_v_mask ? c.y : c.x;
	float steep = poe_fit(pow(poe_sat(vtx_color.a), alpha_power), 0.0, 1.0, -1.0, 1.0);
	float s0 = poe_ss(reverse_direction ? 1.0 : 0.0, steep, cc);
	float m = 4.0 * (s0 * (1.0 - s0));
	float s1 = poe_ss(mask_range.x, mask_range.y, m);
	float lum = poe_luma(albedo.rgb);
	albedo.a = poe_sat(mix(lum * s1, lum + poe_fit(s1, 0.0, 1.0, erosion_range.x, erosion_range.y), erosion_intensity));
}

// @graph general/alphaoperations/spherical_alphamask.fxgraph
// @stage Texturing Texturing_Init
// @slot in world_pos WorldPosition
// @slot inout albedo AlbedoColor
// @engine model_origin ModelOrigin
// @engine model_scale ModelScale
// @param mask_intensity float 0.0 "03. Mask Intensity"
// @param mask_smoothstep vec2 0.5,0.5 "04. Mask Smoothstep"
// @param mask_position vec3 0,0,0 "01. Mask Position"
// @param mask_scale vec3 1,1,1 "05. Mask Scale"
// @param mask_radius float 500.0 "00. Mask Radius"
// @param invert_mask bool false "02. Invert Mask"
// @status unverified-partial
// TODO(port): model_origin/model_scale are new engine inputs (ModelOrigin / ModelTransformDecompose.scale.x).
void poeg_spherical_alphamask(vec3 world_pos, inout vec4 albedo, vec3 model_origin, float model_scale,
		float mask_intensity, vec2 mask_smoothstep, vec3 mask_position, vec3 mask_scale, float mask_radius, bool invert_mask) {
	float d = length((world_pos - model_origin + mask_position) * mask_scale) / (mask_radius * model_scale);
	d = poe_sat(invert_mask ? 1.0 - d : d);
	float ss = poe_ss(mask_smoothstep.x, mask_smoothstep.y, d);
	albedo.a = mix(albedo.a, albedo.a * mask_intensity, ss);
}

// @graph general/basiccolour.fxgraph
// @stage VertexInit Texturing_Init
// @slot in uv UV
// @slot inout albedo AlbedoColor
// @slot inout specular_power SpecularPower
// @slot inout specular_color SpecularColor
// @engine vtx_color VertexColor
// @texture base_color_texture filter_linear_mipmap,repeat_enable,source_color "base_color_texture"
// @param specular_exponent float 5.0 "specular_exponent"
// @status unverified
void poeg_basiccolour(vec2 uv, inout vec4 albedo, inout float specular_power, inout vec3 specular_color, vec4 vtx_color,
		sampler2D base_color_texture, float specular_exponent) {
	albedo = texture(base_color_texture, uv) * vtx_color;
	specular_power = specular_exponent;
	specular_color = vec3(0.0);
}

// @graph general/basiccolour_solidcolor.fxgraph
// @stage VertexInit Texturing_Init
// @slot inout albedo AlbedoColor
// @slot inout specular_power SpecularPower
// @slot inout specular_color SpecularColor
// @engine vtx_color VertexColor
// @param alpha float 1.0 "Alpha"
// @param color color3 1,1,1 "Color"
// @param brightness float 1.0 "Brightness"
// @status unverified
void poeg_basiccolour_solidcolor(inout vec4 albedo, inout float specular_power, inout vec3 specular_color, vec4 vtx_color,
		float alpha, vec3 color, float brightness) {
	albedo = vec4(color * brightness, alpha) * vtx_color;
	specular_power = 5.0; // PoE: 5.0
	specular_color = vec3(0.0);
}

// @graph general/basiccolourdispersion.fxgraph
// @stage VertexInit Texturing_Init
// @slot in uv UV
// @slot inout albedo AlbedoColor
// @engine vtx_color VertexColor
// @texture base_color_texture filter_linear_mipmap,repeat_enable,source_color "base_color_texture"
// @param dispersion vec2 0.02,0.02 "Dispersion"
// @param lod float 0.0 "Lod"
// @status unverified
void poeg_basiccolourdispersion(vec2 uv, inout vec4 albedo, vec4 vtx_color, sampler2D base_color_texture, vec2 dispersion, float lod) {
	albedo = vec4(poe_dispersed(base_color_texture, uv, dispersion, lod).xyz, 1.0) * vtx_color;
}

// @graph general/basiccolourlod.fxgraph
// @stage VertexInit Texturing_Init
// @slot in uv UV
// @slot inout albedo AlbedoColor
// @slot inout specular_power SpecularPower
// @slot inout specular_color SpecularColor
// @engine vtx_color VertexColor
// @param lod float 0.0 "lod"
// @texture base_color_texture filter_linear_mipmap,repeat_enable,source_color "base_color_texture"
// @status unverified
void poeg_basiccolourlod(vec2 uv, inout vec4 albedo, inout float specular_power, inout vec3 specular_color, vec4 vtx_color,
		float lod, sampler2D base_color_texture) {
	albedo = textureLod(base_color_texture, uv, lod) * vtx_color;
	specular_power = 5.0; // PoE: 5.0
	specular_color = vec3(0.0);
}

// @graph general/basiccolourwithchormaabb.fxgraph
// @stage VertexInit Texturing_Init
// @slot in uv UV
// @slot inout albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @slot inout specular_power SpecularPower
// @slot inout specular_color SpecularColor
// @engine vtx_color VertexColor
// @texture base_color_texture filter_linear_mipmap,repeat_enable,source_color "base_color_texture"
// @param specular_exponent float 5.0 "specular_exponent"
// @param uv_dispersion vec2 0.02,0.02 "UV_dispersion"
// @status unverified
void poeg_basiccolourwithchormaabb(vec2 uv, inout vec4 albedo, inout vec3 emissive, inout float specular_power, inout vec3 specular_color,
		vec4 vtx_color, sampler2D base_color_texture, float specular_exponent, vec2 uv_dispersion) {
	albedo = texture(base_color_texture, uv) * vtx_color;
	emissive = poe_dispersed(base_color_texture, uv, uv_dispersion, 0.0).xyz;
	specular_power = specular_exponent;
	specular_color = vec3(0.0);
}

// @graph general/camerafade_noise.fxgraph
// @stage Texturing
// @slot in uv UV
// @slot in world_pos WorldPosition
// @slot inout albedo AlbedoColor
// @engine camera_pos CameraPosition
// @param noise_steepness float 0.5 "04.Noise_Steepness"
// @param noise_uv_tiling float 100.0 "03.Noise_UV_Tiling"
// @param min_distance_to_fade float 600.0 "01.Min_Distance_To_Fade"
// @param max_distance_to_fade float 700.0 "02.Max_Distance_To_Fade"
// @status unverified
void poeg_camerafade_noise(vec2 uv, vec3 world_pos, inout vec4 albedo, vec3 camera_pos, float noise_steepness, float noise_uv_tiling,
		float min_distance_to_fade, float max_distance_to_fade) {
	float d = length(world_pos - (camera_pos - vec3(0.0, 0.0, -50.0)));
	float fade = poe_sat(poe_fit(d, min_distance_to_fade, max_distance_to_fade, 0.0, 1.0));
	float n = poe_vn(vec3(uv, 0.0) * noise_uv_tiling);
	albedo.a = poe_ss(n, noise_steepness, albedo.a * fade);
}

// @graph general/channels/channel_lookupcolor.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @slot inout subsurface SubsurfaceColor
// @slot inout specular SpecularColor
// @slot inout ambient_occlusion AmbientOcclusion
// @param lookup_r curve 0,0,1,1;1,1,1,1 "Color Look Up RGB R"
// @param lookup_g curve 0,0,1,1;1,1,1,1 "Color Look Up RGB G"
// @param lookup_b curve 0,0,1,1;1,1,1,1 "Color Look Up RGB B"
// @param lookup_a curve 0,1,1,1;1,1,1,1 "Color Look Up RGB A"
// @param channel_selection int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient Occlusion} Albedo "Channel Selection"
// @param final_color_multiplier float 1.0 "Final Color Multiplier"
// @param hdr_limiter float 10.0 "HDR Limiter"
// @status unverified-partial
// TODO(port): Ambient Occlusion is the PoE indirect.w channel; mapped to a new float slot
// `ambient_occlusion`. Spline key tangents of the defaults are approximated as linear/flat.
void poeg_channel_lookupcolor_channels(inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular, inout float ambient_occlusion,
		sampler2D lookup_r, sampler2D lookup_g, sampler2D lookup_b, sampler2D lookup_a, int channel_selection, float final_color_multiplier, float hdr_limiter) {
	vec3 src = poe_channelget(channel_selection, albedo, emissive, subsurface, specular, ambient_occlusion, 0.0);
	float x = src.x;
	vec3 r = PLOOKUP_T(lookup_r, lookup_g, lookup_b, lookup_a, x, final_color_multiplier, hdr_limiter);
	if (channel_selection == 0) albedo.rgb = r;
	else if (channel_selection == 1) albedo.a = r.x;
	else if (channel_selection == 2) emissive = r;
	else if (channel_selection == 3) subsurface = r;
	else if (channel_selection == 4) specular = r;
	else if (channel_selection == 5) ambient_occlusion = r.x;
}

// @graph general/channels/channel_rgbmultiplier.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @slot inout subsurface SubsurfaceColor
// @slot inout specular SpecularColor
// @slot inout ambient_occlusion AmbientOcclusion
// @param adjustment_curve curve 0,0,1,1;1,1,1,1 "Adjustment Curve"
// @param channel_selection int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient Occlusion} Albedo "Channel Selection"
// @param rgb_multiplier color3 0.75,0.75,1 "RGB Multiplier"
// @status unverified-partial
// TODO(port): Max3(curve(sel), 0) * multiplier is applied per component and written back to the
// selected channel; ordering of the final write was inferred from the node list.
void poeg_channel_rgbmultiplier(inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular, inout float ambient_occlusion,
		sampler2D adjustment_curve, int channel_selection, vec3 rgb_multiplier) {
	vec3 src = poe_channelget(channel_selection, albedo, emissive, subsurface, specular, ambient_occlusion, 0.0);
	vec3 v = max(vec3(poe_curvetex(adjustment_curve, src.x), poe_curvetex(adjustment_curve, src.y), poe_curvetex(adjustment_curve, src.z)), vec3(0.0)) * rgb_multiplier;
	if (channel_selection == 0) albedo.rgb = v;
	else if (channel_selection == 1) albedo.a = v.x;
	else if (channel_selection == 2) emissive = v;
	else if (channel_selection == 3) subsurface = v;
	else if (channel_selection == 4) specular = v;
	else if (channel_selection == 5) ambient_occlusion = v.x;
}

// @graph general/channels/channeltochannel.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @slot inout subsurface SubsurfaceColor
// @slot inout specular SpecularColor
// @slot inout ambient_occlusion AmbientOcclusion
// @slot inout glossiness Glossiness
// @param to_channel int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient Occlusion,Glossiness} Albedo "To Channel"
// @param adjustment_curve curve 0,0,1,1;1,1,1,1 "Adjustment Curve"
// @param from_channel int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient Occlusion,Glossiness} Albedo "From Channel"
// @param operation int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color Saturation,Color Hue} Override "Operation"
// @param operations_scalar float 0.0 "Operations Scalar"
// @status unverified-partial
// TODO(port): the Threshold branch is ported literally (centre and input both the adjusted
// source), and Color Saturation/Hue pass the scalar straight to RemapHue; the elided
// intermediate nodes were not individually verified.
void poeg_channeltochannel(inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular, inout float ambient_occlusion, inout float glossiness,
		int to_channel, sampler2D adjustment_curve, int from_channel, int operation, float operations_scalar) {
	vec3 src = poe_channelget(from_channel, albedo, emissive, subsurface, specular, ambient_occlusion, glossiness);
	vec3 b = max(vec3(poe_curvetex(adjustment_curve, src.x), poe_curvetex(adjustment_curve, src.y), poe_curvetex(adjustment_curve, src.z)), vec3(0.0));
	vec3 a = poe_channelget(to_channel, albedo, emissive, subsurface, specular, ambient_occlusion, glossiness);
	vec3 r = poe_channelop(operation, a, b, operations_scalar);
	if (to_channel == 0) albedo.rgb = r;
	else if (to_channel == 1) albedo.a = r.x;
	else if (to_channel == 2) emissive = r;
	else if (to_channel == 3) subsurface = r;
	else if (to_channel == 4) specular = r;
	else if (to_channel == 5) ambient_occlusion = r.x;
	else if (to_channel == 6) glossiness = r.x;
}

// @graph general/col_rgb_mult.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @param col_rgb_mult color3 1,1,1 "Col_RGB_Mult"
// @param multiplier float 1.0 "Multiplier"
// @status unverified
void poeg_col_rgb_mult(inout vec4 albedo, vec3 col_rgb_mult, float multiplier) {
	albedo.rgb = col_rgb_mult * albedo.rgb * multiplier;
}

// @graph general/colorcorrection/add_emissive.fxgraph
// @stage Texturing_Init
// @slot inout emissive EmissiveColor
// @param rgb_add_intensity vec4 1,1,1,1 "00. RGB Add & Intensity"
// @status unverified
void poeg_add_emissive(inout vec3 emissive, vec4 rgb_add_intensity) {
	emissive = (emissive + rgb_add_intensity.xyz) * rgb_add_intensity.w;
}

// @graph general/colorcorrection/albedo_coloroverride.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @param color color3 1,1,1 "00. Color"
// @param final_intensity float 1.0 "01. Final Intensity"
// @status unverified
void poeg_albedo_coloroverride(inout vec4 albedo, vec3 color, float final_intensity) {
	albedo.rgb = color * final_intensity;
}

// @graph general/colorcorrection/albedomulti_byalpha.fxgraph
// @stage VertexInit Texturing
// @slot inout albedo AlbedoColor
// @engine vtx_color VertexColor
// @param alpha_power float 1.0 "05. Alpha Power"
// @param range_start_end vec2 0,1 "00. Range Start & End"
// @param values_over_range vec2 0,1 "01. Values Over Range"
// @param final_value_boost float 1.0 "02. Final Value Boost"
// @param alpha_channel_influence float 1.0 "04. Alpha Channel Influence"
// @param multiply_with_alpha bool false "03. Multiply with Alpha Channel"
// @status unverified
void poeg_albedomulti_byalpha(inout vec4 albedo, vec4 vtx_color, float alpha_power, vec2 range_start_end, vec2 values_over_range,
		float final_value_boost, float alpha_channel_influence, bool multiply_with_alpha) {
	float p = pow(poe_sat(vtx_color.a), alpha_power);
	float r = poe_sat(poe_fit(p, range_start_end.x, range_start_end.y, 0.0, 1.0));
	float v = poe_sat(poe_fit(r, 0.0, 1.0, values_over_range.x, values_over_range.y)) * final_value_boost;
	float mult = multiply_with_alpha ? pow(albedo.a * v, alpha_channel_influence) : v;
	albedo.rgb *= mult;
}

// @graph general/colorcorrection/albedomulti_fromalpha.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @param intensity float 0.0 "00. Intensity"
// @param alpha_mask_smoothstep vec2 0.5,0.5 "01. Alpha Mask Smoothstep"
// @param alpha_power float 1.0 "02. Alpha Power"
// @param invert_alpha bool false "- Invert Alpha"
// @status unverified
void poeg_albedomulti_fromalpha(inout vec4 albedo, float intensity, vec2 alpha_mask_smoothstep, float alpha_power, bool invert_alpha) {
	float pa = pow(albedo.a, alpha_power);
	float m = poe_ss(alpha_mask_smoothstep.x, alpha_mask_smoothstep.y, invert_alpha ? pa : 1.0 - pa);
	albedo.rgb = mix(albedo.rgb, albedo.rgb * intensity, m);
}

// @graph general/colorcorrection/albedosaturation.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @param target_saturation float 1.0 "00. Target Saturation (Negative Inverts Color)"
// @status unverified
void poeg_albedosaturation(inout vec4 albedo, float target_saturation) {
	albedo.rgb = poe_remap_hue(albedo.rgb, 0.0, poe_fit(target_saturation, 0.0, 1.0, 0.0, 0.5), 0.5);
}

// @graph general/colorcorrection/alphamulti_albedo.fxgraph
// @stage VertexInit Texturing
// @slot inout albedo AlbedoColor
// @engine vtx_color VertexColor
// @param threshold float 0.5 "- Threshold"
// @param alpha_presmoothstep vec2 0.5,0.5 "- Alpha PreSmoothstep"
// @param by_alpha_range vec2 0,1 "01. By Alpha Range"
// @param alpha_power float 50.0 "00. Alpha Power"
// @param bias float 5.0 "04. Bias"
// @param fixed_bias bool false "03. Fixed Bias"
// @param scale float 1.0 "02. Scale"
// @status unverified
void poeg_alphamulti_albedo(inout vec4 albedo, vec4 vtx_color, float threshold, vec2 alpha_presmoothstep, vec2 by_alpha_range,
		float alpha_power, float bias, bool fixed_bias, float scale) {
	float e = fixed_bias ? bias : poe_fit(poe_sat(vtx_color.a), by_alpha_range.x, by_alpha_range.y, alpha_power, 0.0);
	float pre = poe_ss(alpha_presmoothstep.x, alpha_presmoothstep.y, albedo.a);
	vec3 rgb = mix(albedo.rgb, albedo.rgb * pow(pre, e), poe_sat(scale));
	float a = poe_ss(1.0 - vtx_color.a, clamp(vtx_color.a, 0.0, threshold), albedo.a);
	albedo = vec4(rgb, a);
}

// @graph general/colorcorrection/colorcontrast_albedo.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @param center_steepness vec2 0.5,0.5 "00. Center & Steepness"
// @status unverified
void poeg_colorcontrast_albedo(inout vec4 albedo, vec2 center_steepness) {
	albedo.rgb = vec3(poe_ss(center_steepness.x, center_steepness.y, albedo.r),
			poe_ss(center_steepness.x, center_steepness.y, albedo.g),
			poe_ss(center_steepness.x, center_steepness.y, albedo.b));
}

// @graph general/colorcorrection/data_luminancefromalpha.fxgraph
// @stage Texturing_Final Texturing_Calc Texturing Texturing_Init
// @slot inout albedo AlbedoColor
// @param stage_selection int{Texturing Init,Texturing,Texturing Calc,Texturing Final} Texturing_Init "Stage Selection"
// @status unverified-partial
// TODO(port): the PoE graph runs this at one chosen pipeline stage; a flat function has no
// stages, so stage_selection is accepted but the write always happens.
void poeg_data_luminancefromalpha(inout vec4 albedo, int stage_selection) {
	albedo.rgb = vec3(albedo.a);
}

// @graph general/colorcorrection/rgbmult_specular.fxgraph
// @stage Texturing
// @slot inout specular SpecularColor
// @param saturation float 0.0 "02. Saturation"
// @param specular_multiplier color3 1,1,1 "00. Specular Multiplier ( R G B )"
// @param final_intensity float 1.0 "01. Final Intensity"
// @status unverified
void poeg_rgbmult_specular(inout vec3 specular, float saturation, vec3 specular_multiplier, float final_intensity) {
	vec3 c = specular * specular_multiplier * final_intensity;
	specular = poe_remap_hue(c, 1.0, poe_fit(clamp(saturation, -1.0, 1.0), 0.0, 1.0, 0.5, 1.0), 0.5);
}

// @graph general/colorcorrection/specular_coloroverride.fxgraph
// @stage Texturing
// @slot inout specular SpecularColor
// @param color color3 1,1,1 "00. Color"
// @param final_intensity float 1.0 "02. Final Intensity"
// @status unverified
void poeg_specular_coloroverride(inout vec3 specular, vec3 color, float final_intensity) {
	specular = color * final_intensity;
}

// @graph general/colorcorrection/sss_coloroverride.fxgraph
// @stage Texturing
// @slot inout subsurface SubsurfaceColor
// @slot inout translucency Translucency
// @slot inout front_scattering FrontScattering
// @param color color3 1,1,1 "00. Color"
// @param final_intensity float 1.0 "02. Final Intensity"
// @param sss_translucency_front_scattering vec2 0.6,0.25 "01. SSS Translucency & FrontScattering"
// @status unverified
void poeg_sss_coloroverride(inout vec3 subsurface, inout float translucency, inout float front_scattering, vec3 color, float final_intensity,
		vec2 sss_translucency_front_scattering) {
	subsurface = color * final_intensity;
	translucency = sss_translucency_front_scattering.x;
	front_scattering = 1.0; // PoE: constant
}

// @graph general/colorcorrection/vibrance_albedo.fxgraph
// @stage Texturing_Final
// @slot inout albedo AlbedoColor
// @param range float 1.0 "- Range"
// @param hue color3 1,0.35,0.1 "- Hue"
// @param rgb_channel_boost color3 1,1,1 "- RGB Channel Boost"
// @param intensity float 1.0 "- Intensity"
// @status unverified
void poeg_vibrance_albedo(inout vec4 albedo, float range, vec3 hue, vec3 rgb_channel_boost, float intensity) {
	albedo.rgb = intensity * (poe_vibrance(range * poe_luma(albedo.rgb), hue) * rgb_channel_boost);
}

// @graph general/colorcorrection/vibrance_emissive_texfinal.fxgraph
// @stage Texturing_Final
// @slot inout emissive EmissiveColor
// @param range float 1.0 "- Range"
// @param hue color3 1,0.35,0.1 "- Hue"
// @param rgb_channel_boost color3 1,1,1 "- RGB Channel Boost"
// @param intensity float 1.0 "- Intensity"
// @status unverified
void poeg_vibrance_emissive_texfinal(inout vec3 emissive, float range, vec3 hue, vec3 rgb_channel_boost, float intensity) {
	emissive = intensity * (poe_vibrance(range * poe_luma(emissive), hue) * rgb_channel_boost);
}

// @graph general/colorcorrection/vtx_v_mask_albedomulti.fxgraph
// @stage VertexInit Texturing
// @slot in vtx_uv VertexUV
// @slot inout albedo AlbedoColor
// @param intensity float 0.0 "00. Intensity"
// @param mask_smoothstep vec2 0.5,0.5 "03. Mask Smoothstep"
// @param radius_to_polar bool false "- RadiusToPolar Mask"
// @param v_mask_move float 0.0 "02. V Mask Move"
// @param v_mask_scale float 1.0 "01. V Mask Scale"
// @param invert_mask bool false "04. Invert Mask"
// @status unverified-partial
// TODO(port): the graph passes the scalar v through Length3; read as abs(v + move) * scale,
// not verified against the exact node wiring.
void poeg_vtx_v_mask_albedomulti(vec2 vtx_uv, inout vec4 albedo, float intensity, vec2 mask_smoothstep, bool radius_to_polar,
		float v_mask_move, float v_mask_scale, bool invert_mask) {
	float v = radius_to_polar ? poe_polar(vtx_uv - 0.5).y : vtx_uv.y;
	float m = abs(v + v_mask_move) * v_mask_scale;
	float m2 = 4.0 * (m * (1.0 - m));
	float s = poe_sat(poe_ss(mask_smoothstep.x, mask_smoothstep.y, invert_mask ? 1.0 - m2 : m2));
	albedo.rgb = mix(albedo.rgb, albedo.rgb * intensity, s);
}

// @graph general/contactprojectivedecal.fxgraph
// @stage PixelInit Texturing_Final
// @slot inout uv UV
// @slot inout world_pos WorldPosition
// @slot inout albedo AlbedoColor
// @slot in tbn_normal TBNNormal
// @engine camera_pos CameraPosition
// @engine screen_uv ScreenUV
// @engine depth_texture SceneDepth
// @engine inv_proj InvProjection
// @engine view View
// @engine premultiplied_blend IsPremultipliedAlphaBlend
// @param fade_dist float 50.0 "Fade dist"
// @status unverified-partial
// TODO(port): needs DepthProjection (world point reprojected from the scene depth at this pixel),
// GetScreenspaceWorldToUvTBN (dFdx/dFdy cotangent frame) and the compile-time blend-mode flag
// (new engine input premultiplied_blend). Only the fade/alpha part is ported; the UV and
// world-position offsets are left unchanged.
void poeg_contactprojectivedecal(inout vec2 uv, inout vec3 world_pos, inout vec4 albedo, vec3 tbn_normal, vec3 camera_pos, vec2 screen_uv,
		sampler2D depth_texture, mat4 inv_proj, mat4 view, bool premultiplied_blend, float fade_dist) {
	float z = 0.0; // TODO(port): Transform(view_dir_local, world_to_uv).z
	float f = 1.0 - poe_sat(z / fade_dist);
	albedo.a *= f;
	if (premultiplied_blend) albedo.rgb *= f;
}

// @graph general/contactrender.fxgraph
// @stage UVSetup_Calc Texturing
// @slot in world_pos WorldPosition
// @slot inout albedo AlbedoColor
// @engine camera_pos CameraPosition
// @engine bottom_world_pos DepthWorldPosition
// @param distance_center_steepness vec2 2,1 "Distance Center & Steepness"
// @param fade_distance float 50.0 "Distance"
// @param alpha_test_threshold float 0.0 "AlphaTest Threshold"
// @param invert_mask bool false "Invert_Mask"
// @status unverified-partial
// TODO(port): DepthDistance needs the scene-depth world position (new engine input
// bottom_world_pos); the node discards when the distance is negative. The AlphaTest connection
// pixel slot is dropped (discard is applied directly).
void poeg_contactrender(vec3 world_pos, inout vec4 albedo, vec3 camera_pos, vec3 bottom_world_pos,
		vec2 distance_center_steepness, float fade_distance, float alpha_test_threshold, bool invert_mask) {
	float dd = length(bottom_world_pos - camera_pos) - length(world_pos - camera_pos);
	if (dd < 0.0) discard;
	float s = poe_sat(poe_ss(distance_center_steepness.x, distance_center_steepness.y, dd / fade_distance));
	albedo.a *= invert_mask ? s : 1.0 - s;
	if (albedo.a < alpha_test_threshold) discard;
}

// @graph general/contactrenderprojectivedecal.fxgraph
// @stage UVSetup Texturing_Final
// @slot inout uv UV
// @slot inout world_pos WorldPosition
// @slot inout albedo AlbedoColor
// @engine camera_pos CameraPosition
// @engine screen_uv ScreenUV
// @engine depth_texture SceneDepth
// @engine inv_proj InvProjection
// @engine view View
// @param fade_dist float 50.0 "Fade dist"
// @status unverified-partial
// TODO(port): DepthProjection and the world-to-UV Transform are not available as shader nodes
// here; only the fade is ported (z treated as 0), world_pos and uv are left unchanged.
void poeg_contactrenderprojectivedecal(inout vec2 uv, inout vec3 world_pos, inout vec4 albedo, vec3 camera_pos, vec2 screen_uv,
		sampler2D depth_texture, mat4 inv_proj, mat4 view, float fade_dist) {
	float z = 0.0; // TODO(port): Transform(view_dir_local, world_to_uv).z
	albedo.a *= 1.0 - poe_sat(abs(z) / fade_dist);
}

// @graph general/darkentex.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @param scale float 1.0 "scale"
// @status unverified
void poeg_darkentex(inout vec4 albedo, float scale) {
	albedo.rgb = scale * albedo.rgb;
}

// @graph general/darkentex_byalpha.fxgraph
// @stage Texturing
// @slot inout albedo AlbedoColor
// @engine vtx_color VertexColor
// @param clamp_min float 0.0 "ClampMin"
// @param clamp_max float 1.0 "ClampMax"
// @param intensity float 1.0 "Intensity"
// @param invert_alpha_value bool false "Invert Alpha Value"
// @param fade_curve float 1.0 "FadeCurve"
// @status unverified
void poeg_darkentex_byalpha(inout vec4 albedo, vec4 vtx_color, float clamp_min, float clamp_max, float intensity, bool invert_alpha_value, float fade_curve) {
	float av = invert_alpha_value ? 1.0 - vtx_color.a : vtx_color.a;
	albedo.rgb = clamp(pow(intensity * av, fade_curve), clamp_min, clamp_max) * albedo.rgb;
}

// @graph general/decals/data_groundcolor.fxgraph
// @stage UVSetup Texturing
// @slot in world_pos WorldPosition
// @slot inout albedo AlbedoColor
// @engine ground_tex GroundTexture
// @engine ground_scalemove_uv GroundScaleMoveUV
// @engine tile_ground_tiling TileGroundTiling
// @param original_color_weight float 1.0 "Original Color Weight"
// @param ground_color_max_weight float 1.0 "Ground Color Max Weight"
// @param blend_method int{Override,Max,Min} Override "Blend Method"
// @param ground_color_min_weight float 1.0 "Ground Color Min Weight"
// @param blending_weight float 1.0 "Blending Weight"
// @status unverified-partial
// TODO(port): the engine tile-ground texture and its UV inputs (ground_tex, ground_scalemove_uv,
// tile_ground_tiling) are new engine inputs. The exact weighting of the original/ground colours
// per blend method is approximated: Override = ground, Max/Min = component max/min of weighted colours.
void poeg_data_groundcolor(vec3 world_pos, inout vec4 albedo, sampler2D ground_tex, vec4 ground_scalemove_uv, float tile_ground_tiling,
		float original_color_weight, float ground_color_max_weight, int blend_method, float ground_color_min_weight, float blending_weight) {
	vec2 guv = tile_ground_tiling * world_pos.xy * ground_scalemove_uv.xy;
	vec3 g = texture(ground_tex, guv).rgb;
	vec3 o = albedo.rgb * original_color_weight;
	vec3 r = g;
	if (blend_method == 1) r = max(o, g * ground_color_max_weight);
	else if (blend_method == 2) r = min(o, g * ground_color_min_weight);
	albedo.rgb = mix(albedo.rgb, r, poe_sat(blending_weight));
}

// @graph general/decals/data_groundcolor_triplanar.fxgraph
// @stage VertexInit Texturing
// @slot in vtx_pos VertexPosition
// @slot in tbn_normal TBNNormal
// @slot inout albedo AlbedoColor
// @slot inout specular SpecularColor
// @engine random_seed RandomSeed
// @engine ground_tex GroundTexture
// @param random_offset_amount float 0.0 "Random Offset Amount"
// @param ground_tiling float 1.0 "Ground Tiling"
// @param original_color_weight float 1.0 "Original Color Weight"
// @param ground_color_max_weight float 1.0 "Ground Color Max Weight"
// @param blend_method int{Override,Max,Min} Override "Blend Method"
// @param ground_color_min_weight float 1.0 "Ground Color Min Weight"
// @param blending_weight float 1.0 "Blending Weight"
// @param apply_metallic bool true "Apply Metallic"
// @status unverified-partial
// TODO(port): the PoE graph samples the albedo/specular override atlas (albedo left half, spec right half)
// and handles metallic (albedo *= 1-metallic; specular = mix(spec, albedo, metallic)). Only the
// albedo triplanar (weights abs(n)/sum, random offset from hash33Stable(random_seed)) and the blend
// are ported; specular and apply_metallic are not applied. ground_tex is a new engine input.
void poeg_data_groundcolor_triplanar(vec3 vtx_pos, vec3 tbn_normal, inout vec4 albedo, inout vec3 specular, float random_seed, sampler2D ground_tex,
		float random_offset_amount, float ground_tiling, float original_color_weight, float ground_color_max_weight, int blend_method,
		float ground_color_min_weight, float blending_weight, bool apply_metallic) {
	vec3 off = poe_hs(vec3(random_seed)) * random_offset_amount;
	vec3 p = (vtx_pos + off) * ground_tiling * 0.01;
	vec3 w = abs(tbn_normal);
	w /= (w.x + w.y + w.z + 1e-6);
	vec3 g = texture(ground_tex, p.yz).rgb * w.x + texture(ground_tex, p.xz).rgb * w.y + texture(ground_tex, p.xy).rgb * w.z;
	vec3 o = albedo.rgb * original_color_weight;
	vec3 r = g;
	if (blend_method == 1) r = max(o, g * ground_color_max_weight);
	else if (blend_method == 2) r = min(o, g * ground_color_min_weight);
	albedo.rgb = mix(albedo.rgb, r, poe_sat(blending_weight));
}

// @graph general/decals/data_groundglossiness.fxgraph
// @stage UVSetup Texturing
// @slot in world_pos WorldPosition
// @slot inout glossiness Glossiness
// @engine ground_normal_tex GroundNormalTexture
// @engine ground_scalemove_uv GroundScaleMoveUV
// @engine tile_ground_tiling TileGroundTiling
// @param blend_method int{Override,Max,Min} Override "Blend Method"
// @param original_glossiness float 1.0 "Original Glossiness"
// @param ground_glossiness_max_weight float 1.0 "Ground Glossiness Max Weight"
// @param ground_glossiness_min_weight float 1.0 "Ground Glossiness Min Weight"
// @param blending_weight float 1.0 "Blending Weight"
// @status unverified-partial
// TODO(port): ground normal texture (glossiness in .w) is a new engine input; the blend weighting
// per method is approximated like data_groundcolor.
void poeg_data_groundglossiness(vec3 world_pos, inout float glossiness, sampler2D ground_normal_tex, vec4 ground_scalemove_uv, float tile_ground_tiling,
		int blend_method, float original_glossiness, float ground_glossiness_max_weight, float ground_glossiness_min_weight, float blending_weight) {
	vec2 guv = tile_ground_tiling * world_pos.xy * ground_scalemove_uv.xy;
	float g = texture(ground_normal_tex, guv).w;
	float o = glossiness * original_glossiness;
	float r = g;
	if (blend_method == 1) r = max(o, g * ground_glossiness_max_weight);
	else if (blend_method == 2) r = min(o, g * ground_glossiness_min_weight);
	glossiness = mix(glossiness, r, poe_sat(blending_weight));
}

// @graph general/decals/data_groundnormals_triplanar.fxgraph
// @stage VertexInit Texturing
// @slot in vtx_pos VertexPosition
// @slot inout tbn_normal TBNNormal
// @slot inout glossiness Glossiness
// @engine random_seed RandomSeed
// @engine ground_normal_tex GroundNormalTexture
// @param original_ground_normals_intensity vec2 1,0 "Original & Ground Normals Intensity"
// @param random_offset_amount float 0.0 "Random Offset Amount"
// @param ground_tiling float 1.0 "Ground Tiling"
// @param blend_method int{Override,Max,Min} Override "Blend Method"
// @param original_glossiness float 1.0 "Original Glossiness"
// @param ground_glossiness_max_weight float 1.0 "Ground Glossiness Max Weight"
// @param ground_glossiness_min_weight float 1.0 "Ground Glossiness Min Weight"
// @param glossiness_blending_weight float 100.0 "Glossiness Blending Weight"
// @param include_ambient_occlusion bool false "Include Ambient Occlusion"
// @status unverified-partial
// TODO(port): triplanar normal uses weights n*n with per-axis projected samples in the PoE graph;
// the per-axis tangent-space reorientation is not ported, ground normal xy is combined in the TBN
// frame directly (CombineTbnNormals: xy = n1.xy*s1 + n2.xy*s2, z = sqrt(max(1-dot(xy,xy),0))).
// ground_normal_tex is a new engine input; include_ambient_occlusion is accepted but unused.
void poeg_data_groundnormals_triplanar(vec3 vtx_pos, inout vec3 tbn_normal, inout float glossiness, float random_seed, sampler2D ground_normal_tex,
		vec2 original_ground_normals_intensity, float random_offset_amount, float ground_tiling, int blend_method, float original_glossiness,
		float ground_glossiness_max_weight, float ground_glossiness_min_weight, float glossiness_blending_weight, bool include_ambient_occlusion) {
	vec3 off = poe_hs(vec3(random_seed)) * random_offset_amount;
	vec3 p = (vtx_pos + off) * ground_tiling * 0.01;
	vec3 w = tbn_normal * tbn_normal;
	vec4 sx = texture(ground_normal_tex, p.yz);
	vec4 sy = texture(ground_normal_tex, p.xz);
	vec4 sz = texture(ground_normal_tex, p.xy);
	vec4 s = sx * w.x + sy * w.y + sz * w.z;
	vec2 gxy = (2.0 * s.xy - 1.0);
	vec2 xy = tbn_normal.xy * original_ground_normals_intensity.x + gxy * original_ground_normals_intensity.y;
	tbn_normal = vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0)));
	float o = glossiness * original_glossiness;
	float r = s.w;
	if (blend_method == 1) r = max(o, s.w * ground_glossiness_max_weight);
	else if (blend_method == 2) r = min(o, s.w * ground_glossiness_min_weight);
	glossiness = mix(glossiness, r, poe_sat(glossiness_blending_weight));
}

// @graph general/effectspacks/animation_tochannel.fxgraph
// @stage VertexInit PixelInit Texturing
// @slot in vtx_tmp5 VertexTmp5
// @slot inout albedo AlbedoColor
// @slot inout emissive EmissiveColor
// @slot inout subsurface SubsurfaceColor
// @slot inout specular SpecularColor
// @slot inout ambient_occlusion AmbientOcclusion
// @slot inout glossiness Glossiness
// @param channel_selection int{Albedo,Alpha,Emissive,Subsurface,Specular,Ambient Occlusion,Glossiness} Albedo "Channel Selection"
// @param interpolation_curve curve 0,1,-1,-1;1,0,-1,-1 "Interpolation Curve"
// @param operation int{Add,Subtract,Multiply,Override,Max,Min,Erosion,Threshold,Color Saturation,Color Hue} Override "Operation"
// @param operations_scalar float 0.0 "Operations Scalar"
// @status unverified-partial
// TODO(port): the PoE graph evaluates the spline on vtx_tmp5.w (particle animation phase) and
// feeds it through the same operation switch as channeltochannel; the particle-phase roots with no
// logic are not ported. Slot name `vtx_tmp5` carries a vec4.
void poeg_animation_tochannel(vec4 vtx_tmp5, inout vec4 albedo, inout vec3 emissive, inout vec3 subsurface, inout vec3 specular,
		inout float ambient_occlusion, inout float glossiness, int channel_selection, sampler2D interpolation_curve, int operation, float operations_scalar) {
	vec3 b = vec3(max(poe_curvetex(interpolation_curve, vtx_tmp5.w), 0.0));
	vec3 a = poe_channelget(channel_selection, albedo, emissive, subsurface, specular, ambient_occlusion, glossiness);
	vec3 r = poe_channelop(operation, a, b, operations_scalar);
	if (channel_selection == 0) albedo.rgb = r;
	else if (channel_selection == 1) albedo.a = r.x;
	else if (channel_selection == 2) emissive = r;
	else if (channel_selection == 3) subsurface = r;
	else if (channel_selection == 4) specular = r;
	else if (channel_selection == 5) ambient_occlusion = r.x;
	else if (channel_selection == 6) glossiness = r.x;
}

// @graph general/effectspacks/data_inheritnormals.fxgraph
// @stage UVSetup Texturing_Init
// @slot in uv UV
// @slot inout tbn_normal TBNNormal
// @slot inout glossiness Glossiness
// @slot inout ambient_occlusion AmbientOcclusion
// @engine override_normal_tex OverrideNormalTexture
// @param read_glossiness bool false "Read Glossiness"
// @param read_ambient_occlusion bool false "Read Ambient Occlusion"
// @status unverified-partial
// TODO(port): reads the engine override normal texture (new engine input override_normal_tex).
// MaterialOverrideNormal mode handling (mode 1: normal = .wy, gloss 0) is reduced to the default
// xy / .w / .z layout.
void poeg_data_inheritnormals(vec2 uv, inout vec3 tbn_normal, inout float glossiness, inout float ambient_occlusion, sampler2D override_normal_tex,
		bool read_glossiness, bool read_ambient_occlusion) {
	vec4 s = texture(override_normal_tex, uv);
	vec2 xy = 2.0 * s.xy - 1.0;
	tbn_normal = vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0)));
	if (read_glossiness) glossiness = s.w;
	if (read_ambient_occlusion) ambient_occlusion = s.z;
}

// @graph general/effectspacks/data_inheritoriginalalpha.fxgraph
// @stage UVSetup Texturing_Init
// @slot in uv UV
// @slot inout albedo AlbedoColor
// @engine override_albedo_tex OverrideAlbedoTexture
// @status unverified-partial
// TODO(port): reads the engine override albedo texture (new engine input override_albedo_tex).
void poeg_data_inheritoriginalalpha(vec2 uv, inout vec4 albedo, sampler2D override_albedo_tex) {
	albedo.a = texture(override_albedo_tex, uv).a;
}

#endif
