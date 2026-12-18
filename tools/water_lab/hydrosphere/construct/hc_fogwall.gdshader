shader_type spatial;
// Hydrosphere construct: the frost wave's rolling cold-fog front. Drawn on a
// ring band mesh (UV.x = angle 0..1, UV.y = 0 ground .. 1 top); the vertex
// stage bends the band into a low billow that leans back from the front, with
// a ragged height around the ring. The fragment erodes it with drifting noise
// into wisps with gaps, so it never reads as a clean circle.
render_mode blend_mix, unshaded, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://tools/water_lab/hydrosphere/construct/hc_common.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float front = 1.0;       // metres from the node origin
uniform float height = 0.55;
uniform float lean = 0.7;        // how far the top trails behind the foot
uniform float strength = 1.0;
uniform float time = 0.0;
uniform float seed = 0.0;
uniform vec3 col : source_color = vec3(0.8, 0.87, 0.93);

varying float ang;
varying float hv;
varying float hmul;

void vertex() {
	ang = UV.x * TAU;
	hv = UV.y;
	vec3 ring = vec3(cos(ang), 0.0, sin(ang));
	// ragged: height and front position wander around the ring
	float w1 = wb_fbm(vec3(ring.xz * 2.2, seed + time * 0.4));
	float w2 = wb_noise(vec3(ring.xz * 7.0, seed + 5.0 + time * 0.8));
	hmul = clamp(0.35 + 1.1 * w1 + 0.35 * (w2 - 0.5), 0.1, 1.4);
	float r = front + (w1 - 0.5) * 0.9 - lean * hv * hv + sin(hv * PI) * 0.18;
	VERTEX = ring * max(r, 0.05) + vec3(0.0, height * hmul * hv, 0.0);
}

void fragment() {
	float a = ang;
	vec3 p = vec3(cos(a) * 3.0, sin(a) * 3.0, hv * 1.6 - time * 1.2);
	float n = wb_fbm(p + seed);
	float n2 = wb_noise(vec3(cos(a) * 11.0, sin(a) * 11.0, hv * 4.0 - time * 2.5) + seed);
	float wisp = smoothstep(0.38, 0.72, n * 0.75 + n2 * 0.35);
	// big gaps along the ring
	float gaps = smoothstep(0.32, 0.55, wb_fbm(vec3(cos(a) * 1.7, sin(a) * 1.7, seed + 11.0 + time * 0.2)));
	float vert = smoothstep(0.0, 0.18, hv) * (1.0 - smoothstep(0.35, 1.0, hv));
	// soft where the band meets the floor
	float scene = wb_scene_depth(depth_tex, SCREEN_UV, INV_PROJECTION_MATRIX);
	float soft = clamp((scene + VERTEX.z) / 0.35, 0.0, 1.0);
	ALBEDO = col * (0.85 + 0.15 * hv);
	ALPHA = clamp(wisp * gaps * vert * soft * 0.7 * strength, 0.0, 1.0);
}
