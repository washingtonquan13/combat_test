shader_type spatial;
// Broken ground, laid on whatever is under a box by the depth buffer (as the
// summoning seal is). No hole and no moved ground: a height mask is turned
// into very steep wall normals, and the ground's own picture on screen is lit
// again with them, so the break matches any floor, in sun, shade or lamplight.
//
// One number, `broken`, says how far a pixel has gone. A picture of stone
// plates is compared with it: the dark seams give first, then the plates, then
// only gravel stands. It opens as a curve sliding outward (`open`), and closes
// by `broken` sinking again (`hold`), so cracks shrink to hairlines and are
// gone. It never fades by transparency. See ground_slam.gd.
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_front, shadows_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D plates : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel : filter_linear_mipmap_anisotropic, repeat_enable;
// Normal xy, occlusion, tone.
uniform sampler2D rock : filter_linear_mipmap_anisotropic, repeat_enable;
// How broken by place: 0 the front, 1 the middle.
uniform sampler2D shape : filter_linear, repeat_disable;

uniform float radius = 3.9;
uniform float reach = 0.7;
uniform float open = 0.0;
uniform float hold = 0.0;
uniform float age = 0.0;
// Metres one copy of each picture covers.
uniform float plates_tile = 2.67;
uniform float gravel_tile = 3.2;
uniform float plates_amount = 1.5;
uniform float gravel_amount = 3.0;
uniform float depth = 0.65;
uniform float rock_strength = 1.6;
// Chipped pale lip and darker floor.
uniform float lip = 1.18;
uniform float floor_tone = 0.72;
uniform vec3 earth_tint = vec3(1.0, 0.9, 0.78);
uniform vec3 sun_dir = vec3(0.4, 0.8, 0.3);
// The sun's part of the light; the rest comes from all round.
uniform float sun_share = 0.6;
uniform float glow = 1.0;
uniform vec3 glow_colour = vec3(1.0, 0.5, 0.2);
uniform vec2 shift = vec2(0.0);

varying flat mat4 to_local;
varying flat vec3 side;
varying flat vec3 up;
varying flat vec3 ahead;

void vertex() {
	to_local = inverse(MODEL_MATRIX);
	side = normalize(MODEL_MATRIX[0].xyz);
	up = normalize(MODEL_MATRIX[1].xyz);
	ahead = normalize(MODEL_MATRIX[2].xyz);
}

float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1147));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x * 7.13);
}

float soft(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

// Two-sided power step: x against c, as steep as k.
float cut(float c, float k, float x) {
	c = clamp(c, 1e-4, 0.9999);
	return x < c ? c * pow(x / c, k) : 1.0 - (1.0 - c) * pow((1.0 - x) / (1.0 - c), k);
}

float broken_at(vec2 p) {
	float r = length(p) / radius;
	vec2 q = p + shift;
	float n = soft(q * 0.8) * 0.65 + soft(q * 2.1) * 0.35 - 0.5;
	float t = clamp(1.0 - r, 0.0, 1.0) + clamp(r, 0.0, 1.0) * n * 0.55 - (1.0 - open);
	return texture(shape, vec2(clamp(t, 0.0, 1.0), 0.5)).r * hold;
}

// Crack mask (x) and the softer one for what is inside (y).
vec2 crack_at(vec2 p, float broken, float lod) {
	vec2 q = p + shift;
	float plate = textureLod(plates, q / plates_tile, lod).r * plates_amount;
	float stones = textureLod(gravel, q / gravel_tile, max(lod - 1.0, 0.0)).r * gravel_amount;
	float c = (1.0 - broken) * max(plate, broken * stones);
	return vec2(cut(c, 9.0, broken), cut(c, 15.0, broken));
}

void fragment() {
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth_tex, SCREEN_UV).r, 1.0);
	vec3 seen = view.xyz / view.w;
	vec3 world = (INV_VIEW_MATRIX * vec4(seen, 1.0)).xyz;
	vec3 flat_normal = normalize(cross(dFdy(world), dFdx(world)));
	vec3 local = (to_local * vec4(world, 1.0)).xyz;
	vec2 p = local.xz;
	float broken = length(p) < radius ? broken_at(p) : 0.0;
	// Not up walls, legs or grass, and nothing standing clear of the ground.
	float on = smoothstep(0.45, 0.7, abs(dot(flat_normal, up))) * (1.0 - smoothstep(reach * 0.6, reach, abs(local.y)));

	float metres = -seen.z * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float slant = max(abs(dot(normalize(seen), (VIEW_MATRIX * vec4(up, 0.0)).xyz)), 0.2);
	float lod = max(log2(metres / sqrt(slant) * 1024.0 / plates_tile), 0.0);
	float e = max(0.006, metres);
	vec2 here = crack_at(p, broken, lod);
	vec2 slope = vec2(crack_at(p + vec2(e, 0.0), broken, lod).x, crack_at(p + vec2(0.0, e), broken, lod).x) - here.x;
	slope *= depth / e;
	float inner = here.y;

	vec2 q = p + shift;
	float rock_lod = max(log2(metres / sqrt(slant) * 1024.0 / 2.0), 0.0);
	vec4 stone = textureLod(rock, q / 2.0, rock_lod);
	slope -= (stone.xy * 2.0 - 1.0) * rock_strength * inner;
	vec3 n = normalize(side * slope.x + up + ahead * slope.y);
	float open_sky = mix(1.0, pow(stone.z, 3.0), inner);

	// The ground again, lit as it now lies.
	float before = 1.0 - sun_share + sun_share * max(dot(up, sun_dir), 0.15);
	float after = (1.0 - sun_share) * (0.45 + 0.55 * dot(n, up)) * open_sky + sun_share * max(dot(n, sun_dir), 0.0) * mix(1.0, open_sky, 0.6);
	vec3 ground = mix(textureLod(screen_tex, SCREEN_UV, 0.0).rgb, textureLod(screen_tex, SCREEN_UV, 3.5).rgb, inner * 0.7);
	float tone = mix(1.0, mix(lip, floor_tone, smoothstep(0.1, 0.8, inner)), smoothstep(0.0, 0.08, here.x)) * mix(1.0, 0.6 + 0.8 * stone.w, inner);
	vec3 colour = ground * mix(vec3(1.0), earth_tint, inner) * tone * clamp(after / before, 0.03, 1.7);

	// Hot dust in the cracks: a ring that runs out from the middle and is gone.
	float r = length(p) / radius;
	float ring = exp(-pow((r - mix(0.0, 1.05, 1.0 - pow(1.0 - clamp(age / 0.8, 0.0, 1.0), 2.0))) / 0.28, 2.0));
	float heat = inner * ring * (1.0 - smoothstep(0.5, 0.95, r)) * (1.0 - smoothstep(0.35, 1.1, age)) * (0.25 + soft(q * 3.0));
	// As bright as the place is, so it is a glow by day and no lamp by night.
	colour += glow_colour * glow * heat * (0.04 + 1.6 * dot(ground, vec3(0.3, 0.6, 0.1)));

	ALBEDO = colour;
	ALPHA = smoothstep(0.02, 0.12, here.x) * on * step(1e-3, broken);
}
