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
// never falls under min_pixels; where that widens a blade past its own
// width, blades are thinned out by as much, so the field covers the same
// share of the ground at any distance instead of thickening into a mat of
// stair-stepped lines.
//
// Levels of detail (the bake's BLADE_LODS) nest: a farther level's patch is
// the nearer one's first blades, and CUSTOM1.y is a blade's rank in that
// order. Every level thins by one function of distance, `share`, which
// falls to the next level's share before a cell can switch (a cell switches
// by its centre, so cell_reach before the boundary), widening the blades it
// keeps. So when a cell switches, the blades it shows are the same blades,
// as wide, in the same places: nothing pops, and the thinning is a slow
// slide, not a step.
//
// Colour is grass_colour.gdshaderinc's: the ground's own green at the root,
// the fresh green up the blade. A patch instance gives INSTANCE_CUSTOM.r the
// share of long blades, .g the cover (grass against bare soil), .a the
// density (thinning toward a field's edge).
//
// Cost on the dev PC (RX 5700 XT, 1080p, MSAA 4x), game camera at 8 m: about
// 1.7 ms (1.3 ms at 25 m), against 0.85 for the tuft cards it replaced. Most of it is the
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
uniform float short_len = 0.4;
uniform float long_len = 0.75;
uniform float blade_width = 0.055;
// Width is at least this many pixels.
uniform float min_pixels = 2.0;
// Where the levels of detail end (m, by a cell's centre), each farther
// level's share of the nearest one's blades, and how far a blade can stand
// from its cell's centre. Set by the bake from BLADE_LODS.
uniform float lod0_end = 17.0;
uniform float lod1_end = 32.0;
uniform float share1 = 0.5;
uniform float share2 = 0.25;
uniform float cell_reach = 2.84;
// Over how far (m) a level thins down to the next one's share.
uniform float lod_ramp = 7.0;
uniform float wind_scale = 4.0;
uniform float suppleness = 1.0;
uniform float near_end = 14.0;
uniform float thin_start = 12.0;
uniform float thin_keep = 1.0;
uniform float fade_start = 30.0;
uniform float fade_end = 44.0;
// Tufts: grass grows from crowns, tuft_size apart (m). A tuft's blades share
// a height and a tone, stand tallest at the crown and fan out from it
// (tuft_fan: 0 not at all, 1 straight out). From the game's camera the
// tufts are what the eye reads; single blades are too small to.
uniform float tuft_size = 0.9;
uniform float tuft_fan = 0.6;
// 0: no tufts at all, every blade for itself.
uniform float tuft_amount = 1.0;
// How far a tuft's tone runs either side of the mean, and how much the
// blades at its rim darken (the shade between tufts, which is what
// separates them from the game's camera).
uniform float tuft_tone = 0.26;
uniform float tuft_shade = 0.45;
// Stands: patches patch_size across (m) of taller, darker grass in shorter,
// paler grass, with a skirt of shade round each. Single blades and tufts
// are too small to read from the game's camera; these are not.
uniform float patch_size = 2.2;
uniform float patch_amount = 1.0;
// 0: the blade's own normal. 1: straight up, as the ground lights.
uniform float normal_up_near = 0.35;
uniform float normal_up_far = 0.8;

// Where bodies stand and lately stood, kept by grass_trample.gd in a map of
// the ground that wraps every trample_size metres: rg which way the grass is
// pushed times how hard, b when (on trample_clock), a the height of the
// ground there. A press holds for trample_hold seconds and then springs back,
// halving every trample_half. Only presses within trample_reach of
// trample_centre show, so the wrap never does.
uniform sampler2D trample_map : hint_default_black, filter_linear, repeat_enable;
uniform float trample_size = 48.0;
uniform float trample_reach = 21.0;
uniform vec2 trample_centre = vec2(0.0);
uniform float trample_clock = 0.0;
uniform float trample_hold = 0.6;
uniform float trample_half = 0.9;
// How far over a pressed blade goes: 1 would lay it flat.
uniform float trample_lean = 0.85;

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
	// The share of the nearest level's blades shown at this distance, the
	// same in every level (see the top), and the width that keeps their
	// cover: fewer blades, wider by the square root, and a little more.
	float e0 = lod0_end - cell_reach;
	float e1 = lod1_end - cell_reach;
	float share = mix(1.0, share1, smoothstep(e0 - lod_ramp, e0, dist));
	share = mix(share, share2, smoothstep(e1 - lod_ramp, e1, dist));
	float wmul = sqrt(1.0 / share) * mix(1.0, 1.2, clamp((1.0 - share) * 2.0, 0.0, 1.0));
	// Where min_pixels widens a typical blade, as many fewer of them.
	float pixel = 2.0 * dist / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float widen = max(1.0, pixel * min_pixels / (blade_width * wmul * 0.85));
	// Cover (the patch's share of grass against bare soil): thin ground keeps
	// a third of its blades, and those shorter.
	float cover = INSTANCE_CUSTOM.g;
	float keep = mix(1.0, thin_keep, thin) * INSTANCE_CUSTOM.a * mix(0.3, 1.0, cover) * share / widen;
	float alive = clamp((keep - h3) / (0.08 * share), 0.0, 1.0);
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
		// The nearest crown, on a jittered grid: which way it lies, how far
		// (0 on it, 1 at the tuft's rim), and a number of the tuft's own.
		float patch_n = value_noise(root.xz / patch_size + vec2(71.0, 23.0)) * 0.65 + value_noise(root.xz / (patch_size * 0.37) + vec2(5.0, 88.0)) * 0.35;
		float stand = smoothstep(0.44, 0.58, patch_n) * patch_amount;
		float skirt = smoothstep(0.3, 0.46, patch_n) * (1.0 - smoothstep(0.46, 0.6, patch_n)) * patch_amount;
		vec2 tuft_at = root.xz / tuft_size;
		vec2 tuft_cell = floor(tuft_at);
		vec2 to_crown = vec2(0.0);
		float crown_d = 8.0;
		float tuft = 0.0;
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec2 c = tuft_cell + vec2(float(i), float(j));
				float ch = value_hash(c);
				vec2 d = c + vec2(ch, value_hash(c + vec2(17.0, 59.0))) - tuft_at;
				float dd = dot(d, d);
				if (dd < crown_d) {
					crown_d = dd;
					to_crown = d;
					tuft = fract(ch * 31.7);
				}
			}
		}
		crown_d = sqrt(crown_d);
		float rim = smoothstep(0.15, 0.75, crown_d) * tuft_amount;
		tuft = mix(0.5, tuft, tuft_amount);

		// Colour, as quarry_grass.gdshader takes it, at the blade's root. One
		// read of the soil masks serves the root's colour and the blade's.
		vec2 relief_uv = (root.xz - relief_rect.xy) * relief_rect.zw;
		vec3 relief = textureLod(terrain_relief, relief_uv, 1.0).rgb;
		float dip = (textureLod(terrain_masks, relief_uv, 1.0).b - 0.5) * 2.0 * shape_paint;
		vec2 swell = (relief.rg - 0.5) * 2.0 * relief_amount;
		sky = mix(1.0, relief.b, occlusion_amount);
		float meadow = drift_field(root.xz);
		vec3 drift = ground_drift_in(root.xz, meadow);
		vec3 masks = grass_masks_in(ground_soil, root.xz, 2.0, meadow);
		float dry = masks.y;
		base = grass_floor(grass_root(textureLod(ground_grass, root.xz * grass_tile, 7.0).rgb), grass_top_of(masks, vec3(1.0), dip), 0.8, 1.0) * drift * COLOR.rgb;
		base *= 1.0 - 0.1 * dip;
		// Each blade its own green: a little lighter or darker, a few yellowed.
		// A tuft has a tone of its own, and one in seven has dried.
		vec3 own = COLOR.rgb * mix(1.0 - tuft_tone, 1.0 + tuft_tone, tuft) * mix(vec3(1.0), vec3(1.16, 1.04, 0.7), step(0.86, fract(tuft * 7.9)) * tuft_amount) * mix(0.8, 1.12, h2) * mix(vec3(0.88, 1.0, 0.8), vec3(1.1, 1.0, 0.92), fine) * mix(vec3(1.0), vec3(1.12, 1.02, 0.72), smoothstep(0.86, 1.0, h4));
		own *= mix(vec3(1.1, 1.08, 0.95), vec3(0.78, 0.86, 0.8), stand) * (1.0 - 0.3 * skirt);
		top = grass_top_of(masks, own, dip) * drift * mix(1.0 + 0.3 * tuft_shade, 1.0 - 0.5 * tuft_shade, rim);
		base *= (1.0 - tuft_shade * rim) * (1.0 - 0.45 * skirt);

		// Clumps: height and lean direction drift over the field, so
		// neighbouring blades agree. Long grass by the patch's tall share.
		// Fields: whole stretches stand taller or lie cropped (drift_field's
		// pale fields are the tall, seeded ones), and swathes a few metres
		// across inside them.
		float field = mix(0.55, 1.5, meadow) * mix(0.8, 1.15, value_noise(root.xz / 5.1 + vec2(19.0, 3.0)));
		float len = (h1 < INSTANCE_CUSTOM.r ? long_len : short_len) * mix(0.6, 1.15, clump) * mix(0.75, 1.1, h2) * mix(0.6, 1.0, cover) * field * shown;
		// Tufts stand to different heights, tallest at the crown.
		len *= mix(0.6, 1.5, stand) * mix(0.55, 1.55, tuft) * mix(1.0, 0.5, rim);
		float ang = sweep * 12.566 + (fine - 0.5) * 4.0 + (h4 - 0.5) * 5.0;
		vec3 dir = vec3(cos(ang), 0.0, sin(ang));
		// And fan out from it, more toward the rim.
		vec2 out_of = -to_crown / max(crown_d, 1e-3);
		dir = normalize(mix(dir, vec3(out_of.x, 0.0, out_of.y), tuft_fan * tuft_amount * smoothstep(0.05, 0.4, crown_d)) + vec3(1e-4, 0.0, 0.0));
		vec3 side = vec3(-dir.z, 0.0, dir.x);
		// Lean at the tip, from upright: 0.3 to 1.05 rad; long blades droop more.
		float tilt = mix(0.3, 1.05, fract(h1 * 7.31)) * mix(0.8, 1.0, clump) * mix(0.7, 1.15, rim);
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

		// Trampling: a body leans the blades around it over, the way the map
		// says, hardest under it. They lean, they don't lie flat (flat
		// blades bare the ground and read as a hole). The blade keeps its
		// length.
		float from_centre = length(root.xz - trample_centre);
		if (from_centre < trample_reach) {
			vec4 pressed = textureLod(trample_map, root.xz / trample_size, 0.0);
			float hard = length(pressed.rg);
			float age = max(trample_clock - pressed.b - trample_hold, 0.0);
			float press = hard * exp2(-age / trample_half) * step(abs(root.y - pressed.a), 1.2) * (1.0 - smoothstep(trample_reach * 0.85, trample_reach, from_centre)) * trample_lean;
			if (press > 0.01) {
				vec3 away = vec3(pressed.r, 0.0, pressed.g) / max(hard, 1e-4);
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
		// Width: at least min_pixels at the root, tapering to the tip but
		// never under a pixel (a sub-pixel tip is what sparkles). Seen
		// edge-on, the blade turns part of the way to face the camera.
		// Mostly fine blades, one in six a broad one.
		float w = max(blade_width * wmul * mix(0.6, 1.1, h4) * mix(1.0, 1.9, step(0.84, fract(h2 * 13.7))), pixel * min_pixels);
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
		float wt = max(w * (1.0 - 0.92 * t * t) * mix(0.75, 1.0, smoothstep(0.0, 0.2, t)), pixel);
		VERTEX = root + p + wside * x * 0.5 * wt;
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
