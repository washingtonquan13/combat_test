// What a person's eyes may have that Vitruvian's do not. As it stands here, everything is Vitruvian's own.
uniform sampler2D iris_ramp : source_color, filter_linear, repeat_disable; // another colour, from the pupil to the rim (EyeColour)
uniform float iris_own = 0.0; // 1: that colour; the fibres, their light and dark, stay the picture's
uniform float iris_boost = 1.0;
uniform float iris_turn = 0.0; // radians round the middle
uniform vec3 white_tint = vec3(1.0);
uniform float redness = 1.0; // 0 none, no veins either; 2 twice theirs
uniform float pupil_size = 1.0; // of theirs
uniform vec2 pupil_shape = vec2(1.0); // width and height, of a round one
uniform float pupil_points = 2.0; // 2 round, below it pointed above and below, above it square
uniform float lid_light = 0.0; // OURS, not Vitruvian's: 1 lets only the light past the lids' edge reach the white and the iris, 0 all of it
uniform float lamp_soft = 0.0; // OURS: how rough the eye's wet surface is to a lamp. 0 mirrors the lamp as the sharp disc it is, as Vitruvian's does
uniform float glow = 0.0; // light the iris gives off, in multiples of its own colour
const float IRIS_LIGHT = 0.08; // how bright their iris picture is in the middle of its fibres
const float PUPIL = 0.1745;
const float IRIS_RIM = 0.5855;

// How far out the pupil ends that way.
float pupil_edge(vec2 way) {
	vec2 on = abs(way) / max(PUPIL * pupil_size * pupil_shape, 0.001);
	float edge = pow(pow(on.x, pupil_points) + pow(on.y, pupil_points), -1.0 / pupil_points);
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
	vec3 own = texture(iris_ramp, vec2(clamp((r - PUPIL) / (IRIS_RIM - PUPIL), 0.0, 1.0), 0.5)).rgb * bright;
	return mix(theirs, own, iris_own) * iris_boost;
}

// The picture's own redness, veins and all, made less or more: by how much less green there is than in its cleanest white.
vec3 white_as(vec3 theirs) {
	const float CLEAN = 0.78; // green there, for each red
	float off = clamp(theirs.g / max(theirs.r, 0.001) / CLEAN, 0.05, 1.0);
	return vec3(theirs.r, theirs.gb * pow(off, redness - 1.0));
}
