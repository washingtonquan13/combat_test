shader_type canvas_item;
render_mode unshaded, blend_disabled;

// Ice for decal_surface.gd, ported from Path of Exile 2's chilled ground
// (Metadata/Effects/Spells/grd_Zones/MATs/zoneChill/groundZone_COLD_01.mat:
// ground_CTRLs + MASK_GroundTypeConversion + grdZone_Chilled + two
// MASK_TextureStatic + Alpha_Multiply + ChannelToChannel + LookUpColor;
// study note D:/poe2_study/notes/frozen_ground.md). PoE repaints the
// ground itself: the ground darkened x0.75, a frost texture laid over it
// where the ground's own bumps face up, then the coverage eroded by noise
// x2.5, and the colour scaled by a curve of that coverage - x3 on the
// thin eroded rims, x0.5 on the solid core - so the core reads as dark
// clear ice and the broken edges as bright rime. Gloss and AO come from
// the frost texture, and a faint cold-blue emissive follows coverage.
// The textures are ours (procedural, in meters): ice plates split by
// cracks stand in for VFX_Snow03, fbm noises for Noise_002 / Noise_009.

#include "res://systems/surface_system/film_common.gdshaderinc"

// Meters from the cells' outline (+ inside), and the most meters in
// (decal_surface.gd distance_field).
uniform sampler2D edge_sdf : filter_linear, repeat_disable;
uniform float patch_radius_m = 1.0;

// grdZone_Chilled.
uniform float ground_darken = 0.75;          // PoE MultiplyConst3 0.75 on the ground colour
uniform float select_lum = 1.25;             // PoE MultiplyConst -1.25 (then OneMinus)
uniform float select_value = 0.75;           // PoE SmoothStep in_value
uniform float select_steepness = 0.855;      // PoE SmoothStep steepness
uniform float ground_normal_scale = 0.55;    // PoE NormalTexToTbn 0.55 (ground normal)
uniform float ice_normal_scale = 1.25;       // PoE NormalTexToTbn 1.25 (frost normal)
uniform float tex_meters = 5.0;              // PoE world uv * 0.01 * 0.2: one tile per 5 m
// Our frost texture: clear ice, the whiter crust over it, the cracks.
uniform vec3 ice_color : source_color = vec3(0.6, 0.74, 0.84);
uniform vec3 crust_color : source_color = vec3(0.86, 0.92, 0.96);
uniform vec3 crack_color : source_color = vec3(0.93, 0.96, 1.0);
uniform float plates_per_tile = 14.0;
uniform float big_plate_scale = 0.42;       // the broad plates, as a share of plates_per_tile
uniform float crack_region_freq = 0.3;     // per meter: where the mid/fine cracks come and go

// ground_CTRLs: the zone's radius mask, its outline pushed by noise.
uniform float radius_noise_amp = 0.06;       // PoE Radius Noise Amplitude 0.15, calmed; inward only
uniform float radius_noise_freq = 0.9;       // per meter (PoE Radius Noise Frequency 4, ballpark), slow lumps
uniform float edge_share = 0.25;             // PoE Radius Mask CTRLs: 1 at 0.75, linear to 0 at 1
uniform float edge_min_m = 0.15;
uniform float edge_max_m = 0.6;              // calm: the eroded rim no deeper than this
uniform float lump_in_m = 0.18;              // most the outline is bitten in
uniform float rim_m = 0.14;                  // the thin bright rim just inside the outline
// The Water film's outline lumps (water_film.gdshader lump, blot_scale,
// broad_scale): the ice follows the water's inward bays.
uniform float water_lump = 0.45;
uniform float water_blot_scale = 1.3;
uniform float water_broad_scale = 0.45;

// MASK_GroundTypeConversion: the freeze front's noisy edge.
uniform float low_freq_amp = 0.15;           // PoE Low Frequency Amplitude
uniform float low_freq = 2.0;                // PoE Low Frequency Noise (per meter here)
uniform float high_freq_amp = 0.1;           // PoE High Frequency Amplitude
uniform float high_freq = 6.0;               // PoE High Frequency Noise 0.4 per PoE unit, ballpark per meter
uniform float front_steepness = 0.9;         // PoE Mask 01 Steepness

// MASK_TextureStatic (Erosion by Noise_002, remap 0..1.5), Alpha_Multiply,
// MASK_TextureStatic (Multiply by 1 - Noise_009).
uniform float erode_scale = 1.1;             // noise per meter
uniform float erode_remap = 1.5;             // PoE Texture Remap 0 -> 0, 1 -> 1.5
uniform float alpha_intensity = 2.5;         // PoE Alpha_Multiply 2.5
uniform float pit_scale = 3.0;
uniform float pit_amount : hint_range(0.0, 1.0) = 0.6;

// Channel_LookUpColor on Emissive, fed 0..0.1 of the coverage.
uniform vec3 glow_lookup : source_color = vec3(0.7, 0.82, 1.0);
uniform float glow_from_alpha = 0.1;         // PoE ChannelToChannel Alpha -> Emissive 0 -> 0.1
uniform float glow_fresnel = 0.5;            // PoE MASK_FresnelStatic; no view in a decal picture

// PoE SmoothStep (nodes/utilitynodes.ffx), code as written.
float poe_smoothstep_node(float center, float steepness, float in_value) {
	float power = clamp(2.0 / max(1e-3, 1.0 - steepness) - 1.0, -1e5, 1e5);
	float lo = 1.0 - center;
	if (lo <= 0.0 || center <= 0.0) {
		return center; // PoE: pow(0, 0) NaN -> center
	}
	return 1.0 - center + (-pow(clamp((1.0 - max(center, in_value)) / lo, 0.0, 1.0), power) * lo
			+ pow(clamp(min(center, in_value) / center, 0.0, 1.0), power) * center);
}

// PoE Luminance.
float poe_lum(vec3 v) {
	return 0.299 * v.x + 0.587 * v.y + 0.114 * v.z;
}

// PoE ChannelToChannel Alpha -> Albedo, Multiply, Adjustment Curve
// 0:0, 0.365:3 (Flat), 0.6:1 (Flat), 1:0.5.
float albedo_curve(float a) {
	if (a < 0.365) {
		return 3.0 * smoothstep(0.0, 0.365, a);
	} else if (a < 0.6) {
		return mix(3.0, 1.0, smoothstep(0.365, 0.6, a));
	}
	return mix(1.0, 0.5, (a - 0.6) / 0.4);
}

// Cracks: distance to the nearest plate border (f2 - f1), in plate units,
// and a hash of that border (the two plates' ids, either order) so some
// borders can be left uncracked.
vec2 crack_dist(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	vec2 id1 = vec2(0.0);
	vec2 id2 = vec2(0.0);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = vec2(hash(i + g), hash(i + g + 17.3)) * 0.8 + 0.1;
			float d = length(g + o - f);
			if (d < d1) {
				d2 = d1;
				id2 = id1;
				d1 = d;
				id1 = i + g;
			} else if (d < d2) {
				d2 = d;
				id2 = i + g;
			}
		}
	}
	return vec2(d2 - d1, hash(id1 + id2 + 71.0));
}

// One crack network: 1 on a kept border, fading to 0 over width (plate
// units); `keep` of the borders crack, the rest are only a faint line.
float cracks(vec2 p, float width, float keep) {
	vec2 c = crack_dist(p);
	float line = 1.0 - smoothstep(0.0, width, c.x);
	return line * mix(0.15, 1.0, step(c.y, keep));
}

// Our frost texture at world point m: rgb colour, a gloss (as VFX_Snow03's
// normal map alpha); height for its normal; ao (its normal map's blue).
struct Frost {
	vec3 color;
	float gloss;
	float height;
	float ao;
};

Frost frost_tex(vec2 m) {
	vec2 t = m / tex_meters * plates_per_tile;
	vec2 warp = (vec2(fbm(m * 2.3), fbm(m * 2.3 + 9.0)) - 0.5) * 0.6;
	// Three crack scales so a big patch never shows one regular paving:
	// broad plates everywhere, the mid plates only where a slow noise
	// lets them in (so the plate size wanders across the sheet), the fine
	// crazing in its own patches; and each network leaves some borders
	// uncracked.
	float w_mid = smoothstep(0.3, 0.7, noise(m * crack_region_freq + 61.0));
	float w_fine = smoothstep(0.45, 0.8, noise(m * crack_region_freq * 1.7 + 83.0));
	float big = cracks(t * big_plate_scale + warp * 0.6 + 5.0, 0.05, 0.8);
	float mid = cracks(t + warp, 0.09, 0.6) * w_mid;
	float fine = cracks(t * 2.7 + 31.0, 0.05, 0.55) * w_fine;
	float crack = max(big, mid);
	float crust = smoothstep(0.58, 0.9, fbm(m * 1.7 + 3.0) * 0.7 + noise(m * 26.0) * 0.3);
	Frost f;
	f.color = mix(mix(ice_color, crust_color, crust), crack_color, max(crack, fine * 0.5));
	f.gloss = mix(0.82, 0.35, max(crust, crack));
	f.height = 0.5 + 0.35 * crust - 0.4 * crack - 0.15 * fine + 0.06 * noise(m * 40.0);
	f.ao = 1.0 - 0.35 * crack;
	return f;
}

// Stand-in for the terrain's own normal map (SampleTileGroundNormalTexture).
vec3 ground_normal(vec2 m) {
	float e = 0.03;
	float hx = fbm((m + vec2(e, 0.0)) * 1.4) - fbm((m - vec2(e, 0.0)) * 1.4);
	float hy = fbm((m + vec2(0.0, e)) * 1.4) - fbm((m - vec2(0.0, e)) * 1.4);
	vec2 xy = vec2(-hx, -hy) / (2.0 * e) * 0.25;
	vec2 n = clamp(xy, -1.0, 1.0) * ground_normal_scale;
	return vec3(n, sqrt(max(1.0 - dot(n, n), 0.0)));
}

vec2 near_cells(vec2 uv) {
	vec2 c = 1.0 / mask_cells;
	vec2 best = vec2(0.0);
	for (int y = -2; y <= 2; y++) {
		for (int x = -2; x <= 2; x++) {
			if (x * x + y * y > 5) {
				continue;
			}
			vec4 t = texture(cell_mask, uv + vec2(float(x), float(y)) * c);
			best = max(best, vec2(t.r, t.a));
		}
	}
	return best;
}

// Coverage 0..1: the radius mask, the freeze front, the erosion and the
// pits, then the recede.
float coverage(vec2 uv) {
	vec2 m = meters(uv);
	float r = max(patch_radius_m, 0.3);
	// ground_CTRLs: radius pushed by noise, linear fall over the outer
	// quarter. Ours only pushes in, so the ice never leaves its cells: the
	// water's own inward bays (water_film.gdshader inside_m, same noise,
	// same world point) so the ice keeps the puddle's shape, then a slow
	// two-octave noise bites a little further in, up to radius_noise_amp
	// * r (capped at lump_in_m).
	float sdf = texture(edge_sdf, uv).r;
	float blot = fbm(m * water_blot_scale + 7.0) / 0.9375;
	float broad = fbm(m * water_broad_scale + 23.0) / 0.9375;
	float wn = mix(blot, broad * 0.6 + blot * 0.4, smoothstep(1.8, 4.5, r));
	float bay = min((0.5 - wn) * water_lump * r, 0.0);
	vec2 q = m * radius_noise_freq;
	float wob = noise(q + 5.0) * 0.7 + noise(q * 2.1 + 23.0) * 0.3;
	float push = bay - smoothstep(0.25, 0.85, wob) * min(radius_noise_amp * r, lump_in_m);
	float e = sdf + push;
	float zone = clamp(e / clamp(edge_share * r, edge_min_m, edge_max_m), 0.0, 1.0);
	// MASK_GroundTypeConversion: the cells' arrival is the front's progress;
	// two perlin octaves push the place it has reached.
	vec2 near = near_cells(uv);
	float arrived = mix(near.x, texture(cell_mask, uv).r, smoothstep(0.0, 0.6, texture(edge_sdf, uv).r));
	float off = (noise(m * low_freq + 13.0) - 0.5) * 2.0 * low_freq_amp
			+ (noise(m * high_freq + 29.0) - 0.5) * 2.0 * high_freq_amp;
	// PoE: SmoothStep(center = distance + noise, in = progress); here the
	// cells' arrival stands for progress - distance, so it is 1 - arrived.
	float conv = poe_smoothstep_node(clamp(1.0 - arrived + off, 0.001, 0.999), front_steepness, 0.5);
	float a = zone * conv;
	// MASK_TextureStatic Erosion: eat the coverage where the noise is low.
	// Two soft octaves, not four: a calm sheet edge, not a splat.
	vec2 qe = m * erode_scale + 41.0;
	float n1 = noise(qe) * 0.72 + noise(qe * 2.03 + 17.3) * 0.28;
	float remap = erode_remap * smoothstep(0.0, 1.0, n1);
	// remap runs to 1.5, so where the noise is high this adds coverage:
	// held to the pushed-in outline (e > 0), the ice never past its cells,
	// and thinned over rim_m inside it so the curve below lights a frosty rim.
	a = clamp(a - (1.0 - remap), 0.0, 1.0);
	a = clamp(a * alpha_intensity, 0.0, 1.0) * smoothstep(0.0, rim_m, e);
	// MASK_TextureStatic Multiply by (1 - noise): small thin pits.
	float n2 = smoothstep(0.5, 0.85, fbm(m * pit_scale + 57.0) / 0.9375);
	a *= 1.0 - n2 * pit_amount;
	// Recede: thin ice goes first.
	float cut = near.y * 1.05;
	return a * smoothstep(cut, cut + 0.12, a) * (1.0 - smoothstep(0.9, 1.0, near.y));
}

void fragment() {
	vec2 uv = UV;
	vec2 m = meters(uv);
	float a = coverage(uv);
	if (film_pass == 0) {
		Frost f = frost_tex(m);
		// grdZone_Chilled: which bits of ground the frost covers.
		float center = clamp(1.0 + select_lum * poe_lum(ground_normal(m)), 0.0, 1.0);
		float sel = poe_smoothstep_node(center, select_steepness, select_value);
		// PoE: mix(ground, k * mix(ground * 0.75, frost, sel), a). As one
		// colour blended over the ground by alpha A: the ground keeps
		// 1 - a + 0.75 a k (1 - sel) of itself.
		float k = albedo_curve(a);
		float A = clamp(a * (1.0 - ground_darken * k * (1.0 - sel)), 0.0, 1.0);
		vec3 C = clamp(a * k * sel * f.color / max(A, 1e-3), 0.0, 1.0);
		COLOR = vec4(C, A);
	} else if (film_pass == 2) {
		COLOR = vec4(glow_lookup * glow_from_alpha * a * glow_fresnel, 1.0);
	} else if (film_pass == 3) {
		Frost f = frost_tex(m);
		COLOR = vec4(mix(1.0, f.ao, a), mix(0.8, 1.0 - f.gloss, a), 0.0, 1.0);
	} else {
		// NormalTexToTbn 1.25 on the frost texture's normal, where the ice is.
		vec2 e = SCREEN_PIXEL_SIZE * 1.5 * size_m;
		float dx = (frost_tex(m + vec2(e.x, 0.0)).height - frost_tex(m - vec2(e.x, 0.0)).height) / (2.0 * e.x);
		float dy = (frost_tex(m + vec2(0.0, e.y)).height - frost_tex(m - vec2(0.0, e.y)).height) / (2.0 * e.y);
		vec2 g = vec2(dx, dy) * 0.02 * ice_normal_scale * a;
		vec3 n = normalize(vec3(-g.x, g.y, 1.0));
		COLOR = vec4(n * 0.5 + 0.5, 1.0);
	}
}
