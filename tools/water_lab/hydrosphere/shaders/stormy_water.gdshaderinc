// My implementation of the StormyWater method (vertex displacement + pixel normal / foam / thickness)
// and SubsurfaceRefraction, as read from the PoE2 node descriptions (see notes/water_orb_hydrosphere.md).
// Textures are my own numpy bakes (bake_textures.py), the scattering lookup is an analytic fit.
//
// planar_pos = mesh UV * Material Frequency; freq = Master Frequency (2).
// Wind = (WindBias, 1 - WindBias) * Wind Velocity; turbulence = Turbulence Bias.

uniform sampler2D sw_displ : filter_linear_mipmap, repeat_enable;     // ocean_p
uniform sampler2D sw_norm : filter_linear_mipmap, repeat_enable;      // ocean_norm
uniform sampler2D sw_cusp : filter_linear_mipmap, repeat_enable;      // cusp (foam_tex)
uniform sampler2D sw_foam_col : filter_linear_mipmap, repeat_enable;  // foam_colour
uniform sampler2D sw_noise : filter_linear_mipmap, repeat_enable;     // turbulent_flow (noise_sampler)
uniform sampler2D sw_inner : source_color, filter_linear_mipmap, repeat_enable; // ocean_bubbles (subsurface_tex)
uniform sampler2D sw_scatter : filter_linear, repeat_disable;  // scattering lookup, RG float (our own Monte Carlo table)

uniform vec2 sw_material_freq = vec2(1.25, 1.0);
uniform float sw_master_freq = 2.0;
uniform vec2 sw_wind_velocity = vec2(0.15, -0.65);
uniform float sw_wind_bias = 2000.0;
uniform float sw_turbulence = 750.0;
uniform vec2 sw_displ_intensity = vec2(1.0, 0.35);
uniform float sw_foam_bias = 1.25;
uniform float sw_mip_offset = 2.0; // ConstantPixel20 -> StormyWaterPixel mip_offset (normal map bias only)
uniform float sw_displ_mip = 5.0; // graph: mip 6 of a 1024 map = mip 5 of my 512 bake (same 16 px detail)

const float SW_BAKED_SIZE = 10.0;
const float SW_BAKED_DISPL_MULT = 0.3;
const float SW_PERIOD = 4.0;

vec3 sw_hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 19.19);
	return fract((p.xxy + p.yxx) * p.zyx);
}

// GetLinearInterpNodes: two staggered phases running at half the global rate.
// out: phases, seeds, weights (triangle, peak 1 at phase 0.5).
void sw_lin_nodes(float g, out vec2 ph, out vec2 seeds, out vec2 w) {
	vec2 gp = vec2(0.5, 0.0) + g * 0.5;
	ph = fract(gp);
	seeds = floor(gp) * 2.0 + vec2(0.0, 1.0);
	w = min(ph, 1.0 - ph) * 2.0;
}

// GetTriangleInterpNodes (untiling3): three offset hex grids, weight = hex SDF * 2 (not normalised).
const vec2 SW_HEX_RATIO = vec2(1.0, 1.7320508076);

vec4 sw_hex_info(vec2 uv) {
	vec4 idx = floor(vec4(uv, uv - vec2(0.5, 1.0)) / SW_HEX_RATIO.xyxy + 0.5);
	vec4 ctr = vec4(idx.xy * SW_HEX_RATIO, (idx.zw + 0.5) * SW_HEX_RATIO);
	vec4 off = uv.xyxy - ctr;
	return dot(off.xy, off.xy) < dot(off.zw, off.zw)
		? vec4(ctr.xy, idx.x * 2.0, idx.y * 3.0)
		: vec4(ctr.zw, idx.z * 2.0 + 1.0, idx.w * 2.0 + 1.0);
}

float sw_hex_sdf(vec2 p) {
	p = abs(p);
	return 0.5 - max(dot(p, SW_HEX_RATIO * 0.5), p.x);
}

void sw_tri_nodes(vec2 p, float f, out vec2 pos[3], out vec2 seeds[3], out float w[3]) {
	vec2 offs[3] = vec2[3](vec2(0.0), vec2(1.0, 1.0), vec2(1.0, -1.0));
	for (int i = 0; i < 3; i++) {
		vec2 huv = p * f + offs[i] / SW_HEX_RATIO * 0.5;
		vec4 hi = sw_hex_info(huv);
		pos[i] = hi.xy / f;
		seeds[i] = hi.zw * 3.0 + float(i);
		w[i] = sw_hex_sdf(huv - hi.xy) * 2.0;
	}
}

struct SwPhase {
	mat2 m[2];
	mat2 inv_m[2];
	vec2 op;
	vec2 uv[2];
	vec2 sm;
};

// GetFlowingStormPhaseData.
SwPhase sw_phase(float freq, vec2 delta_pos, vec2 node_seed, vec2 flow_vec, float turb, float t) {
	SwPhase r;
	vec3 nh = sw_hash33(vec3(0.0, node_seed));
	vec2 ph; vec2 sd; vec2 wt;
	sw_lin_nodes(t / SW_PERIOD + nh.x, ph, sd, wt);
	r.op = wt * wt * 3.0 - wt * wt * wt * 2.0;
	for (int i = 0; i < 2; i++) {
		vec3 hh = sw_hash33(vec3(sd[i], node_seed));
		vec2 hf = flow_vec + (hh.xy - 0.5) * 2.0 * turb / freq * 1e-3;
		vec2 dir = normalize(hf + 1e-9);
		float scroll = ph[i] * length(hf) * SW_PERIOD;
		// MakePlanarRotationMatrix(dir), row-major in the source: rows (-dy, dx), (-dx, -dy).
		mat2 rot = mat2(vec2(-dir.y, -dir.x), vec2(dir.x, -dir.y));
		mat2 m = rot * freq;
		r.m[i] = m;
		r.inv_m[i] = inverse(m);
		float smul = float(i) * 0.37 + 1.0;
		r.sm[i] = smul;
		r.uv[i] = (m * delta_pos + hh.xy) * smul - vec2(0.0, freq) * scroll;
	}
	return r;
}

vec2 sw_wind_flow() {
	vec2 wind = vec2(sw_wind_bias, 1.0 - sw_wind_bias) * sw_wind_velocity;
	return wind * 1e-3 / sw_master_freq;
}

// Displacement in PoE units, in the surface frame (x tangent, y binormal, z normal), before the graph's
// intensity multipliers.
vec3 sw_displacement(vec2 planar, float t) {
	float freq = sw_master_freq;
	vec2 pos[3]; vec2 seeds[3]; float w[3];
	sw_tri_nodes(planar, freq * 2.0, pos, seeds, w);
	vec3 d = vec3(0.0);
	vec2 wf = sw_wind_flow();
	for (int n = 0; n < 3; n++) {
		SwPhase ph = sw_phase(freq, planar - pos[n], seeds[n], wf, sw_turbulence, t);
		for (int i = 0; i < 2; i++) {
			vec3 ld = (textureLod(sw_displ, ph.uv[i], sw_displ_mip).xyz - 0.5) / SW_BAKED_DISPL_MULT / SW_BAKED_SIZE;
			vec3 wd = vec3(ph.inv_m[i] * ld.xy, ld.z / freq); // Inverse3x3 of scale*rot: z row is 1/freq
			d += wd / ph.sm[i] * ph.op[i] * w[n];
		}
	}
	return d;
}

// Apply the WaterSphere graph's vertex wiring: tangent*dx + binormal*(-dy) scaled by 1000*intensity.x,
// normal*dz*(-1000)*intensity.y. Result in PoE units (object space of the mesh).
vec3 sw_vertex_offset(vec2 planar, vec3 n, vec3 tg, vec3 bn, float t) {
	vec3 d = sw_displacement(planar, t);
	vec3 side = (tg * d.x + bn * (-d.y)) * 1000.0 * sw_displ_intensity.x;
	vec3 up = n * d.z * (-1000.0) * sw_displ_intensity.y;
	return side + up;
}

// SampleFlowingTexture (water.ffx), seed 0, phase_offset 0.
vec4 sw_flowing(sampler2D ftex, vec2 uv, vec2 flow, float t, float period) {
	vec2 ph; vec2 sd; vec2 wt;
	sw_lin_nodes(t / period, ph, sd, wt);
	vec4 acc = vec4(0.0);
	for (int i = 0; i < 2; i++) {
		vec3 hh = sw_hash33(vec3(sd[i], 0.0, 0.0));
		acc += texture(ftex, uv + hh.xy - flow * period * (ph[i] * 2.0 - 1.0)) * wt[i];
	}
	return acc;
}

struct SwPixel {
	vec3 normal_ts;   // tangent-space normal (x tangent, y binormal, z out)
	vec4 foam;        // rgb 0.9, a foam alpha
	float foam_density;
	float thickness;
};

SwPixel sw_pixel(vec2 planar, float t, float foam_amount) {
	SwPixel r;
	float freq = sw_master_freq;
	vec2 pos[3]; vec2 seeds[3]; float w[3];
	sw_tri_nodes(planar, freq * 2.0, pos, seeds, w);
	vec2 wf = sw_wind_flow();
	vec2 grad = vec2(0.0);
	vec4 isample = vec4(0.0);
	for (int n = 0; n < 3; n++) {
		SwPhase ph = sw_phase(freq, planar - pos[n], seeds[n], wf, sw_turbulence, t);
		for (int i = 0; i < 2; i++) {
			vec3 ln = (texture(sw_norm, ph.uv[i], sw_mip_offset).xyz - 0.5) * 2.0;
			ln.x *= -1.0;
			vec3 wn = vec3(transpose(ph.m[i]) * ln.xy, ln.z * freq); // transpose(scale*rot): z row is freq
			grad += (wn.xy / max(wn.z, 1e-3)) * ph.op[i] * w[n];
			isample += texture(sw_cusp, ph.uv[i]) * ph.op[i] * w[n];
		}
	}
	r.normal_ts = normalize(vec3(-grad, 1.0));
	// util SmoothStep(value, centre 0.1, steepness 0.5): PoE's S-curve, not GLSL smoothstep.
	float fi = clamp(poe_ss(0.1, 0.5, isample.r * 0.3 + isample.g * 0.7) * foam_amount, 0.0, 1.0);
	float thr = pow(1.0 - fi, 2.5);
	float foam_speed = 0.4;
	float nf = freq * 4.0;
	vec4 ns = sw_flowing(sw_noise, planar * nf, wf * foam_speed * nf, t, 5.0);
	vec2 turb_flow = (ns.rg - 0.5) * 5.0 / freq * 1e-3;
	float ff = freq * 5.0;
	vec4 fc = sw_flowing(sw_foam_col, planar * ff, (turb_flow * 20.0 + wf * foam_speed) * ff, t, 3.0);
	r.foam_density = fi;
	r.foam = vec4(vec3(0.9), max(0.0, fc.a - thr) / (1.0 - 0.3 * thr) * fi);
	r.thickness = isample.b;
	return r;
}

// Scattering lookup (x = |cos| of the refracted ray, y = 1/(rel free run + 1)), 64x64 float table that
// scatter_sim.py computes: R = average scatter count, G = relative average path. Texel centres sit at (i+0.5)/64,
// so x and y are the uv directly.
vec2 sw_scatter_lut(float x, float y) {
	return texture(sw_scatter, vec2(clamp(x, 0.0, 1.0), clamp(y, 0.0, 1.0))).rg;
}

vec3 srgb_to_lin(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

// SubsurfaceRefraction. view-space inputs: v_dir = normalized view ray (camera -> point),
// n/t/b = surface frame. Returns subsurface colour in .rgb of out_sub and emission in out_em.
void sw_subsurface(vec3 ray, vec3 n, vec3 t, vec3 b, vec2 uv, vec4 scatter_col, vec4 mult_col, float depth,
		float p_glow, float p_dispersion, float p_blurriness, float p_cloudiness, out vec3 out_sub, out vec3 out_em) {
	vec3 rd = refract(ray, n, 1.0 / 1.33);
	if (dot(rd, rd) < 1e-6) rd = ray;
	vec3 ruv = vec3(dot(rd, t), dot(rd, b), dot(rd, n));
	float cos_a = abs(dot(rd, n)) + 1e-5;
	float sub_dist = depth / cos_a;
	vec2 inner_delta = ruv.xy * sub_dist;
	float free_run = 1.0 / (scatter_col.a + 1e-7);
	vec2 lk = sw_scatter_lut(abs(dot(rd, n)), clamp(1.0 / (free_run / depth + 1.0), 0.0, 1.0));
	float avg_scatter = lk.x;
	float avg_path = depth * lk.y;
	float lod = avg_scatter * p_blurriness;
	vec3 disp;
	disp.r = textureLod(sw_inner, uv + inner_delta, lod).r;
	disp.g = textureLod(sw_inner, uv + inner_delta * (1.0 + p_dispersion), lod).g;
	disp.b = textureLod(sw_inner, uv + inner_delta * (1.0 + 2.0 * p_dispersion), lod).b;
	vec3 sub_mult = mix(mult_col.rgb, vec3(1.0), exp(-avg_path * mult_col.a));
	vec3 refr = mix(vec3(1.0), disp, 1.0 / (1.0 + p_cloudiness * avg_scatter));
	vec3 sc = pow(max(scatter_col.rgb, vec3(1e-4)), vec3(avg_scatter));
	out_em = sc * refr * sub_mult * p_glow;
	out_sub = sc * refr * sub_mult;
}

// Fresnel_Emissive_Multi, inverse factor 1: emissive *= SmoothStep(c, s, 1 - F^0.1), F = (1 - NdotV)^5.
float sw_fresnel_emissive(vec3 n, vec3 v, float c, float s) {
	float f = clamp(pow(clamp(1.0 - dot(v, n), 0.0, 1.0), 5.0), 1e-5, 1.0 - 1e-5);
	return poe_ss(c, s, 1.0 - pow(f, 0.1));
}

// SpecGlossPbrMaterial direct light (lighting.ffx ComputeDiffuse + GGXSpecular), for light().
// Albedo is 0 on these materials, so the only diffuse is the subsurface term
// lerp(sat(1 - NdotL), 1, front_scattering = 1) * sat((NdotL + tr) / (1 + tr)); Godot multiplies
// DIFFUSE_LIGHT by ALBEDO (= subsurface colour here) after the light loop. PoE folds pi into the light
// colour; Godot's LIGHT_COLOR carries pi, so callers divide by PI.
float sw_poe_wrap(vec3 n, vec3 l, float tr) {
	return clamp((dot(n, l) + tr) / (1.0 + tr), 0.0, 1.0);
}

float sw_poe_ggx(vec3 n, vec3 l, vec3 v, float rough, float f0) {
	float alpha = max(rough * rough, 2e-3);
	float a2 = alpha * alpha;
	vec3 h = normalize(v + l);
	float ndh = clamp(dot(n, h), 0.0, 1.0);
	float ldn = clamp(dot(l, n), 0.0, 1.0);
	float vdn = clamp(dot(v, n), 0.0, 1.0);
	float vdh = clamp(dot(v, h), 0.0, 1.0);
	float dd = (a2 - 1.0) * ndh * ndh + 1.0;
	float d = a2 / (dd * dd);
	float k = alpha * 0.5;
	float g = 1.0 / ((vdn * (1.0 - k) + k) * (ldn * (1.0 - k) + k));
	float fr = exp2((-5.55473 * vdh - 6.98316) * vdh);
	float f = mix(fr, 1.0, f0);
	return d * f * g * ldn / 4.0;
}
