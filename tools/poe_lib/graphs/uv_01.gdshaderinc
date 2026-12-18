// Batch uv_01: 66 PoE2 graphs -> poeg_* (uv / animation / render-state / muddle / ground / surge).
// Lab/reference only. Requires poe_nodes.gdshaderinc first. PoE space (cm, Z up), no unit conversion.
// Per-node NodeIDHash constants are poe_nid(1000 + 20 * <graph no.> + <node>) (graph no. = line order in uv_01.tsv).
#ifndef POEG_UV_01_INC
#define POEG_UV_01_INC

// ================================================================ new nodes
// PoE Worley31 (GetWorleyNoise): s = 0.01, 27 cells, min squared distance (init 1).
#ifndef POE_NODE_WORLEYNOISE31
#define POE_NODE_WORLEYNOISE31
float poe_worleynoise31(vec3 pos) {
	vec3 sp = pos * 0.01;
	ivec3 id = ivec3(floor(sp));
	vec3 fd = fract(sp);
	float m = 1.0;
	for (int z = -1; z <= 1; z++) {
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec3 c = vec3(float(x), float(y), float(z));
				vec3 r = c + poe_hash3i(id + ivec3(x, y, z)) - fd;
				m = min(m, dot(r, r));
			}
		}
	}
	return m;
}
#endif

// PoE PerlinNoise31: trilinear (3r^2 - 2r^3) blend of gradient dots, gradient = normalize(hash - 0.5).
#ifndef POE_NODE_PERLINNOISE31
#define POE_NODE_PERLINNOISE31
float poe_perlinnoise31(vec3 pos) {
	vec3 b = floor(pos);
	vec3 r = pos - b;
	vec3 w = r * r * (3.0 - 2.0 * r);
	float sum = 0.0;
	for (int k = 0; k < 8; k++) {
		vec3 o = vec3(float(k & 1), float((k >> 1) & 1), float((k >> 2) & 1));
		vec3 corner = b + o;
		vec3 g = poe_hash3i(ivec3(corner)) - 0.5;
		g = g / (length(g) + 1e-5);
		vec3 wt3 = mix(vec3(1.0) - w, w, o);
		sum += dot(pos - corner, g) * wt3.x * wt3.y * wt3.z;
	}
	return sum / (sqrt(3.0) * 0.5) * 0.5 + 0.5;
}
#endif

// Hex node i (0..2) of the skewed triangular lattice used by EvolvingNoise21/23.
#ifndef POE_NODE_HEXNODE
#define POE_NODE_HEXNODE
void poe_hx_node(vec2 pos, int i, out vec2 hpos, out ivec2 hidx, out float soft) {
	float hs = sqrt(3.0);
	float s = sqrt(3.0) * 0.5;
	vec2 g = pos / hs;
	float fi = float(i) / 3.0;
	vec2 sk = vec2(g.x - 0.5 * g.y / s, g.y / s) + fi;
	vec3 cube = vec3(sk, -sk.x - sk.y);
	vec3 tri = floor(cube - cube.zxy);
	vec3 hexv = round((tri - tri.yzx) / 3.0);
	vec2 hxy = hexv.xy - fi;
	hpos = vec2(hxy.x + 0.5 * hxy.y, hxy.y * s) * hs;
	hidx = ivec2(hexv.xy) * ivec2(3, 1) + ivec2(i, 0);
	soft = clamp(1.0 - length(cube - hexv) / (sqrt(2.0) * 0.5), 0.0, 1.0);
}
#endif

// Linear node j (0..1) along the evolution axis.
#ifndef POE_NODE_LINNODE
#define POE_NODE_LINNODE
void poe_lin_node(float p, int j, out float lpos, out int lidx, out float lw) {
	float g = j == 0 ? floor(p * 0.5 + 0.5) : floor(p * 0.5);
	lpos = g * 2.0 + (j == 0 ? 0.0 : 1.0);
	lidx = int(g) * 2 + j;
	lw = 1.0 - abs(p - lpos);
}
#endif

// PoE EvolvingNoise23: vec3 random-valued noise, radial hex weights x linear evolution blend.
#ifndef POE_NODE_EVOLVINGNOISE23
#define POE_NODE_EVOLVINGNOISE23
vec3 poe_evolvingnoise23(vec2 uv, float t) {
	vec2 hp[3];
	ivec2 hi[3];
	float sf[3];
	float sum = 0.0;
	for (int i = 0; i < 3; i++) {
		poe_hx_node(uv, i, hp[i], hi[i], sf[i]);
		sum += sf[i];
	}
	vec3 res = vec3(0.0);
	for (int i = 0; i < 3; i++) {
		float w = sf[i] / max(1e-5, sum);
		float ph = t + poe_hash3i(ivec3(hi[i], 0)).x;
		vec3 acc = vec3(0.0);
		for (int j = 0; j < 2; j++) {
			float lp;
			int li;
			float lw;
			poe_lin_node(ph, j, lp, li, lw);
			acc += poe_hash3i(ivec3(hi[i], li)) * lw;
		}
		res += acc * w;
	}
	return res;
}
#endif

// PoE EvolvingNoise21: scalar gradient noise, smoothstepped hex weights.
#ifndef POE_NODE_EVOLVINGNOISE21
#define POE_NODE_EVOLVINGNOISE21
float poe_evolvingnoise21(vec2 uv, float t) {
	vec2 hp[3];
	ivec2 hi[3];
	float sf[3];
	float sum = 0.0;
	for (int i = 0; i < 3; i++) {
		poe_hx_node(uv, i, hp[i], hi[i], sf[i]);
		sf[i] = smoothstep(0.0, 1.0, sf[i]);
		sum += sf[i];
	}
	float res = 0.0;
	for (int i = 0; i < 3; i++) {
		float wh = sf[i] / max(1e-5, sum);
		float ph = t + poe_hash3i(ivec3(hi[i], 0)).x;
		for (int j = 0; j < 2; j++) {
			float lp;
			int li;
			float lw;
			poe_lin_node(ph, j, lp, li, lw);
			vec3 grad = poe_hash3i(ivec3(hi[i], li)) - 0.5;
			grad = grad / (length(grad) + 1e-5);
			vec3 delta = vec3(uv, ph) - vec3(hp[i], lp);
			res += dot(grad, delta) * wh * lw;
		}
	}
	return res / sqrt(1.0 / 3.0 + 1.0 / 4.0) * 0.5 + 0.5;
}
#endif

// Shared "UV Type" block of the utility_muddle* graphs.
// 0 UV - 0.5, 1 Vertex UV - 0.5, 2 WorldPos.xy * 0.0024, 3 (WorldPos - model origin).xy * 0.0024, 4 Vertex UV2.
#ifndef POE_NODE_MUDDLEBASE
#define POE_NODE_MUDDLEBASE
vec2 poe_muddle_base(int type, vec2 uv, vec2 vtx_uv, vec2 vtx_uv2, vec3 world_pos, mat4 model) {
	if (type == 1) return vtx_uv - 0.5;
	if (type == 2) return world_pos.xy * 0.0024;
	if (type == 3) return (world_pos - model[3].xyz).xy * 0.0024;
	if (type == 4) return vtx_uv2;
	return uv - 0.5;
}
#endif

// PoE Hash-of-node helpers: UV scroll time selector of the muddle graphs.
#ifndef POE_NODE_MUDDLETSEL
#define POE_NODE_MUDDLETSEL
float poe_muddle_tsel(int f, float time, vec4 vtx_color) {
	if (f == 1) return vtx_color.w;
	if (f == 2) return vtx_color.x;
	if (f == 3) return vtx_color.y;
	if (f == 4) return vtx_color.z;
	return time;
}
#endif

// snow_render: header-only graph (header shader_group + overriden_lighting_model SpecGlossPbrMaterial only, no nodes; no registry header key for the lighting model)
// @graph metadata/art/particles/cold_comet/tex/snow_render.fxgraph
// @status unverified
void poeg_snow_render() {}

// disablealphatesting: header-only graph
// @graph general/alphaoperations/disablealphatesting.fxgraph
// @header alphatest=0.0
// @status unverified
void poeg_disablealphatesting() {}

// alphatestnoscaling: header-only graph (PoE also sets render_state_overwrite src_color_blend=one; no spec key for it)
// @graph general/alphatestnoscaling.fxgraph
// @header alphatest=0.5
// @status unverified
void poeg_alphatestnoscaling() {}

// cullmodenone: header-only graph
// @graph general/cullmodenone.fxgraph
// @header cull=disabled
// @status unverified
void poeg_cullmodenone() {}

// decal_alphablend: header-only graph
// @graph general/decal_alphablend.fxgraph
// @header blend=alpha
// @header depth_write=off
// @header effect_order=1
// @status unverified
void poeg_decal_alphablend() {}

// decal_alphablend_movetoback: header-only graph
// @graph general/decal_alphablend_movetoback.fxgraph
// @header blend=alpha
// @header depth_write=off
// @header effect_order=4
// @status unverified
void poeg_decal_alphablend_movetoback() {}

// disableculling: header-only graph
// @graph general/disableculling.fxgraph
// @header cull=disabled
// @status unverified
void poeg_disableculling() {}

// disablelighting: header-only graph
// @graph general/disablelighting.fxgraph
// @header lighting=disabled
// @status unverified
void poeg_disablelighting() {}

// disablezwrites: header-only graph
// @graph general/disablezwrites.fxgraph
// @header depth_write=off
// @status unverified
void poeg_disablezwrites() {}

// effectordereffects: header-only graph
// @graph general/effectordereffects.fxgraph
// @header effect_order=4
// @status unverified
void poeg_effectordereffects() {}

// effectorderpreeffect: header-only graph
// @graph general/effectorderpreeffect.fxgraph
// @header effect_order=3
// @status unverified
void poeg_effectorderpreeffect() {}

// forceaddablend: header-only graph
// @graph general/forceaddablend.fxgraph
// @header blend=additive
// @status unverified
void poeg_forceaddablend() {}

// forceadditive: header-only graph
// @graph general/forceadditive.fxgraph
// @header blend=additive
// @status unverified
void poeg_forceadditive() {}

// forcealpha: header-only graph
// @graph general/forcealpha.fxgraph
// @header blend=alpha
// @status unverified
void poeg_forcealpha() {}

// forcealphablendnogi: header-only graph (no-GI flag has no spec key)
// @graph general/forcealphablendnogi.fxgraph
// @header blend=alpha
// @status unverified
void poeg_forcealphablendnogi() {}

// forcealphatest: header-only graph
// @graph general/forcealphatest.fxgraph
// @header alphatest=0.5
// @status unverified
void poeg_forcealphatest() {}

// forcealphatestnogi: header-only graph (no-GI flag has no spec key)
// @graph general/forcealphatestnogi.fxgraph
// @header alphatest=0.5
// @status unverified
void poeg_forcealphatestnogi() {}

// forcealphatestwithshadow: header-only graph (shadow casting of the test has no spec key)
// @graph general/forcealphatestwithshadow.fxgraph
// @header alphatest=0.5
// @status unverified
void poeg_forcealphatestwithshadow() {}

// forcedownscaledaddablend: header-only graph (downscaled-buffer pass has no spec key)
// @graph general/forcedownscaledaddablend.fxgraph
// @header blend=additive
// @status unverified
void poeg_forcedownscaledaddablend() {}

// forcedownscaledalphablend: header-only graph (downscaled-buffer pass has no spec key)
// @graph general/forcedownscaledalphablend.fxgraph
// @header blend=alpha
// @status unverified
void poeg_forcedownscaledalphablend() {}

// forceforegroundalphablend: header-only graph (foreground pass has no spec key)
// @graph general/forceforegroundalphablend.fxgraph
// @header blend=alpha
// @status unverified
void poeg_forceforegroundalphablend() {}

// forcenozwritealphablend: header-only graph (depth_write=off inferred from the graph name)
// @graph general/forcenozwritealphablend.fxgraph
// @header blend=alpha
// @header depth_write=off
// @status unverified
void poeg_forcenozwritealphablend() {}

// forcepremulalphablend: header-only graph
// @graph general/forcepremulalphablend.fxgraph
// @header blend=premul_alpha
// @status unverified
void poeg_forcepremulalphablend() {}

// nolighting: header-only graph
// @graph general/nolighting.fxgraph
// @header lighting=disabled
// @status unverified
void poeg_nolighting() {}

// nomipmaps: header-only graph (NoMipmaps root only: textures sampled by the material use no mipmaps (NO_MIPMAPS macro); no spec key)
// @graph general/nomipmaps.fxgraph
// @status unverified
void poeg_nomipmaps() {}

// renderorder_01: header-only graph
// @graph general/renderorder_01.fxgraph
// @header effect_order=6
// @status unverified
void poeg_renderorder_01() {}

// renderorder_02: header-only graph (default order, no header override)
// @graph general/renderorder_02.fxgraph
// @status unverified
void poeg_renderorder_02() {}

// renderorder_03: header-only graph
// @graph general/renderorder_03.fxgraph
// @header effect_order=4
// @status unverified
void poeg_renderorder_03() {}

// renderorder_04: header-only graph
// @graph general/renderorder_04.fxgraph
// @header effect_order=3
// @status unverified
void poeg_renderorder_04() {}


// ================================================================ animation
// general/effectspacks/animation_animationdata.fxgraph  @VertexInit, PixelInit
// Tmp5.w = Curve(AnimationData percent); the type bool picks the attached animation's percent.
// @graph general/effectspacks/animation_animationdata.fxgraph
// @stage VertexInit PixelInit
// @slot inout vtx_tmp5 VertexTmp5
// @slot inout pixel_tmp5 PixelTmp5
// @engine animation_percent AnimationPercent
// @engine attached_animation_percent AttachedAnimationPercent
// @param time_curve_control curve 0,0,0,0;1,1,0,0 "Time Curve Control"
// @param animation_data_type bool false "Animation Data Type"
// @status unverified
void poeg_animation_animationdata(inout vec4 vtx_tmp5, inout vec4 pixel_tmp5, float animation_percent,
		float attached_animation_percent, sampler2D time_curve_control, bool animation_data_type) {
	float v = poe_curvetex(time_curve_control, animation_data_type ? attached_animation_percent : animation_percent);
	vtx_tmp5.w = v;
	pixel_tmp5.w = v;
}

// general/effectspacks/animation_epktime.fxgraph  @VertexInit, PixelInit
// Tmp5.w = FitRange(EpkFloat, -0.5, 0.5, 0, 1) = EpkFloat + 0.5
// @graph general/effectspacks/animation_epktime.fxgraph
// @stage VertexInit PixelInit
// @slot inout vtx_tmp5 VertexTmp5
// @slot inout pixel_tmp5 PixelTmp5
// @engine epk_float EpkFloat
// @status unverified
void poeg_animation_epktime(inout vec4 vtx_tmp5, inout vec4 pixel_tmp5, float epk_float) {
	float v = poe_fit(epk_float, -0.5, 0.5, 0.0, 1.0);
	vtx_tmp5.w = v;
	pixel_tmp5.w = v;
}

// general/effectspacks/animation_starttime.fxgraph  @VertexInit, PixelInit
// t = (Time - StartTime - Delay) / max(AnimationTime, eps); Once = sat(t), Looping = frac(t); Tmp5.w = Curve(t)
// @graph general/effectspacks/animation_starttime.fxgraph
// @stage VertexInit PixelInit
// @slot inout vtx_tmp5 VertexTmp5
// @slot inout pixel_tmp5 PixelTmp5
// @engine time Time
// @engine start_time StartTime
// @param time_curve_control curve 0,0,2,2;1,1,2,2 "Time Curve Control"
// @param time_delay float 0.0 "Time Delay"
// @param animation_time float 2.0 "Animation Time"
// @param time_frequency int{Once,Looping} Once "Time Frequency"
// @param looping_offset float 0.0 "Looping Offset"
// @status unverified
void poeg_animation_starttime(inout vec4 vtx_tmp5, inout vec4 pixel_tmp5, float time, float start_time,
		sampler2D time_curve_control, float time_delay, float animation_time, int time_frequency, float looping_offset) {
	// PoE: Looping Offset (AddConst) is not connected to anything.
	float t = (time - start_time - time_delay) / max(animation_time, 1e-4);
	float tt = time_frequency == 0 ? clamp(t, 0.0, 1.0) : fract(t);
	float v = poe_curvetex(time_curve_control, tt);
	vtx_tmp5.w = v;
	pixel_tmp5.w = v;
}

// general/effectspacks/animation_timeline.fxgraph  @VertexInit, PixelInit
// Tmp5.w = Curve(timeline float picked by Time Frequency)
// @graph general/effectspacks/animation_timeline.fxgraph
// @stage VertexInit PixelInit
// @slot inout vtx_tmp5 VertexTmp5
// @slot inout pixel_tmp5 PixelTmp5
// @engine surge_time_r SurgeTimeR
// @engine surge_time_l SurgeTimeL
// @engine release_time_r ReleaseTimeR
// @engine release_time_l ReleaseTimeL
// @param time_curve_control curve 0,0,0,0;1,1,0,0 "Time Curve Control"
// @param time_frequency int{Surge_Time_Right_Hand,Surge_Time_Left_Hand,Release_Time_Right_Hand,Release_Time_Left_Hand} Surge_Time_Right_Hand "Time Frequency"
// @status unverified
void poeg_animation_timeline(inout vec4 vtx_tmp5, inout vec4 pixel_tmp5, float surge_time_r, float surge_time_l,
		float release_time_r, float release_time_l, sampler2D time_curve_control, int time_frequency) {
	vec4 ch = vec4(surge_time_r, surge_time_l, release_time_r, release_time_l);
	float tl = time_frequency == 0 ? ch.x : (time_frequency == 1 ? ch.y : (time_frequency == 2 ? ch.z : ch.w));
	float v = poe_curvetex(time_curve_control, tl);
	vtx_tmp5.w = v;
	pixel_tmp5.w = v;
}

// general/fields/liquid/animation/animation_particletime.fxgraph  @VertexInit, PixelInit
// Tmp5.w = Curve(selected lifetime value). Types 0..3 pick (particle, emitter, vertex-emitter, rescaled particle)
// phases, 4 = CustomData / multiplier, 5 = saturate(EmitterTime / EmitterDuration).
// @graph general/fields/liquid/animation/animation_particletime.fxgraph
// @stage VertexInit PixelInit
// @slot inout vtx_tmp5 VertexTmp5
// @slot inout pixel_tmp5 PixelTmp5
// @engine particle_phase ParticlePhase
// @engine emitter_phase EmitterPhase
// @engine vertex_emitter_phase VertexEmitterPhase
// @engine particle_duration ParticleDuration
// @engine emitter_particle_duration EmitterParticleDuration
// @engine custom_data CustomData
// @engine emitter_time EmitterTime
// @engine emitter_duration EmitterDuration
// @param lifetime_curve_ctrl curve 0,1,0,0;1,0,0,0 "Lifetime Curve CTRL"
// @param lifetime_type int{Particle_Duration,Emitter_Duration,At_Spawn_Time,Particle_Age,Custom_Data,Emitter_Duration_Once} Particle_Duration "Lifetime Type"
// @param customdata_multiplier float 1.0 "CustomData Multiplier"
// @status unverified
void poeg_animation_particletime(inout vec4 vtx_tmp5, inout vec4 pixel_tmp5, float particle_phase, float emitter_phase,
		float vertex_emitter_phase, float particle_duration, float emitter_particle_duration, float custom_data,
		float emitter_time, float emitter_duration, sampler2D lifetime_curve_ctrl, int lifetime_type,
		float customdata_multiplier) {
	// PoE UInt type values 0,1,5,2,3,4 -> options are listed in value order here.
	float rescaled = abs(emitter_particle_duration) > 0.0 ? particle_phase * particle_duration / emitter_particle_duration : 0.0;
	vec4 sc0 = vec4(particle_phase, emitter_phase, vertex_emitter_phase, rescaled);
	float cd = custom_data / max(customdata_multiplier, 1e-4);
	float em = abs(emitter_duration) > 0.0 ? clamp(emitter_time / emitter_duration, 0.0, 1.0) : 0.0;
	float x = 0.0;
	if (lifetime_type == 0) x = sc0.x;
	else if (lifetime_type == 1) x = sc0.y;
	else if (lifetime_type == 2) x = sc0.z;
	else if (lifetime_type == 3) x = sc0.w;
	else if (lifetime_type == 4) x = cd;
	else x = em;
	float v = poe_curvetex(lifetime_curve_ctrl, x);
	vtx_tmp5.w = v;
	pixel_tmp5.w = v;
}

// ================================================================ per-particle UV randomisation
// general/particlerandomseed/perparticle_umove.fxgraph  @UVSetup
// uv.x += FitRange(SS(steep)(Hash(seed, nid0, nid1).x), 0, 1, min, max) [truncated if Force Integers]
// @graph general/particlerandomseed/perparticle_umove.fxgraph
// @stage UVSetup
// @slot inout uv UV
// @engine random_seed RandomSeed
// @param variance_steepness vec2 0.0,0.0 "01. Variance Steepness"
// @param min_max_variance vec2 1.0,2.0 "00. Min & Max Variance"
// @param force_integers bool false "- Force Integers"
// @status unverified
void poeg_perparticle_umove(inout vec2 uv, float random_seed, vec2 variance_steepness, vec2 min_max_variance, bool force_integers) {
	vec3 h = poe_hs(vec3(random_seed, poe_nid(1820.0), poe_nid(1821.0)));
	float f = poe_fit(poe_ss(variance_steepness.x, variance_steepness.y, h.x), 0.0, 1.0, min_max_variance.x, min_max_variance.y);
	f = force_integers ? trunc(f) : f;
	uv.x = f + uv.x;
}

// general/particlerandomseed/perparticle_uscale.fxgraph  @UVSetup
// @graph general/particlerandomseed/perparticle_uscale.fxgraph
// @stage UVSetup
// @slot inout uv UV
// @engine random_seed RandomSeed
// @param variance_steepness vec2 0.0,0.0 "01. Variance Steepness"
// @param min_max_variance vec2 1.0,2.0 "00. Min & Max Variance"
// @param force_integers bool false "- Force Integers"
// @status unverified
void poeg_perparticle_uscale(inout vec2 uv, float random_seed, vec2 variance_steepness, vec2 min_max_variance, bool force_integers) {
	vec3 h = poe_hs(vec3(poe_nid(1840.0), poe_nid(1841.0), random_seed));
	float f = poe_fit(poe_ss(variance_steepness.x, variance_steepness.y, h.x), 0.0, 1.0, min_max_variance.x, min_max_variance.y);
	f = force_integers ? trunc(f) : f;
	uv.x = f * uv.x;
}

// general/particlerandomseed/perparticle_vmove.fxgraph  @UVSetup
// @graph general/particlerandomseed/perparticle_vmove.fxgraph
// @stage UVSetup
// @slot inout uv UV
// @engine random_seed RandomSeed
// @param variance_steepness vec2 0.0,0.0 "01. Variance Steepness"
// @param min_max_variance vec2 1.0,2.0 "00. Min & Max Variance"
// @param force_integers bool false "- Force Integers"
// @status unverified
void poeg_perparticle_vmove(inout vec2 uv, float random_seed, vec2 variance_steepness, vec2 min_max_variance, bool force_integers) {
	vec3 h = poe_hs(vec3(poe_nid(1860.0), random_seed, poe_nid(1861.0)));
	float f = poe_fit(poe_ss(variance_steepness.x, variance_steepness.y, h.y), 0.0, 1.0, min_max_variance.x, min_max_variance.y);
	f = force_integers ? trunc(f) : f;
	uv.y = uv.y + f;
}

// general/particlerandomseed/perparticle_vscale.fxgraph  @UVSetup
// @graph general/particlerandomseed/perparticle_vscale.fxgraph
// @stage UVSetup
// @slot inout uv UV
// @engine random_seed RandomSeed
// @param variance_steepness vec2 0.0,0.0 "01. Variance Steepness"
// @param min_max_variance vec2 1.0,2.0 "00. Min & Max Variance"
// @param force_integers bool false "- Force Integers"
// @status unverified
void poeg_perparticle_vscale(inout vec2 uv, float random_seed, vec2 variance_steepness, vec2 min_max_variance, bool force_integers) {
	vec3 h = poe_hs(vec3(poe_nid(1881.0), poe_nid(1880.0), random_seed));
	float f = poe_fit(poe_ss(variance_steepness.x, variance_steepness.y, h.y), 0.0, 1.0, min_max_variance.x, min_max_variance.y);
	f = force_integers ? trunc(f) : f;
	uv.y = uv.y * f;
}

// ================================================================ UV graphs
// general/uvs/uv_flipbook.fxgraph  @UVSetup
// Per-particle random flipbook cell: uv = ((uv - 0.5) * (1,1) + 0.5) / size + cell * 1/size.
// @graph general/uvs/uv_flipbook.fxgraph
// @stage UVSetup
// @slot inout uv UV
// @engine random_seed RandomSeed
// @param flipbook_size vec2 2.0,2.0 "Flipbook Size"
// @status unverified
void poeg_uv_flipbook(inout vec2 uv, float random_seed, vec2 flipbook_size) {
	vec2 sz = max(round(flipbook_size), vec2(1.0));
	vec2 inv = 1.0 / sz;
	vec2 base = ((uv - 0.5) * vec2(1.0, 1.0) + 0.5) * inv; // PoE: (1,1) unexposed constant
	float frames = sz.x * sz.y;
	float f = poe_hs(vec3(random_seed, poe_nid(2121.0), poe_nid(2120.0))).x;
	float f0 = frames * f;
	f0 = f0 - frames * trunc(f0 / frames);
	float f1 = f0 - sz.x * trunc(f0 / sz.x);
	uv = base + vec2(inv.x * round(f1), inv.y * round(f0 / sz.y));
}

// general/uvs/uv_rotate.fxgraph  @VertexInit, UVSetup
// @graph general/uvs/uv_rotate.fxgraph
// @stage VertexInit UVSetup
// @slot inout uv UV
// @slot in vtx_color VertexColor
// @engine time Time
// @param fixed_rotation_radians float 0.0 "00. Fixed Rotation ( RADIANS )"
// @param rotation_over_time_speed float 1.0 "02. Rotation Over Time Speed"
// @param rotate_over_time bool false "01. Rotate Over Time"
// @param alpha_power float 1.0 "04. Alpha Power"
// @param rotate_by_alpha_controls vec4 0.0,1.0,-3.14,3.14 "03. Rotate By Alpha Controls"
// @param rotate_by_alpha bool false "03. Rotate By Alpha"
// @param angle_offset vec2 0.5,0.5 "- Angle Offset"
// @status unverified
void poeg_uv_rotate(inout vec2 uv, vec4 vtx_color, float time, float fixed_rotation_radians,
		float rotation_over_time_speed, bool rotate_over_time, float alpha_power, vec4 rotate_by_alpha_controls,
		bool rotate_by_alpha, vec2 angle_offset) {
	float inner = rotate_over_time ? time * rotation_over_time_speed : fixed_rotation_radians;
	float a = pow(clamp(vtx_color.a, 0.0, 1.0), alpha_power);
	a = poe_fit(a, clamp(rotate_by_alpha_controls.x, 0.0, 1.0), clamp(rotate_by_alpha_controls.y, 0.0, 1.0), 0.0, 1.0);
	a = clamp(a, 0.0, 1.0);
	float ang_a = poe_fit(a, 0.0, 1.0, rotate_by_alpha_controls.z, rotate_by_alpha_controls.w);
	float ang = rotate_by_alpha ? ang_a : inner;
	uv = poe_rot2(ang, uv - angle_offset) + angle_offset; // PoE RotateUV about the centre param
}

// general/uvs/v_scale_byalpha.fxgraph  @VertexInit, UVSetup, LocalTransform
// @graph general/uvs/v_scale_byalpha.fxgraph
// @stage VertexInit UVSetup LocalTransform
// @slot inout vtx_uv VertexUV
// @slot in vtx_color VertexColor
// @slot inout uv UV
// @param flip_v bool false "00. Flip V"
// @param v_pivot_fix float 0.0 "- V Pivot Fix"
// @param alpha_range_v vec2 1.0,0.0 "03. Alpha Range V"
// @param v_values_over_alpha vec2 1.0,0.0 "02. V Values over Alpha"
// @param move_instead_of_scaling_v bool false "01. Move instead of Scaling V"
// @status unverified
void poeg_v_scale_byalpha(inout vec2 vtx_uv, vec4 vtx_color, inout vec2 uv, bool flip_v, float v_pivot_fix,
		vec2 alpha_range_v, vec2 v_values_over_alpha, bool move_instead_of_scaling_v) {
	vtx_uv.y = flip_v ? 1.0 - vtx_uv.y : vtx_uv.y;
	float piv = clamp(v_pivot_fix, -1.0, 1.0);
	float a = clamp(poe_fit(vtx_color.a, alpha_range_v.y, alpha_range_v.x, 0.0, 1.0), 0.0, 1.0);
	float val = poe_fit(a, 0.0, 1.0, v_values_over_alpha.y, v_values_over_alpha.x);
	uv.y = move_instead_of_scaling_v ? (uv.y - piv) + val : (uv.y - piv) * val;
}

// general/uvs/ws_uvs.fxgraph  @UVSetup, WorldTransform
// World-space planar UVs. The two selects have opposite polarity in PoE (kept):
//   vtx_uv = cond ? vtx_pos.xy * vtx_tiling : vtx_uv;   uv = cond ? uv : world_pos.xy * tiling.
// tbn_basis = GetGroundTBN, rows (1,0,0) (0,-1,0) (0,0,-1).
// @graph general/uvs/ws_uvs.fxgraph
// @stage UVSetup WorldTransform
// @slot inout vtx_uv VertexUV
// @slot in vtx_pos VertexPosition
// @slot in world_pos WorldPosition
// @slot inout uv UV
// @slot out tbn_basis TbnBasis
// @param vtx_tiling_factor vec2 0.005,0.005 "Vtx Tiling_Factor"
// @param uv_type_to_project bool false "UV Type to Project"
// @param tiling_factor vec2 0.005,0.005 "Tiling_Factor"
// @status unverified
void poeg_ws_uvs(inout vec2 vtx_uv, vec3 vtx_pos, vec3 world_pos, inout vec2 uv, out mat3 tbn_basis,
		vec2 vtx_tiling_factor, bool uv_type_to_project, vec2 tiling_factor) {
	vtx_uv = uv_type_to_project ? vtx_pos.xy * vtx_tiling_factor : vtx_uv;
	uv = uv_type_to_project ? uv : world_pos.xy * tiling_factor;
	tbn_basis = transpose(mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, -1.0, 0.0), vec3(0.0, 0.0, -1.0)));
}

// general/rotateuv.fxgraph  @UVSetup
// @graph general/rotateuv.fxgraph
// @stage UVSetup
// @slot inout uv UV
// @engine time Time
// @param rotateuv_radians float 0.0 "RotateUV_radians"
// @param angletime float 0.0 "AngleTime"
// @param angleoffset vec2 0.5,0.5 "AngleOffset"
// @status unverified
void poeg_rotateuv(inout vec2 uv, float time, float rotateuv_radians, float angletime, vec2 angleoffset) {
	float ang = rotateuv_radians + time * angletime;
	uv = poe_rot2(ang, uv - angleoffset) + angleoffset;
}

// general/uvs/scroll_uvs.fxgraph  @VertexInit, UVSetup
// uv += (ScrollOver ? pow(vc.a, power) : Time) * speed
// @graph general/uvs/scroll_uvs.fxgraph
// @stage VertexInit UVSetup
// @slot inout uv UV
// @slot in vtx_color VertexColor
// @engine time Time
// @param over_alpha_power float 1.0 "Over Alpha - Power"
// @param scroll_over bool false "Scroll Over:"
// @param scrolling_speed vec2 0.0,0.0 "00. Scrolling Speed"
// @status unverified
void poeg_scroll_uvs(inout vec2 uv, vec4 vtx_color, float time, float over_alpha_power, bool scroll_over, vec2 scrolling_speed) {
	uv = uv + (scroll_over ? pow(vtx_color.a, over_alpha_power) : time) * scrolling_speed;
}

// general/uvs/uv_ctrls.fxgraph  @UVSetup
// uv = ScaleUVMaya(uv, 1 + c.xy, pivot (p.x, 1 - p.y)) + c.zw
// @graph general/uvs/uv_ctrls.fxgraph
// @stage UVSetup
// @slot inout uv UV
// @param scale_move_uv vec4 0.0,0.0,0.0,0.0 "00. Scale & Move UV"
// @param pivot_fix vec2 0.0,0.0 "- Pivot Fix"
// @status unverified
void poeg_uv_ctrls(inout vec2 uv, vec4 scale_move_uv, vec2 pivot_fix) {
	vec2 rp = vec2(pivot_fix.x, 1.0 - pivot_fix.y);
	vec2 sc = 1.0 + scale_move_uv.xy; // PoE: FitRange {1;1;2} per axis reduces to 1 + x
	uv = (uv - rp) * sc + rp + scale_move_uv.zw;
}

// general/uvs/uv_polarcoordinates.fxgraph  @UVSetup  (graph also carries a NoMipmaps root)
// @graph general/uvs/uv_polarcoordinates.fxgraph
// @stage UVSetup
// @slot inout uv UV
// @status unverified
void poeg_uv_polarcoordinates(inout vec2 uv) {
	uv = poe_polar(uv - 0.5);
}

// themes/lightning/utility_beamuvfix.fxgraph  @PixelInit
// uv.y *= ModelTransformDecompose.scale.y (length of the model matrix Y column)
// @graph themes/lightning/utility_beamuvfix.fxgraph
// @stage PixelInit
// @slot inout uv UV
// @engine model Model
// @status unverified
void poeg_utility_beamuvfix(inout vec2 uv, mat4 model) {
	uv = vec2(uv.x, uv.y * length(model[1].xyz));
}

// themes/lightning/uv_randomflipu.fxgraph  @UVSetup_Calc
// @graph themes/lightning/uv_randomflipu.fxgraph
// @stage UVSetup_Calc
// @slot inout uv UV
// @engine random_seed RandomSeed
// @status unverified
void poeg_uv_randomflipu(inout vec2 uv, float random_seed) {
	uv.x = mix(uv.x, 1.0 - uv.x, clamp(floor(random_seed * 2.0), 0.0, 1.0));
}

// themes/lightning/uv_randomflipv.fxgraph  @UVSetup_Calc
// @graph themes/lightning/uv_randomflipv.fxgraph
// @stage UVSetup_Calc
// @slot inout uv UV
// @engine random_seed RandomSeed
// @status unverified
void poeg_uv_randomflipv(inout vec2 uv, float random_seed) {
	uv.y = mix(uv.y, 1.0 - uv.y, clamp(floor(random_seed * 2.0), 0.0, 1.0));
}

// themes/lightning/selector_particlerandomseed.fxgraph  @PixelInit
// PixelTmp1.w = Hash(nid1, seed, nid0).y
// @graph themes/lightning/selector_particlerandomseed.fxgraph
// @stage PixelInit
// @slot inout pixel_tmp1 PixelTmp1
// @engine random_seed RandomSeed
// @status unverified
void poeg_selector_particlerandomseed(inout vec4 pixel_tmp1, float random_seed) {
	pixel_tmp1.w = poe_hs(vec3(poe_nid(1261.0), random_seed, poe_nid(1260.0))).y;
}

// themes/lightning/lightning_flicker.fxgraph  @VertexInit, PixelInit
// h = Hash(seed, nid1, nid0); s = Time * lerp(Speed.x, Speed.y, h.y) + vc.a;
// PixelTmp1.z = sat(SS(0.55, 0.95)(Noise31(s + h.z, s + h.x, h.z)) * Curve(1 - vc.a))
// @graph themes/lightning/lightning_flicker.fxgraph
// @stage VertexInit PixelInit
// @slot inout pixel_tmp1 PixelTmp1
// @slot in vtx_color VertexColor
// @engine random_seed RandomSeed
// @engine time Time
// @param flickering_frequency_speed vec2 100.0,100.0 "Flickering Frequency Speed"
// @param flickering_curve curve 0,1,2,2;1,0,2,2 "Flickering Curve"
// @status unverified
void poeg_lightning_flicker(inout vec4 pixel_tmp1, vec4 vtx_color, float random_seed, float time,
		vec2 flickering_frequency_speed, sampler2D flickering_curve) {
	vec3 h = poe_hs(vec3(random_seed, poe_nid(1241.0), poe_nid(1240.0)));
	float s = time * mix(flickering_frequency_speed.x, flickering_frequency_speed.y, h.y) + vtx_color.a;
	float n = poe_vn(vec3(s + h.z, s + h.x, h.z));
	pixel_tmp1.z = clamp(poe_ss(0.55, 0.95, n) * poe_curvetex(flickering_curve, 1.0 - vtx_color.a), 0.0, 1.0);
}

// themes/lightning/alpha_extradecay.fxgraph  @VertexInit, PixelInit
// @graph themes/lightning/alpha_extradecay.fxgraph
// @stage VertexInit PixelInit
// @slot in uv UV
// @slot in vtx_color VertexColor
// @slot inout pixel_tmp1 PixelTmp1
// @engine random_seed RandomSeed
// @param texture_tile float 1.0 "01. Texture Tile"
// @param use_different_coordinate bool false "- Use Different Coordinate"
// @param flip_direction bool false "05. Flip Direction"
// @param random_direction bool false "07. Random Direction"
// @param directional_weight float 0.0 "04. Directional Weight"
// @param decay_roughness float 0.55 "03. Decay Roughness"
// @param extra_decay_power float 1.0 "02. Extra Decay Power"
// @param flip_ends bool false "06. Flip Ends"
// @texture decay_texture filter_linear_mipmap,repeat_enable "00. Decay Texture"
// @status unverified
void poeg_alpha_extradecay(vec2 uv, vec4 vtx_color, inout vec4 pixel_tmp1, float random_seed, float texture_tile,
		bool use_different_coordinate, bool flip_direction, bool random_direction, float directional_weight,
		float decay_roughness, float extra_decay_power, bool flip_ends, sampler2D decay_texture) {
	// PoE: noise_caustic_03_BC7.dds; the sample is offset/scaled per particle.
	vec2 tuv = uv * texture_tile * clamp(random_seed + 0.5, 0.0, 1.0) + (random_seed - 0.5) * 20.0;
	float tex = texture(decay_texture, tuv).x;
	float c = use_different_coordinate ? uv.x : uv.y;
	float d0 = flip_direction ? 1.0 - c : c;
	float d4 = (poe_hs(vec3(random_seed, poe_nid(2220.0), poe_nid(2221.0))).z < 0.5) ? c : 1.0 - c;
	float dir = random_direction ? d4 : d0;
	float ctr = mix(1.0 - tex, dir, directional_weight);
	float a = pow(1.0 - vtx_color.a, extra_decay_power);
	float s = poe_ss(ctr, decay_roughness, a);
	pixel_tmp1.y = clamp(flip_ends ? s : 1.0 - s, 0.0, 1.0);
}

// general/trails/trail_uvselect.fxgraph  @PixelInit, UVSetup
// The four TrailUV engine inputs are 2D; Selection option 0 is a placeholder so int value = PoE value.
// PoE also routes InputUV to the root; the later Add2 link wins, so uv is overwritten.
// @graph general/trails/trail_uvselect.fxgraph
// @stage PixelInit UVSetup
// @slot out uv UV
// @engine trail_uv_moving_normalized TrailUVMovingNormalized
// @engine trail_uv_moving_square TrailUVMovingSquare
// @engine trail_uv_standing_normalized TrailUVStandingNormalized
// @engine trail_uv_standing_square TrailUVStandingSquare
// @engine random_seed RandomSeed
// @engine time Time
// @param rotate_uv float 0.0 "- Rotate UV"
// @param texture_scrolling vec2 0.0,0.0 "01. Texture Scrolling"
// @param uv_selection int{Unused,Moving,Moving_Squared,Standing,Standing_Squared} Moving "- UV Selection"
// @param texture_skewing float 0.0 "02. Texture Skewing"
// @param texture_tile vec2 1.0,1.0 "00. Texture Tile"
// @param uv_random_offset_per_trail int{No_Randomness,Random_U_and_V,Random_U,Random_V} No_Randomness "- UV Random Offset per Trail"
// @param uv_offset vec2 0.0,0.0 "- UV Offset"
// @status unverified
void poeg_trail_uvselect(out vec2 uv, vec2 trail_uv_moving_normalized, vec2 trail_uv_moving_square,
		vec2 trail_uv_standing_normalized, vec2 trail_uv_standing_square, float random_seed, float time,
		float rotate_uv, vec2 texture_scrolling, int uv_selection, float texture_skewing, vec2 texture_tile,
		int uv_random_offset_per_trail, vec2 uv_offset) {
	vec2 s2 = uv_selection == 3 ? trail_uv_standing_normalized + vec2(0.0, -0.5) : trail_uv_standing_square;
	vec2 s1 = uv_selection == 2 ? trail_uv_moving_square : s2;
	vec2 s = uv_selection == 1 ? trail_uv_moving_normalized + vec2(0.0, -0.5) : s1;
	vec2 sk = s + vec2(texture_skewing * s.y, 0.0);
	float r = (random_seed - 0.5) * 2.0 * 400.0;
	vec2 rnd = uv_random_offset_per_trail == 1 ? vec2(r, r) : (uv_random_offset_per_trail == 2 ? vec2(r, 0.0) : (uv_random_offset_per_trail == 3 ? vec2(0.0, r) : vec2(0.0)));
	vec2 a9 = sk * texture_tile + rnd + uv_offset;
	float ang = rotate_uv * 3.14159265;
	uv = poe_rot2(ang, texture_scrolling) * time + poe_rot2(ang, a9);
}

// general/screenspace_tbn.fxgraph  @UVSetup_Final
// GetScreenspaceTBN: T/B from screen derivatives of world position and uv, N = normalize(cross(T, B)),
// flipped to face the camera.
// @graph general/screenspace_tbn.fxgraph
// @stage UVSetup_Final
// @slot in world_pos WorldPosition
// @slot in uv UV
// @slot out tbn_basis TbnBasis
// @engine camera_pos CameraPosition
// @status unverified-partial
void poeg_screenspace_tbn(vec3 world_pos, vec2 uv, out mat3 tbn_basis, vec3 camera_pos) {
#ifndef POE_PARTICLES
	vec3 px = dFdx(world_pos);
	vec3 py = dFdy(world_pos);
	vec2 ux = dFdx(uv);
	vec2 uy = dFdy(uv);
	float det = ux.x * uy.y - ux.y * uy.x;
	det = abs(det) > 0.0 ? det : 1.0;
	// [T;B] = inverse([ux.x ux.y; uy.x uy.y]) * [px; py]
	vec3 t = (uy.y * px - ux.y * py) / det;
	vec3 b = (-uy.x * px + ux.x * py) / det;
	vec3 n = normalize(cross(t, b));
	if (dot(n, world_pos - camera_pos) > 0.0) n = -n;
	tbn_basis = mat3(t, b, n);
#else
	// TODO(port): derivatives are not available in particle shaders.
	tbn_basis = mat3(1.0);
#endif
}

// general/hdr.fxgraph  @UVSetup
// Graph only has ConnectionPixel <- HDR (macro HDR_OUTPUT): marks the material as HDR-output.
// @graph general/hdr.fxgraph
// @stage UVSetup
// @status unverified-partial
void poeg_hdr() {
	// TODO(port): HDR_OUTPUT macro has no Godot equivalent (no node ports); no header key in the spec.
}

// ================================================================ muddle utilities
// general/masks/utility_muddletexture.fxgraph  @VertexInit, PixelInit
// Shared muddle UV pipeline (see PoE): seed = Randomness ? synced seed : particle seed; h0/h1 = Hash33Stable of seed and node ids.
// @graph general/masks/utility_muddletexture.fxgraph
// @stage VertexInit PixelInit
// @slot in vtx_uv VertexUV
// @slot in vtx_uv2 VertexUV2
// @slot in world_pos WorldPosition
// @slot in uv UV
// @slot in vtx_color VertexColor
// @slot inout pixel_tmp5 PixelTmp5
// @engine time Time
// @engine random_seed RandomSeed
// @engine synced_random_seed SyncedRandomSeed
// @engine model Model
// @param texture_remap curve 0,1,0,0;1,0,0,0 "Texture Remap"
// @texture muddle_texture filter_linear_mipmap,repeat_enable "Texture"
// @param uv_rotation vec2 0.0,0.0 "UV Rotation"
// @param randomness_type bool false "Randomness Type"
// @param uv_type int{UV,Vertex_UV,World_Position,Local_Position,Vertex_UV2} UV "UV Type"
// @param uv_collapse vec2 0.0,0.0 "UV Collapse"
// @param uv_axis bool false "UV Axis"
// @param uv_tiling vec4 1.0,1.0,1.0,1.0 "UV Tiling"
// @param uv_scrolling_time_function int{Time,Vertex_Alpha,Vertex_Red,Vertex_Green,Vertex_Blue} Time "UV Scrolling Time Function"
// @param scrolling_stagger float 0.0 "Scrolling Stagger"
// @param uv_scrolling vec4 0.0,0.0,0.0,0.0 "UV Scrolling"
// @param texture_mip vec2 0.0,0.0 "Texture Mip"
// @status unverified
void poeg_utility_muddletexture(vec2 vtx_uv, vec2 vtx_uv2, vec3 world_pos, vec2 uv, vec4 vtx_color, inout vec4 pixel_tmp5, float time, float random_seed, float synced_random_seed, mat4 model, sampler2D texture_remap, sampler2D muddle_texture, vec2 uv_rotation, bool randomness_type, int uv_type, vec2 uv_collapse, bool uv_axis, vec4 uv_tiling, int uv_scrolling_time_function, float scrolling_stagger, vec4 uv_scrolling, vec2 texture_mip) {
	float seed = randomness_type ? synced_random_seed : random_seed;
	vec3 h0 = poe_hs(vec3(poe_nid(3301.0), seed, poe_nid(3300.0)));
	vec3 h1 = poe_hs(vec3(seed, poe_nid(3303.0), poe_nid(3302.0)));
	vec2 base = poe_muddle_base(uv_type, uv, vtx_uv, vtx_uv2, world_pos, model);
	base *= pow(length(uv - 0.5), mix(uv_collapse.x, uv_collapse.y, h0.x));
	base = uv_axis ? poe_polar(base) : base;
	base *= vec2(mix(uv_tiling.x, uv_tiling.y, h0.x), mix(uv_tiling.z, uv_tiling.w, h0.z));
	vec2 en = vec2(poe_evolvingnoise23(vec2(time * 0.25), time).y);
	float tsel = poe_muddle_tsel(uv_scrolling_time_function, time, vtx_color);
	vec2 scroll = vec2(mix(uv_scrolling.x, uv_scrolling.y, h0.y), mix(uv_scrolling.z, uv_scrolling.w, h0.x)) * (tsel + scrolling_stagger * en.x);
	vec2 muv = poe_rot2(mix(uv_rotation.x, uv_rotation.y, h0.z), base + scroll) + 0.5;
	muv += vec2(h0.z, h1.y);
	vec4 t = textureLod(muddle_texture, muv, mix(texture_mip.x, texture_mip.y, h0.y));
	pixel_tmp5.xy = vec2(clamp(poe_curvetex(texture_remap, t.x), 0.0, 1.0));
}


// general/masks/utility_muddleflowtex.fxgraph  @VertexInit, PixelInit
// Shared muddle UV pipeline (see PoE): seed = Randomness ? synced seed : particle seed; h0/h1 = Hash33Stable of seed and node ids.
// @graph general/masks/utility_muddleflowtex.fxgraph
// @stage VertexInit PixelInit
// @slot in vtx_uv VertexUV
// @slot in vtx_uv2 VertexUV2
// @slot in world_pos WorldPosition
// @slot in uv UV
// @slot in vtx_color VertexColor
// @slot inout pixel_tmp5 PixelTmp5
// @engine time Time
// @engine random_seed RandomSeed
// @engine synced_random_seed SyncedRandomSeed
// @engine model Model
// @texture muddle_texture filter_linear_mipmap,repeat_enable "Texture"
// @param uv_rotation vec2 0.0,0.0 "UV Rotation"
// @param randomness_type bool false "Randomness Type"
// @param uv_type int{UV,Vertex_UV,World_Position,Local_Position,Vertex_UV2} UV "UV Type"
// @param uv_collapse vec2 0.0,0.0 "UV Collapse"
// @param uv_axis bool false "UV Axis"
// @param uv_tiling vec4 1.0,1.0,1.0,1.0 "UV Tiling"
// @param uv_scrolling vec4 0.0,0.0,0.0,0.0 "UV Scrolling"
// @param uv_scrolling_time_function int{Time,Vertex_Alpha,Vertex_Red,Vertex_Green,Vertex_Blue} Time "UV Scrolling Time Function"
// @param scrolling_stagger float 0.0 "Scrolling Stagger"
// @param uv_offset vec4 0.0,0.0,0.0,0.0 "UV Offset"
// @param texture_mip vec2 0.0,0.0 "Texture Mip"
// @status unverified
void poeg_utility_muddleflowtex(vec2 vtx_uv, vec2 vtx_uv2, vec3 world_pos, vec2 uv, vec4 vtx_color, inout vec4 pixel_tmp5, float time, float random_seed, float synced_random_seed, mat4 model, sampler2D muddle_texture, vec2 uv_rotation, bool randomness_type, int uv_type, vec2 uv_collapse, bool uv_axis, vec4 uv_tiling, vec4 uv_scrolling, int uv_scrolling_time_function, float scrolling_stagger, vec4 uv_offset, vec2 texture_mip) {
	float seed = randomness_type ? synced_random_seed : random_seed;
	vec3 h0 = poe_hs(vec3(poe_nid(3321.0), seed, poe_nid(3320.0)));
	vec3 h1 = poe_hs(vec3(seed, poe_nid(3323.0), poe_nid(3322.0)));
	vec2 base = poe_muddle_base(uv_type, uv, vtx_uv, vtx_uv2, world_pos, model);
	base *= pow(length(uv - 0.5), mix(uv_collapse.x, uv_collapse.y, h0.x));
	base = uv_axis ? poe_polar(base) : base;
	base *= vec2(mix(uv_tiling.x, uv_tiling.y, h0.x), mix(uv_tiling.z, uv_tiling.w, h0.z));
	vec2 en = vec2(poe_evolvingnoise23(vec2(time * 0.25), time).y);
	float tsel = poe_muddle_tsel(uv_scrolling_time_function, time, vtx_color);
	vec2 scroll = vec2(mix(uv_scrolling.x, uv_scrolling.y, h0.y), mix(uv_scrolling.z, uv_scrolling.w, h0.x)) * (tsel + scrolling_stagger * en.x);
	vec2 muv = poe_rot2(mix(uv_rotation.x, uv_rotation.y, h0.z), base + scroll) + 0.5;
	muv += vec2(mix(uv_offset.x, uv_offset.y, h1.y), mix(uv_offset.z, uv_offset.w, h1.z));
	vec4 t = textureLod(muddle_texture, muv, mix(texture_mip.x, texture_mip.y, h0.y));
	pixel_tmp5.xy = t.xy;
}


// general/masks/utility_muddleenoise21.fxgraph  @PixelInit, VertexOutput
// @graph general/masks/utility_muddleenoise21.fxgraph
// @stage PixelInit VertexOutput
// @slot in vtx_uv VertexUV
// @slot in vtx_uv2 VertexUV2
// @slot in world_pos WorldPosition
// @slot in uv UV
// @slot inout pixel_tmp5 PixelTmp5
// @engine time Time
// @engine random_seed RandomSeed
// @engine synced_random_seed SyncedRandomSeed
// @engine model Model
// @param noise_tiling vec4 4.0,4.0,4.0,4.0 "Noise Tiling"
// @param randomness_type bool false "Randomness Type"
// @param uv_type int{UV,Vertex_UV,World_Position,Local_Position,Vertex_UV2} UV "UV Type"
// @param uv_collapse vec2 0.0,0.0 "UV Collapse"
// @param uv_axis bool false "UV Axis"
// @param noise_scrolling vec4 0.0,0.0,0.0,0.0 "Noise Scrolling"
// @param scrolling_stagger float 0.0 "Scrolling Stagger"
// @param noise_evolution vec2 0.0,0.0 "Noise Evolution"
// @param evolution_stagger float 0.0 "Evolution Stagger"
// @status unverified
void poeg_utility_muddleenoise21(vec2 vtx_uv, vec2 vtx_uv2, vec3 world_pos, vec2 uv, inout vec4 pixel_tmp5, float time, float random_seed, float synced_random_seed, mat4 model, vec4 noise_tiling, bool randomness_type, int uv_type, vec2 uv_collapse, bool uv_axis, vec4 noise_scrolling, float scrolling_stagger, vec2 noise_evolution, float evolution_stagger) {
	float seed = randomness_type ? synced_random_seed : random_seed;
	vec3 h0 = poe_hs(vec3(seed, poe_nid(3340.0), poe_nid(3343.0)));
	vec3 h1 = poe_hs(vec3(poe_nid(3342.0), poe_nid(3341.0), seed));
	vec2 base = poe_muddle_base(uv_type, uv, vtx_uv, vtx_uv2, world_pos, model);
	base *= pow(length(uv - 0.5), uv_collapse.x);
	base = uv_axis ? poe_polar(base) : base;
	vec2 en = poe_evolvingnoise23(vec2(time * 0.25), time).xy;
	vec2 scroll = vec2(mix(noise_scrolling.x, noise_scrolling.y, h0.y), mix(noise_scrolling.z, noise_scrolling.w, h0.x)) * (time + scrolling_stagger * en.y);
	vec2 p = vec2(mix(noise_tiling.x, noise_tiling.y, h0.z), mix(noise_tiling.z, noise_tiling.w, h1.y)) * base + scroll + vec2(h1.z, h0.y);
	float t = mix(noise_evolution.x, noise_evolution.y, h1.x) * (time + evolution_stagger * en.x);
	pixel_tmp5.xy = vec2(poe_evolvingnoise21(p, t));
}


// general/masks/utility_muddlepnoise31.fxgraph  @PixelInit, VertexOutput
// @graph general/masks/utility_muddlepnoise31.fxgraph
// @stage PixelInit VertexOutput
// @slot in vtx_uv VertexUV
// @slot in vtx_uv2 VertexUV2
// @slot in world_pos WorldPosition
// @slot in uv UV
// @slot inout pixel_tmp5 PixelTmp5
// @engine time Time
// @engine random_seed RandomSeed
// @engine synced_random_seed SyncedRandomSeed
// @engine model Model
// @param noise_tiling vec4 4.0,4.0,4.0,4.0 "Noise Tiling"
// @param randomness_type bool false "Randomness Type"
// @param uv_type int{UV,Vertex_UV,World_Position,Local_Position,Vertex_UV2} UV "UV Type"
// @param uv_collapse vec2 0.0,0.0 "UV Collapse"
// @param uv_axis bool false "UV Axis"
// @param noise_scrolling vec4 0.0,0.0,0.0,0.0 "Noise Scrolling"
// @param scrolling_stagger float 0.0 "Scrolling Stagger"
// @param noise_evolution vec2 0.0,0.0 "Noise Evolution"
// @param evolution_stagger float 0.0 "Evolution Stagger"
// @status unverified
void poeg_utility_muddlepnoise31(vec2 vtx_uv, vec2 vtx_uv2, vec3 world_pos, vec2 uv, inout vec4 pixel_tmp5, float time, float random_seed, float synced_random_seed, mat4 model, vec4 noise_tiling, bool randomness_type, int uv_type, vec2 uv_collapse, bool uv_axis, vec4 noise_scrolling, float scrolling_stagger, vec2 noise_evolution, float evolution_stagger) {
	float seed = randomness_type ? synced_random_seed : random_seed;
	vec3 h0 = poe_hs(vec3(poe_nid(3360.0), poe_nid(3361.0), seed));
	vec3 h1 = poe_hs(vec3(poe_nid(3362.0), seed, poe_nid(3363.0)));
	vec2 base = poe_muddle_base(uv_type, uv, vtx_uv, vtx_uv2, world_pos, model);
	base *= pow(length(uv - 0.5), uv_collapse.x);
	base = uv_axis ? poe_polar(base) : base;
	vec2 en = poe_evolvingnoise23(vec2(time * 0.25), time).xy;
	vec2 scroll = vec2(mix(noise_scrolling.x, noise_scrolling.y, h0.y), mix(noise_scrolling.z, noise_scrolling.w, h0.x)) * (time + scrolling_stagger * en.y);
	vec2 p = vec2(mix(noise_tiling.x, noise_tiling.y, h0.z), mix(noise_tiling.z, noise_tiling.w, h1.y)) * base + scroll + vec2(h1.z, h0.y);
	float t = mix(noise_evolution.x, noise_evolution.y, h1.x) * (time + evolution_stagger * en.x);
	pixel_tmp5.xy = vec2(poe_perlinnoise31(vec3(p, t)));
}

// ================================================================ MuddleTex wrappers
// general/muddletex.fxgraph  @UVSetup
// The MuddleTex node group is exposed as a sampler + vec4 (Freq, ScrollX, ScrollY, Intensity).
// @graph general/muddletex.fxgraph
// @stage UVSetup
// @slot inout uv UV
// @engine time Time
// @texture muddletex_texture filter_linear_mipmap,repeat_enable "MuddleTex"
// @param muddletex_params vec4 1.0,0.0,0.0,0.2 "MuddleTex"
// @status unverified
void poeg_muddletex(inout vec2 uv, float time, sampler2D muddletex_texture, vec4 muddletex_params) {
	uv = poe_muddletex(muddletex_texture, false, uv, muddletex_params.x, muddletex_params.yz, muddletex_params.w, 0.0, time);
}

// general/muddletex2.fxgraph  @UVSetup
// Two layers of one texture (Freq/Scroll/Intensity each), summed.
// @graph general/muddletex2.fxgraph
// @stage UVSetup
// @slot inout uv UV
// @engine time Time
// @texture muddletex2_texture filter_linear_mipmap,repeat_enable "MuddleTex2"
// @param muddletex2_params1 vec4 1.0,0.0,0.0,0.0 "MuddleTex2"
// @param muddletex2_params2 vec4 1.0,0.0,0.0,0.0 "MuddleTex2"
// @status unverified
void poeg_muddletex2(inout vec2 uv, float time, sampler2D muddletex2_texture, vec4 muddletex2_params1, vec4 muddletex2_params2) {
	vec2 m1 = uv * muddletex2_params1.x + time * muddletex2_params1.yz;
	vec2 m2 = uv * muddletex2_params2.x + time * muddletex2_params2.yz;
	uv = uv + (texture(muddletex2_texture, m1).rg - 0.5) * muddletex2_params1.w
			+ (texture(muddletex2_texture, m2).rg - 0.5) * muddletex2_params2.w;
}

// general/muddletex_bylifetime.fxgraph  @PixelInit, UVSetup
// uv = lerp(MuddleTex(uv), uv, lerp(m, 1 - m, Reverse)), m = pow(phase, FadeIn)
// @graph general/muddletex_bylifetime.fxgraph
// @stage PixelInit UVSetup
// @slot inout uv UV
// @engine time Time
// @engine particle_phase ParticlePhase
// @texture muddletex_texture filter_linear_mipmap,repeat_enable "MuddleTex"
// @param muddletex_params vec4 1.0,0.0,0.0,0.5 "MuddleTex"
// @param fadein_curve float 1.0 "FadeIn_Curve"
// @param reverse_0_or_1 float 0.0 "Reverse (0 or 1)"
// @status unverified
void poeg_muddletex_bylifetime(inout vec2 uv, float time, float particle_phase, sampler2D muddletex_texture,
		vec4 muddletex_params, float fadein_curve, float reverse_0_or_1) {
	vec2 m = poe_muddletex(muddletex_texture, false, uv, muddletex_params.x, muddletex_params.yz, muddletex_params.w, 0.0, time);
	float f = pow(particle_phase, fadein_curve);
	uv = mix(m, uv, mix(f, 1.0 - f, reverse_0_or_1));
}

// general/muddletex_byalpha.fxgraph  @VertexInit, UVSetup   (function suffixed _general: clash with general/uvs/muddletex_byalpha)
// Same as muddletex_bylifetime with vertex alpha instead of the particle phase.
// @graph general/muddletex_byalpha.fxgraph
// @stage VertexInit UVSetup
// @slot inout uv UV
// @slot in vtx_color VertexColor
// @engine time Time
// @texture muddletex_texture filter_linear_mipmap,repeat_enable "MuddleTex"
// @param muddletex_params vec4 1.0,0.0,0.0,0.5 "MuddleTex"
// @param fadein_curve float 1.0 "FadeIn_Curve"
// @param reverse_0_or_1 float 0.0 "Reverse (0 or 1)"
// @status unverified
void poeg_muddletex_byalpha_general(inout vec2 uv, vec4 vtx_color, float time, sampler2D muddletex_texture,
		vec4 muddletex_params, float fadein_curve, float reverse_0_or_1) {
	vec2 m = poe_muddletex(muddletex_texture, false, uv, muddletex_params.x, muddletex_params.yz, muddletex_params.w, 0.0, time);
	float f = pow(vtx_color.a, fadein_curve);
	uv = mix(m, uv, mix(f, 1.0 - f, reverse_0_or_1));
}

// general/uvs/muddletex_byalpha.fxgraph  @VertexInit, UVSetup
// uv += (flow(x * sf.z + sf.xy * Time [+ seed]).xy - 0.5) * Alpha(vc.a) * Intensity
// @graph general/uvs/muddletex_byalpha.fxgraph
// @stage VertexInit UVSetup
// @slot in vtx_uv VertexUV
// @slot inout uv UV
// @slot in vtx_color VertexColor
// @engine time Time
// @engine random_seed RandomSeed
// @texture flowmap filter_linear_mipmap,repeat_enable "- FlowMap"
// @param sample_from_vertex_uv bool false "- Sample from Vertex UV"
// @param scroll_xy_frequency vec3 0.0,0.0,1.0 "00. Scroll XY & Frequency"
// @param random_uv_per_particle bool false "- Random UV Per Particle"
// @param mip_level float 0.0 "00. Mip Level"
// @param alpha_power_curve float 1.0 "03. Alpha Power Curve"
// @param alpha_range vec2 0.0,1.0 "01. Alpha Range"
// @param alpha_values_over_range vec2 0.0,1.0 "02. Alpha Values Over Range"
// @param u_v_intensity vec2 1.0,1.0 "- U & V Intensity"
// @status unverified
void poeg_muddletex_byalpha_uvs(vec2 vtx_uv, inout vec2 uv, vec4 vtx_color, float time, float random_seed,
		sampler2D flowmap, bool sample_from_vertex_uv, vec3 scroll_xy_frequency, bool random_uv_per_particle,
		float mip_level, float alpha_power_curve, vec2 alpha_range, vec2 alpha_values_over_range, vec2 u_v_intensity) {
	vec2 x = sample_from_vertex_uv ? vtx_uv : uv;
	vec2 suv = x * scroll_xy_frequency.z + scroll_xy_frequency.xy * time;
	suv += random_uv_per_particle ? vec2(random_seed) : vec2(0.0);
	vec4 t = textureLod(flowmap, suv, mip_level * 10.0);
	float p = pow(clamp(vtx_color.a, 0.0, 1.0), alpha_power_curve);
	p = poe_fit(p, alpha_range.x, alpha_range.y, 0.0, 1.0);
	p = clamp(p, 0.0, 1.0);
	p = poe_fit(p, 0.0, 1.0, alpha_values_over_range.x, alpha_values_over_range.y);
	uv += (t.xy - 0.5) * p * u_v_intensity;
}

// ================================================================ big graphs
// spells/necromancer_spectre/graphs/mainmask.fxgraph  @VertexInit, PixelInit, WorldTransform
// Two Worley31 octaves of a scrolling local position, offset per instance.
// @graph metadata/effects/spells/necromancer_spectre/graphs/mainmask.fxgraph
// @stage VertexInit PixelInit WorldTransform
// @slot in vtx_pos VertexPosition
// @slot in world_pos WorldPosition
// @slot inout pixel_tmp4 PixelTmp4
// @engine time Time
// @engine synced_random_seed SyncedRandomSeed
// @status unverified
void poeg_mainmask(vec3 vtx_pos, vec3 world_pos, inout vec4 pixel_tmp4, float time, float synced_random_seed) {
	vec3 m = (vtx_pos * 1.0 + vec3(0.0, 0.0, 50.0) * time) * vec3(2.0, 2.0, 1.5);
	vec3 p0 = 2.0 * m + 50.0 * poe_hs(vec3(0.0, poe_nid(2701.0), synced_random_seed));
	vec3 p1 = 0.5 * m + 50.0 * poe_hs(vec3(synced_random_seed, poe_nid(2700.0), 0.0));
	pixel_tmp4.x = poe_worleynoise31(p0);
	pixel_tmp4.y = poe_worleynoise31(p1);
}

// spells/grd_zones/graphs/masks/mask_groundtypeconversion.fxgraph  @PixelInit, LocalTransform
// PixelTmp2.x *= mask1 + mask2 (radial field with two perlin octaves, thresholded by EffectValues.w).
// OFFSET and OffsetTEST are unconnected in PoE (exposed, unused).
// @graph metadata/effects/spells/grd_zones/graphs/masks/mask_groundtypeconversion.fxgraph
// @stage PixelInit LocalTransform
// @slot in vtx_pos VertexPosition
// @slot in world_pos WorldPosition
// @slot inout pixel_tmp2 PixelTmp2
// @engine effect_values EffectValues
// @param low_frequency_noise float 1.0 "Low Frequency Noise"
// @param low_frequency_amplitude float 0.0 "Low Frequency Amplitude"
// @param high_frequency_noise float 1.0 "High Frequency Noise"
// @param high_frequency_amplitude float 0.0 "High Frequency Amplitude"
// @param mask_01_steepness float 0.9 "Mask 01 Steepness"
// @param mask_02_steepness float 0.9 "Mask 02 Steepness"
// @param offset float 0.0 "OFFSET"
// @param offsettest float 0.5 "OffsetTEST"
// @status unverified
void poeg_mask_groundtypeconversion(vec3 vtx_pos, vec3 world_pos, inout vec4 pixel_tmp2, vec4 effect_values,
		float low_frequency_noise, float low_frequency_amplitude, float high_frequency_noise,
		float high_frequency_amplitude, float mask_01_steepness, float mask_02_steepness, float offset, float offsettest) {
	vec3 wp = world_pos * 0.01;
	float lo = low_frequency_amplitude * (poe_perlinnoise31(wp * low_frequency_noise) - 0.5) * 2.0;
	float hi = high_frequency_amplitude * (poe_perlinnoise31(wp * 40.0 * high_frequency_noise) - 0.5) * 2.0;
	float radial = length(effect_values.xy - vtx_pos.xy) / max(effect_values.z, 1e-4);
	float center = clamp(radial + (lo + hi), 0.0, 1.0);
	float m1 = clamp(poe_ss(center, mask_01_steepness, clamp((effect_values.w - 0.5) * 2.0, 0.0, 1.0)), 0.0, 1.0);
	float m2 = clamp(1.0 - poe_ss(center, mask_02_steepness, clamp(effect_values.w * 2.0, 0.0, 1.0)), 0.0, 1.0);
	pixel_tmp2.x = pixel_tmp2.x * (m1 + m2);
}

// spells/grd_zones/graphs/ground_ctrls.fxgraph  @VertexInit, PixelInit
// Vertex: lays the mesh out as a ring/disc (UV.x = angle, UV.y = radius) and writes VertexUV2.
// Pixel: PixelTmp4.x = angle mask x radius mask (spline remaps with per-axis noise).
// GroundEffectShape.x/.y = angular / radial extent; IsTool is false in game and is dropped.
// Rotate3's scalar angle feeds the z component only (Dummy3 .z), so it is a rotation about Z.
// @graph metadata/effects/spells/grd_zones/graphs/ground_ctrls.fxgraph
// @stage VertexInit PixelInit
// @slot in vtx_uv VertexUV
// @slot out vtx_uv2 VertexUV2
// @slot inout vtx_pos VertexPosition
// @slot in world_pos WorldPosition
// @slot out tbn_basis TbnBasis
// @slot out pixel_tmp2 PixelTmp2
// @slot inout pixel_tmp4 PixelTmp4
// @engine ground_effect_shape GroundEffectShape
// @param zone_radius float 200.0 "Zone Radius"
// @param angle_mask_ctrls curve 0,0,0,0;0.5,1,2,2;1,0,0,0 "Angle Mask CTRLs"
// @param angle_noise_frequency float 1.0 "Angle Noise Frequency"
// @param angle_noise_amplitude float 0.0 "Angle Noise Amplitude"
// @param radius_noise_frequency float 1.0 "Radius Noise Frequency"
// @param radius_noise_amplitude float 0.0 "Radius Noise Amplitude"
// @param radius_mask_ctrls curve 0,0,2,2;0.5,1,0,0;1,0,0,0 "Radius Mask CTRLs"
// @status unverified
void poeg_ground_ctrls(vec2 vtx_uv, out vec2 vtx_uv2, inout vec3 vtx_pos, vec3 world_pos, out mat3 tbn_basis,
		out vec4 pixel_tmp2, inout vec4 pixel_tmp4, vec3 ground_effect_shape, float zone_radius,
		sampler2D angle_mask_ctrls, float angle_noise_frequency, float angle_noise_amplitude,
		float radius_noise_frequency, float radius_noise_amplitude, sampler2D radius_mask_ctrls) {
	// ---- vertex
	float sx = clamp(ground_effect_shape.x, 0.0, 1.0);
	float d = clamp(ground_effect_shape.y, 0.0, 1.0);
	float ruv = 1.0 - vtx_uv.y;
	float r2 = d > 1e-4 ? ruv / max(d, 1e-4) : ruv;
	vtx_uv2 = vec2(vtx_uv.x, 1.0 - r2);
	float ang = (vtx_uv.x - 0.5) * 2.0 * (0.5 * (sx * 6.28318530718)) - 0.5 * 3.14159265359;
	vec3 inpos = vec3(max(vtx_uv.y, 1.0 - d), 0.0, 0.0);
	vtx_pos = poe_rot3(vec3(0.0, 0.0, ang), inpos) * zone_radius;
	// ---- pixel
	vec3 wp = world_pos * 0.01;
	float nA = (poe_perlinnoise31(wp * angle_noise_frequency) - 0.5) * 2.0 * mix(angle_noise_amplitude, 0.0, pow(sx, 4.0));
	float x = vtx_uv2.x + nA;
	float l3 = mix(0.5, 0.0, sx);
	float s;
	if (x < l3) s = x / max(l3, 1e-4);
	else if (x < 1.0 - l3) s = 1.0 + (x - l3) / max(1.0 - 2.0 * l3, 1e-4);
	else s = 2.0 + (x - (1.0 - l3)) / max(l3, 1e-4);
	float angle_mask = clamp(poe_curvetex(angle_mask_ctrls, s / 3.0), 0.0, 1.0);
	float l11 = mix(radius_noise_amplitude, radius_noise_amplitude * vtx_uv2.y, pow(d, 8.0));
	float nR = (poe_perlinnoise31(wp * radius_noise_frequency) - 0.5) * 2.0 * l11;
	float y = vtx_uv2.y + nR + 0.25 * l11;
	float l8 = 1.0 - d;
	float ry;
	if (y < l8) ry = y / max(l8, 1e-4);
	else ry = 1.0 + (y - l8) / max(1.0 - l8, 1e-4);
	float rt = 0.5 * ry;
	float tri = clamp(1.0 - abs(2.0 * rt - 1.0), 0.0, 1.0); // PoE: unexposed spline 0:0 0.5:1 1:0 (linear)
	float radius_mask = clamp(mix(tri, poe_curvetex(radius_mask_ctrls, rt), d), 0.0, 1.0);
	pixel_tmp4.x = clamp(angle_mask * radius_mask, 0.0, 1.0);
	pixel_tmp2 = vec4(1.0);
	tbn_basis = transpose(mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, -1.0, 0.0), vec3(0.0, 0.0, -1.0)));
}

// microtransactions/spells/witch/sanguinebone/bind_spectre/graphs/pxl_mask_triplanartex.fxgraph  @VertexInit, PixelInit
// Triplanar grayscale mask in the attached bone space; PixelTmp5.xy = remapped channel, uv += mask * muddle.
// Parts that need engine-only nodes are approximated (see TODO).
// @graph metadata/effects/microtransactions/spells/witch/sanguinebone/bind_spectre/graphs/pxl_mask_triplanartex.fxgraph
// @stage VertexInit PixelInit
// @slot in vtx_pos VertexPosition
// @slot in vtx_normal VertexNormal
// @slot in world_pos WorldPosition
// @slot in tbn_basis TbnBasis
// @slot in tbn_normal TbnNormal
// @slot inout uv UV
// @slot inout pixel_tmp5 PixelTmp5
// @engine time Time
// @engine start_time StartTime
// @engine synced_random_seed SyncedRandomSeed
// @engine camera_pos CameraPosition
// @engine animation_percent AnimationPercent
// @engine attached_bind_transform AttachedBindTransform
// @param texture_remap curve 0,0,0,0;1,1,0,0 "Texture Remap"
// @texture grayscale_texture filter_linear_mipmap,repeat_enable "Grayscale Texture"
// @param tiling vec3 1.0,1.0,1.0 "Tiling"
// @param scrolling vec3 0.0,0.0,0.0 "Scrolling"
// @param scrolling_time_function int{Time_Looping,Time_Once,Animation_Graph} Time_Looping "Scrolling Time Function"
// @param randomness_type bool false "Randomness Type"
// @param random_offset bool false "Random Offset"
// @param fresnel_tbn float 0.0 "Fresnel TBN"
// @param fresnel_tbn_influence float 0.0 "Fresnel TBN Influence"
// @param texture_channel int{Unused,Red,Green,Blue,Alpha} Red "Texture Channel"
// @param uv_muddle_intensity vec2 0.0,0.0 "UV Muddle intensity"
// @param fresnel_ramp float 1.0 "Fresnel Ramp"
// @status unverified-partial
void poeg_pxl_mask_triplanartex_graphs(vec3 vtx_pos, vec3 vtx_normal, vec3 world_pos, mat3 tbn_basis, vec3 tbn_normal,
		inout vec2 uv, inout vec4 pixel_tmp5, float time, float start_time, float synced_random_seed, vec3 camera_pos,
		float animation_percent, mat4 attached_bind_transform, sampler2D texture_remap, sampler2D grayscale_texture,
		vec3 tiling, vec3 scrolling, int scrolling_time_function, bool randomness_type, bool random_offset,
		float fresnel_tbn, float fresnel_tbn_influence, int texture_channel, vec2 uv_muddle_intensity, float fresnel_ramp) {
	// TODO(port): SampleInputTriplanar is an engine node; the blend below (|n| weights, planes yz/xz/xy) is a stand-in.
	// TODO(port): the PoE select chain for Scrolling Time Function = Animation Graph was not fully traced.
	// TODO(port): tbn_normal must come from the engine's SampleNormalTexture; Fresnel Ramp is only an unattached Add root in PoE.
	vec3 vp = (attached_bind_transform * vec4(vtx_pos, 1.0)).xyz * 0.01 * tiling;
	float tsel = scrolling_time_function == 0 ? time : (scrolling_time_function == 1 ? clamp(time - start_time, 0.0, 1.0) : animation_percent);
	vp += scrolling * tsel;
	float rnd = poe_hs(vec3(start_time, synced_random_seed, randomness_type ? 1.0 : poe_nid(2900.0))).x;
	vp += random_offset ? vec3(100.0 * rnd) : vec3(0.0);
	vec3 view_dir = normalize(world_pos - camera_pos);
	float l0 = mix(dot(view_dir, tbn_basis * vec3(0.0, 0.0, 1.0)), dot(view_dir, tbn_basis * tbn_normal), fresnel_tbn);
	vp += vec3(mix(0.0, l0, fresnel_tbn_influence));
	mat3 r3 = mat3(attached_bind_transform[0].xyz, attached_bind_transform[1].xyz, attached_bind_transform[2].xyz);
	vec3 wn = normalize(transpose(inverse(r3)) * vtx_normal);
	vec3 w = abs(wn);
	w = w / max(w.x + w.y + w.z, 1e-5);
	vec4 c = texture(grayscale_texture, vp.yz) * w.x + texture(grayscale_texture, vp.xz) * w.y + texture(grayscale_texture, vp.xy) * w.z;
	float ch = texture_channel == 2 ? c.g : (texture_channel == 3 ? c.b : (texture_channel == 4 ? c.a : c.r));
	float v = clamp(poe_curvetex(texture_remap, ch), 0.0, 1.0);
	pixel_tmp5.xy = vec2(v);
	uv = uv + v * uv_muddle_intensity;
}

// spells/spell_surges/graphs/surge_armmask.fxgraph  @VertexInit, PixelInit, UVSetup, Animation, LocalTransform
// Mask along the arm (rotated local position, per-arm), animated by a time source; drives vertex expansion
// along the normal (LocalTransform) and an albedo/translucency layer (UVSetup).
// @graph metadata/effects/spells/spell_surges/graphs/surge_armmask.fxgraph
// @stage VertexInit PixelInit UVSetup Animation LocalTransform
// @slot inout vtx_pos VertexPosition
// @slot in vtx_normal VertexNormal
// @slot in view_pos ViewPosition
// @slot inout albedo AlbedoColor
// @engine time Time
// @engine start_time StartTime
// @engine surge_time_r SurgeTimeR
// @engine surge_time_l SurgeTimeL
// @engine release_time_r ReleaseTimeR
// @engine release_time_l ReleaseTimeL
// @engine animation_percent AnimationPercent
// @engine screen_uv ScreenUV
// @engine depth_texture SceneDepth
// @engine inv_proj InvProjection
// @param expansion_amplitude float 0.0 "Expansion Amplitude"
// @param expansion_mask_smoothstep vec2 0.0,0.0 "Expansion Mask Smoothstep"
// @param arm_choice bool false "Arm Choice"
// @param animation_curve curve 0,0,0,0;1,0,0,0 "Animation Curve"
// @param time_speed float 1.0 "Time Speed"
// @param time_function int{Time,Time_Looping,Surge_Time_Right_Hand,Surge_Time_Left_Hand,Release_Time_Right_Hand,Release_Time_Left_Hand,Parent_Animation_Time} Time "Time Function"
// @param value_fade bool false "Value Fade"
// @param value_fade_range float 1.0 "Value Fade Range"
// @param expansion_function int{Full_Length,Mask,Inverse_Mask} Full_Length "Expansion Function"
// @param alpha_layer_smoothstep vec2 0.0,0.0 "Alpha Layer Smoothstep"
// @param translucency_intensity float 0.0 "Translucency Intensity"
// @param translucency_layer_influence vec2 0.0,0.0 "Translucency Layer Influence"
// @param color_layer_smoothstep vec2 0.0,0.0 "Color Layer Smoothstep"
// @status unverified-partial
void poeg_surge_armmask(inout vec3 vtx_pos, vec3 vtx_normal, vec3 view_pos, inout vec4 albedo, float time,
		float start_time, float surge_time_r, float surge_time_l, float release_time_r, float release_time_l,
		float animation_percent, vec2 screen_uv, sampler2D depth_texture, mat4 inv_proj,
		float expansion_amplitude, vec2 expansion_mask_smoothstep, bool arm_choice, sampler2D animation_curve,
		float time_speed, int time_function, bool value_fade, float value_fade_range, int expansion_function,
		vec2 alpha_layer_smoothstep, float translucency_intensity, vec2 translucency_layer_influence,
		vec2 color_layer_smoothstep) {
	// TODO(port): the vertex-stage vtx_pos is read after expansion in the PixelInit mask; the PoE graph evaluates the
	// mask per stage from the same input position, which is done here from the incoming vtx_pos.
	// TODO(port): DepthDistance is built from poe_depth_distance_cm (view-space), PoE uses the world-position input.
	vec3 p = vtx_pos - vec3(0.0, 0.0, -160.0);
	vec3 ang = vec3(0.0, 0.2, 0.0) * 3.14159265359;
	vec3 pl = poe_rot3(ang, p) + vec3(0.0, 0.0, -5.8);
	vec3 pr = vec3(0.0, 0.0, -5.8) + poe_rot3(-ang, p);
	vec3 sel = arm_choice ? pr : pl;
	float sx = arm_choice ? -sel.x : sel.x;
	vec2 rng = vec2(26.85, 94.0); // PoE: unexposed range constant
	float dn = rng.y - rng.x;
	float dv = (sx - rng.x) / (abs(dn) > 0.0 ? dn : 1.0);
	// time source: x=once, y=looping, z/w=surge R/L, release R/L, parent animation
	float tonce = clamp((time - start_time) * time_speed, 0.0, 1.0);
	float tloop = fract(time * time_speed);
	float tt;
	if (time_function == 0) tt = tonce;
	else if (time_function == 1) tt = tloop;
	else if (time_function == 2) tt = surge_time_r;
	else if (time_function == 3) tt = surge_time_l;
	else if (time_function == 4) tt = release_time_r;
	else if (time_function == 5) tt = release_time_l;
	else tt = animation_percent;
	float add3 = poe_curvetex(animation_curve, tt) + dv;
	float m10 = add3 * clamp(dv - sel.z, 0.0, 1.0);
	float vf = value_fade ? abs((m10 - 0.5) * 2.0) : 1.0 - m10;
	float mfade = clamp(1.0 - pow(vf, value_fade_range), 0.0, 1.0);
	float mask = poe_ss(0.005, 1.0, dv) * mfade; // PoE: SmoothStep with unexposed (0.005, 1.0)
	// expansion (LocalTransform)
	float ss4 = poe_ss(expansion_mask_smoothstep.x, expansion_mask_smoothstep.y, mask);
	vec3 ch = vec3(expansion_amplitude, expansion_amplitude * ss4, expansion_amplitude * (1.0 - ss4));
	float exp_sel = expansion_function == 1 ? ch.y : (expansion_function == 2 ? ch.z : ch.x);
	float expansion = exp_sel * step(1e-4, mask);
	vtx_pos = vtx_pos + vtx_normal * (0.01 + 2.0 * expansion);
	// albedo layers (UVSetup)
	float dd = poe_depth_distance_cm(depth_texture, screen_uv, inv_proj, view_pos);
	float tr = clamp(dd / max(translucency_intensity, 1e-4), 0.0, 1.0);
	float mc = clamp(mask, 0.0, 1.0);
	float s6 = poe_ss(color_layer_smoothstep.x, color_layer_smoothstep.y, mc);
	float s7 = poe_ss(alpha_layer_smoothstep.x, alpha_layer_smoothstep.y, mc);
	vec2 infl = translucency_layer_influence * 0.01;
	float l0 = mix(s6, s6 * tr, infl.x);
	float l1 = mix(s7, s7 * tr, infl.y);
	albedo.w = clamp(max(l1, albedo.w), 0.0, 1.0);
	albedo.xyz = clamp(max(vec3(l0), albedo.xyz), 0.0, 1.0);
}

#endif
