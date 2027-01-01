// What a person's eyes may have that Vitruvian's do not. As it stands here, everything is Vitruvian's own.
uniform sampler2D iris_ramp : source_color, filter_linear, repeat_disable; // another colour, from the pupil to the rim (EyeColour)
uniform float iris_own = 0.0; // 1: that colour; the fibres, their light and dark, stay the picture's
uniform float iris_boost = 1.0;
uniform vec3 iris_bend = vec3(1.0); // that other colour to this power, and times this: how a colour made for another eye looks the same here
uniform vec3 iris_tint = vec3(1.0);
uniform float iris_turn = 0.0; // radians round the middle
uniform vec3 white_tint = vec3(1.0);
uniform float redness = 1.0; // 0 none, no veins either; 2 twice theirs
uniform float pupil_size = 1.0; // of theirs
uniform vec2 pupil_shape = vec2(1.0); // width and height, of a round one
uniform float pupil_points = 2.0; // 2 round, below it pointed above and below, above it square
uniform float lid_light = 0.0; // OURS, not Vitruvian's: 1 lets only the light past the lids' edge reach the white and the iris, 0 all of it
uniform float lamp_soft = 0.0; // OURS: how rough the eye's wet surface is to a lamp. 0 mirrors the lamp as the sharp disc it is, as Vitruvian's does
uniform float glow = 0.0; // light the iris gives off, in multiples of its own colour
uniform float glow_share = 1.0; // of that: below 1 where the strengths (eye_glow.gd) were chosen on the eye before this one, whose iris was darker
uniform vec3 pupil_colour = vec3(0.002);
uniform float pupil_glow = 0.0; // as glow, of the pupil's own colour: a black one shows none
uniform float white_glow = 0.0; // as glow, of the white
uniform sampler2D iris_pattern : source_color, hint_default_white, filter_linear_mipmap, repeat_disable; // laid over the whole iris, upright
uniform float iris_pattern_strength = 0.0;
uniform sampler2D pupil_pattern : source_color, hint_default_white, filter_linear_mipmap, repeat_disable; // and over the pupil
uniform float pupil_pattern_strength = 0.0;
uniform int pupil_kind = 0; // 1 a dragon's slit, 2 a heart
uniform float pupil_kind_blend = 1.0; // 0 still round
const float IRIS_LIGHT = 0.08; // how bright their iris picture is in the middle of its fibres
const float PUPIL = 0.1745;
const float IRIS_RIM = 0.5855;

// A slit between two arcs: two circles over each other (Quilez' "vesica"), HIGH and WIDE in pupil radii.
float slit_edge(vec2 way) {
	const float HIGH = 2.4;
	const float WIDE = 0.5;
	const float ROUND = (HIGH * HIGH + WIDE * WIDE) / (2.0 * WIDE);
	float off = (ROUND - WIDE) * abs(way.x);
	return sqrt(off * off + HIGH * HIGH) - off;
}

// Quilez' heart: a square on its corner at 0, with half circles round (0.25, 0.75) on its upper sides. Seen from a point inside it.
float heart_edge(vec2 way) {
	const float MIDDLE = 0.55;
	const float SIZE = 2.1; // pupil radii for each of its own units
	way.x = abs(way.x);
	float side_at = way.x > way.y ? MIDDLE / (way.x - way.y) : 1e6;
	if (side_at * (way.x + way.y) + MIDDLE <= 1.0) {
		return side_at * SIZE;
	}
	vec2 from = vec2(-0.25, MIDDLE - 0.75);
	float along = dot(from, way);
	return (sqrt(max(along * along - dot(from, from) + 0.125, 0.0)) - along) * SIZE;
}

// How far out the pupil ends that way.
float pupil_edge(vec2 way) {
	vec2 on = abs(way) / max(PUPIL * pupil_size * pupil_shape, 0.001);
	float edge = pow(pow(on.x, pupil_points) + pow(on.y, pupil_points), -1.0 / pupil_points);
	if (pupil_kind > 0) {
		vec2 scaled = way / max(PUPIL * pupil_size * pupil_shape, 0.001);
		float own = pupil_kind == 1 ? slit_edge(normalize(scaled)) : heart_edge(normalize(scaled));
		edge = mix(edge, own / length(scaled), pupil_kind_blend);
	}
	return min(edge, 0.47);
}

// Where that lies on Vitruvian's own iris: a wider pupil pushes the fibres together, a narrow one draws them out.
float as_theirs(float r, float edge) {
	if (r >= IRIS_RIM) {
		return r;
	}
	return r < edge ? r / edge * PUPIL : mix(PUPIL, IRIS_RIM, (r - edge) / (IRIS_RIM - edge));
}

vec3 iris_as(vec3 theirs, float r) {
	float bright = dot(theirs, vec3(0.2126, 0.7152, 0.0722)) / IRIS_LIGHT;
	vec3 own = texture(iris_ramp, vec2(clamp((r - PUPIL) / (IRIS_RIM - PUPIL), 0.0, 1.0), 0.5)).rgb;
	own = pow(own, iris_bend) * iris_tint * bright;
	return mix(theirs, own, iris_own) * iris_boost;
}

// The picture's own redness, veins and all, made less or more: by how much less green there is than in its cleanest white.
vec3 white_as(vec3 theirs) {
	const float CLEAN = 0.78; // green there, for each red
	float off = clamp(theirs.g / max(theirs.r, 0.001) / CLEAN, 0.05, 1.0);
	return vec3(theirs.r, theirs.gb * pow(off, redness - 1.0));
}
