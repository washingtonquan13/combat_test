shader_type spatial;
render_mode blend_add, depth_draw_never, specular_disabled;
// The light that goes into Vitruvian's white and comes out again near by: the "Random Walk (Skin)" subsurface of "Sclera_Cornea",
// weight 1, radius (0.1, 0.2, 0.3) x 0.01 m, worked out live for every lamp. Blender follows single paths; this adds up where they
// come out on average, by Christensen and Burley's formula. The shine and the glass are eye_white.gdshader's.
#include "eye_white_body.gdshaderinc"
#include "eye_past_lids.gdshaderinc"
#include "eye_off_skin.gdshaderinc"
uniform int rings = 8;
uniform int turns = 8;
uniform float lamp_wide = 0.1745; // a lamp's radius as seen from here, in radians: Godot does not tell a shader
const vec3 DISTANCE = vec3(0.001, 0.002, 0.003); // metres: red, green, blue
// how far out an eighth of the light each comes out, in units of distance / shape
const float OUT[8] = float[](0.1305, 0.4299, 0.7976, 1.2651, 1.8883, 2.7792, 4.2184, 7.4616);
varying vec3 spread; // those units, as an angle on the ball
varying vec3 uneven; // how unlike green the light from all round is

// The light from all round that comes out here went in near by, where the lids may leave more or less of it: the same spread.
vec3 from_all_round(vec3 at) {
	vec3 a = normalize(cross(at, vec3(0.0, 1.0, 0.0)));
	vec3 b = cross(at, a);
	vec3 lit = vec3(0.0);
	float here = sheet_under(round_to_map(at));
	for (int i = 0; i < 8; i++) {
		vec3 far = spread * OUT[i];
		for (int k = 0; k < 8; k++) {
			float turn = (float(k) + 0.5 * float(i % 2)) / 8.0 * TAU;
			vec3 way = a * cos(turn) + b * sin(turn);
			for (int c = 0; c < 3; c++) {
				vec2 map = round_to_map(at * cos(far[c]) + way * sin(far[c]));
				lit[c] += with_skin(textureLod(around, map, 0.0).a)[c] * (1.0 - abs(here - sheet_under(map)));
			}
		}
	}
	return lit / 64.0;
}

// Blender's bssrdf_setup_radius() for skin: the distance that gives this spread in a white of this colour
vec3 skin_distance(vec3 colour) {
	float inv = 1.0 / 1.4;
	float f = inv * (-1.440 * inv + 0.710) + 0.668 + 0.0636 * 1.4;
	float a = (4.0 / 3.0) * (1.0 + f) / (1.0 - f);
	vec3 low = vec3(0.0);
	vec3 high = vec3(1.0);
	vec3 mid;
	for (int i = 0; i < 12; i++) {
		mid = 0.5 * (low + high);
		vec3 s = sqrt(3.0 * (1.0 - mid));
		vec3 under = step(0.5 * mid * (1.0 + exp(-a * s)) * exp(-s), colour);
		low = mix(low, mid, under);
		high = mix(mid, high, under);
	}
	return DISTANCE * sqrt(3.0 * (1.0 - mid));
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
	vec3 a = clamp(white.rgb, 0.0, 1.0);
	spread = skin_distance(a) / (1.9 - a + 3.5 * (a - 0.8) * (a - 0.8)) / length(MODEL_MATRIX[0].xyz);
	vec3 kept = 1.0 - lost_to_iris(on_ball);
	ALBEDO = pow(a, vec3(0.84)) * kept * white.a; // what Blender's walk gives back in all, within a hundredth
	vec3 open = from_all_round(normalize(on_ball));
	AO = open.g; // Godot takes one number here: the other colours go by the white, and light() takes them out again
	uneven = max(open, 0.001) / max(open.g, 0.001);
	ALBEDO *= uneven;
	AO_LIGHT_AFFECT = 0.0;
	NORMAL_MAP = texture(white_relief, UV).xyz;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	LIGHT_VERTEX = VERTEX + (VIEW_MATRIX * vec4(MODEL_MATRIX[2].xyz, 0.0)).xyz * 3.0; // out in front of the face: the face's own shadow is light()'s to say
}

void light() {
	// what came in near by, each place by its own share of the lamp
	mat3 to_ball = transpose(mat3(normalize(MODEL_MATRIX[0].xyz), normalize(MODEL_MATRIX[1].xyz), normalize(MODEL_MATRIX[2].xyz))) * mat3(INV_VIEW_MATRIX);
	vec3 lamp = normalize(to_ball * LIGHT);
	vec3 at = normalize(on_ball);
	vec3 towards = normalize(lamp - at * dot(lamp, at) + vec3(1e-5, 0.0, 0.0));
	vec3 aside = cross(at, towards);
	float up = dot(NORMAL, LIGHT);
	float along = sqrt(max(1.0 - up * up, 0.0));
	vec3 lit = vec3(0.0);
	float here = sheet_under(round_to_map(at));
	vec3 thrown = off_skin(at, lamp);
	for (int i = 0; i < rings; i++) {
		vec3 far = spread * OUT[i];
		for (int k = 0; k < turns; k++) {
			float turn = (float(k) + 0.25 + 0.5 * float(i % 2)) / float(turns) * TAU;
			vec3 way = towards * cos(turn) + aside * sin(turn);
			vec3 enters = max(cos(far) * up + sin(far) * along * cos(turn), vec3(0.0));
			for (int c = 0; c < 3; c++) {
				vec3 place = at * cos(far[c]) + way * sin(far[c]);
				vec2 map = round_to_map(place);
				lit[c] += (enters[c] * past_lids(place, lamp, lamp_wide) + thrown[c]) * (1.0 - abs(here - sheet_under(map)));
			}
		}
	}
	DIFFUSE_LIGHT += lit / float(rings * turns) / uneven * ATTENUATION * LIGHT_COLOR / PI;
}
