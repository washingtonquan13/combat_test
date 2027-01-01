shader_type spatial;
// One eye drawn on a plain ball. Nothing is painted on the ball itself: the white, the iris and the pupil are worked out
// from the direction each point faces, so where the eye looks, how wide the pupil is and the eye colour are all settings.
// Lengths are millimetres from the middle of the ball; x = the body's left, y = up, z = straight ahead.
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D white_picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D iris_picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec2 gaze = vec2(0.0);                       // degrees the eye is turned: to the body's left, up
uniform float pupil : hint_range(0.15, 0.7) = 0.34;  // pupil size as a share of the iris
uniform vec2 pupil_shape = vec2(1.0);                // stretches the pupil sideways and upright: 1, 1 round; 0.25, 2.2 a cat's slit; 2.0, 0.5 a goat's bar
uniform float caustics : hint_range(0.0, 1.0) = 0.0; // light bent by the dome and gathered on the far side of the iris: 0 off, 1 as traced
uniform float ball = 12.92;                          // eyeball radius
uniform float iris_size = 5.9;                       // iris radius
uniform float dome = 7.8;                            // radius of the clear dome over the iris
uniform vec3 ring_colour : source_color = vec3(0.10, 0.085, 0.08);
uniform float iris_strength = 0.7;                   // how vivid the colour is
uniform float iris_light = 0.8;                     // the dome gathers light onto the iris

varying vec3 tint;
varying mat3 eye_space;	// view to eye
varying vec2 landed;	// where the view lands on the iris, in iris radii
varying float iris_share;

#include "res://systems/unit_system/portrait.gdshaderinc"

void vertex() {
	tint = COLOR.rgb;
	POSITION = portrait_clip((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

vec3 facing(vec2 uv) {
	vec2 q = (uv - 0.5) * 2.0 * vec2(1.0, -1.0);
	float r = length(q);
	float a = r * PI * 0.5;
	return vec3(q * (r > 1e-5 ? sin(a) / r : PI * 0.5), cos(a));
}

void fragment() {
	// how the eye sits on screen
	vec3 d = normalize(facing(UV));
	vec3 side = normalize(vec3(1.0, 0.0, 0.0) - d * d.x);
	mat3 own = mat3(side, cross(d, side), d);
	vec3 n_view = normalize(NORMAL);
	vec3 t_view = normalize(TANGENT - n_view * dot(TANGENT, n_view));
	mat3 seen = mat3(t_view, cross(n_view, t_view), n_view);
	vec2 g = radians(gaze);
	mat3 turn = mat3(vec3(cos(g.x), 0.0, -sin(g.x)), vec3(0.0, 1.0, 0.0), vec3(sin(g.x), 0.0, cos(g.x)))
			* mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, cos(g.y), -sin(g.y)), vec3(0.0, sin(g.y), cos(g.y)));
	mat3 to_eye = transpose(turn) * own * transpose(seen);
	d = transpose(turn) * d;

	// the clear dome: a smaller ball that meets the white at the edge of the iris
	float edge = sqrt(ball * ball - iris_size * iris_size);
	float middle = edge - sqrt(dome * dome - iris_size * iris_size);
	float along = d.z * middle;
	vec3 p = d * (along + sqrt(max(along * along + dome * dome - middle * middle, 0.0)));
	float off_axis = d.z > 0.0 ? length(d.xy) * ball : ball;
	float on_dome = 1.0 - smoothstep(iris_size * 0.9, iris_size * 1.12, off_axis);
	p = mix(d * ball, p, on_dome);
	vec3 n = normalize(mix(d, (p - vec3(0.0, 0.0, middle)) / dome, on_dome));

	// bend the view through the dome and see where it lands on the iris
	vec3 ray = refract(-normalize(to_eye * VIEW), n, 1.0 / 1.336);
	vec2 hit = (p + ray * max((edge - 0.2 - p.z) / min(ray.z, -0.15), 0.0)).xy / iris_size;
	float rho = length(hit);
	float hole = min(pupil * rho / max(length(hit / pupil_shape), 1e-4), 0.92);	// the pupil's edge in this direction
	float from_pupil = (rho - hole) / (1.0 - hole);
	vec2 at = rho > 1e-4 ? hit / rho * clamp(0.25 + 0.75 * from_pupil, 0.0, 0.99) : vec2(0.0);
	vec3 iris = texture(iris_picture, 0.5 + 0.5 * at * vec2(1.0, -1.0)).rgb * iris_light;
	iris = mix(vec3(dot(iris, vec3(0.3, 0.6, 0.1))), iris, iris_strength);
	iris *= mix(vec3(1.0), ring_colour, smoothstep(0.72, 0.98, rho) * 0.65);
	iris *= mix(0.45, 1.0, smoothstep(0.0, 0.16, from_pupil));
	iris = mix(vec3(0.004), iris, smoothstep(-0.035, 0.035, from_pupil));

	float angle = acos(clamp(d.z, -1.0, 1.0)) / PI;
	vec2 round_way = d.xy / max(length(d.xy), 1e-5);
	vec3 white = texture(white_picture, 0.5 + angle * round_way * vec2(1.0, -1.0)).rgb;
	white *= mix(0.62, 1.0, smoothstep(0.2, 0.75, d.z));
	white *= mix(vec3(1.0), vec3(1.0, 0.72, 0.66), smoothstep(0.25, 0.85, abs(d.x)));	// redder toward both corners

	float in_iris = 1.0 - smoothstep(iris_size * 0.94, iris_size * 1.07, off_axis);
	ALBEDO = mix(white, iris, in_iris) * tint;
	NORMAL = normalize(transpose(to_eye) * n);
	ROUGHNESS = mix(0.2, 0.15, on_dome);
	SPECULAR = 0.5;
	AO = dot(tint, vec3(0.3333));
	AO_LIGHT_AFFECT = 0.5;
	SSS_STRENGTH = 0.25 * (1.0 - in_iris);
	eye_space = to_eye;
	landed = hit;
	iris_share = in_iris;
}

float schlick(float u) {
	float m = clamp(1.0 - u, 0.0, 1.0);
	return m * m * m * m * m;
}

// Where light from direction l that enters the dome above point s lands on the iris (iris radii).
vec2 lands(vec2 s, vec3 l, float flat_z, float middle) {
	vec3 p = vec3(s * iris_size, 0.0);
	p.z = middle + sqrt(max(dome * dome - dot(p.xy, p.xy), 0.0));
	vec3 ray = refract(-l, vec3(p.xy, p.z - middle) / dome, 1.0 / 1.336);
	return (p.xy + ray.xy * (flat_z - p.z) / min(ray.z, -0.15)) / iris_size;
}

// How strongly a light lights this point of the iris: walks back to where its ray entered the dome, then compares the
// size of a small patch there with the size it lands as. Squeezed patches are the bright caustic.
float gathered(vec2 at, vec3 l) {
	float edge = sqrt(ball * ball - iris_size * iris_size);
	float middle = edge - sqrt(dome * dome - iris_size * iris_size);
	vec2 s = at;
	for (int i = 0; i < 5; i++) {
		s += 0.8 * (at - lands(s, l, edge - 0.2, middle));
		s *= min(1.0, 1.15 / max(length(s), 1e-4));
	}
	vec2 here = lands(s, l, edge - 0.2, middle);
	vec2 dx = (lands(s + vec2(0.02, 0.0), l, edge - 0.2, middle) - here) / 0.02;
	vec2 dy = (lands(s + vec2(0.0, 0.02), l, edge - 0.2, middle) - here) / 0.02;
	float squeeze = 1.0 / max(abs(dx.x * dy.y - dx.y * dy.x), 0.25);
	vec3 n = vec3(s * iris_size, 0.0) / dome;
	n.z = sqrt(max(1.0 - dot(n.xy, n.xy), 0.05));
	float into = max(dot(n, l), 0.0);
	float open = 1.0 - smoothstep(0.88, 1.1, length(s));
	return into / n.z * (1.0 - schlick(into)) * squeeze * open;
}

// The engine's own Burley and GGX, written out because a light() replaces them, plus the caustic.
void light() {
	float nl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float nv = max(dot(NORMAL, VIEW), 1e-4);
	vec3 h = normalize(VIEW + LIGHT);
	float nh = clamp(dot(NORMAL, h), 0.0, 1.0);
	float lh = clamp(dot(LIGHT, h), 0.0, 1.0);
	float bend = 2.0 * lh * lh * ROUGHNESS - 0.5;
	float lit = nl * (1.0 + bend * schlick(nv)) * (1.0 + bend * schlick(nl));
	if (caustics * iris_share > 0.0) {
		lit = mix(lit, gathered(landed, normalize(eye_space * LIGHT)), caustics * iris_share);
	}
	DIFFUSE_LIGHT += lit / PI * LIGHT_COLOR * ATTENUATION;

	float a = ROUGHNESS * ROUGHNESS;
	float k = 1.0 + (a * a - 1.0) * nh * nh;
	float spread = a * a / (PI * k * k);
	float hidden = 0.5 / mix(2.0 * nl * nv, nl + nv, a);
	float shine = 0.04 + (1.0 - 0.04) * schlick(lh);	// SPECULAR stays 0.5
	SPECULAR_LIGHT += nl * spread * hidden * shine * LIGHT_COLOR * ATTENUATION * SPECULAR_AMOUNT;
}
