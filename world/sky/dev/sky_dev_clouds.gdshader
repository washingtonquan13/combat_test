// DEV ONLY: renders world/sky/sky_clouds.gdshaderinc over the stub atmosphere
// (world/sky/dev/atmo_stub.gdshaderinc). Not used by the game.
shader_type sky;
render_mode use_half_res_pass;

#include "res://world/sky/dev/atmo_stub.gdshaderinc"
#include "res://world/sky/sky_clouds.gdshaderinc"

group_uniforms output;
uniform float sky_exposure : hint_range(0.0, 50.0, 0.01) = 5.0;
uniform float light_color_amount : hint_range(0.0, 1.0, 0.01) = 0.3;
uniform float sun_disk_scale : hint_range(0.0, 10.0, 0.01) = 1.0;
group_uniforms;

vec3 dev_sun_dir() {
	return LIGHT0_ENABLED ? LIGHT0_DIRECTION : normalize(vec3(0.0, 0.5, 1.0));
}

vec3 dev_sun_irradiance() {
	if (!LIGHT0_ENABLED) {
		return vec3(sky_exposure);
	}
	return mix(vec3(1.0), LIGHT0_COLOR, light_color_amount) * LIGHT0_ENERGY * sky_exposure;
}

void sky() {
	vec3 sun_dir = dev_sun_dir();
	vec3 sun_irr = dev_sun_irradiance();
	if (AT_CUBEMAP_PASS || AT_HALF_RES_PASS) {
		vec3 t;
		vec3 bg = atmosphere(EYEDIR, sun_dir, atmosphere_view_samples, atmosphere_light_samples, t) * sun_irr;
		vec4 c = clouds_render(camera_position_m(), EYEDIR, sun_dir, sun_irr, SCREEN_UV, cloud_time);
		COLOR = bg * c.a + c.rgb;
		ALPHA = 1.0 - c.a;
	} else {
		COLOR = HALF_RES_COLOR.rgb;
		if (LIGHT0_ENABLED) {
			float size = max(LIGHT0_SIZE, 0.0047) * sun_disk_scale;
			float d = acos(clamp(dot(EYEDIR, LIGHT0_DIRECTION), -1.0, 1.0));
			if (d < size) {
				vec3 tr = atmo_sun_transmittance(camera_altitude_m, LIGHT0_DIRECTION);
				COLOR += tr * sun_irr * 40.0 * (1.0 - HALF_RES_COLOR.a);
			}
		}
	}
}
