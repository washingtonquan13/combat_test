// The clear front of Vitruvian's eye as light meets it on its way in: its height and its slope, read off the white-and-cornea piece
// (its points and its smooth normals), in radii of the ball, +z ahead. Glass of 1.376, and the picture's alpha where the white is solid.
uniform sampler2D white_colour : source_color, filter_linear_mipmap;
uniform float side = 1.0; // +1 her left eye, -1 the right: its picture lies the other way round
uniform int halvings = 12; // not a constant: the driver would write every loop out in full, and compile for minutes
const float GLASS = 1.376;
const float EVERY = 0.06; // out from the middle
const float HEIGHT[13] = float[](1.1045, 1.0949, 1.0846, 1.0613, 1.0360, 1.0040, 0.9732, 0.9396, 0.9038, 0.8613, 0.8170, 0.7668, 0.7087);
const float SLOPE[13] = float[](0.0000, 0.1278, 0.2582, 0.3796, 0.4507, 0.5143, 0.5283, 0.5556, 0.6548, 0.7411, 0.7894, 0.9235, 1.0829);

vec2 dome_at(float out_by) { // height, slope
	float k = clamp(out_by / EVERY, 0.0, 11.999);
	int i = int(k);
	return mix(vec2(HEIGHT[i], SLOPE[i]), vec2(HEIGHT[i + 1], SLOPE[i + 1]), k - float(i));
}

vec3 dome_met(vec3 from, vec3 way) {
	float near = 0.0;
	float far = 1.5;
	for (int i = 0; i < halvings; i++) {
		float half_way = 0.5 * (near + far);
		vec3 at = from + way * half_way;
		if (at.z < dome_at(length(at.xy)).x && length(at.xy) < 0.72) {
			near = half_way;
		} else {
			far = half_way;
		}
	}
	return from + way * far;
}

vec3 dome_normal(vec3 at) {
	float r = max(length(at.xy), 1e-5);
	return normalize(vec3(at.xy / r * dome_at(r).y, 1.0));
}

// what the glass lets through, by the angles on its two sides
float let_through(float outside, float inside) {
	float s = (outside - GLASS * inside) / (outside + GLASS * inside);
	float p = (inside - GLASS * outside) / (inside + GLASS * outside);
	return 1.0 - 0.5 * (s * s + p * p);
}

// how clear the picture is there
float clear_at(vec3 at) {
	vec3 way = normalize(at);
	vec2 flat_way = way.xy / max(length(way.xy), 1e-5) * acos(clamp(way.z, -1.0, 1.0)) / PI * 0.8046;
	return 1.0 - textureLod(white_colour, vec2(0.5036 - side * flat_way.x, 0.5019 + flat_way.y), 0.0).a;
}

// from a point inside, along `way`: where that leads outside (nothing if the glass throws it back)
vec3 led_out(vec3 from, vec3 way) {
	return refract(way, -dome_normal(dome_met(from, way)), GLASS);
}

// The way the light of a lamp comes from inside, where `lamp` points to its middle.
vec3 from_lamp(vec3 at, vec3 lamp) {
	vec3 met = vec3(at.xy, 1.0);
	vec3 way = vec3(0.0, 0.0, 1.0);
	vec3 n = way;
	for (int i = 0; i < 6; i++) {
		n = dome_normal(met);
		if (dot(n, lamp) <= 0.0) { // its light only grazes here
			n = normalize(n - lamp * (dot(n, lamp) - 0.01));
		}
		way = -refract(-lamp, n, 1.0 / GLASS);
		met = dome_met(at, way);
	}
	return way;
}

// One place on that lamp, `off` from its middle: found from the middle's way by how the dome turns ways nearby.
vec4 from_part(vec3 at, vec3 way, vec3 a, vec3 b, vec3 over_a, vec3 over_b, vec3 off, out vec3 came_in) {
	came_in = vec3(0.0, 0.0, 1.0);
	vec3 over = cross(over_a, over_b);
	float much = max(dot(over, over), 0.04);
	vec2 turned = vec2(dot(cross(off, over_b), over), dot(cross(over_a, off), over)) / much;
	vec3 inside = normalize(way + a * turned.x + b * turned.y);
	vec3 met = dome_met(at, inside);
	vec3 n = dome_normal(met);
	vec3 outside = refract(inside, -n, GLASS);
	if (dot(outside, outside) == 0.0 || length(met.xy) > 0.7) {
		return vec4(inside, 0.0);
	}
	came_in = met;
	return vec4(inside, clear_at(met) * let_through(dot(outside, n), dot(inside, n)) / sqrt(much));
}
