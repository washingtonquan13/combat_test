// =============================================================================
// sky_atmosphere.gdshaderinc: physically based sky atmosphere (Hillaire 2020)
//
// Port of Sebastien Hillaire, "A Scalable and Production Ready Sky and
// Atmosphere Rendering Technique" (EGSR 2020), reference implementation:
//   https://github.com/sebh/UnrealEngineSkyAtmosphere
//   MIT License, Copyright (c) 2020 Epic Games, Inc.
//   Permission is hereby granted, free of charge, to any person obtaining a
//   copy of this software and associated documentation files (the
//   "Software"), to deal in the Software without restriction, including
//   without limitation the rights to use, copy, modify, merge, publish,
//   distribute, sublicense, and/or sell copies of the Software, and to permit
//   persons to whom the Software is furnished to do so, subject to the
//   following conditions: The above copyright notice and this permission
//   notice shall be included in all copies or substantial portions of the
//   Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND.
//
// Ported functions (per function, source file in that repository):
//   atmo_ray_sphere           raySphereIntersectNearest   Resources/RenderSkyCommon.hlsl
//   atmo_medium               sampleMediumRGB             Resources/RenderSkyCommon.hlsl
//   atmo_phase_rayleigh       RayleighPhase               Resources/RenderSkyRayMarching.hlsl
//   atmo_phase_mie            CornetteShanksMiePhaseFunction Resources/RenderSkyCommon.hlsl
//   atmo_transmittance_uv     LutTransmittanceParamsToUv  Resources/RenderSkyCommon.hlsl
//   atmo_transmittance_params UvToLutTransmittanceParams  Resources/RenderSkyCommon.hlsl
//   atmo_skyview_params       UvToSkyViewLutParams        Resources/RenderSkyCommon.hlsl
//   atmo_skyview_uv           SkyViewLutParamsToUv        Resources/RenderSkyCommon.hlsl
//   atmo_multiscatter         GetMultipleScattering       Resources/RenderSkyRayMarching.hlsl
//   atmo_integrate            IntegrateScatteredLuminance Resources/RenderSkyRayMarching.hlsl
//   (LUT kernels in sky_atmosphere_luts.gd: TransmittanceLutPS, NewMultiScattCS,
//    SkyViewLutPS from Resources/RenderSkyRayMarching.hlsl)
// Changes from the reference, all marked "CHANGE" below: y-up frame; the
// sub-uv helpers are exact inverses; the sun's earth shadow is a smooth
// step over the sun's disk; the ground term also gets sky light (from the
// ambient LUT); a fourth "ambient" LUT (upper-hemisphere fluence) for clouds.
//
// Everything is per unit of sun irradiance at the top of the atmosphere; the
// caller multiplies by its sun irradiance (colour * energy * exposure).
// Planet frame: y up, the ground (sea level) at y = 0 under the camera, the
// planet centre at y = -ATMO_RB. Inner maths in km.
//
// LUTs are made by world/sky/sky_atmosphere_luts.gd (RenderingDevice compute
// into Texture2DRD). That script compiles the text between ATMO_CORE_BEGIN
// and ATMO_CORE_END below as GLSL, so that block must stay plain GLSL that is
// also valid Godot shader language: no uniforms, hints or built-ins in it.
// Never use TIME or POSITION in this file (they force sky redraws).
// =============================================================================

group_uniforms atmosphere;
// Camera height above the ground plane (sea level of the planet).
uniform float atmo_camera_altitude_m : hint_range(0.0, 5000.0, 1.0) = 300.0;
uniform float atmo_rayleigh_strength : hint_range(0.0, 5.0, 0.01) = 1.0;
uniform float atmo_mie_strength : hint_range(0.0, 10.0, 0.01) = 1.0;
uniform float atmo_ozone_strength : hint_range(0.0, 5.0, 0.01) = 1.0;
// Scales all three media (Rayleigh, Mie, ozone) together.
uniform float atmo_density : hint_range(0.0, 5.0, 0.01) = 1.0;
uniform float atmo_mie_g : hint_range(0.0, 0.95, 0.01) = 0.8;
// Boundary-layer haze: extra aerosol (Mie) with a 0.5 km scale height, in
// units of the sea-level Mie density. It barely touches a vertical column
// (0.5 km of it) but fills the 60 km path to the ground disc and the
// grazing sky just above it, so the ground fades into the horizon haze.
uniform float atmo_haze_strength : hint_range(0.0, 10.0, 0.01) = 0.0;
// Linear albedo of the planet ground (not source_color: the LUT kernels get
// the same number and must agree).
uniform vec3 atmo_ground_albedo = vec3(0.3, 0.3, 0.3);
// Samples per call for atmo_aerial.
uniform int atmo_aerial_samples : hint_range(2, 32, 1) = 8;
// Reference path: march the whole sky per pixel instead of reading the
// sky-view LUT (comparison / probe only; costs ~50x more).
uniform bool atmo_sky_per_pixel = false;
uniform int atmo_per_pixel_samples : hint_range(4, 64, 1) = 32;
group_uniforms;

group_uniforms atmosphere_luts;
// Written by SkyAtmosphereLuts (sky_atmosphere_luts.gd); never set by hand.
uniform sampler2D atmo_transmittance_lut : filter_linear, repeat_disable;
uniform sampler2D atmo_multiscatter_lut : filter_linear, repeat_disable;
uniform sampler2D atmo_ambient_lut : filter_linear, repeat_disable;
uniform sampler2D atmo_skyview_lut : filter_linear, repeat_disable;
// A second sky-view bake for a second body (the day/night rig's moon during
// the sun-to-moon cross-fade). atmo_skyview_mu = the two bakes'
// sin(elevation), 9 = none; atmo_sky reads the bake made nearest its body.
uniform sampler2D atmo_skyview_lut_2 : filter_linear, repeat_disable;
uniform vec2 atmo_skyview_mu = vec2(9.0);
// Bumped after every LUT rewrite so the sky (and its radiance cubemap)
// redraws: Texture2DRD content changes alone do not dirty the sky.
uniform float atmo_lut_epoch = 0.0;
group_uniforms;

// ATMO_CORE_BEGIN
const float ATMO_PI = 3.14159265358979;
const float ATMO_RB = 6360.0;               // ground radius, km
const float ATMO_RT = 6460.0;               // top of the atmosphere, km
const float ATMO_RADIUS_OFFSET = 0.01;      // PLANET_RADIUS_OFFSET, km
const vec3 ATMO_RAYLEIGH_SCAT = vec3(5.802, 13.558, 33.1) * 0.001;   // per km
const float ATMO_MIE_SCAT = 3.996 * 0.001;
const float ATMO_MIE_EXT = 4.44 * 0.001;
const vec3 ATMO_OZONE_ABS = vec3(0.65, 1.881, 0.085) * 0.001;
const vec2 ATMO_TRANSMITTANCE_RES = vec2(256.0, 64.0);
const float ATMO_MS_RES = 32.0;             // multiscatter and ambient LUTs
const vec2 ATMO_SKYVIEW_RES = vec2(192.0, 108.0);

// CHANGE: exact inverse pair (the reference's pair is off by a fraction of a
// texel). Unit [0,1] <-> texel-centre uv.
float atmo_unit_to_sub(float u, float res) { return (u * (res - 1.0) + 0.5) / res; }
float atmo_sub_to_unit(float u, float res) { return (u * res - 0.5) / (res - 1.0); }

// Nearest t >= 0 where the ray o + t*d (o relative to the planet centre)
// meets the sphere of radius R, or -1. c = (r-R)(r+R) keeps fp32 precision.
float atmo_ray_sphere(vec3 o, vec3 d, float R) {
	float r = length(o);
	float b = dot(o, d);
	float c = (r - R) * (r + R);
	float disc = b * b - c;
	if (disc < 0.0) {
		return -1.0;
	}
	float s = sqrt(disc);
	float t0 = -b - s;
	float t1 = -b + s;
	if (t0 >= 0.0) {
		return t0;
	}
	if (t1 >= 0.0) {
		return t1;
	}
	return -1.0;
}

// Medium at height h_km: Rayleigh 8 km, Mie 1.2 km (+ haze 0.5 km), ozone
// tent 25 +- 15 km.
void atmo_medium(float h_km, out vec3 scat_ray, out float scat_mie, out vec3 extinction) {
	float h = max(h_km, 0.0);
	float k = atmo_density;
	float d_ray = exp(-h / 8.0);
	float d_mie = exp(-h / 1.2);
	float d_oz = max(0.0, 1.0 - abs(h - 25.0) / 15.0);
	float aerosol = d_mie * atmo_mie_strength + exp(-h / 0.5) * atmo_haze_strength;
	scat_ray = ATMO_RAYLEIGH_SCAT * d_ray * atmo_rayleigh_strength * k;
	scat_mie = ATMO_MIE_SCAT * aerosol * k;
	extinction = scat_ray + vec3(ATMO_MIE_EXT * aerosol * k)
			+ ATMO_OZONE_ABS * d_oz * atmo_ozone_strength * k;
}

float atmo_phase_rayleigh(float cos_theta) {
	return 3.0 / (16.0 * ATMO_PI) * (1.0 + cos_theta * cos_theta);
}

// Cornette-Shanks. cos_theta = dot(toward sun, view dir): forward peak at 1.
float atmo_phase_mie(float cos_theta, float g) {
	float k = 3.0 / (8.0 * ATMO_PI) * (1.0 - g * g) / (2.0 + g * g);
	return k * (1.0 + cos_theta * cos_theta) / pow(1.0 + g * g - 2.0 * g * cos_theta, 1.5);
}

// Transmittance LUT mapping (Bruneton 2017 as used by Hillaire).
vec2 atmo_transmittance_uv(float r, float mu) {
	float H = sqrt((ATMO_RT - ATMO_RB) * (ATMO_RT + ATMO_RB));
	float rho = sqrt(max(0.0, (r - ATMO_RB) * (r + ATMO_RB)));
	float disc = r * r * (mu * mu - 1.0) + ATMO_RT * ATMO_RT;
	float d = max(0.0, -r * mu + sqrt(max(disc, 0.0)));
	float d_min = ATMO_RT - r;
	float d_max = rho + H;
	return vec2((d - d_min) / (d_max - d_min), rho / H);
}

void atmo_transmittance_params(vec2 uv, out float r, out float mu) {
	float H = sqrt((ATMO_RT - ATMO_RB) * (ATMO_RT + ATMO_RB));
	float rho = H * uv.y;
	r = sqrt(rho * rho + ATMO_RB * ATMO_RB);
	float d_min = ATMO_RT - r;
	float d_max = rho + H;
	float d = d_min + uv.x * (d_max - d_min);
	mu = d == 0.0 ? 1.0 : (H * H - rho * rho - d * d) / (2.0 * r * d);
	mu = clamp(mu, -1.0, 1.0);
}

vec3 atmo_transmittance(float r, float mu) {
	return textureLod(atmo_transmittance_lut, atmo_transmittance_uv(r, mu), 0.0).rgb;
}

// CHANGE: the reference tests the planet with a hard ray hit. This fades the
// sun out over its own disk (0.53 deg) as it sinks behind the horizon seen
// from radius r, which removes the hard terminator band at dusk.
float atmo_earth_shadow(float r, float mu_s) {
	float s = ATMO_RB / max(r, ATMO_RB + ATMO_RADIUS_OFFSET);
	float mu_h = -sqrt(max(0.0, 1.0 - s * s));
	return smoothstep(mu_h - 0.0046, mu_h + 0.0046, mu_s);
}

// x = cos(sun zenith), y = height; texel-centre sub-uvs on both axes.
vec2 atmo_ms_uv(float r, float mu_s) {
	vec2 uv = clamp(vec2(mu_s * 0.5 + 0.5, (r - ATMO_RB) / (ATMO_RT - ATMO_RB)), 0.0, 1.0);
	return vec2(atmo_unit_to_sub(uv.x, ATMO_MS_RES), atmo_unit_to_sub(uv.y, ATMO_MS_RES));
}

vec3 atmo_multiscatter(float r, float mu_s) {
	return textureLod(atmo_multiscatter_lut, atmo_ms_uv(r, mu_s), 0.0).rgb;
}

// Upper-hemisphere sky fluence (not cosine weighted), all scattering orders.
vec3 atmo_ambient_fluence(float r, float mu_s) {
	return textureLod(atmo_ambient_lut, atmo_ms_uv(r, mu_s), 0.0).rgb;
}

// Sky-view LUT: x = sun-relative azimuth (sqrt-packed toward the sun),
// y = view zenith, split at the horizon, quadratic toward it.
void atmo_skyview_params(vec2 uv, float r, out float view_zenith_cos, out float light_view_cos) {
	uv = vec2(atmo_sub_to_unit(uv.x, ATMO_SKYVIEW_RES.x), atmo_sub_to_unit(uv.y, ATMO_SKYVIEW_RES.y));
	float v_horizon = sqrt(max(0.0, (r - ATMO_RB) * (r + ATMO_RB)));
	float beta = acos(clamp(v_horizon / r, -1.0, 1.0));
	float zenith_horizon = ATMO_PI - beta;
	if (uv.y < 0.5) {
		float c = 1.0 - 2.0 * uv.y;
		c = 1.0 - c * c;
		view_zenith_cos = cos(zenith_horizon * c);
	} else {
		float c = uv.y * 2.0 - 1.0;
		c = c * c;
		view_zenith_cos = cos(zenith_horizon + beta * c);
	}
	float x = uv.x * uv.x;
	light_view_cos = -(x * 2.0 - 1.0);
}

vec2 atmo_skyview_uv(bool hits_ground, float view_zenith_cos, float light_view_cos, float r) {
	float v_horizon = sqrt(max(0.0, (r - ATMO_RB) * (r + ATMO_RB)));
	float beta = acos(clamp(v_horizon / r, -1.0, 1.0));
	float zenith_horizon = ATMO_PI - beta;
	float a = acos(clamp(view_zenith_cos, -1.0, 1.0));
	float v;
	if (!hits_ground) {
		float c = clamp(a / zenith_horizon, 0.0, 1.0);
		v = 0.5 * (1.0 - sqrt(1.0 - c));
	} else {
		float c = clamp((a - zenith_horizon) / beta, 0.0, 1.0);
		v = 0.5 + 0.5 * sqrt(c);
	}
	float u = sqrt(clamp(-light_view_cos * 0.5 + 0.5, 0.0, 1.0));
	return vec2(atmo_unit_to_sub(u, ATMO_SKYVIEW_RES.x), atmo_unit_to_sub(v, ATMO_SKYVIEW_RES.y));
}

// Single scattering + multi-scattering source along o + t*d (o relative to
// the planet centre, km). n_min == n_max: uniform steps; otherwise the
// reference's variable count with quadratic spacing. t_limit clips the ray.
// ground: add the lit ground (sun Lambert; CHANGE: + sky light when
// ground_sky_light) at the hit, through the air in front of it.
// Returns radiance per unit sun irradiance. f_ms: the multi-scatter
// transfer (for the multiscatter LUT); throughput: view transmittance.
vec3 atmo_integrate(vec3 o, vec3 d, vec3 sun, float n_min, float n_max, bool use_ms,
		bool ground, bool ground_sky_light, bool mie_ray_phase, float t_limit,
		out vec3 f_ms, out vec3 throughput) {
	f_ms = vec3(0.0);
	throughput = vec3(1.0);
	float t_bottom = atmo_ray_sphere(o, d, ATMO_RB);
	float t_top = atmo_ray_sphere(o, d, ATMO_RT);
	if (t_top < 0.0) {
		return vec3(0.0);
	}
	float t_max = t_bottom >= 0.0 ? min(t_bottom, t_top) : t_top;
	bool reaches_ground = t_bottom >= 0.0 && t_bottom <= t_limit;
	t_max = min(t_max, t_limit);

	bool variable = n_min < n_max;
	float n = variable ? mix(n_min, n_max, clamp(t_max * 0.01, 0.0, 1.0)) : n_min;
	float n_floor = floor(n);
	float t_max_floor = t_max * n_floor / n;
	float cos_theta = dot(sun, d);
	float ph_ray = atmo_phase_rayleigh(cos_theta);
	float ph_mie = atmo_phase_mie(cos_theta, atmo_mie_g);
	float ph_uniform = 1.0 / (4.0 * ATMO_PI);

	vec3 L = vec3(0.0);
	int steps = int(ceil(n));
	for (int i = 0; i < steps; i++) {
		float t;
		float dt;
		if (variable) {
			float t0 = float(i) / n_floor;
			float t1 = float(i + 1) / n_floor;
			t0 = t0 * t0 * t_max_floor;
			t1 = t1 * t1;
			t1 = t1 > 1.0 ? t_max : t1 * t_max_floor;
			t = t0 + (t1 - t0) * 0.3;
			dt = t1 - t0;
		} else {
			dt = t_max / n;
			t = t_max * (float(i) + 0.3) / n;
		}
		vec3 p = o + t * d;
		float r = length(p);
		vec3 up = p / r;
		vec3 scat_ray;
		float scat_mie;
		vec3 ext;
		atmo_medium(r - ATMO_RB, scat_ray, scat_mie, ext);
		vec3 scat = scat_ray + vec3(scat_mie);
		float mu_s = dot(sun, up);
		vec3 t_sun = atmo_transmittance(r, mu_s) * atmo_earth_shadow(r, mu_s);
		vec3 phase_scat = mie_ray_phase
				? scat_mie * ph_mie + scat_ray * ph_ray
				: scat * ph_uniform;
		vec3 ms = use_ms ? atmo_multiscatter(r, mu_s) : vec3(0.0);
		vec3 S = t_sun * phase_scat + ms * scat;

		vec3 step_t = exp(-ext * dt);
		// (1 - T) / ext, with the dt limit where the medium is vanishingly thin.
		vec3 k = (1.0 - step_t) / max(ext, vec3(1e-9));
		k = mix(vec3(dt), k, step(vec3(1e-4), ext * dt));
		f_ms += throughput * scat * k;
		L += throughput * S * k;
		throughput *= step_t;
	}

	if (ground && reaches_ground) {
		vec3 p = o + t_bottom * d;
		float r = length(p);
		vec3 up = p / r;
		float mu_s = dot(sun, up);
		vec3 e = atmo_transmittance(r, mu_s) * atmo_earth_shadow(r, mu_s) * max(mu_s, 0.0);
		if (ground_sky_light) {
			// Horizontal-surface irradiance ~ half the hemisphere fluence.
			e += 0.5 * atmo_ambient_fluence(r, mu_s);
		}
		L += throughput * e * atmo_ground_albedo / ATMO_PI;
	}
	return L;
}
// ATMO_CORE_END

// =============================================================================
// PUBLIC API (Godot side; LUT reads + per-call marches)
// =============================================================================

float atmo_camera_r() {
	return ATMO_RB + max(atmo_camera_altitude_m, 1.0) * 0.001;
}

// Sky radiance along view_dir from the camera, full sphere (the ground disc
// below the horizon is lit and seen through the air). No sun disk.
vec3 atmo_sky(vec3 view_dir, vec3 sun_dir) {
	vec3 v = normalize(view_dir);
	float r = atmo_camera_r();
	vec3 o = vec3(0.0, r, 0.0);
	vec3 col;
	if (atmo_sky_per_pixel) {
		vec3 f;
		vec3 tr;
		float n = float(atmo_per_pixel_samples);
		col = atmo_integrate(o, v, sun_dir, n, n, true, true, true, true, 1e9, f, tr);
	} else {
		bool hits = atmo_ray_sphere(o, v, ATMO_RB) >= 0.0;
		vec2 vxz = v.xz;
		vec2 sxz = sun_dir.xz;
		float len = length(vxz) * length(sxz);
		float lvc = len > 1e-6 ? dot(vxz, sxz) / len : 1.0;
		vec2 uv = atmo_skyview_uv(hits, v.y, lvc, r);
		float mu = normalize(sun_dir).y;
		col = abs(mu - atmo_skyview_mu.y) < abs(mu - atmo_skyview_mu.x)
				? textureLod(atmo_skyview_lut_2, uv, 0.0).rgb
				: textureLod(atmo_skyview_lut, uv, 0.0).rgb;
	}
	return col + vec3(atmo_lut_epoch * 0.0);
}

// Below the horizon: the same sky-view data, which already holds the lit
// ground disc (sun + sky light, albedo atmo_ground_albedo) behind the
// air in front of it, so it fades into the haze at the horizon.
vec3 atmo_below_horizon(vec3 view_dir, vec3 sun_dir) {
	return atmo_sky(view_dir, sun_dir);
}

// Transmittance from a point altitude_m above the ground to the sun; 0
// once the planet hides the sun.
vec3 atmo_sun_transmittance(float altitude_m, vec3 sun_dir) {
	float r = ATMO_RB + max(altitude_m, 0.0) * 0.001;
	vec3 s = normalize(sun_dir);
	return atmo_transmittance(r, s.y) * atmo_earth_shadow(r, s.y);
}

// Sky fluence onto a cloud at altitude_m from the upper hemisphere: the
// integral of L_sky over the upper half of the sphere, not cosine weighted
// (2*PI*L for a uniform sky). All scattering orders (multi-scatter LUT
// source), so it is a soft blue-grey rather than the saturated zenith blue.
vec3 atmo_cloud_ambient(float altitude_m, vec3 sun_dir) {
	float r = ATMO_RB + max(altitude_m, 0.0) * 0.001;
	return atmo_ambient_fluence(r, normalize(sun_dir).y);
}

// Air in-scatter between the camera and dist_m along view_dir (single +
// multi-scatter, Rayleigh + Mie phase), and the air transmittance over it.
vec3 atmo_aerial(vec3 view_dir, float dist_m, vec3 sun_dir, out vec3 transmittance) {
	vec3 f;
	float n = float(atmo_aerial_samples);
	return atmo_integrate(vec3(0.0, atmo_camera_r(), 0.0), normalize(view_dir), sun_dir,
			n, n, true, false, false, true, max(dist_m, 0.0) * 0.001, f, transmittance);
}
