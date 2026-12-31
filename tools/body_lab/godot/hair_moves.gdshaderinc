// How swinging hair moves, for every kind of hair: wind, the head's turn, and keeping out of the face, the skin and the clothes.
// Shared by hair_sheets_v2.gdshaderinc and tools/body_lab/hair/hair_strips.gdshader. The bones' part comes before this.

#define BODY_STEPS 2
#ifdef GUIDES // hair_guides.gdshader has a material for each person
#define EACH
#else
#define EACH instance
#endif

// Wind, set for each person by hair_strands_wind.gd, in the hair's own space. Nothing below moves when these are zero.
EACH uniform vec3 wind_now = vec3(0.0); // push, in times the hair's weight
EACH uniform vec3 wind_late = vec3(0.0); // the same a moment ago: what the slower hairs still feel
EACH uniform vec4 wind_beat = vec4(0.0); // x flutter's clock, y how hard it flutters, z the head's turn not yet followed, w 0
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
uniform float pressed : hint_range(0.0, 1.0) = 0.0; // wind straight onto where a lock grows holds it against the head: this share of the push is lost there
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
EACH uniform vec4 neck_turn = vec4(0.0, 0.0, 0.0, 1.0);
EACH uniform vec3 neck_at = vec3(0.0);
EACH uniform vec4 chest_turn = vec4(0.0, 0.0, 0.0, 1.0);
EACH uniform vec3 chest_at = vec3(0.0);
EACH uniform vec4 left_shoulder_turn = vec4(0.0, 0.0, 0.0, 1.0);
EACH uniform vec3 left_shoulder_at = vec3(0.0);
EACH uniform vec4 right_shoulder_turn = vec4(0.0, 0.0, 0.0, 1.0);
EACH uniform vec3 right_shoulder_at = vec3(0.0);
EACH uniform vec4 left_arm_turn = vec4(0.0, 0.0, 0.0, 1.0);
EACH uniform vec3 left_arm_at = vec3(0.0);
EACH uniform vec4 right_arm_turn = vec4(0.0, 0.0, 0.0, 1.0);
EACH uniform vec3 right_arm_at = vec3(0.0);
uniform vec3 skull = vec3(0.0, 0.0437, -0.0450); // an egg laid through her cheeks and forehead: blown hair is kept out of it
uniform vec3 skull_size = vec3(0.0826, 0.1700, 0.1315);

// Air goes round a head, not through it: as round_head in addons/hair_springs/src/hair_springs.cpp. home: where the lock grows, at: where it is now.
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
	float met = dot(push, from) / hard;
	return (push + out_ * into + along * side * into * 0.7 + vec3(mine * past * 0.3, 0.0, 0.0)) * (1.0 - 0.6 * smoothstep(0.35, 0.95, met)) * (1.0 - pressed * smoothstep(0.2, 0.95, -met));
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
