// StormyWaterVertex / StormyWaterPixel (+ baked_stormy_water, untiling3, flowing_surface helpers) and
// SubsurfaceRefraction, re-expressed from the PoE2 node source (parity table: notes/hydro_parity_water.md).
// Tags: PoE: = matches the named node/param; INFERRED: = not settled by source (reason given);
// NOT IN SOURCE: = our stand-in.
// NOT IN SOURCE: textures are our own numpy bakes (bake_textures.py) and our own Monte Carlo scatter table.
//
// PoE: planar_pos = UV * Material Frequency * vc.z (Material Frequency Bias 1); freq = Master Frequency (2).
// PoE: wind = (Wind Bias, 1 - Wind Bias) * Wind Velocity. Turbulence: vertex = Turbulence Bias; pixel is
// passed in by the caller (WaterSphere: Turbulence Bias * Max(Turbulence & Foam, 1e-4); WaterDroplets: Max only).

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
uniform float sw_mip_offset = 2.0; // PoE: ConstantPixel#20 "- MipOffset" -> StormyWaterPixel mip_offset (normal bias; foam_tex bias * 0)
// PoE: ConstantVertex#2 mip_level = 6. INFERRED: our bake differs in size, so hydrosphere.gd sets the mip that
// leaves the same 16 px of detail (log2(width / 16)); equal to 6 only for a 1024 map.
uniform float sw_displ_mip = 5.0;

const float SW_BAKED_SIZE = 10.0;        // PoE: baked_size
const float SW_BAKED_DISPL_MULT = 0.3;   // PoE: baked_displ_mult
const float SW_PERIOD = 4.0;             // PoE: GetFlowingStormPhaseData period

// PoE: hash33 (noises / util).
vec3 sw_hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 19.19);
	return fract((p.xxy + p.yxx) * p.zyx);
}

// PoE: GetLinearInterpNodes (util): phases, seeds, weights.
void sw_lin_nodes(float g, out vec2 ph, out vec2 seeds, out vec2 w) {
	vec2 gp = vec2(0.5, 0.0) + g * 0.5;
	ph = fract(gp);
	seeds = floor(gp) * 2.0 + vec2(0.0, 1.0);
	w = min(ph, 1.0 - ph) * 2.0;
}

// PoE: untiling3 GetHexGridInfo / GetHexSDF / GetTriangleInterpNodes (weights = SDF * 2, not normalised).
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

// PoE: GetFlowingStormPhaseData (scale_matrix = I * freq, MakePlanarRotationMatrix, Inverse3x3).
SwPhase sw_phase(float freq, vec2 delta_pos, vec2 node_seed, vec2 flow_vec, float turb, float t) {
	SwPhase r;
	vec3 nh = sw_hash33(vec3(0.0, node_seed));
	vec2 ph; vec2 sd; vec2 wt;
	sw_lin_nodes(t / SW_PERIOD + nh.x, ph, sd, wt);
	r.op = wt * wt * 3.0 - wt * wt * wt * 2.0;
	for (int i = 0; i < 2; i++) {
		vec3 hh = sw_hash33(vec3(sd[i], node_seed));
		vec2 hf = flow_vec + (hh.xy - 0.5) * 2.0 * turb / freq * 1e-3;
		vec2 dir = normalize(hf); // PoE: normalize(harmonic_flow_vec), no epsilon
		float scroll = ph[i] * length(hf) * SW_PERIOD;
		// PoE: MakePlanarRotationMatrix(dir), HLSL rows (-dy, dx), (-dx, -dy); GLSL mat2 takes columns.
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

// PoE: wind_flow = wind_velocity * 1e-3 / freq (vertex), wind_velocity / freq * 1e-3 (pixel).
vec2 sw_wind_flow() {
	vec2 wind = vec2(sw_wind_bias, 1.0 - sw_wind_bias) * sw_wind_velocity;
	return wind * 1e-3 / sw_master_freq;
}

// PoE: StormyWaterVertex displ_vec (GetFlowingDispl per triangle node, textureLod at mip_level).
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
			vec3 wd = vec3(ph.inv_m[i] * ld.xy, ld.z / freq); // PoE: mul(Inverse3x3(scale*rot), local_disp): z row 1/freq
			d += wd / ph.sm[i] * ph.op[i] * w[n];
		}
	}
	return d;
}

// PoE: WaterSphere / WaterDroplets vertex wiring @WorldTransform: (tangent*dx + binormal*(dy * -1)) * 1000 *
// Displacement Intensity.x + (normal*dz) * -1000 * Displacement Intensity.y. n/tg/bn are world-space vectors;
// result in PoE world units (cm).
vec3 sw_vertex_offset(vec2 planar, vec3 n, vec3 tg, vec3 bn, float t) {
	vec3 d = sw_displacement(planar, t);
	vec3 side = (tg * d.x + bn * (-d.y)) * 1000.0 * sw_displ_intensity.x;
	vec3 up = n * d.z * (-1000.0) * sw_displ_intensity.y;
	return side + up;
}

// PoE: SampleFlowingTexture (water.ffx flowing_surface), seed 0, phase_offset 0.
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

// PoE: math_utils SmoothStep(val, center, curve) (used inside StormyWaterPixel; differs from the SmoothStep node).
float sw_mu_smoothstep(float val, float center, float curve) {
	float p = 2.0 / max(1e-3, 1.0 - curve) - 1.0;
	return clamp(1.0 - center
		- pow(clamp(1.0 - max(center, val), 0.0, 1.0), p) * pow(clamp(1.0 - center, 0.0, 1.0), -(p - 1.0))
		+ pow(clamp(min(center, val), 0.0, 1.0), p) * pow(clamp(center, 0.0, 1.0), -(p - 1.0)), 0.0, 1.0);
}

// PoE: StormyWaterPixel. turbulence and foam_amount are the graph inputs (see header).
SwPixel sw_pixel(vec2 planar, float t, float turbulence, float foam_amount) {
	SwPixel r;
	float freq = sw_master_freq;
	vec2 pos[3]; vec2 seeds[3]; float w[3];
	sw_tri_nodes(planar, freq * 2.0, pos, seeds, w);
	vec2 wf = sw_wind_flow();
	vec2 grad = vec2(0.0);
	vec4 isample = vec4(0.0);
	for (int n = 0; n < 3; n++) {
		SwPhase ph = sw_phase(freq, planar - pos[n], seeds[n], wf, turbulence, t);
		for (int i = 0; i < 2; i++) {
			vec3 ln = (texture(sw_norm, ph.uv[i], sw_mip_offset).xyz - 0.5) * 2.0;
			ln.x *= -1.0; // PoE: baked textures have flipped x
			vec3 wn = vec3(transpose(ph.m[i]) * ln.xy, ln.z * freq); // PoE: mul(transpose(res_matrix), local_norm)
			grad += (wn.xy / wn.z) * ph.op[i] * w[n]; // PoE: plain division
			isample += texture(sw_cusp, ph.uv[i], 0.0) * ph.op[i] * w[n]; // PoE: GetFlowingColor, bias mip_offset * 0
		}
	}
	r.normal_ts = normalize(vec3(-grad, 1.0));
	float fi = clamp(sw_mu_smoothstep(isample.r * 0.3 + isample.g * 0.7, 0.1, 0.5) * foam_amount, 0.0, 1.0); // PoE
	float thr = pow(1.0 - fi, 2.5);
	float foam_speed = 0.4;
	float nf = freq * 4.0;
	vec4 ns = sw_flowing(sw_noise, planar * nf, wf * foam_speed * nf, t, 5.0); // PoE: GetStormyTurbulenceWaveFlow
	vec2 turb_flow = (ns.rg - 0.5) * 5.0 / freq * 1e-3;
	float ff = freq * 5.0;
	vec4 fc = sw_flowing(sw_foam_col, planar * ff, (turb_flow * 20.0 + wf * foam_speed) * ff, t, 3.0);
	r.foam_density = fi;
	r.foam = vec4(vec3(0.9), max(0.0, fc.a - thr) / (1.0 - 0.3 * thr) * fi);
	r.thickness = isample.b;
	return r;
}

// PoE: scatter_lookup_tex (x = |cos| of the refracted ray, y = 1/(free run / depth + 1)), LOD 0, clamp sampler;
// R = average scatter count, G = relative average path.
// NOT IN SOURCE: the table itself is our own 64x64 Monte Carlo bake (scatter_sim.py), not PoE's scattering.dds.
vec2 sw_scatter_lut(float x, float y) {
	return textureLod(sw_scatter, vec2(clamp(x, 0.0, 1.0), clamp(y, 0.0, 1.0)), 0.0).rg; // PoE: LOD 0, clamp sampler
}

// PoE: "srgb": true colour constants are decoded to linear (rgb only). INFERRED: exact sRGB curve.
vec3 srgb_to_lin(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

// PoE: GetRefractedDir (water.ffx).
vec3 sw_refracted_dir(vec3 ray_dir, vec3 normal, float n1, float n2) {
	vec3 rd = ray_dir;
	float r = n1 / max(1.0, n2);
	float c = -dot(ray_dir, normal);
	float tmp = 1.0 - r * r * (1.0 - c * c);
	if (tmp > 0.0) {
		rd = r * ray_dir + (r * c - sqrt(tmp)) * normal;
	}
	return rd;
}

// PoE: SubsurfaceRefraction. All vectors in one space (we use view space: the maths only uses dots and the
// TBN inverse, so it is space-independent). ray = normalize(world_pos - camera); n = world_normal input;
// t/b/tn = InputTbnBasis rows (tangent, binormal, vertex normal).
// INFERRED: Godot BINORMAL (generate_tangents) has PoE's binormal sign (-dP/dv), as in the Siren port.
void sw_subsurface(vec3 ray, vec3 n, vec3 t, vec3 b, vec3 tn, vec2 uv, vec4 scatter_col, vec4 mult_col, float depth,
		float p_glow, float p_dispersion, float p_blurriness, float p_cloudiness, out vec3 out_sub, out vec3 out_em) {
	vec3 rd = sw_refracted_dir(ray, n, 1.0, 1.33);
	// PoE: refracted_uv_dir = mul(refr, Inverse3x3(tbn_basis)) = coordinates of refr in the (t, b, tn) basis.
	vec3 ruv = inverse(mat3(t, b, tn)) * rd;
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
	vec3 sc = pow(scatter_col.rgb, vec3(avg_scatter)); // PoE: pow(scatter_color.rgb, average_scatter)
	out_em = sc * refr * sub_mult * p_glow;
	out_sub = sc * refr * sub_mult;
}

// PoE: Fresnel_Emissive_Multi with FresnelFactor (ZeroFactor 0), Fresnel Exponent 0.1, Use Time 0,
// Inverse Fresnel Factor 1, Final Intensity 1: emissive *= SmoothStep node(c, s, 1 - F^0.1).
// v = normalize(camera - world_pos).
float sw_fresnel_emissive(vec3 n, vec3 v, float c, float s) {
	float f = clamp(pow(clamp(1.0 - dot(v, n), 0.0, 1.0), 5.0), 1e-5, 1.0 - 1e-5);
	return poe_ss(c, s, 1.0 - pow(f, 0.1));
}

// PoE: lighting.ffx ComputeDiffuse + GGXSpecular (ComputeLight, GGX path). AlbedoColor is 0 on these
// materials, so the only diffuse is the subsurface term lerp(sat(1 - NdotL), 1, front_scattering 1) *
// sat((NdotL + tr) / (1 + tr)) * subsurface_color. INFERRED: Godot multiplies DIFFUSE_LIGHT by ALBEDO (= subsurface
// colour here) after the light loop; PoE folds pi into the light colour, Godot's LIGHT_COLOR carries it, so
// callers divide by PI.
float sw_poe_wrap(vec3 n, vec3 l, float tr) {
	return clamp((dot(n, l) + tr) / (1.0 + tr), 0.0, 1.0);
}

// PoE: GGXSpecular; rough = GlossinessToRoughness(gloss) = saturate(1 - gloss); f0 = SpecularColor.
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
