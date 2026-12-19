shader_type canvas_item;
render_mode unshaded, blend_disabled;
// The wind sky's clouds seen from above, as light let through to the ground:
// the same sheet, wind and shaping as the visible sky. Drawn by
// cloud_shadow_map.gd into the picture the sun's or moon's light shines
// through. Owner doc: docs/systems/sky.md.
#include "res://world/sky/sky_wind.gdshaderinc"

// The picture covers centre +- half_size metres on a plane plane_height up,
// which stands in for every cloud layer (each at its own scale).
uniform vec2 centre = vec2(0.0);
uniform float half_size = 900.0;
uniform float plane_height = 150.0;
uniform float clock = 0.0;
// 1 = the clouds' shape, 0 = their average light everywhere (a low sun, whose
// patches would race over the ground).
uniform float shape : hint_range(0.0, 1.0) = 1.0;
// Light left under the thickest cloud.
uniform float floor_light = 0.25;

// Light through the clouds: the thick tenth and the clear tenth of the sky
// become the darkest and the full light (measured over the sheet), and the
// cast light's average.
const vec2 STRETCH = vec2(0.007, 0.95);
const float MEAN = 0.48;

vec4 tap(vec2 m, float px, int i, float finer, float faster) {
	float km = WIND_KM[i] / plane_height;
	return wind_at(m * km, vec2(px * km, 0.0), vec2(0.0, px * km), i, clock, finer, faster);
}

void fragment() {
	vec2 at = UV * 2.0 - 1.0;
	vec2 m = centre + at * half_size;
	float px = 2.0 * half_size * length(dFdx(UV));
	float place = wind_cover(tap(m, px, 3, 1.0, 1.0).a);
	float lo = tap(m, px, 1, 1.0, 1.0).g + 0.3 * tap(m, px, 1, 3.7, 1.2).g;
	float t = exp(-wind_low_depth(lo, place) - wind_scrap_depth(tap(m, px, 2, 1.0, 1.0).b));
	t = mix(floor_light, 1.0, clamp((t - STRETCH.x) / (STRETCH.y - STRETCH.x), 0.0, 1.0));
	// Past the rim the light sees one even value, so blend to it there.
	t = mix(MEAN, t, shape * (1.0 - smoothstep(0.75, 0.97, length(at))));
	COLOR = vec4(vec3(t <= 0.0031308 ? t * 12.92 : 1.055 * pow(t, 1.0 / 2.4) - 0.055), 1.0);
}
