// Head hair as thin cards, one a hair (strips.py), each a ribbon that turns to the eye. No picture of hair anywhere.
// From afar hairs are left out and the rest drawn wider, as in groom.gdshader, so the hair stays as dense and no hair is thinner than can be drawn.
// NORMAL: out of the hair as a whole. TANGENT: root to tip, w which side. CUSTOM0: how much hair lies towards any light, blocked =
// 1 / (1 + exp(-(a + b.L))), L in the head's axes. CUSTOM1: x half its width, mm, and side, y its rank, z root to tip, w height over the skin, mm.
// COLOR: tone, chance, kind / 4, width / 0.5 mm. The light on a hair: Karis 2016 after Marschner 2003, as in hair_sheets_v2.gdshaderinc.
// CUSTOM2: the two guide hairs it follows, how much it goes with the second, its length in metres. A hair in a twist (third number 2) goes with one guide,
// at the place on it that the second number says, and as one with all others there. The guides are swung by hair_guides.gdshader.
// With SOFT, for short and loose hairs on open skin: a hair is drawn only as strong as it covers each pixel. Left out or
// drawn whole, as those within the hair are, they would stand on the skin as black specks.
// With PICTURED, for hair of few triangles (picture_cards.py): the corners are real ones, and which way each hair runs and looks, its tone and how deep it
// lies come from two pictures drawn from these same hairs. TANGENT then runs along the cord, CUSTOM0 is the light round each corner and CUSTOM1 how
// far the corner is from the cord's middle, metres, and, for hair in no cord, how far down its lock it is.
// With LOCKS, for loose hair on flat cards (locks.py): only where the picture has hair is anything drawn. COLOR: r how much lighter
// or darker a lock is than the one whose picture it wears, 0.5: as it; g its chance, for how it parts from the others when it swings.
#ifdef SOFT
render_mode cull_disabled, skip_vertex_transform, blend_mix, depth_draw_never;
#else
render_mode cull_disabled, skip_vertex_transform;
#endif

uniform sampler2D guides : repeat_disable, filter_linear; // how far every place of every guide has gone
uniform float guides_on = 0.0;
uniform float parts = 0.12; // hairs of a lock go apart by this share of the way it is swung
uniform float lit_free = 0.85; // locks blown out of the hair lose the shade they had in it

#ifdef SOFT
uniform float least_pixels = 0.25; // hairs fainter than this begin to be left out instead
uniform float nearer = 0.05; // see POSITION below
uniform sampler2D seen : hint_depth_texture, repeat_disable, filter_nearest;
varying flat float v_pixels; // how many it is wide
varying float v_beside; // pixels from its middle
#else
uniform float least_pixels = 0.6;
#endif
uniform float width = 1.0;
uniform float share = 1.0; // of the hairs
uniform vec3 tint : source_color = vec3(0.055, 0.055, 0.058);
uniform vec3 other : source_color = vec3(0.075, 0.068, 0.066); // what some of the hairs lean to
uniform float differs = 1.0; // light and dark hairs
uniform float shine = 0.75;
uniform float roughness = 0.38;
uniform float glow = 0.3;
uniform float bounce = 0.95;
uniform float scatter = 0.22; // how far the hairs differ in where they catch the light: at 0 the shine is one neat stripe
uniform float lone = 0.4; // a hair by itself: how much of the light handed from hair to hair it still gets
uniform float room = 1.2;
uniform float shadow_strength = 1.0;
uniform float under_dark = 0.7; // the hair beneath the locks
uniform float far_from = 1.0; // hairs this much thinner than can be drawn begin to share one shade and one shine, or they glitter
uniform float far_to = 3.5;
uniform float calm = 0.45;
uniform float shadow_out = 0.02; // others' shadows are looked up this far outside the hair, whose own are baked

#ifdef PICTURED
uniform sampler2D way_picture : repeat_disable, filter_linear_mipmap_anisotropic;
uniform sampler2D look_picture : repeat_disable, filter_linear_mipmap_anisotropic;
uniform float hair_width = 0.16; // mm, of the hairs in the pictures
uniform float sharper = -1.0; // steps of the pictures' smaller copies
uniform float spread = 0.11; // curly neighbours shine each at another place; a picture has only their middle way, and would draw one bright line down a twist. 0: hair straight along its strand, as in braids
#ifdef LOCKS
uniform float solid = 0.4; // of a place, how much must be hair
uniform float solid_end = 0.9; // and at the ends of a lock, where the rest is drawn see-through (SOFT)
#endif
uniform float shadow_round = 0.0; // how much of shadow_out goes straight out of the head: a flat card's own outside may point into the hair, where all is black; nor does any then face into the head
uniform float fades = 0.0; // a flat card seen from its edge
varying vec3 p_along;
varying vec3 p_out;
varying vec3 p_round;
varying vec4 p_block;
#ifdef LOCKS
varying float p_tone;
varying float p_down;
#endif
// light() reads the rest; here each pixel has its own.
varying float v_differs;
varying float v_far;
varying float v_shift;
#else
varying flat float v_differs;
varying flat float v_far;
varying flat float v_shift;
#endif
varying vec3 v_way;
varying vec3 v_out;
varying vec3 v_colour;
varying vec4 v_block;
varying float v_across;
varying float v_open;

float blocked(vec4 b, vec3 l) {
	return 1.0 / (1.0 + exp(-clamp(b.x + dot(b.yzw, l), -12.0, 12.0)));
}

float open_at(vec4 b) {
	return 1.0 - (blocked(b, vec3(0.0, 0.9, 0.0)) + blocked(b, vec3(0.8, 0.3, 0.0)) + blocked(b, vec3(-0.8, 0.3, 0.0))
			+ blocked(b, vec3(0.0, 0.3, 0.8)) + blocked(b, vec3(0.0, 0.3, -0.8))) / 5.0;
}

vec4 gone(float place, vec4 mine) {
	vec2 size = vec2(textureSize(guides, 0));
	float x = (place * (size.x - 1.0) + 0.5) / size.x;
	return mix(textureLod(guides, vec2(x, (mine.x + 0.5) / size.y), 0.0), textureLod(guides, vec2(x, (mine.y + 0.5) / size.y), 0.0), mine.z);
}

#ifdef PACKED
// Every hair and every place along it once, in a picture (pack.py says what is where); the mesh has nothing but the order of its corners.
uniform sampler2D cards : repeat_disable, filter_nearest;
uniform vec3 low;
uniform vec3 high;
uniform int rows = 9;
uniform int hairs_at = 0;
uniform int points_at = 0;
#endif
#if defined(PACKED) || defined(PICTURED)
uniform sampler3D fit : repeat_disable, filter_linear; // millimetres from the head it was groomed on to this one (fit.py)
uniform vec3 fit_low;
uniform vec3 fit_high;
uniform float fit_on = 0.0;
#endif
#ifdef PACKED
const float side_first = -1.0;

ivec4 texel(int at) {
	int wide = textureSize(cards, 0).x;
	return ivec4(texelFetch(cards, ivec2(at % wide, at / wide), 0) * 255.0 + 0.5);
}

vec3 unfold(ivec2 packed) {
	vec2 p = vec2(packed) / 127.5 - 1.0;
	vec3 v = vec3(p, 1.0 - abs(p.x) - abs(p.y));
	float under = max(-v.z, 0.0);
	v.xy -= vec2(v.x >= 0.0 ? under : -under, v.y >= 0.0 ? under : -under);
	return normalize(v);
}
#endif

#include "res://systems/unit_system/portrait.gdshaderinc"

void vertex() {
	vec3 place;
	vec3 out_;
	vec3 way_;
	vec4 c0;
	vec4 c1;
	vec4 c2;
	vec4 hue;
#ifdef PACKED
	int hair = VERTEX_ID / 2 / rows;
	int row = VERTEX_ID / 2 - hair * rows;
	ivec4 a = texel(points_at + (hair * rows + row) * 4);
	ivec4 b = texel(points_at + (hair * rows + row) * 4 + 1);
	c0 = (vec4(texel(points_at + (hair * rows + row) * 4 + 2)) / 255.0 - 0.5) * 12.8;
	ivec4 d = texel(points_at + (hair * rows + row) * 4 + 3);
	hue = vec4(texel(hairs_at + hair * 4)) / 255.0;
	ivec4 e = texel(hairs_at + hair * 4 + 1);
	ivec4 f = texel(hairs_at + hair * 4 + 2);
	vec4 g = vec4(texel(hairs_at + hair * 4 + 3)) / 255.0;
	place = mix(low, high, vec3(ivec3(a.x, a.z, b.x) * 256 + ivec3(a.y, a.w, b.y)) / 65535.0);
	if (fit_on > 0.5) {
		vec3 cells = vec3(textureSize(fit, 0));
		place += textureLod(fit, ((place - fit_low) / (fit_high - fit_low) * (cells - 1.0) + 0.5) / cells, 0.0).xyz * 0.001;
	}
	out_ = unfold(b.zw);
	way_ = unfold(d.xy);
	float down = float(row) / float(rows - 1);
	c1 = vec4(float(d.z) / 510.0 * ((VERTEX_ID & 1) == 0 ? side_first : -side_first), float(e.x * 256 + e.y) / 65535.0, down, 0.0);
	c2 = vec4(ivec4(f.xzzz) * 256 + ivec4(f.ywww));
	c2.zw = vec2(float(e.z) / 255.0, float(e.w) / 510.0);
	if (g.z > 0.5) {
		c2.yz = vec2(mix(g.x, g.y, down), 2.0);
	}
#else
	place = VERTEX;
	out_ = NORMAL;
	way_ = TANGENT;
	c0 = CUSTOM0;
	c1 = CUSTOM1;
	c2 = CUSTOM2;
	hue = COLOR;
#ifdef PICTURED
	if (fit_on > 0.5) {
		vec3 cells = vec3(textureSize(fit, 0));
		place += textureLod(fit, ((place - fit_low) / (fit_high - fit_low) * (cells - 1.0) + 0.5) / cells, 0.0).xyz * 0.001;
	}
#endif
#endif
	vec4 block = c0;
	float lost = 0.0;
	vec3 at = place;
	vec3 along = way_;
	vec3 outward = out_;
	if (guides_on > 0.5 && c2.w > 0.004) {
		vec4 mine = c2;
		float tip = c1.z;
		bool twist = mine.z > 1.5;
#ifdef PICTURED
		tip = c1.w;
#endif
		if (twist) {
			tip = mine.y;
			mine.yz = vec2(mine.x, 0.0);
		}
		float other_ = tip > 0.5 ? tip - 0.07 : tip + 0.07;
		vec4 went = gone(tip, mine);
		vec3 bent = (went.xyz - gone(other_, mine).xyz) / ((tip - other_) * mine.w);
		at += went.xyz + (vec3(hue.g, fract(hue.g * 7.3), fract(hue.g * 13.7)) - 0.5) * length(went.xyz) * (twist ? 0.0 : parts) * tip;
#ifdef PICTURED
		// A cord turns with its bend, or it would go flat.
		vec3 now = normalize(along + bent);
		vec3 axis = cross(along, now);
		float less = 1.0 / max(1.0 + dot(along, now), 0.1);
		at += cross(axis, c1.xyz) + cross(axis, cross(axis, c1.xyz)) * less;
		outward = normalize(outward + cross(axis, outward) + cross(axis, cross(axis, outward)) * less);
		along = now;
#else
		along = normalize(along + bent);
		outward = normalize(outward - along * dot(outward, along) * 0.6 + vec3(1e-5));
#endif
		float free_ = smoothstep(0.3, 1.0, length(bent)) * smoothstep(0.3, 1.0, tip) * smoothstep(0.02, 0.05, length(went.xyz)) * lit_free;
		block = mix(block, vec4(min(block.x, 0.3), block.yzw * 0.4), free_);
		lost = went.w;
	}
	vec3 eye_at = (MODELVIEW_MATRIX * vec4(at, 1.0)).xyz;
#ifdef PICTURED
	VERTEX = eye_at;
	p_along = (MODELVIEW_MATRIX * vec4(along, 0.0)).xyz;
	p_out = (MODELVIEW_MATRIX * vec4(outward, 0.0)).xyz;
	NORMAL = normalize(p_out);
	p_block = block;
	vec3 round_ = at - vec3(0.0, 0.06, -0.008);
	p_round = (MODELVIEW_MATRIX * vec4(normalize(vec3(round_.x, max(round_.y, 0.0), round_.z)), 0.0)).xyz; // never down: there are the shoulders
#ifdef LOCKS
	p_tone = COLOR.r - 0.5;
	p_down = c1.w;
#endif
#ifdef SOFT
	POSITION = portrait_clip(eye_at, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
	vec4 nearer_ = PROJECTION_MATRIX * vec4(eye_at - normalize(eye_at) * nearer, 1.0);
	POSITION.z = nearer_.z / nearer_.w * POSITION.w;
#endif
#else
	vec3 way = normalize((MODELVIEW_MATRIX * vec4(along, 0.0)).xyz);
	bool flat_view = PROJECTION_MATRIX[3][3] > 0.5;
	vec3 to_eye = flat_view ? vec3(0.0, 0.0, 1.0) : normalize(-eye_at);
	float pixel = 2000.0 * (flat_view ? 1.0 : -eye_at.z) / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y); // mm
	float own = hue.a * 0.5 * width;
	float wider = max(1.0, least_pixels * pixel / own);
	float few = share / wider;
	float stays = clamp((few - c1.y) * 12.0 + 0.5, 0.0, 1.0) * (1.0 - smoothstep(0.0, 0.5, lost));
#ifdef SOFT
	// The engine smooths no edges once it has blurred the light in the skin, so a hair is drawn half a pixel wider each side and fades there.
	v_pixels = own * wider / pixel;
	float drawn = (v_pixels + 1.0) / max(v_pixels, 1e-4);
	v_beside = c1.x * width * wider * drawn / pixel;
	eye_at += normalize(cross(to_eye, way)) * c1.x * 0.001 * width * wider * drawn * stays;
	// It also keeps one depth for each pixel, the nearest: beside other hair these would leave a rim of bare skin. So the engine's own test only throws
	// out what lies far behind, and fragment() looks at the pixels beside it too.
	POSITION = portrait_clip(eye_at, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
	vec4 near = PROJECTION_MATRIX * vec4(eye_at + to_eye * nearer, 1.0);
	POSITION.z = near.z / near.w * POSITION.w;
#else
	eye_at += normalize(cross(to_eye, way)) * c1.x * 0.001 * width * wider * stays;
#endif
	VERTEX = eye_at;
	v_out = normalize((MODELVIEW_MATRIX * vec4(outward, 0.0)).xyz);
	NORMAL = v_out;
	v_way = way;
	v_across = sign(c1.x);
	v_far = smoothstep(far_from, far_to, wider);
	v_differs = (hue.r - 0.5) * 2.0;
	v_shift = (hue.g - 0.5) * 0.6 + v_differs * 0.7;
	v_block = block;
	v_open = open_at(block);
	vec3 c = mix(tint, other, smoothstep(0.35, 1.0, hue.g) * 0.8);
	c *= hue.b < 0.1 ? under_dark : 1.0;
	v_colour = clamp(c * exp(v_differs * differs * 1.6 * (1.0 - v_far * calm)) * mix(0.9, 1.1, c1.z), 0.002, 0.95);
#endif
#ifndef SOFT
	POSITION = portrait_clip(VERTEX, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
#endif
}

// With MSAA a pixel's middle may lie outside a ribbon this thin, and what is handed over is then guessed beyond its ends: keep it in range.
vec3 colour_of(vec3 c) { return clamp(c, 0.002, 0.95); }

#ifdef SOFT
float deep(vec2 at, mat4 back) {
	vec4 p = back * vec4(at * 2.0 - 1.0, textureLod(seen, at, 0.0).r, 1.0);
	return -p.z / p.w;
}
#endif

void fragment() {
#ifdef SOFT
	vec2 one = 1.0 / VIEWPORT_SIZE;
	float far_ = max(max(deep(SCREEN_UV + vec2(one.x, 0.0), INV_PROJECTION_MATRIX), deep(SCREEN_UV - vec2(one.x, 0.0), INV_PROJECTION_MATRIX)),
			max(deep(SCREEN_UV + vec2(0.0, one.y), INV_PROJECTION_MATRIX), deep(SCREEN_UV - vec2(0.0, one.y), INV_PROJECTION_MATRIX)));
	if (-VERTEX.z > far_ + 0.0005) {
		discard;
	}
#endif
#ifdef PICTURED
	vec4 runs = texture(way_picture, UV, sharper) * 2.0 - 1.0;
	vec4 look = texture(look_picture, UV, sharper);
#ifdef LOCKS
	// The pictures' smaller copies even the hairs out, and a lock would thin away with distance.
	float hairy = look.a * (1.0 + max(textureQueryLod(look_picture, UV).x + sharper, 0.0) * 0.25);
	float enough = mix(solid, solid_end, smoothstep(0.5, 0.9, p_down));
#ifndef SOFT
	if (hairy < enough) {
		discard;
	}
#endif
#endif
	vec3 along = normalize(p_along);
	vec3 outward = normalize(p_out - along * dot(p_out, along));
	vec3 round_ = cross(along, outward);
	float pixel = 2000.0 * (PROJECTION_MATRIX[3][3] > 0.5 ? 1.0 : -VERTEX.z) / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y); // mm
	v_far = smoothstep(far_from, far_to, max(1.0, least_pixels * pixel / (hair_width * 0.5)));
	v_way = normalize(round_ * runs.z + outward * runs.w + along * sqrt(max(1.0 - dot(runs.zw, runs.zw), 0.01)));
	v_out = normalize(round_ * runs.x + outward * runs.y + along * 0.001);
	v_out = normalize(v_out - p_round * min(dot(v_out, p_round), 0.0) * 1.3 * shadow_round);
	v_across = 0.0; // is in the picture
	v_block = p_block + vec4((look.b - 0.5) * 8.0, 0.0, 0.0, 0.0);
	v_open = open_at(v_block);
	v_differs = (look.r - 0.5) * 2.0 * (1.0 + 0.3 * v_far); // what the pictures' smaller copies have evened out
#ifdef LOCKS
	v_differs += p_tone * 2.0;
#endif
	v_shift = (look.g - 0.5) * 0.6 + v_differs * 0.7;
	v_colour = clamp(mix(tint, other, smoothstep(0.35, 1.0, look.g) * 0.8) * exp(v_differs * differs * 1.6 * (1.0 - v_far * calm)), 0.002, 0.95);
#endif
	vec3 t = normalize(v_way);
	vec3 n = normalize(v_out - t * dot(v_out, t) * 0.7);
	NORMAL = normalize(n + cross(t, n) * clamp(v_across, -1.0, 1.0) * 0.35);
	ALBEDO = min(colour_of(v_colour) * room, vec3(0.9));
#if defined(SOFT) && defined(LOCKS)
	ALPHA = clamp(hairy / enough, 0.0, 1.0) * smoothstep(0.5, 0.6, p_down);
#elif defined(SOFT) && defined(PICTURED)
	ALPHA = look.a * mix(1.0, smoothstep(0.45, 0.8, abs(dot(normalize(p_out), VIEW))), fades);
#elif defined(SOFT)
	ALPHA = clamp(min(v_beside + 0.5, v_pixels * 0.5) - max(v_beside - 0.5, -v_pixels * 0.5), 0.0, 1.0); // of the pixel, what it covers
#endif
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	AO = mix(0.12, 1.0, clamp(v_open * 1.4, 0.0, 1.0));
	AO_LIGHT_AFFECT = 0.0;
#ifdef PICTURED
	LIGHT_VERTEX = VERTEX + mix(v_out, p_round, shadow_round) * shadow_out;
#else
	LIGHT_VERTEX = VERTEX + v_out * shadow_out;
#endif
}

float bell(float x, float w) {
	return exp(-0.5 * x * x / (w * w)) / (w * 2.5066);
}

void light() {
	vec3 t = normalize(v_way);
	vec3 local = normalize((vec4(LIGHT, 0.0) * (VIEW_MATRIX * MODEL_MATRIX)).xyz); // the head may be turned, never stretched
	float shadow = pow(1.0 - blocked(v_block, local), shadow_strength);
	float differ = clamp(v_differs, -1.0, 1.0);
	float tl = dot(t, LIGHT);
	float tv = dot(t, VIEW);
	float half_theta = cos(0.5 * abs(asin(clamp(tv, -1.0, 1.0)) - asin(clamp(tl, -1.0, 1.0))));
	vec3 lp = LIGHT - tl * t;
	vec3 vp = VIEW - tv * t;
	float cos_phi = dot(lp, vp) / sqrt(dot(lp, lp) * dot(vp, vp) + 1e-4);
	float cos_half = sqrt(clamp(0.5 + 0.5 * cos_phi, 0.0, 1.0));
	float a = 0.035 + clamp(v_shift, -1.0, 1.0) * scatter * (1.0 - v_far * calm);
	float b = roughness * roughness + 0.08 * v_far;
#ifdef PICTURED
	b += spread;
#endif
	float across = tl + tv;
	vec3 c = colour_of(v_colour);
	float f = 0.0466 + 0.9534 * pow(1.0 - sqrt(clamp(0.5 + 0.5 * dot(VIEW, LIGHT), 0.0, 1.0)), 5.0);
	vec3 lobes = vec3((bell(across + 2.0 * a, b * 0.5 + 0.04 * v_far) * 0.11 + bell(across + 0.07 + clamp(v_shift, -1.0, 1.0) * scatter, b * 0.5 + 0.2) * 0.045 * exp(differ * 2.2 * (1.0 - v_far))) * cos_half * f * shine);
	float thin = 1.0 / (1.19 / half_theta + 0.36 * half_theta);
	float h = cos_half * (1.0 + thin * (0.6 - 0.8 * cos_phi));
	float ft = 1.0 - (0.0466 + 0.9534 * pow(1.0 - clamp(half_theta * sqrt(clamp(1.0 - h * h, 0.0, 1.0)), 0.0, 1.0), 5.0));
	lobes += bell(across - a, b * 0.5) * exp(-3.65 * cos_phi - 3.98) * ft * ft * pow(c, vec3(0.5 * sqrt(max(1.0 - h * h * thin * thin, 0.0)) / half_theta)) * glow;
#ifdef PICTURED
	// As with spread, round the hair.
	float handed_back = mix(exp(17.0 * cos_phi - 16.78), 0.45 * exp(2.4 * (cos_phi - 1.0)), clamp(spread / 0.11, 0.0, 1.0));
#else
	float handed_back = exp(17.0 * cos_phi - 16.78);
#endif
	float fi = 1.0 - (0.0466 + 0.9534 * pow(1.0 - half_theta * 0.5, 5.0));
	lobes += bell(across - 4.0 * a, b * 2.0) * handed_back * fi * fi * (1.0 - fi) * pow(c, vec3(0.8 / half_theta)) * shine;
	lobes *= smoothstep(0.05, 0.5, clamp(v_open, 0.0, 1.0));
	vec3 fake = normalize(mix(normalize(VIEW - t * tv), NORMAL, 0.6));
	float wrap = clamp((dot(fake, LIGHT) + 1.0) * 0.25, 0.0, 1.0);
	float lum = dot(c, vec3(0.3, 0.59, 0.11));
	float dark = pow(min(lum / 0.03, 1.0), 0.48);
	vec3 many = dark * 1.3 * pow(lum, 0.64) * (wrap / PI) * pow(c / lum, vec3(mix(1.34, 0.95, shadow))) * bounce;
	// light is handed on only where there are other hairs, and short hair on skin has few
#if defined(SOFT) && !defined(LOCKS)
	many *= lone * 0.5;
#else
	many *= mix(1.0, lone, smoothstep(0.45, 0.9, v_open));
#endif
	SPECULAR_LIGHT += (lobes + many) * shadow * LIGHT_COLOR * ATTENUATION;
}
