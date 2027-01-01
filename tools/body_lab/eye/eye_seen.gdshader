shader_type spatial;
render_mode blend_add, depth_draw_never, specular_disabled;
// What is seen through the glass of "Sclera_Cornea": the line of sight is bent once, by 1.376, and followed to the iris, the pupil or
// the white's far inside, which are shaded here. Nothing is taken from the screen. "Iris": its picture, gamma 0.9, its relief,
// roughness 1, 1.376. "Pupil": plain 0.002, a cup behind the iris. Both pieces are turned round the axis, so a table of rings holds them.
#include "res://systems/unit_system/portrait.gdshaderinc"
#include "eye_dome.gdshaderinc"
#include "eye_look.gdshaderinc"
#include "eye_past_lids.gdshaderinc"
#include "eye_off_skin.gdshaderinc"
uniform sampler2D iris_colour : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D iris_relief : hint_normal, filter_linear_mipmap;
uniform int steps = 24;
uniform int rings = 6;
uniform int ways = 32;
uniform int parts = 12; // places on the lamp's disc
uniform float lamp_wide = 0.1745; // a lamp's radius as seen from here, in radians: Godot does not tell a shader
// the iris, ring by ring: how far out, its height, how far out in the picture, the way it leans
const vec3 RING[7] = vec3[](vec3(0.1745, 0.7682, 0.1168), vec3(0.3235, 0.7837, 0.2338), vec3(0.4720, 0.7983, 0.3520), vec3(0.5050, 0.8067, 0.4109), vec3(0.5280, 0.8235, 0.4429), vec3(0.5580, 0.8014, 0.4671), vec3(0.5855, 0.7792, 0.4913));
const float LEAN[7] = float[](-0.817, -0.101, -0.180, -0.452, 0.042, 0.660, 0.658);
const float EVEN_SHINE = 0.0089; // what Godot makes of a wholly rough 1.376 in light from all round
varying vec3 on_ball;
varying vec3 ball_normal;
varying vec3 found; // where the line of sight ends
varying vec3 facing_out; // and the way the thing there faces
varying vec3 along_u;
varying vec3 colour;
varying vec2 place;
varying vec2 across;
varying vec2 down;
varying vec3 seen_from;
varying float glass_lets; // of light from all round
varying vec3 uneven; // the light from all round by colour: Godot takes one number, so the rest goes by ALBEDO and light() takes it out

void vertex() {
	on_ball = VERTEX;
	ball_normal = NORMAL;
	POSITION = portrait_clip((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

vec4 ring_at(float out_by) { // height, place in the picture, lean
	vec3 a = RING[0];
	float lean = LEAN[0];
	if (out_by <= a.x) {
		return vec4(a.y, a.z * out_by / a.x, sin(lean), cos(lean));
	}
	for (int i = 1; i <= rings; i++) {
		vec3 b = RING[i];
		if (out_by < b.x || i == rings) {
			float k = clamp((out_by - a.x) / (b.x - a.x), 0.0, 1.0);
			return vec4(mix(a.yz, b.yz, k), mix(vec2(sin(lean), cos(lean)), vec2(sin(LEAN[i]), cos(LEAN[i])), k));
		}
		a = b;
		lean = LEAN[i];
	}
	return vec4(0.0);
}

// Of even light from all around, the share that gets to this point past the glass and the face; in y, what the glass alone would let by.
vec2 from_all_round(vec3 at, vec3 normal) {
	vec3 a = normalize(cross(normal, abs(normal.x) < 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0)));
	vec3 b = cross(normal, a);
	vec2 sum = vec2(0.0);
	for (int i = 0; i < ways; i++) {
		float u = (float(i) + 0.5) / float(ways);
		float turn = float(i) * 2.39996;
		vec3 way = (a * cos(turn) + b * sin(turn)) * sqrt(u) + normal * sqrt(1.0 - u);
		if (way.z <= 0.0) {
			continue;
		}
		vec3 met = dome_met(at, way);
		vec3 n = dome_normal(met);
		vec3 out_way = refract(way, -n, GLASS);
		if (dot(out_way, out_way) > 0.0) {
			float much = clear_at(met) * let_through(dot(out_way, n), dot(way, n));
			sum += much * vec2(past_lids(met, out_way, 0.15), 1.0); // each way stands for a bundle about this wide
		}
	}
	return sum / float(ways);
}

bool reached(vec3 at, vec2 middle) {
	float r = length(at.xy - middle);
	return r < RING[6].x ? at.z < ring_at(as_theirs(r, pupil_edge((at.xy - middle) / max(r, 1e-5)))).x : (r > 0.72 || at.z > dome_at(length(at.xy)).x || at.z < 0.5);
}

void fragment() {
	mat3 to_own = transpose(mat3(normalize(MODEL_MATRIX[0].xyz), normalize(MODEL_MATRIX[1].xyz), normalize(MODEL_MATRIX[2].xyz))) * mat3(INV_VIEW_MATRIX);
	float clear = 1.0 - texture(white_colour, UV).a;
	vec3 look = -normalize(to_own * VIEW);
	vec3 n = normalize(ball_normal);
	float facing = clamp(-dot(look, n), 0.0, 1.0);
	vec3 way = refract(look, n, 1.0 / GLASS);
	vec2 middle = vec2(0.0024 * side, -0.0006);
	float near = 0.03;
	float far = near;
	for (int i = 1; i <= steps; i++) {
		far = 0.03 + 1.1 * float(i) / float(steps);
		if (reached(on_ball + way * far, middle)) {
			break;
		}
		near = far;
	}
	for (int i = 0; i < halvings; i++) {
		float half_way = 0.5 * (near + far);
		if (reached(on_ball + way * half_way, middle)) {
			far = half_way;
		} else {
			near = half_way;
		}
	}
	found = on_ball + way * far;
	seen_from = -way;
	vec2 out_way = found.xy - middle;
	float r = length(out_way);
	out_way /= max(r, 1e-5);
	float edge = pupil_edge(out_way);
	float theirs = as_theirs(r, edge);
	vec4 ring = ring_at(theirs);
	place = vec2(side > 0.0 ? 0.5008 : 0.4992, 0.5) + mat2(vec2(cos(iris_turn), sin(iris_turn)), vec2(-sin(iris_turn), cos(iris_turn))) * vec2(-side * out_way.x, -out_way.y) * ring.y;
	across = dFdx(place);
	down = dFdy(place);
	facing_out = normalize(vec3(out_way * ring.z, ring.w));
	vec3 picture_u = vec3(-side * cos(iris_turn), sin(iris_turn), 0.0); // the picture's own way across
	along_u = normalize(picture_u - facing_out * dot(picture_u, facing_out));
	colour = pow(textureGrad(iris_colour, place, across, down).rgb, vec3(0.9));
	colour = iris_as(colour, theirs);
	float shiny = EVEN_SHINE;
	float soft = max(fwidth(r), 1e-4);
	float pupil = clamp((edge - r) / soft + 0.5, 0.0, 1.0);
	float wall = r > RING[6].x ? 1.0 : 0.0;
	if (wall > 0.5) { // past the iris: the white from within
		vec3 from_middle = normalize(found);
		vec2 flat_way = from_middle.xy / max(length(from_middle.xy), 1e-5) * acos(clamp(from_middle.z, -1.0, 1.0)) / PI * 0.8046;
		vec4 white = textureLod(white_colour, vec2(0.5036 - side * flat_way.x, 0.5019 + flat_way.y), 0.0);
		colour = pow(white.rgb, vec3(0.6)) * white_tint * white.a;
		facing_out = -from_middle;
		shiny = 0.0;
	}
	colour = mix(colour, vec3(0.002), pupil);
	shiny *= 1.0 - pupil;
	float let_by = clear * (1.0 - 0.025 - 0.975 * pow(1.0 - facing, 5.0));
	ALBEDO = (colour + shiny) * let_by;
	EMISSION = colour * glow * let_by * (1.0 - pupil) * (1.0 - wall);
	vec2 comes = let_by > 0.001 ? from_all_round(found, facing_out) : vec2(0.0);
	vec3 open = with_skin(comes.x / max(comes.y, 1e-4));
	uneven = open / max(open.g, 0.001);
	ALBEDO *= uneven;
	glass_lets = comes.y;
	AO = comes.y * open.g;
	AO_LIGHT_AFFECT = 0.0;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	along_u *= 1.0 - wall; // no relief there
	LIGHT_VERTEX = VERTEX + (VIEW_MATRIX * vec4(MODEL_MATRIX[2].xyz, 0.0)).xyz * 3.0; // out in front of the face: the face's own shadow is light()'s to say
}

void light() {
	mat3 to_ball = transpose(mat3(normalize(MODEL_MATRIX[0].xyz), normalize(MODEL_MATRIX[1].xyz), normalize(MODEL_MATRIX[2].xyz))) * mat3(INV_VIEW_MATRIX);
	vec3 lamp = normalize(to_ball * LIGHT);
	vec3 a = normalize(cross(lamp, abs(lamp.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	vec3 b = cross(lamp, a);
	vec3 mid = from_lamp(found, lamp);
	vec3 in_a = normalize(cross(mid, abs(mid.x) < 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0)));
	vec3 in_b = cross(mid, in_a);
	vec3 over_a = (led_out(found, normalize(mid + in_a * 0.05)) - led_out(found, normalize(mid - in_a * 0.05))) / 0.1;
	vec3 over_b = (led_out(found, normalize(mid + in_b * 0.05)) - led_out(found, normalize(mid - in_b * 0.05))) / 0.1;
	bool rough = dot(along_u, along_u) > 0.5;
	vec3 along_v = cross(facing_out, along_u) * -side;
	float lit = 0.0;
	vec3 middle = vec3(0.0);
	for (int i = 0; i < parts; i++) { // the lamp is a disc: twelve places on it
		float out_by = sin(lamp_wide) * sqrt((float(i) + 0.5) / float(parts));
		vec3 off = (a * cos(float(i) * 2.39996) + b * sin(float(i) * 2.39996)) * out_by;
		vec3 came_in;
		vec4 come = from_part(found, mid, in_a, in_b, over_a, over_b, off, came_in);
		come.w *= come.w > 0.0 ? past_lids(came_in, normalize(lamp + off), 0.25 * lamp_wide) : 0.0; // each place a quarter as wide
		float facing = max(dot(facing_out, come.xyz), 0.0);
		if (rough) { // Blender reads the relief at its full steepness, and averages the light, not the relief
			vec3 flat_way = vec3(dot(along_u, come.xyz), dot(along_v, come.xyz), dot(facing_out, come.xyz));
			facing = 0.0;
			for (int k = 0; k < 4; k++) {
				vec2 off = (vec2(float((i + k * 5) % 4), float((i / 4 + k) % 4)) + 0.5) / 4.0 - 0.5;
				vec3 n;
				n.xy = textureLod(iris_relief, place + across * off.x + down * off.y, 0.0).xy * 2.0 - 1.0;
				n.z = sqrt(max(1.0 - dot(n.xy, n.xy), 0.0));
				facing += max(dot(n, flat_way), 0.0) / 4.0;
			}
		}
		lit += come.w * facing / float(parts);
		middle += come.xyz * (come.w * facing + 1e-6);
	}
	vec3 light = LIGHT_COLOR * ATTENUATION * lit / PI;
	vec3 way = normalize(middle);
	float grow = pow(1.0 - max(dot(way, normalize(way + seen_from)), 0.0), 5.0);
	float shine = rough ? 0.5 / max(max(dot(facing_out, way), 0.0) + max(dot(facing_out, seen_from), 1e-4), 0.05) * (0.025 + 0.975 * grow) : 0.0;
	// and what the lids throw in through the glass
	light += LIGHT_COLOR * ATTENUATION * off_skin(found, lamp) * glass_lets / PI;
	DIFFUSE_LIGHT += light * (colour + shine) / (colour + (rough ? EVEN_SHINE : 0.0) + 1e-5) / max(uneven, 0.001);
}
