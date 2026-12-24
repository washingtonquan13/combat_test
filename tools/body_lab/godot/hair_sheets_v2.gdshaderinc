// Loose hair as layered sheets, second version: pictures baked from the real strands, and light worked out hair by hair.
// Shine: the three ways light leaves a hair (off the front, through it, round the inside), and the stand-in for light handed from hair to
// hair, as published by Karis, "Physically Based Hair Shading in Unreal" (SIGGRAPH 2016 course), after Marschner 2003.
// Self-shadow: how much hair lies towards any light was counted when baking, and is kept at every corner as four numbers in the
// hair's own frame, so it answers to where the light is and turns with the lock. CUSTOM0: blocked = 1 / (1 + exp(-(a + b.L))).
// NORMAL: out of the hair as a whole. TANGENT: root to tip. COLOR.r: lighter or darker, 0.5 = as it is.
// Sheets: UV2 = across (-1..1), root to tip; COLOR.g = width of the picture / 1024; COLOR.b = 0.
// COLOR.a: the first of those numbers for the open hair round about, from -4 to 4: used from afar.
// CUSTOM1: xyz the arm, from where the lock leaves the head to here, in metres; w chance, one for each lock or strand.
// ROPE, for braids and twists (hair_ropes_v2.gdshader): what moves is the middle of the braid, and all round it follows. CUSTOM2: xyz from
// the middle to the corner along its own tangent, normal and side; w metres the middle keeps from the skin. The pictures are those of
// hair_sheets.gdshader (cover_picture: r shade, g strand number, a cover; relief_picture: r slope across), and way_picture is not used.
// Single hairs: COLOR.b = half their width / 0.25 mm, COLOR.g = side; UV.x = along the hair.

uniform sampler2D cover_picture : repeat_disable, filter_linear_mipmap_anisotropic; // r cover, g strand number
uniform sampler2D relief_picture : repeat_disable, filter_linear_mipmap_anisotropic, hint_default_white; // r depth in the sheet, g slope across
uniform sampler2D way_picture : repeat_disable, filter_linear_mipmap_anisotropic; // r direction across, g direction outwards

#ifdef ROPE
uniform float rope_contrast : hint_range(0.0, 1.0) = 0.9; // how much of the shade in the picture is used
#endif
uniform vec3 tint : source_color = vec3(0.268, 0.163, 0.116);
uniform float strand_contrast : hint_range(0.0, 2.0) = 0.75;
uniform float hue_differs : hint_range(0.0, 1.0) = 0.25;
uniform float roughness : hint_range(0.1, 1.0) = 0.42;
uniform float shine : hint_range(0.0, 2.0) = 0.25;
uniform float glow : hint_range(0.0, 2.0) = 0.3; // light coming through from behind
uniform float bounce : hint_range(0.0, 3.0) = 1.1; // light handed from hair to hair
uniform float room : hint_range(0.0, 3.0) = 1.2; // the same for the light of the room
uniform float shadow_strength : hint_range(0.0, 3.0) = 1.0;
uniform float relief : hint_range(0.0, 4.0) = 0.95; // shade between the hairs of one sheet
uniform float relief_slope : hint_range(0.0, 2.0) = 0.5;
uniform float shift_differs : hint_range(0.0, 1.0) = 0.12;
// From afar a hair is thinner than a pixel and its differences would only make specks: they fade to their average.
uniform float far_fill = 1.25; // the small gaps close, which many pixels would have averaged
uniform float soft_from = 5.0; // mm a pixel: the soft edges fade out from here
uniform float soft_to = 7.0;
uniform float far_gone = 2.2; // the same once the soft edges are gone as well
uniform float far_dark = 0.93; // and the shade they held goes on the hair instead
uniform float far_even = 0.8; // how far the shade of each sheet gives way to that of the open hair round about
uniform float far_calm = 0.4; // what is left of the differences between hairs
uniform float cut : hint_range(0.0, 1.0) = 0.35;
uniform float shadow_out : hint_range(0.0, 0.05) = 0.02; // others' shadows are looked up this far outside the hair, whose own are baked
uniform float single_tone : hint_range(0.0, 1.0) = 0.42; // single hairs lie on dark painted skin and would stand out pale
uniform float single_cover : hint_range(0.5, 3.0) = 1.5; // drawn one by one and faded, they hide less skin than solid ones did
uniform float least_pixels : hint_range(0.0, 2.0) = 0.9; // single hairs are never drawn thinner, but paler

// Wind, set for each person by hair_strands_wind.gd, in the hair's own space. Nothing below moves when these are zero.
instance uniform vec3 wind_now = vec3(0.0); // push, in times the hair's weight
instance uniform vec3 wind_late = vec3(0.0); // the same a moment ago: what the slower hairs still feel
instance uniform vec4 wind_beat = vec4(0.0); // x flutter's clock, y how hard it flutters, z the head's turn not yet followed, w 0
uniform float lock_swing : hint_range(0.0, 1.0) = 0.42; // each sheet swings by itself this much, besides its bones
uniform float lock_open : hint_range(0.0, 1.5) = 0.9; // how much the sheets differ in it: they open and let air in
uniform float lock_body : hint_range(0.0, 0.06) = 0.028; // metres: blown locks stand this far apart, so they do not draw together into one tail
uniform float crown_lift : hint_range(0.0, 0.05) = 0.018; // metres: hair rises off the crown in a strong gust, more on the side away from the wind
#ifdef ROPE // braids are too heavy to be parted by it
uniform float round_it = 0.0;
uniform float lit_free = 0.0;
uniform float split_over = 0.0;
uniform float split_free = 0.0;
#else
uniform float round_it : hint_range(0.0, 1.0) = 1.0; // the wind goes round the head, not through it
uniform float lit_free : hint_range(0.0, 1.0) = 0.85; // locks blown out of the hair lose the shade they had in it
uniform float split_over : hint_range(0.0, 1.0) = 1.0; // locks blown over the face part into thin strands, up and down it, with gaps
uniform float split_free : hint_range(0.0, 1.0) = 0.4; // and so, less, do the ends of all locks blown free
#endif
uniform float across_face : hint_range(0.0, 1.0) = 0.12; // share of the locks that a wind from behind does blow over the face
uniform float strand_swing : hint_range(0.0, 1.0) = 0.6; // the loose single strands
uniform float weave : hint_range(0.0, 3.0) = 1.0; // hairs of a sheet move against each other, about this many mm
uniform float fade_near = 3.2; // metres: loose single strands start to fade here
uniform float fade_far = 5.0;
// The body, baked for each person by body_shape.py; where its bones are now, against the head, set by hair_strands_wind.gd.
uniform sampler3D body_shape : repeat_disable, filter_linear; // rgb the way out, a how far out
uniform sampler3D body_goes : repeat_disable, filter_linear; // how much each place goes with neck, chest, shoulder, upper arm
uniform vec3 body_low = vec3(-0.19, -0.25, -0.15);
uniform vec3 body_high = vec3(0.19, 0.165, 0.14);
uniform vec2 body_range = vec2(0.04, 0.02);
uniform float body_on : hint_range(0.0, 1.0) = 0.0; // 0 for a person without the two volumes
uniform float body_clear : hint_range(0.0, 0.005) = 0.0008; // metres hair keeps off skin and cloth
uniform float body_soft : hint_range(0.0, 0.01) = 0.004; // metres over which hair is turned aside, on neck and clothes
uniform float body_layers : hint_range(0.0, 0.01) = 0.004; // metres between the lowest and the highest of the locks that lie on her
instance uniform vec4 neck_turn = vec4(0.0, 0.0, 0.0, 1.0);
instance uniform vec3 neck_at = vec3(0.0);
instance uniform vec4 chest_turn = vec4(0.0, 0.0, 0.0, 1.0);
instance uniform vec3 chest_at = vec3(0.0);
instance uniform vec4 left_shoulder_turn = vec4(0.0, 0.0, 0.0, 1.0);
instance uniform vec3 left_shoulder_at = vec3(0.0);
instance uniform vec4 right_shoulder_turn = vec4(0.0, 0.0, 0.0, 1.0);
instance uniform vec3 right_shoulder_at = vec3(0.0);
instance uniform vec4 left_arm_turn = vec4(0.0, 0.0, 0.0, 1.0);
instance uniform vec3 left_arm_at = vec3(0.0);
instance uniform vec4 right_arm_turn = vec4(0.0, 0.0, 0.0, 1.0);
instance uniform vec3 right_arm_at = vec3(0.0);
uniform vec3 skull = vec3(0.0, 0.0437, -0.0450); // an egg laid through her cheeks and forehead: blown hair is kept out of it
uniform vec3 skull_size = vec3(0.0826, 0.1700, 0.1315);

varying vec3 v_strand; // the sheet's own way
varying vec3 v_hair; // the way of the hair seen here
varying vec4 v_block;
varying float v_soft; // the soft edges and hairline hairs, gone where a pixel is 3 mm
varying float v_far; // 0 near, 1 where a pixel is wider than several hairs
varying float v_thin; // single hairs: share of a pixel covered. Sheets: -1
varying float v_lost; // 1 where the hair would run through the middle of the body
varying vec3 v_colour;
varying vec2 v_split; // how far the sheet has come apart into strands, and its chance
varying float v_differs;
varying float v_open;
varying float v_spec;
varying vec3 v_weave; // how far, clock, chance

#ifdef LOOSE
#define SINGLE_TONE 1.0
#define SINGLE_OUT shadow_out
#else
#define SINGLE_TONE single_tone * 1.75 * pow(COLOR.r * 1.14, 2.5) / (COLOR.r * 2.0)
#define SINGLE_OUT 0.003
#endif

#define LOW_MEAN 0.78
#define BODY_STEPS 2

// What is left of a sheet that comes apart: strands that taper towards their ends, wider gaps the further out.
float strands_left(vec2 at, vec2 split) {
	float gone = split.x * smoothstep(0.1, 0.75, at.y) * mix(0.55, 1.45, fract(split.y * 0.4371)); // some sheets keep only a hair or two
	if (gone < 0.01) {
		return 1.0;
	}
	float wide = fwidth(at.x) * 9.0; // of a pixel: far off only as fine as can still be drawn whole, or the strands break into dashes
	float fine = 1.0 - smoothstep(0.45, 1.1, wide);
	gone = min(gone, mix(0.74, 1.0, fine));
	// so many sheets lie over each other that gaps in each are not seen: over the face most of them end early
	gone = mix(gone, 1.5, step(fract(split.y * 0.7312), 0.75) * smoothstep(0.3, 0.75, at.y) * smoothstep(0.4, 1.0, split.x));
	float x = at.x * 9.0 + split.y + 0.5 * sin(at.y * 4.0 + split.y);
	float hair = 0.5 + 0.22 * sin(x) + 0.18 * fine * sin(x * 2.3 + 1.7) + 0.10 * fine * sin(x * 4.1 + split.y);
	float soft = clamp(wide, 0.06, 0.3);
	return smoothstep(gone - soft, gone + soft, hair + 0.05);
}

float blocked(vec4 b, vec3 l) {
	return 1.0 / (1.0 + exp(-(b.x + dot(b.yzw, l))));
}

// Air goes round a head, not through it: as round_head in hair_strands_wind.gd. home: where the lock grows, at: where it is now.
vec3 round_head(vec3 push, vec3 home, vec3 at) {
	float hard = length(push.xz);
	if (hard < 0.001) {
		return push;
	}
	vec3 out_ = normalize(vec3(at.x, 0.0, at.z + 0.025) + vec3(1e-5, 0.0, 0.0));
	vec3 from = normalize(vec3(home.x, 0.0, home.z + 0.025) + vec3(1e-5, 0.0, 0.0));
	float into = max(-dot(push, out_), 0.0);
	vec3 along = vec3(out_.z, 0.0, -out_.x);
	float mine = home.x < 0.0 ? -1.0 : 1.0;
	float side = clamp(dot(push, along) / hard * 1.3 + mine * (out_.z > 0.0 ? 0.6 : -0.6), -1.0, 1.0);
	float past = max(dot(push, out_), 0.0);
	return (push + out_ * into + along * side * into * 0.7 + vec3(mine * past * 0.3, 0.0, 0.0)) * (1.0 - 0.6 * smoothstep(0.35, 0.95, dot(push, from) / hard));
}

// Turns the arm from where a lock leaves the head to this corner: length is kept, the root stays.
void swing(vec3 arm, float chance, float much, inout vec3 at, inout vec3 way, inout vec3 out_) {
	float reach = smoothstep(0.0, 0.14, length(arm));
	vec3 push = mix(wind_now, wind_late, chance) * mix(0.55, 1.35, fract(chance * 7.31));
	push = mix(push, round_head(push, at - arm, at), round_it);
	push += cross(push, vec3(0.0, 1.0, 0.0)) * (fract(chance * 3.71) - 0.5) * lock_open; // locks part from each other instead of going as one
	push.y += length(push) * (fract(chance * 5.13) - 0.3) * lock_open * 0.5;
	much *= mix(1.0 - 1.9 * lock_open, 1.0 + 0.7 * lock_open, fract(chance * 11.7)); // some hang back from what their bones do, so the hair fans out from top to bottom
	float clock = wind_beat.x + chance * 40.0;
	push += (vec3(sin(clock), 0.35 * sin(clock * 1.7 + 1.0), sin(clock * 0.83 + 2.0)) + 0.6 * vec3(sin(clock * 2.3 - 9.0 * reach), 0.0, sin(clock * 2.9 - 8.0 * reach))) * wind_beat.y;
	vec3 axis = cross(vec3(0.0, -1.0, 0.0), push);
	float turn = atan(length(axis)) * much * reach;
	axis = normalize(axis + vec3(1e-5));
	float s = sin(turn);
	float c = cos(turn);
	vec3 went = arm * c + cross(axis, arm) * s + axis * dot(axis, arm) * (1.0 - c);
	float yaw = wind_beat.z * much * reach * mix(0.5, 1.2, chance);
	went = vec3(went.x * cos(yaw) + went.z * sin(yaw), went.y, went.z * cos(yaw) - went.x * sin(yaw));
	vec3 step_ = went - arm;
	vec3 outward = normalize(vec3(at.x, 0.0, at.z + 0.025) + vec3(1e-5)); // away from the neck: hair pressed towards head and throat gives way less
	step_ -= outward * min(dot(step_, outward), 0.0) * 0.8;
	at += step_;
	float long_ = length(arm);
	at += (vec3(0.0, 1.0, 0.0) * fract(chance * 9.17) + outward * 0.5 * fract(chance * 6.43)) * lock_body * min(length(push), 1.0) * smoothstep(0.015, 0.14, long_);
	way = way * c + cross(axis, way) * s + axis * dot(axis, way) * (1.0 - c);
	out_ = out_ * c + cross(axis, out_) * s + axis * dot(axis, out_) * (1.0 - c);
}

// Hair the wind has pressed into the face comes out again. Not in still air, when the hair lies as it was made.
vec3 off_face(vec3 at, float how) {
	vec3 egg = (at - skull) / skull_size;
	float in_ = length(egg);
	how *= smoothstep(-0.060, -0.045, at.y) * (1.0 - smoothstep(0.045, 0.075, at.y)) * smoothstep(0.0, 0.02, at.z); // only beside and before the face
	return at + egg / max(in_, 0.001) * skull_size * max(1.09 - in_, 0.0) * how;
}

// Locks from beside the face pass beside it. A few still go across.
vec3 beside_face(vec3 at, vec3 arm, float chance, float how) {
	vec3 home = at - arm;
	float mine = home.x < 0.0 ? -1.0 : 1.0;
	how *= smoothstep(0.01, 0.07, abs(home.x)) * (1.0 - smoothstep(0.02, 0.08, home.z)) * smoothstep(-0.02, 0.08, at.z) * smoothstep(-0.16, -0.03, at.y) * step(fract(chance * 17.9), 1.0 - across_face);
	float wide = skull_size.x * mix(0.92, 1.25, fract(chance * 23.3));
	float gone = wide - at.x * mine; // how far it has come over the face
	at.x += mine * 0.012 * log(1.0 + exp(min(gone / 0.012, 40.0))) * how;
	return at;
}

vec3 turned(vec4 q, vec3 v) {
	return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v);
}

vec3 turned_back(vec4 q, vec3 v) {
	return v + 2.0 * cross(q.xyz, cross(q.xyz, v) - q.w * v);
}

// Hair stays out of the skin and the shirt, in any wind and none. The body is a small volume made from its meshes, she standing in the
// skeleton's rest; a place in the hair is taken back there through the bones that carry the body near it, as skin is carried by them.
void off_body(inout vec3 at, inout vec3 way, float chance, float how, float room_, inout float lost) {
	vec3 size = body_high - body_low;
	for (int pass = 0; pass < 2; pass++) {
		vec3 rest = mix(at, turned_back(chest_turn, at - chest_at), smoothstep(-0.03, -0.10, at.y));
		vec4 goes;
		bool left;
		vec4 shoulder_turn;
		vec4 arm_turn;
		for (int i = 0; i < BODY_STEPS; i++) { // where on the resting body is the place that the bones have brought here?
			goes = textureLod(body_goes, (rest - body_low) / size, 0.0);
			left = rest.x > 0.0;
			shoulder_turn = left ? left_shoulder_turn : right_shoulder_turn;
			arm_turn = left ? left_arm_turn : right_arm_turn;
			vec3 comes = rest * (1.0 - dot(goes, vec4(1.0))) + (turned(neck_turn, rest) + neck_at) * goes.x + (turned(chest_turn, rest) + chest_at) * goes.y
					+ (turned(shoulder_turn, rest) + (left ? left_shoulder_at : right_shoulder_at)) * goes.z + (turned(arm_turn, rest) + (left ? left_arm_at : right_arm_at)) * goes.w;
			vec3 off = at - comes;
			rest += off * (1.0 - dot(goes, vec4(1.0))) + turned_back(neck_turn, off) * goes.x + turned_back(chest_turn, off) * goes.y
					+ turned_back(shoulder_turn, off) * goes.z + turned_back(arm_turn, off) * goes.w;
		}
		vec3 where = (rest - body_low) / size;
		if (any(lessThan(where, vec3(0.0))) || any(greaterThan(where, vec3(1.0)))) {
			return;
		}
		vec4 shape = textureLod(body_shape, where, 0.0);
		float deep = room_ + body_clear - (shape.a * (body_range.x + body_range.y) - body_range.x);
		if (pass == 0) { // pushed out from here, neighbours would go to opposite sides and stretch round the neck
			lost = smoothstep(0.018, 0.026, deep - room_);
		}
		float soft = body_soft * min(dot(goes, vec4(1.0)) * 2.0, 1.0); // not on the head, where hair lies close and is to stay as it was made
		if (deep <= -5.0 * soft) {
			return;
		}
		deep = soft > 0.0002 ? soft * log(1.0 + exp(min(deep / soft, 40.0))) : max(deep, 0.0); // bends out before it touches, so no hair gets a corner
		vec3 out_ = shape.rgb * 2.0 - 1.0;
		out_ = normalize(out_ * (1.0 - dot(goes, vec4(1.0))) + turned(neck_turn, out_) * goes.x + turned(chest_turn, out_) * goes.y
				+ turned(shoulder_turn, out_) * goes.z + turned(arm_turn, out_) * goes.w + vec3(1e-5));
		// locks keep their order: each comes to lie a little higher or lower than the next
		vec3 step_ = out_ * (deep + body_layers * fract(chance * 13.3) * (pass == 0 ? 1.0 - exp(-deep / 0.004) : 0.0)) * how;
		at += step_;
		if (pass == 0) { // and are drawn lying
			way = normalize(way - out_ * min(dot(way, out_), 0.0) * smoothstep(0.0, 0.004, deep) * how * 0.9);
		}
	}
}

void vertex() {
	v_block = CUSTOM0;
#ifdef ROPE
	VERTEX -= TANGENT * CUSTOM2.x + NORMAL * CUSTOM2.y + cross(NORMAL, TANGENT) * CUSTOM2.z; // from here on VERTEX is the middle of the braid
#endif
	v_thin = -1.0;
	v_lost = 0.0;
	v_far = smoothstep(0.7, 1.6, -2000.0 * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y)); // mm a pixel
	v_soft = 1.0 - smoothstep(soft_from, soft_to, -2000.0 * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y));
#ifndef LOOSE
	v_block.x = mix(v_block.x, COLOR.a * 8.0 - 4.0, far_even * v_far);
#endif
#ifdef LOOSE
	float much = strand_swing;
#else
	float much = lock_swing;
#endif
	if (dot(CUSTOM1.xyz, CUSTOM1.xyz) > 1e-7 && dot(wind_now, wind_now) + dot(wind_late, wind_late) + abs(wind_beat.z) > 1e-6) {
		swing(CUSTOM1.xyz, abs(CUSTOM1.w), much, VERTEX, TANGENT, NORMAL);
	}
	float blown = min(length(wind_now), 1.5);
	float arm = length(CUSTOM1.xyz);
	v_split = vec2(0.0, abs(CUSTOM1.w) * 40.0);
	if (arm > 0.01) { // the arm is the lock's way when still: how far it has been turned from there, by bones and wind
		float free_ = smoothstep(0.35, 1.1, acos(clamp(dot(normalize(TANGENT), CUSTOM1.xyz / arm), -1.0, 1.0))) * smoothstep(0.02, 0.07, arm) * smoothstep(0.05, 0.5, blown) * lit_free;
		v_block = mix(v_block, vec4(min(v_block.x, 0.3), v_block.yzw * 0.4), free_);
		v_split.x = free_ * split_free * smoothstep(0.3, 1.0, UV2.y) * smoothstep(0.07, 0.14, arm);
	}
#ifndef LOOSE
	if (blown > 0.3 && CUSTOM1.w > 0.0 && COLOR.b < 0.002) {
		vec3 up = normalize(VERTEX - vec3(0.0, 0.02, -0.03));
		float lee = 0.5 + 0.5 * dot(up, wind_now / length(wind_now));
		float beat = 1.0 + 0.25 * sin(wind_beat.x * 1.3 + CUSTOM1.w * 6.0);
		VERTEX += up * crown_lift * beat * mix(0.45, 1.0, lee) * mix(0.8, 1.1, fract(CUSTOM1.w * 15.1)) * smoothstep(0.3, 1.1, blown) * smoothstep(0.03, 0.5, UV2.y) * (1.0 - 0.5 * smoothstep(0.6, 1.0, UV2.y)) * (1.0 - smoothstep(-0.035, 0.06, VERTEX.z));
	}
#endif
	if (blown > 0.01 && arm > 0.001 && split_over > 0.0) {
		float over = split_over * smoothstep(0.15, 0.6, blown) * smoothstep(-0.02, 0.07, VERTEX.z) * (1.0 - smoothstep(0.7, 1.3, abs(VERTEX.x) / skull_size.x))
				* smoothstep(-0.2, -0.06, VERTEX.y) * (1.0 - smoothstep(-0.02, 0.1, VERTEX.y)) * smoothstep(0.035, 0.075, arm); // not short hair
		VERTEX.y += over * UV2.y * (fract(abs(CUSTOM1.w) * 29.7) - 0.5) * 0.09; // wide ramps: steep ones put kinks in the strands
		v_split.x = max(v_split.x, over);
	}
	if (blown > 0.01 && UV2.y > 0.25 && COLOR.b < 0.002) {
		VERTEX = off_face(VERTEX, smoothstep(0.1, 0.6, blown) * smoothstep(0.25, 0.5, UV2.y));
		if (arm > 0.001) {
			VERTEX = beside_face(VERTEX, CUSTOM1.xyz, abs(CUSTOM1.w), smoothstep(0.1, 0.6, blown) * smoothstep(0.02, 0.07, arm) * round_it);
		}
	}
#ifdef LOOSE
	if (body_on > 0.0 && VERTEX.y < 0.1 && UV2.y > 0.1) {
#else
	if (body_on > 0.0 && VERTEX.y < 0.1 && UV2.y > 0.1 && COLOR.b < 0.002) {
#endif
		float lost = 0.0;
#ifdef ROPE
		vec3 way = TANGENT;
		off_body(VERTEX, way, abs(CUSTOM1.w), body_on * smoothstep(0.1, 0.3, UV2.y), CUSTOM2.w, lost);
#else
		off_body(VERTEX, TANGENT, abs(CUSTOM1.w), body_on * smoothstep(0.1, 0.3, UV2.y), 0.0, lost);
#endif
		v_lost = lost;
	}
	v_weave = vec3(weave * blown * smoothstep(0.25, 1.0, UV2.y) * step(1e-7, dot(CUSTOM1.xyz, CUSTOM1.xyz)), wind_beat.x, abs(CUSTOM1.w) * 40.0);
	if (COLOR.b > 0.002) {
		float side = COLOR.g > 0.75 ? 1.0 : COLOR.g < 0.25 ? -1.0 : 0.0;
		float wide = COLOR.b * 0.00025;
		vec3 centre = VERTEX - normalize(cross(TANGENT, NORMAL)) * side * wide;
		vec3 eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		float pixel = 2.0 * length(eye - centre) / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
		float half_wide = max(wide, 0.5 * least_pixels * pixel);
		VERTEX = centre + normalize(cross(eye - centre, TANGENT)) * side * half_wide;
		v_thin = min(wide / half_wide * single_cover, 1.0) * smoothstep(0.0, 0.12, UV.x + 0.03) * (1.0 - smoothstep(0.45, 1.0, UV.x) * 0.6);
#ifdef LOOSE
		v_thin = wide / half_wide * (1.0 - 0.7 * smoothstep(0.6, 1.0, UV.x)) * smoothstep(0.0, 0.2, UV.x) * (1.0 - smoothstep(fade_near, fade_far, length(eye - centre)));
#endif
	}
#ifdef ROPE
	VERTEX += TANGENT * CUSTOM2.x + NORMAL * CUSTOM2.y + cross(NORMAL, TANGENT) * CUSTOM2.z;
#endif
	v_strand = (MODELVIEW_MATRIX * vec4(TANGENT, 0.0)).xyz;
}

#ifdef CASTER
void fragment() {
	if (v_thin >= 0.0) {
		discard;
	}
	ALPHA = texture(cover_picture, UV).r * strands_left(UV2, v_split) * 1.5 * (1.0 - smoothstep(0.0, 0.5, v_lost));
	ALPHA_SCISSOR_THRESHOLD = cut;
}
#else
void fragment() {
	bool single = v_thin >= 0.0;
	float calm = mix(1.0, far_calm, v_far);
	vec2 uv = UV;
	float leaning = 0.0;
	if (!single && v_weave.x > 0.001) { // every hair a little to the side of where it was drawn, more towards the tip, none at the sheet's edges
		float x = uv.x * float(textureSize(cover_picture, 0).x) / 8.0; // mm, near enough
		float k = v_weave.x * (1.0 - pow(UV2.x, 4.0));
		vec3 a = vec3(x * 0.15 + UV2.y * 5.0 - v_weave.y * 1.1, x * 0.35 - UV2.y * 8.0 + v_weave.y * 1.6, x * 0.7 + UV2.y * 11.0 - v_weave.y * 2.3) + v_weave.z;
		float aside = dot(sin(a), vec3(0.75, 0.33, 0.14)) * k;
		leaning = dot(cos(a), vec3(0.75, -0.33, 0.14) * vec3(5.0, 8.0, 11.0)) * k * 0.008; // about 120 mm from root to tip. Neighbours never move past each other (0.33 mm more a mm), which broke the hairs into specks
		uv.x += aside * 8.0 / float(textureSize(cover_picture, 0).x);
	}
	vec4 first = textureGrad(cover_picture, uv, dFdx(UV), dFdy(UV));
#ifdef ROPE
	float painted = mix(1.0, first.r * 2.0, rope_contrast);
	first.r = first.a;
#endif
	float cover = min(first.r * mix(far_gone, mix(1.0, far_fill, v_far), v_soft), 1.0) * (1.0 - smoothstep(0.0, 0.5, v_lost));
	if (!single) {
		// far off the picture's own hairs are finer than a pixel: there the strands are drawn whole instead
		float whole = smoothstep(0.4, 0.7, v_split.x) * smoothstep(0.45, 1.1, fwidth(UV2.x) * 9.0) * (1.0 - smoothstep(0.75, 1.0, abs(UV2.x)));
		cover = max(cover, whole * 0.8) * strands_left(UV2, v_split);
		// every hair ends at a length of its own, more plainly once the wind has opened the locks
		cover *= smoothstep(0.0, 0.05, 1.0 - UV2.y - (0.5 + 0.3 * sin(UV2.x * 23.0 + v_weave.z) + 0.2 * sin(UV2.x * 51.0 - v_weave.z)) * 0.12 * min(v_weave.x, 1.0));
	}
#ifdef SOFT_EDGE
	if (single) {
		ALPHA = v_thin * v_soft;
	} else {
		if (cover >= cut || cover < 0.004) {
			discard;
		}
			ALPHA = cover / cut * v_soft;
	}
#else
	if (single) {
		discard;
	}
#ifdef SOLID
	if (v_lost > 0.5) {
		discard;
	}
#elif defined(COVERAGE)
	ALPHA = clamp((cover - cut) / max(fwidth(cover), 0.0001) + 0.5, 0.0, 1.0);
	if (ALPHA < 0.05) {
		discard;
	}
#else
	ALPHA = cover;
	ALPHA_SCISSOR_THRESHOLD = cut;
#endif
#endif
	vec2 lie = texture(relief_picture, uv).rg;
	vec2 way = texture(way_picture, uv).rg * 1.6 - 0.8;
#ifdef ROPE
	way = vec2(lie.r * 0.5 - 0.25, 0.0);
	lie = vec2(0.62, lie.r);
#endif
	way.x += leaning;
	float number = single ? COLOR.r : first.g;
	vec3 n = normalize(FRONT_FACING ? NORMAL : -NORMAL); // undoes the engine's flip: always the hair's own way out
	vec3 s = normalize(v_strand - n * dot(v_strand, n));
	vec3 across = cross(n, s);
	if (single) {
		lie = vec2(0.6, 0.5);
		way = vec2(0.0);
#ifdef LOOSE
		number = 0.2 + 0.6 * fract(COLOR.a * 13.7);
#else
		number = 0.5;
#endif
	}
	v_hair = normalize(s + across * way.x + n * way.y);
	NORMAL = normalize(n + across * (lie.g * 2.0 - 1.0) * relief_slope * calm);
	v_differs = number - 0.5;
	float tone = COLOR.r * 2.0 * mix(1.0, far_dark, v_far) * (single ? (SINGLE_TONE) : 1.0) * exp(v_differs * 2.0 * strand_contrast * calm);
	v_colour = clamp(tint * tone * (1.0 + vec3(0.5, 0.0, -0.6) * v_differs * hue_differs), 0.002, 0.95);
	float low = exp(min(lie.r - 0.62, 0.0) * relief * 2.0); // hairs lower in the sheet are shaded by those beside them
	low = mix(LOW_MEAN, low, calm);
#ifdef ROPE
	v_colour = clamp(v_colour * painted, 0.002, 0.95);
	low = min(0.35 + 0.65 * painted, 1.0); // the grooves of the weave
#endif
	v_open = low;
	vec4 b = v_block;
	float open = 1.0 - (blocked(b, vec3(0.0, 0.9, 0.0)) + blocked(b, vec3(0.8, 0.3, 0.0)) + blocked(b, vec3(-0.8, 0.3, 0.0)) + blocked(b, vec3(0.0, 0.3, 0.8)) + blocked(b, vec3(0.0, 0.3, -0.8))) / 5.0;
	v_spec = smoothstep(0.05, 0.5, open) * low;
#ifndef LOOSE
	if (single) {
		v_spec *= 0.25; // hundreds of short hairs would add up to a grey sheen
	}
#endif
	ALBEDO = min(v_colour * room, vec3(0.9));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	AO = mix(0.12, 1.0, min(open * 1.4, 1.0)) * low;
	AO_LIGHT_AFFECT = 0.0;
	LIGHT_VERTEX = VERTEX + n * (single ? SINGLE_OUT : shadow_out);
}

float bell(float x, float w) {
	return exp(-0.5 * x * x / (w * w)) / (w * 2.5066);
}

void light() {
	vec3 t = v_hair;
	// light let through by the hair between here and this light
	vec3 n = NORMAL;
	vec3 s = normalize(t - n * dot(t, n));
	vec3 own = vec3(dot(s, LIGHT), dot(n, LIGHT), dot(cross(n, s), LIGHT));
	float shadow = pow(1.0 - blocked(v_block, own), shadow_strength) * v_open;
	float tl = dot(t, LIGHT);
	float tv = dot(t, VIEW);
	float half_theta = cos(0.5 * abs(asin(clamp(tv, -1.0, 1.0)) - asin(clamp(tl, -1.0, 1.0))));
	vec3 lp = LIGHT - tl * t;
	vec3 vp = VIEW - tv * t;
	float cos_phi = dot(lp, vp) / sqrt(dot(lp, lp) * dot(vp, vp) + 1e-4);
	float cos_half = sqrt(clamp(0.5 + 0.5 * cos_phi, 0.0, 1.0));
	float a = 0.035 + v_differs * shift_differs * (1.0 - v_far);
	float b = roughness * roughness + 0.08 * v_far; // many hairs in a pixel: a wider, flatter shine
	float across = tl + tv;
	vec3 c = v_colour;

	float f = 0.0466 + 0.9534 * pow(1.0 - sqrt(clamp(0.5 + 0.5 * dot(VIEW, LIGHT), 0.0, 1.0)), 5.0);
	// A narrow band, and round it a wide dim one in which every hair catches the light by its own share: strands show in
	// black hair in the sun. Were the narrow one wider, hair that hangs nearly straight would lie in it whole and turn silver.
	float catches = exp(v_differs * 4.5 * (1.0 - v_far));
	vec3 lobes = vec3((bell(across + 2.0 * a, b * 0.5 + 0.04 * v_far) * 0.11
			+ bell(across + 0.07 + v_differs * 0.12 * (1.0 - v_far), b * 0.5 + 0.2) * 0.045 * catches) * cos_half * f * shine);

	float thin = 1.0 / (1.19 / half_theta + 0.36 * half_theta);
	float h = cos_half * (1.0 + thin * (0.6 - 0.8 * cos_phi));
	float ft = 1.0 - (0.0466 + 0.9534 * pow(1.0 - clamp(half_theta * sqrt(clamp(1.0 - h * h, 0.0, 1.0)), 0.0, 1.0), 5.0));
	vec3 through = pow(c, vec3(0.5 * sqrt(max(1.0 - h * h * thin * thin, 0.0)) / half_theta));
	lobes += bell(across - a, b * 0.5) * exp(-3.65 * cos_phi - 3.98) * ft * ft * through * glow;

	float fi = 1.0 - (0.0466 + 0.9534 * pow(1.0 - half_theta * 0.5, 5.0));
	lobes += bell(across - 4.0 * a, b * 2.0) * exp(17.0 * cos_phi - 16.78) * fi * fi * (1.0 - fi) * pow(c, vec3(0.8 / half_theta)) * shine;
	lobes *= v_spec;

	// light that has gone from hair to hair: weaker and redder the deeper it had to go
	vec3 fake = normalize(mix(normalize(VIEW - t * tv), NORMAL, 0.6));
	float wrap = clamp((dot(fake, LIGHT) + 1.0) * 0.25, 0.0, 1.0);
	float lum = dot(c, vec3(0.3, 0.59, 0.11));
	float dark = pow(min(lum / 0.03, 1.0), 0.48); // black hair swallows it before it comes out again: without this it turned grey in strong light
	vec3 many = dark * 1.3 * pow(lum, 0.64) * (wrap / PI) * pow(c / lum, vec3(mix(1.34, 0.95, shadow))) * bounce;

	// LIGHT_COLOR carries a factor of pi that the engine's own shaders take back out
	SPECULAR_LIGHT += (lobes + many) * shadow * LIGHT_COLOR * ATTENUATION;
}
#endif
