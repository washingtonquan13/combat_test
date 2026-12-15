// One flame ribbon of the Wall of Fire (fire_wall_ribbons.gd): a strip
// anchored at its foot, turned to the camera about the up axis, bent like a
// flag in rising air. Two authored caustic noises scroll up inside it and
// are multiplied; a tongue-shaped gradient erodes that product, so the
// outline is cut by the noise itself. The ribbon is eaten away as it ages,
// then is born again nearby.
// Instances: basis.x = along the wall (length = how far it may wander),
// basis.y = up (length = height), basis.z = across (length = depth jitter),
// custom = (seed, life s, phase, width m), colour = (lit at, died at) on the
// wall's clock (fire_wall_presence.gdshaderinc).
// The shaders that include this only set the blend: the dark backing mixes
// (fire_wall_backing.gdshader), body, tongues and hot core add
// (fire_wall_ribbon.gdshader). Uniforms pick the layer.

#include "res://systems/surface_system/vfx_layers.gdshaderinc"
#include "res://systems/surface_system/fire_wall_presence.gdshaderinc"

uniform sampler2D caustic_noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D hollow_noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D smoke_noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform float brightness = 1.0;
// Above 0 the layer is the dark backing: this much opacity, colour ignored.
uniform float backing : hint_range(0.0, 1.0) = 0.0;
uniform vec3 backing_colour : source_color = vec3(0.03, 0.012, 0.006);
// Noise cells per metre (x across, y up); each ribbon varies it +-20%.
uniform vec2 tiling = vec2(0.3, 0.1);
uniform float rise_speed = 1.6;
uniform float muddle = 0.16;
uniform float sway = 0.3;
// Fraction of the height that is solid body; above it the ribbon narrows
// to a tip of tip_width (fraction of the full width).
uniform float solid = 0.45;
uniform float tip_width = 0.25;
// How hard the shape gradient cuts the noise (erosion blend).
uniform float shape_erosion = 1.1;
// Eaten everywhere, so the body has dark hollows between the filaments.
uniform float erosion_base = 0.3;
// Gain on the two-noise product. Too high and the product saturates, the
// erosion edge then follows the smooth shape gradient and reads as a card.
uniform float contrast = 3.0;
uniform float age_erosion = 0.75;
uniform float edge_softness = 0.22;
// Heat: base value, extra low down (the core), loss toward the tips.
uniform float heat_gain = 1.0;
uniform float heat_low = 0.25;
uniform float heat_falloff = 0.6;
uniform float lean_to_camera = 0.25;
// Off, the noise scrolls and the ribbons live on TIME (the wall). On, on
// `clock` (fire_wall_presence.gdshaderinc), which the owner accumulates
// from the frame delta, so pause and time scale hold the flames too.
uniform bool use_clock = false;
// How far in front of the ground a ribbon has to be to show fully, in m.
uniform float soft_distance = 0.35;
// How much of the ribbon's height its foot takes to fade in, and how far
// the foot narrows. The defaults are the wall's; burning ground grows
// many short ribbons out of the floor, where a full-width foot fading in
// over a few cm reads as a card's bottom edge.
uniform float foot_rise = 0.06;
uniform float foot_pinch = 0.0;
// How much a ribbon narrows with its height as it sinks while dying, and
// fades out before it is a stub. Off for the wall; burning ground's short
// ribbons sinking at full width left rows of flat orange dashes.
uniform float shrink_narrows = 0.0;

float fire_now() {
	return use_clock ? clock : TIME;
}

varying vec2 strip_uv;
varying vec4 life;  // age 0..1, seed of this life, second seed, width m
varying vec2 extra; // height m, presence 0..1

void vertex() {
	float seed = INSTANCE_CUSTOM.x;
	float span = fire_now() / INSTANCE_CUSTOM.y + INSTANCE_CUSTOM.z;
	float age = fract(span);
	float born = floor(span);
	float r1 = vfx_hash(seed * 91.0 + born * 7.3);
	float r2 = vfx_hash(seed * 53.0 + born * 3.1 + 5.0);
	vec3 along = MODEL_MATRIX[0].xyz;
	vec3 up = normalize(MODEL_MATRIX[1].xyz);
	vec3 across = MODEL_MATRIX[2].xyz;
	vec3 foot = MODEL_MATRIX[3].xyz + along * (r1 - 0.5) + across * (r2 - 0.5);
	// Catching grows a ribbon up from a stub; dying sinks it back.
	float presence = fire_wall_presence(COLOR.rg);
	float height = length(MODEL_MATRIX[1].xyz) * mix(0.88, 1.08, r2) * mix(0.05, 1.0, presence);
	vec3 to_camera = CAMERA_POSITION_WORLD - foot;
	vec3 flat_to_camera = normalize(to_camera - up * dot(to_camera, up));
	vec3 right = normalize(cross(up, flat_to_camera));
	float u = VERTEX.x;
	float v = VERTEX.y;
	// Shoots up fast, then holds; sinks a little as it dies.
	float grow = 1.0 - pow(1.0 - clamp(age / 0.15, 0.0, 1.0), 3.0);
	grow *= 1.0 - 0.15 * smoothstep(0.75, 1.0, age);
	float width = INSTANCE_CUSTOM.w * mix(0.85, 1.2, r1) * mix(1.0, presence, shrink_narrows);
	float t = fire_now() + seed * 40.0;
	float bend = pow(v, 1.7) * sway * height * 0.25;
	vec2 drift = vec2(
			sin(t * 1.9 + v * 2.6 + r1 * 6.0) + 0.45 * sin(t * 3.7 + v * 5.3 + r2 * 9.0),
			sin(t * 1.6 + v * 2.2 + r2 * 6.0) + 0.45 * sin(t * 3.1 + v * 4.9 + r1 * 9.0));
	float pitch = clamp(dot(normalize(to_camera), up), 0.0, 1.0);
	vec3 world = foot + right * (u * width + drift.x * bend)
			+ up * (v * height * grow)
			+ flat_to_camera * (drift.y * bend * 0.5 + v * height * lean_to_camera * pitch);
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	strip_uv = vec2(u + 0.5, v);
	life = vec4(age, r1, r2, width);
	extra = vec2(height * grow, presence);
}

void fragment() {
	float age = life.x;
	float u = strip_uv.x;
	float v = strip_uv.y;
	float height = max(extra.x, 0.01);
	// Noise space in metres, so wide and narrow ribbons share one grain;
	// random tiling and offset per life so no two ribbons match.
	vec2 jitter = vec2(mix(0.8, 1.2, life.y), mix(0.8, 1.2, life.z));
	vec2 metres = vec2((u - 0.5) * life.w, v * height);
	vec2 base = metres * tiling * jitter + vec2(life.y * 11.0, life.z * 7.0);
	// Rising air speeds up with height: stretch the scroll upward.
	float climb = fire_now() * rise_speed * tiling.y;
	vec2 m = vec2(texture(smoke_noise, base * 0.45 + vec2(0.0, -climb * 0.5)).r,
			texture(smoke_noise, base * 0.45 + vec2(0.37, -climb * 0.5 + 0.21)).r) - 0.5;
	vec2 uv = base + m * muddle * (0.5 + v);
	float a = texture(caustic_noise, uv + vec2(0.0, -climb)).r;
	float b = texture(hollow_noise, uv * vec2(0.7, 0.55) + vec2(0.31, -climb * 0.78)).r;
	float n = a * b * contrast;
	n = n / (1.0 + 0.35 * n); // soft knee, never flat
	// Tongue shape: solid body to `solid`, then narrows to a tip. The
	// slow smoke bends the outline so no edge is a straight line.
	float bent = (u - 0.5) * 2.0 + (m.x * 1.6) * smoothstep(0.1, 1.0, v);
	float narrowing = smoothstep(solid, 1.0, v);
	float half_width = mix(1.0, tip_width, narrowing) * mix(1.0 - foot_pinch, 1.0, smoothstep(0.0, 0.35, v));
	float side = 1.0 - smoothstep(half_width * 0.35, half_width, abs(bent));
	float top = 1.0 - smoothstep(mix(solid, 1.0, 0.35), 1.0, v);
	float foot = smoothstep(0.0, foot_rise * (1.0 + 2.0 * b), v);
	float shape = side * top * foot;
	// Age eats it from the top down, nothing left at the end.
	float dying = smoothstep(0.65, 1.0, age);
	float birth = smoothstep(0.0, 0.1, age);
	float presence = extra.y;
	shape *= birth * mix(1.0, 1.0 - v, dying);
	float cut = vfx_erode_by(n - erosion_base, shape, shape_erosion + dying * age_erosion + (1.0 - presence) * 0.8);
	float lit = smoothstep(0.0, edge_softness, cut) * clamp(cut * 1.6, 0.0, 1.0);
	// The filaments always show inside the body, even where it is solid.
	lit *= 0.45 + 0.75 * a * mix(0.7, 1.3, b);
	// Tips thin out to nothing instead of breaking into floating scraps.
	lit *= 1.0 - smoothstep(0.62, 1.0, v);
	lit *= vfx_soft_depth(depth_texture, SCREEN_UV, INV_PROJECTION_MATRIX, VERTEX.z, soft_distance);
	// Heat: strong where the noise is strong and low down; tips cool to red.
	float low = 1.0 - smoothstep(0.0, 0.45, v);
	float heat = (min(cut, 0.9) * 1.3 + low * heat_low) * heat_gain * mix(1.0, 1.0 - heat_falloff, smoothstep(0.1, 0.9, v));
	if (backing > 0.0) {
		ALBEDO = backing_colour;
		ALPHA = clamp(smoothstep(0.0, 0.5, shape * (0.5 + n)) * 0.9, 0.0, 1.0) * backing * presence
				* mix(1.0, smoothstep(0.15, 0.45, presence), shrink_narrows);
	} else {
		ALBEDO = vfx_fire_ramp(heat) * lit * brightness * smoothstep(0.0, 0.6, presence)
				* mix(1.0, smoothstep(0.15, 0.45, presence), shrink_narrows);
		ALPHA = 1.0;
	}
}
