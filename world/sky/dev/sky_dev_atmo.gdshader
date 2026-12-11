// sky_dev_atmo.gdshader: DEV harness for world/sky/sky_atmosphere.gdshaderinc
// (and, once it exists, world/sky/sky_clouds.gdshaderinc: uncomment the
// define below). Not for the game: realistic_sky.gdshader is the real one.
// Needs a SkyAtmosphereLuts node (world/sky/sky_atmosphere_luts.gd) feeding
// its atmo_* LUTs. Composite rules follow realistic_sky.gdshader: half res =
// atmosphere (+ clouds), full res = sun disk + dither.
shader_type sky;
render_mode use_half_res_pass;

#define ATMO_DEV_CLOUDS

#include "res://world/sky/sky_atmosphere.gdshaderinc"
#ifdef ATMO_DEV_CLOUDS
#include "res://world/sky/sky_clouds.gdshaderinc"
#endif

uniform float sky_exposure : hint_range(0.0, 20.0, 0.01) = 5.0;
uniform float light_color_amount : hint_range(0.0, 1.0, 0.01) = 0.5;
uniform float sun_angular_diameter_deg : hint_range(0.1, 5.0, 0.01) = 0.53;
uniform float sun_disk_intensity : hint_range(0.0, 5000.0, 1.0) = 200.0;
uniform float limb_darkening : hint_range(0.0, 1.0, 0.01) = 0.6;
uniform float dither_strength : hint_range(0.0, 0.05, 0.001) = 0.008;

uvec3 dev_pcg3d(uvec3 v) {
	v = v * 1664525u + 1013904223u;
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	v ^= v >> 16u;
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	return v;
}

float dev_sun_disk(vec3 dir, vec3 sun_dir, float light_size) {
	float radius = max(radians(sun_angular_diameter_deg), light_size) * 0.5;
	float angle = 2.0 * asin(clamp(length(dir - sun_dir) * 0.5, 0.0, 1.0));
	if (angle > radius * 1.05) {
		return 0.0;
	}
	float r = clamp(angle / radius, 0.0, 1.0);
	float limb = 1.0 - limb_darkening * (1.0 - sqrt(1.0 - r * r));
	return limb * (1.0 - smoothstep(0.95, 1.05, angle / radius));
}

void sky() {
	vec3 sun_dir = normalize(LIGHT0_DIRECTION);
	vec3 irradiance = mix(vec3(1.0), LIGHT0_COLOR, light_color_amount) * LIGHT0_ENERGY * sky_exposure;
	vec3 dir = EYEDIR;
	if (AT_HALF_RES_PASS) {
		vec3 col = atmo_sky(dir, sun_dir);
		COLOR = col * irradiance;
		ALPHA = 0.0;
	} else if (AT_CUBEMAP_PASS) {
		COLOR = HALF_RES_COLOR.rgb;
	} else {
		vec3 color = HALF_RES_COLOR.rgb;
		float disk = dev_sun_disk(dir, sun_dir, LIGHT0_SIZE);
		if (disk > 0.0) {
			vec3 t = atmo_sun_transmittance(atmo_camera_altitude_m, dir);
			color += min(disk * sun_disk_intensity * irradiance * t, vec3(60000.0));
		}
		vec3 r = vec3(dev_pcg3d(uvec3(floatBitsToUint(SCREEN_UV), 11u))) * (1.0 / 4294967295.0);
		color *= 1.0 + (r.x - r.y) * dither_strength;
		COLOR = color;
	}
}
