// =============================================================================
// atmo_stub.gdshaderinc: DEV STAND-IN for world/sky/sky_atmosphere.gdshaderinc.
//
// Only here so world/sky/sky_clouds.gdshaderinc can be compiled and rendered
// before the real atmosphere include lands. It wraps the single-scattering
// atmosphere of world/sky/realistic_sky.gdshader (124f04cd): the functions
// below up to "CONTRACT" are copied from there unchanged (that file credits
// them: CC0 "Rayleigh/Mie/Ozone based atmospheric scatter" on
// godotshaders.com, a port of Fewes' MinimalAtmosphere).
//
// CONTRACT the cloud include relies on (all per unit of sun irradiance at the
// top of the atmosphere; the caller multiplies by its sun irradiance):
//   vec3 atmo_sun_transmittance(float altitude_m, vec3 sun_dir)
//       Transmittance of the air from a point at altitude_m (above the camera's
//       sea level) to the sun. 0 when the planet blocks the sun.
//   vec3 atmo_cloud_ambient(float altitude_m, vec3 sun_dir)
//       Sky irradiance onto a cloud at altitude_m from the upper hemisphere:
//       E = integral of L_sky * dw over the upper half (not cosine-weighted:
//       a cloud voxel scatters isotropically, it has no surface). For a
//       uniform sky of radiance L this is 2*PI*L. The cloud include turns it
//       into in-scatter with E / (4*PI).
//   vec3 atmo_aerial(vec3 view_dir, float dist_m, vec3 sun_dir, out vec3 transmittance)
//       Air in-scatter between the camera and dist_m along view_dir, and the
//       air transmittance over that distance.
//   vec3 atmo_sky(vec3 view_dir, vec3 sun_dir)
//       Sky radiance along view_dir from the camera, no sun disk (the cloud
//       include's legacy lighting reads it for its ambient).
//
// Never ship this file. Never use TIME or POSITION in it.
// =============================================================================

group_uniforms atmosphere;
uniform float camera_altitude_m : hint_range(0.0, 5000.0, 1.0) = 300.0;
uniform float rayleigh_strength : hint_range(0.0, 5.0, 0.01) = 1.0;
uniform float mie_strength : hint_range(0.0, 10.0, 0.01) = 1.0;
uniform float ozone_strength : hint_range(0.0, 5.0, 0.01) = 1.0;
uniform float atmosphere_density : hint_range(0.0, 5.0, 0.01) = 1.0;
uniform float mie_anisotropy : hint_range(0.0, 0.95, 0.01) = 0.8;
uniform vec3 ground_albedo : source_color = vec3(0.36, 0.36, 0.30);
uniform int atmosphere_view_samples : hint_range(4, 64, 1) = 16;
uniform int atmosphere_light_samples : hint_range(1, 8, 1) = 4;
group_uniforms;

vec2 sphere_intersection(vec3 ray_start, vec3 ray_dir, vec3 sphere_center, float sphere_radius) {
	ray_start -= sphere_center;
	float a = dot(ray_dir, ray_dir);
	float b = 2.0 * dot(ray_start, ray_dir);
	float c = dot(ray_start, ray_start) - (sphere_radius * sphere_radius);
	float d = b * b - 4.0 * a * c;
	if (d < 0.0) {
		return vec2(-1.0);
	}
	d = sqrt(d);
	return vec2(-b - d, -b + d) / (2.0 * a);
}

const float BIG = 1e30;
const float PLANET_RADIUS = 6371000.0;
const vec3 PLANET_CENTER = vec3(0.0, -PLANET_RADIUS, 0.0);
const float ATMOSPHERE_HEIGHT = 100000.0;
const float RAYLEIGH_HEIGHT = ATMOSPHERE_HEIGHT * 0.08;
const float MIE_HEIGHT = ATMOSPHERE_HEIGHT * 0.012;
const vec3 C_RAYLEIGH = vec3(5.802, 13.558, 33.100) * 1e-6;
const vec3 C_MIE = vec3(3.996, 3.996, 3.996) * 1e-6;
const vec3 C_OZONE = vec3(0.650, 1.881, 0.085) * 1e-6;

vec2 planet_intersection(vec3 ray_start, vec3 ray_dir) {
	return sphere_intersection(ray_start, ray_dir, PLANET_CENTER, PLANET_RADIUS);
}

vec2 atmosphere_intersection(vec3 ray_start, vec3 ray_dir) {
	return sphere_intersection(ray_start, ray_dir, PLANET_CENTER, PLANET_RADIUS + ATMOSPHERE_HEIGHT);
}

float phase_rayleigh(float costh) {
	return 3.0 * (1.0 + costh * costh) / (16.0 * PI);
}

float phase_mie(float costh, float g) {
	g = min(g, 0.9381);
	float k = 1.55 * g - 0.55 * g * g * g;
	float kcosth = k * costh;
	return (1.0 - k * k) / ((4.0 * PI) * (1.0 - kcosth) * (1.0 - kcosth));
}

float atmosphere_height(vec3 p) {
	return distance(p, PLANET_CENTER) - PLANET_RADIUS;
}

vec3 density_atmosphere(float h) {
	return vec3(
		exp(-max(0.0, h / RAYLEIGH_HEIGHT)),
		exp(-max(0.0, h / MIE_HEIGHT)),
		max(0.0, 1.0 - abs(h - 25000.0) / 15000.0));
}

vec3 absorb(vec3 optical_depth) {
	return exp(-(
		optical_depth.x * C_RAYLEIGH * rayleigh_strength +
		optical_depth.y * C_MIE * mie_strength * 1.1 +
		optical_depth.z * C_OZONE * ozone_strength
	) * atmosphere_density);
}

vec3 integrate_optical_depth(vec3 ray_start, vec3 ray_dir, int sample_count) {
	float ray_length = atmosphere_intersection(ray_start, ray_dir).y;
	float step_size = ray_length / float(sample_count);
	vec3 optical_depth = vec3(0.0);
	for (int i = 0; i < sample_count; i++) {
		vec3 p = ray_start + ray_dir * (float(i) + 0.5) * step_size;
		optical_depth += density_atmosphere(atmosphere_height(p)) * step_size;
	}
	return optical_depth;
}

vec3 sun_transmittance(vec3 p, vec3 sun_dir, int sample_count) {
	if (planet_intersection(p, sun_dir).x > 0.0) {
		return vec3(0.0);
	}
	return absorb(integrate_optical_depth(p, sun_dir, sample_count));
}

vec3 integrate_scattering(vec3 ray_start, vec3 ray_dir, float ray_length, vec3 light_dir,
		int view_samples, int light_samples, out vec3 transmittance) {
	float ray_height = atmosphere_height(ray_start);
	float distribution_exponent = 1.0 + clamp(1.0 - ray_height / ATMOSPHERE_HEIGHT, 0.0, 1.0) * 8.0;
	vec2 hit = atmosphere_intersection(ray_start, ray_dir);
	ray_length = min(ray_length, hit.y);
	if (hit.x > 0.0) {
		ray_start += ray_dir * hit.x;
		ray_length -= hit.x;
	}
	float costh = dot(ray_dir, light_dir);
	float phase_r = phase_rayleigh(costh);
	float phase_m = phase_mie(costh, mie_anisotropy);
	vec3 optical_depth = vec3(0.0);
	vec3 rayleigh = vec3(0.0);
	vec3 mie = vec3(0.0);
	float prev_t = 0.0;
	for (int i = 0; i < view_samples; i++) {
		float t = pow(float(i + 1) / float(view_samples), distribution_exponent) * ray_length;
		float step_size = t - prev_t;
		vec3 p = ray_start + ray_dir * (0.5 * (t + prev_t));
		vec3 local_density = density_atmosphere(atmosphere_height(p));
		optical_depth += local_density * step_size;
		vec3 view_t = absorb(optical_depth);
		vec3 light_t = sun_transmittance(p, light_dir, light_samples);
		rayleigh += view_t * light_t * phase_r * local_density.x * step_size;
		mie += view_t * light_t * phase_m * local_density.y * step_size;
		prev_t = t;
	}
	transmittance = absorb(optical_depth);
	return (rayleigh * C_RAYLEIGH * rayleigh_strength + mie * C_MIE * mie_strength) * atmosphere_density;
}

vec3 camera_position_m() {
	return vec3(0.0, camera_altitude_m, 0.0);
}

vec3 zenith_radiance(vec3 sun_dir) {
	vec3 t;
	return integrate_scattering(camera_position_m(), vec3(0.0, 1.0, 0.0), BIG, sun_dir, 6, 2, t);
}

// Full atmosphere along a view direction (dev shader's background).
vec3 atmosphere(vec3 dir, vec3 sun_dir, int view_samples, int light_samples, out vec3 transmittance) {
	vec3 origin = camera_position_m();
	vec2 ground = planet_intersection(origin, dir);
	bool hits_ground = ground.x > 0.0;
	float len = hits_ground ? ground.x : BIG;
	vec3 radiance = integrate_scattering(origin, dir, len, sun_dir, view_samples, light_samples, transmittance);
	if (hits_ground) {
		vec3 p = origin + dir * len;
		vec3 n = normalize(p - PLANET_CENTER);
		vec3 sun_t = sun_transmittance(p, sun_dir, light_samples);
		vec3 irradiance = sun_t * max(dot(n, sun_dir), 0.0) + PI * zenith_radiance(sun_dir);
		radiance += transmittance * ground_albedo * irradiance / PI;
		transmittance = vec3(0.0);
	}
	return radiance;
}

// =============================================================================
// CONTRACT
// =============================================================================

vec3 atmo_sun_transmittance(float altitude_m, vec3 sun_dir) {
	return sun_transmittance(vec3(0.0, altitude_m, 0.0), sun_dir, 4);
}

// Upper-hemisphere sky fluence at altitude_m: 2*PI times the mean of the
// zenith and three directions 20 degrees up (toward, side-on to and away from
// the sun's azimuth). Cheap stand-in for a proper dome integral / LUT.
vec3 atmo_cloud_ambient(float altitude_m, vec3 sun_dir) {
	vec3 o = vec3(0.0, altitude_m, 0.0);
	vec2 az = vec2(sun_dir.x, sun_dir.z);
	az = dot(az, az) > 1e-6 ? normalize(az) : vec2(1.0, 0.0);
	vec3 t;
	vec3 l = integrate_scattering(o, vec3(0.0, 1.0, 0.0), BIG, sun_dir, 6, 2, t);
	l += integrate_scattering(o, vec3(az.x * 0.94, 0.342, az.y * 0.94), BIG, sun_dir, 6, 2, t);
	l += integrate_scattering(o, vec3(-az.y * 0.94, 0.342, az.x * 0.94), BIG, sun_dir, 6, 2, t);
	l += integrate_scattering(o, vec3(-az.x * 0.94, 0.342, -az.y * 0.94), BIG, sun_dir, 6, 2, t);
	return 2.0 * PI * l * 0.25;
}

// Sky radiance along view_dir from the camera (ground disc lit below the
// horizon), no sun disk. Used by the clouds' legacy lighting ambient.
vec3 atmo_sky(vec3 view_dir, vec3 sun_dir) {
	vec3 t;
	return atmosphere(normalize(view_dir), sun_dir, 6, 2, t);
}

vec3 atmo_aerial(vec3 view_dir, float dist_m, vec3 sun_dir, out vec3 transmittance) {
	return integrate_scattering(camera_position_m(), view_dir, dist_m, sun_dir, 8, 2, transmittance);
}
