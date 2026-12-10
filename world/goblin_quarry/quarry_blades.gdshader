shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled, world_vertex_coords;

// The quarry's grass: every blade is its own strip of triangles, shaped
// here, not a texture on a card. The mesh (tools/quarry/bake_goblin_quarry.gd,
// _blade_patch) is a 1.1 m patch of blades and carries no shape, only what
// each blade is:
//   UV.x       across the blade, 0 and 1 at the edges, 0.5 at the tip
//   UV.y       along it, 0 at the root and 1 at the tip
//   CUSTOM0    xyz the blade's root in the patch, w a random number
//   CUSTOM1    xyz three more random numbers (y is the thinning order)
// A blade is a quadratic curve in the plane of its lean: it stands up out of
// the root and droops toward its tip, so from the game's high camera it shows
// its face, not its edge. Height and lean direction come from noise over the
// field, so neighbours agree and the grass grows in clumps and drifts. Width
// never falls under about a pixel. Three levels of detail (the bake's
// BLADE_LODS) put fewer, wider, simpler blades farther off.
//
// Colour is grass_colour.gdshaderinc's: the ground's own green at the root,
// the fresh green up the blade. A patch instance gives INSTANCE_CUSTOM.r the
// share of long blades, .g the cover (grass against bare soil), .a the
// density (thinning toward a field's edge).
//
// Cost on the dev PC (RX 5700 XT, 1080p, MSAA 4x), game camera at 8 m: about
// 1.4 ms, against 0.85 for the tuft cards it replaced. Most of it is the
// engine's lighting on thin triangles, so blade count and segment count are
// what to cut first.

#include "res://world/goblin_quarry/wind.gdshaderinc"
#include "res://world/goblin_quarry/grass_colour.gdshaderinc"

uniform sampler2D ground_grass : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D ground_soil : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D terrain_relief : filter_linear_mipmap, repeat_disable;
uniform sampler2D terrain_masks : filter_linear_mipmap, repeat_disable;
uniform vec4 relief_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float relief_amount = 0.0;
uniform float occlusion_amount = 0.0;
uniform float shape_paint = 0.0;
uniform float grass_tile = 0.33;

// Blade length, short and long grass (m), and width at the root (m).
uniform float short_len = 0.3;
uniform float long_len = 0.66;
uniform float blade_width = 0.023;
// Width is at least this many pixels.
uniform float min_pixels = 1.3;
// This material's share of blades kept at any distance (a far mesh has
// fewer, wider blades) and its width multiplier.
uniform float lod_width = 1.0;
uniform float wind_scale = 4.0;
uniform float suppleness = 1.0;
uniform float near_end = 14.0;
uniform float thin_start = 12.0;
uniform float thin_keep = 1.0;
uniform float fade_start = 30.0;
uniform float fade_end = 44.0;
// 0: the blade's own normal. 1: straight up, as the ground lights.
uniform float normal_up_near = 0.35;
uniform float normal_up_far = 0.8;

// Bodies standing in or lately gone through the grass, set every frame by
// grass_trample.gd: xyz where, w how hard (1 under a body, fading behind it).
uniform vec4 trample[16];
uniform int trample_count = 0;
uniform float trample_reach = 0.55;

varying float tip;
varying vec3 base;
varying vec3 top;
varying float near;
varying float sky;

void vertex() {
	tip = UV.y;
	vec3 root = (MODEL_MATRIX * vec4(CUSTOM0.xyz, 1.0)).xyz;
	float h1 = CUSTOM0.w;
	float h2 = CUSTOM1.x;
	float h3 = CUSTOM1.y;
	float h4 = CUSTOM1.z;

	float dist = length(CAMERA_POSITION_WORLD - root);
	float thin = smoothstep(thin_start, fade_start, dist);
	// Cover (the patch's share of grass against bare soil): thin ground keeps
	// a third of its blades, and those shorter.
	float cover = INSTANCE_CUSTOM.g;
	float keep = mix(1.0, thin_keep, thin) * INSTANCE_CUSTOM.a * mix(0.3, 1.0, cover);
	float alive = clamp((keep - h3) / 0.08, 0.0, 1.0);
	float shown = alive * (1.0 - smoothstep(fade_start, fade_end, dist));
	if (shown <= 0.0) {
		// Not drawn: every vertex on the root, and nothing else worked out.
		VERTEX = root;
		NORMAL = vec3(0.0, 1.0, 0.0);
		base = vec3(0.0);
		top = vec3(0.0);
		near = 0.0;
		sky = 1.0;
	} else {
		near = 1.0 - smoothstep(near_end * 0.4, near_end, dist);
		// Three noises over the field: clumps, the sweep of the lean, and a
		// finer one that turns blades off the sweep and tints them.
		float clump = value_noise(root.xz * 2.3 + vec2(3.7, 1.1));
		float sweep = value_noise(root.xz * 0.7 + vec2(11.0, 5.0));
		float fine = value_noise(root.xz * 1.9 + vec2(40.0, 9.0));

		// Colour, as quarry_grass.gdshader takes it, at the blade's root. One
		// read of the soil masks serves the root's colour and the blade's.
		vec2 relief_uv = (root.xz - relief_rect.xy) * relief_rect.zw;
		vec3 relief = textureLod(terrain_relief, relief_uv, 1.0).rgb;
		float dip = (textureLod(terrain_masks, relief_uv, 1.0).b - 0.5) * 2.0 * shape_paint;
		vec2 swell = (relief.rg - 0.5) * 2.0 * relief_amount;
		sky = mix(1.0, relief.b, occlusion_amount);
		vec3 drift = ground_drift(root.xz);
		vec3 masks = grass_masks(ground_soil, root.xz, 2.0);
		float dry = masks.y;
		base = grass_floor(grass_root(textureLod(ground_grass, root.xz * grass_tile, 7.0).rgb), grass_top_of(masks, vec3(1.0), dip), 0.8, 1.0) * drift * COLOR.rgb;
		base *= 1.0 - 0.1 * dip;
		// Each blade its own green: a little lighter or darker, a few yellowed.
		vec3 own = COLOR.rgb * mix(0.8, 1.12, h2) * mix(vec3(0.88, 1.0, 0.8), vec3(1.1, 1.0, 0.92), fine) * mix(vec3(1.0), vec3(1.12, 1.02, 0.72), smoothstep(0.86, 1.0, h4));
		top = grass_top_of(masks, own, dip) * drift;

		// Clumps: height and lean direction drift over the field, so
		// neighbouring blades agree. Long grass by the patch's tall share.
		// Fields: whole stretches stand taller or lie cropped (drift_field's
		// pale fields are the tall, seeded ones), and swathes a few metres
		// across inside them.
		float field = mix(0.55, 1.5, drift_field(root.xz)) * mix(0.8, 1.15, value_noise(root.xz / 5.1 + vec2(19.0, 3.0)));
		float len = (h1 < INSTANCE_CUSTOM.r ? long_len : short_len) * mix(0.6, 1.15, clump) * mix(0.75, 1.1, h2) * mix(0.6, 1.0, cover) * field * shown;
		float ang = sweep * 12.566 + (fine - 0.5) * 4.0 + (h4 - 0.5) * 5.0;
		vec3 dir = vec3(cos(ang), 0.0, sin(ang));
		vec3 side = vec3(-dir.z, 0.0, dir.x);
		// Lean at the tip, from upright: 0.3 to 1.05 rad; long blades droop more.
		float tilt = mix(0.3, 1.05, fract(h1 * 7.31)) * mix(0.8, 1.0, clump);
		vec3 end = (dir * sin(tilt) + vec3(0.0, cos(tilt), 0.0)) * len;
		vec3 mid = vec3(0.0, len * 0.62, 0.0) + dir * len * sin(tilt) * 0.05;

		// Wind (wind_lean, with its gust read once): the tip goes downwind,
		// the middle a third as far, and the blade keeps its length. A small
		// flutter of its own on top.
		float give = suppleness * mix(1.0, 0.5, dry) * wind_scale;
		vec2 wd = wind_dir();
		float gust = wind_gust_at(root.xz, wd, TIME);
		float lean = 0.2 * wind_strength * (0.5 + gust) * (0.45 + 0.55 * wind_wave_at(root.xz, wd, TIME, 1.0)) * give;
		vec3 w3 = vec3(wd.x, 0.0, wd.y);
		float flutter = sin(TIME * (2.3 + h2 * 1.7) + h4 * 6.283) * 0.03 * give * gust;
		end += (w3 * lean + side * flutter) * len;
		end.y -= lean * lean * len * 0.5;
		end *= len / max(length(end), 1e-4);
		mid += w3 * lean * len * 0.33;

		// Trampling: a body leans the blades around it over, away from
		// itself, hardest beside it. They lean, they don't lie flat (flat
		// blades bare the ground and read as a hole). The blade keeps its
		// length.
		for (int i = 0; i < trample_count; i++) {
			vec3 off = root - trample[i].xyz;
			float d = length(off.xz);
			float press = (1.0 - smoothstep(0.1, trample_reach, d)) * trample[i].w * step(abs(off.y), 1.2) * 0.6;
			if (press > 0.0) {
				vec3 away = vec3(off.x, 0.0, off.z) / max(d, 0.05);
				end = mix(end, away * len * 0.9 + vec3(0.0, len * 0.35, 0.0), press);
				end *= len / max(length(end), 1e-4);
				mid = mix(mid, away * len * 0.3 + vec3(0.0, len * 0.4, 0.0), press);
			}
		}

		float t = UV.y;
		vec3 p = 2.0 * (1.0 - t) * t * mid + t * t * end;
		vec3 tan_ = normalize(2.0 * (1.0 - t) * mid + 2.0 * t * (end - mid));
		vec3 n = normalize(cross(side, tan_));
		if (n.y < 0.0) {
			n = -n;
		}
		// Width: at least a pixel wide, tapering to the tip. Seen edge-on,
		// the blade turns part of the way to face the camera.
		float pixel = 2.0 * dist / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
		// Mostly fine blades, one in six a broad one.
		float w = max(blade_width * lod_width * mix(0.6, 1.1, h4) * mix(1.0, 1.9, step(0.84, fract(h2 * 13.7))), pixel * min_pixels);
		vec3 view = (CAMERA_POSITION_WORLD - root) / max(dist, 1e-4);
		vec3 across_view = cross(end / len, view);
		float al = length(across_view);
		vec3 wside = side;
		if (al > 0.05) {
			across_view /= al;
			across_view *= sign(dot(across_view, side) + 1e-4);
			float edge_on = abs(dot(view, side));
			wside = normalize(mix(side, across_view, 0.6 * edge_on));
		}
		float x = UV.x * 2.0 - 1.0;
		VERTEX = root + p + wside * x * 0.5 * w * (1.0 - 0.92 * t * t) * mix(0.75, 1.0, smoothstep(0.0, 0.2, t));
		// The normal the light sees: rounded across the blade, turned toward
		// straight up (more with distance), and tilted by the ground's relief.
		vec3 wn = normalize(n + side * x * 0.5);
		wn = normalize(mix(wn, vec3(0.0, 1.0, 0.0), mix(normal_up_far, normal_up_near, near)));
		NORMAL = normalize(wn / max(wn.y, 0.2) - vec3(swell.x, 0.0, swell.y));
	}
}

void fragment() {
	// Both faces light as the upper one.
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	float x = abs(UV.x * 2.0 - 1.0);
	float up = smoothstep(0.0, 0.7, tip);
	vec3 col = mix(base, top, smoothstep(0.0, 0.55, tip));
	// A darker midrib close up, and shade toward the root: deep close to the
	// camera, shallow from the game's height, where it reads as dark spots.
	col *= mix(1.0, mix(0.86, 1.0, smoothstep(0.0, 0.5, x)), near);
	col *= mix(mix(0.6, 0.92, up), mix(0.4, 0.95, up), near);
	col = mix(vec3(dot(col, vec3(0.3, 0.6, 0.1))), col, 1.08) * 0.86;
	ALBEDO = max(col, vec3(0.0)) * mix(0.9, 1.0, sky);
	ROUGHNESS = 0.6;
	AO = mix(0.85, 1.0, tip) * sky;
	AO_LIGHT_AFFECT = 0.3;
	BACKLIGHT = top * vec3(1.0, 0.95, 0.5) * 0.25 * tip;
}
