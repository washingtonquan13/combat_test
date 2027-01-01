shader_type spatial;
render_mode blend_add, depth_draw_never, specular_disabled;
// The light that goes into Vitruvian's white and comes out again near by: the "Random Walk (Skin)" subsurface of "Sclera_Cornea",
// weight 1, radius (0.1, 0.2, 0.3) x 0.01 m, worked out live for every lamp. Blender follows single paths; this adds up where they
// come out on average, by Christensen and Burley's formula. The shine and the glass are eye_white.gdshader's.
#include "eye_white_body.gdshaderinc"
uniform int rings = 8;
uniform int turns = 8;
const vec3 DISTANCE = vec3(0.001, 0.002, 0.003); // metres: red, green, blue
// how far out an eighth of the light each comes out, in units of distance / shape
const float OUT[8] = float[](0.1305, 0.4299, 0.7976, 1.2651, 1.8883, 2.7792, 4.2184, 7.4616);
varying vec3 spread; // those units, as an angle on the ball

// Blender's bssrdf_setup_radius() for skin: the distance that gives this spread in a white of this colour, worked out once for every
// shade by vitruvian_eye.gd
uniform sampler2D skin_distance : filter_linear, repeat_disable;
vec3 distance_for(vec3 colour) {
	vec3 at = (colour * 1023.0 + 0.5) / 1024.0;
	return DISTANCE * vec3(textureLod(skin_distance, vec2(at.r, 0.5), 0.0).r, textureLod(skin_distance, vec2(at.g, 0.5), 0.0).r, textureLod(skin_distance, vec2(at.b, 0.5), 0.0).r);
}

// How much of the light meets the iris instead of coming out of the white: the formula's share over the iris' own disc, as far from
// here as the iris piece lies.
vec3 past(float far) { // what comes out farther away than this
	return 0.25 * exp(-far / spread) + 0.75 * exp(-far / (3.0 * spread));
}

vec3 lost_to_iris(vec3 at) {
	if (at.z < 0.0) {
		return vec3(0.0);
	}
	const float RIM_OUT = 0.59;
	float r = length(at.xy);
	float iris = r < 0.464 ? mix(0.768, 0.798, clamp((r - 0.178) / 0.286, 0.0, 1.0)) : (r < 0.527 ? mix(0.798, 0.823, (r - 0.464) / 0.063) : mix(0.823, 0.779, min((r - 0.527) / 0.063, 1.0)));
	float deep = at.z - iris;
	float nearest = length(vec2(max(r - RIM_OUT, 0.0), deep));
	if (nearest > 24.0 * max(spread.r, max(spread.g, spread.b))) { // less than a thousandth gets there
		return vec3(0.0);
	}
	vec3 lost = vec3(0.0);
	for (int i = 0; i < 24; i++) {
		float turn = (float(i) + 0.5) / 24.0 * PI;
		float middle = -r * cos(turn);
		float aside = r * sin(turn);
		float half_wide = RIM_OUT * RIM_OUT - aside * aside;
		if (half_wide > 0.0 && middle + sqrt(half_wide) > 0.0) {
			float begins = max(middle - sqrt(half_wide), 0.0);
			float ends = middle + sqrt(half_wide);
			lost += past(sqrt(begins * begins + deep * deep)) - past(sqrt(ends * ends + deep * deep));
		}
	}
	return lost / 24.0;
}

void fragment() {
	vec4 white = eye_white(UV);
	if (white.a <= 0.0) { // clear glass
		discard;
	}
	vec3 a = clamp(white.rgb, 0.0, 1.0);
	spread = distance_for(a) / (1.9 - a + 3.5 * (a - 0.8) * (a - 0.8)) / length(MODEL_MATRIX[0].xyz);
	vec3 kept = 1.0 - lost_to_iris(on_ball);
	ALBEDO = pow(a, vec3(0.84)) * kept * white.a; // what Blender's walk gives back in all, within a hundredth
	if (lid_light > 0.0) { // by the pixel: the corners lie too far apart for it
		ALBEDO *= lids_leave(normalize(on_ball), lid_light);
	}
	EMISSION = ALBEDO * white_glow;
	NORMAL_MAP = texture(white_relief, UV).xyz;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	// what came in near by, each place by its own share of the lamp
	float up = dot(NORMAL, LIGHT);
	float along = sqrt(max(1.0 - up * up, 0.0));
	vec3 lit = vec3(0.0);
	for (int i = 0; i < rings; i++) {
		vec3 far = spread * OUT[i];
		for (int k = 0; k < turns; k++) {
			float turn = (float(k) + 0.25 + 0.5 * float(i % 2)) / float(turns) * TAU;
			lit += max(cos(far) * up + sin(far) * along * cos(turn), vec3(0.0));
		}
	}
	DIFFUSE_LIGHT += lit / float(rings * turns) * ATTENUATION * LIGHT_COLOR / PI;
}
