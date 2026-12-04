shader_type spatial;
// One layer of a summoning seal burned into the ground. See summon_circle.gd.
// The layer is drawn by a burning pen: `timemap` (baked by
// tools/vfx/bake_seal_timemap.py) holds, per pixel, when in the draw (0..1)
// the pen reaches it. A pixel ignites once `clock` passes that time: white-
// yellow at the tip, cooling through orange to a flickering ember red. When
// the fire goes out (`fade`) a dark scorch stays until `scorch` reaches 0.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D seal : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D timemap : filter_nearest, repeat_disable;
uniform float energy = 2.0;
// Draw progress, 0..1 (keeps rising past 1 so the last strokes cool).
uniform float clock = 2.0;
// How fast a fresh stroke cools (per unit of clock).
uniform float cooling = 6.0;
// Extra heat over the whole seal (the flare), 0..1.
uniform float flare = 0.0;
uniform float time = 0.0;
uniform float fade = 1.0;
uniform float scorch = 1.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

// Heat 0..1 -> fire colour: dull ember red, orange, yellow, white.
vec3 fire(float h) {
	vec3 c = mix(vec3(0.45, 0.04, 0.01), vec3(1.0, 0.35, 0.05), smoothstep(0.0, 0.45, h));
	c = mix(c, vec3(1.0, 0.8, 0.35), smoothstep(0.4, 0.8, h));
	return mix(c, vec3(1.0, 0.97, 0.85), smoothstep(0.8, 1.0, h));
}

void fragment() {
	// A shaky hand: the ink is sampled slightly off true.
	vec2 wob = vec2(vnoise(UV * 23.0), vnoise(UV * 23.0 + 7.3)) - 0.5;
	float m = texture(seal, UV + wob * 0.004).a;
	float t = texture(timemap, UV).r * 255.0 / 254.0;
	float since = clock - t;
	float drawn = smoothstep(0.0, 0.006, since);
	float pen = exp(-max(since, 0.0) * cooling) * drawn;
	// Coals: slow crawling flicker along the lines.
	float flick = vnoise(UV * 40.0 + vec2(0.0, -time * 1.7)) * 0.6 + vnoise(UV * 9.0 - time * 0.9) * 0.4;
	float h = clamp(0.28 + 0.22 * flick + 0.75 * pen + 0.7 * flare, 0.0, 1.0);
	float glow = energy * (0.6 + 0.6 * flick) * (1.0 + 2.5 * pen);
	// The fire dies to black char; the char lingers.
	ALBEDO = fire(h) * glow * fade;
	ALPHA = m * drawn * max(fade, 0.75 * scorch);
}
