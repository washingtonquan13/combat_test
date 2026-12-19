// The wind sky's cloud sheet: where each layer stands over a flat plane and how
// the raw noise becomes cloud depth. Shared by the visible sky
// (sky_paint.gdshaderinc) and the shadows it casts (cloud_shadow.gdshader), so
// the two cannot drift apart. Sheet made by tools/sky/paint_sheet.py.
// Owner doc: docs/systems/sky.md.
group_uniforms wind_sky;
// R high streaks, G low deck, B scraps, A gap mask; 0.5 = zero.
uniform sampler2D wind_sheet : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
// Optical depth where the cloud is thickest: high layer, low layer.
uniform vec2 paint_depth = vec2(0.8, 4.0);
// Where the wind blows to (azimuth, deg) and the speed of each layer, km per
// real second: high, low, scraps, gap mask.
uniform float wind_to_deg = 110.0;
uniform vec4 wind_speed = vec4(0.09, 0.095, 0.05, 0.06);
uniform float wind_gaps : hint_range(0.0, 1.5, 0.01) = 0.95;
// Depth of the low scraps; 0 = none, not sampled.
uniform float wind_scraps : hint_range(0.0, 10.0, 0.01) = 0.0;
group_uniforms;

const vec4 WIND_KM = vec4(9.0, 2.8, 1.2, 2.8);      // height of each layer
const vec4 WIND_TILE = vec4(160.0, 44.0, 16.0, 70.0);  // km the sheet covers
const vec4 WIND_ROWS = vec4(-30.0, 70.0, 95.0, 20.0);  // the long axis (deg)

// Raw noise of layer i at p (km on its plane); gx and gy = the footprint (km).
// clock = SkyDriver's cloud clock, 6 per real second.
vec4 wind_at(vec2 p, vec2 gx, vec2 gy, int i, float clock, float finer, float faster) {
	float w = radians(wind_to_deg);
	p -= vec2(sin(w), cos(w)) * wind_speed[i] * faster * clock / 6.0;
	float r = radians(WIND_ROWS[i]);
	mat2 turn = mat2(vec2(cos(r), -sin(r)), vec2(sin(r), cos(r)));
	float tile = WIND_TILE[i] / finer;
	return (textureGrad(wind_sheet, turn * p / tile, turn * gx / tile, turn * gy / tile) - 0.5) / 1.2;
}

// Share of the sky the drifting gaps leave to the clouds.
float wind_cover(float gap) {
	return 1.0 - wind_gaps * smoothstep(-0.02, 0.22, gap);
}

float wind_high_depth(float hi) {
	return smoothstep(0.11, 0.74, hi + 0.12) * paint_depth.x;
}

float wind_low_depth(float lo, float place) {
	return pow(clamp(0.42 + 2.1 * lo, 0.03, 1.0), 1.4)
			* smoothstep(0.02, 0.7, place + 0.9 * lo) * paint_depth.y;
}

float wind_scrap_depth(float scrap) {
	return smoothstep(0.08, 0.38, scrap) * wind_scraps;
}
