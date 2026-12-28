shader_type spatial;
// A beard of single hairs (tools/body_lab/beard/groom.py), each a ribbon that turns to the eye.
// A corner is a place in the face picture and a height over the skin: the head's own pictures (field.py) say where that is, and how its face
// shapes carry it. From afar hairs are left out and the rest drawn wider, so the beard stays as dense and no hair is thinner than can be drawn.
// CUSTOM0: xy place in the picture, z height mm, w how far it goes with the skin under it instead of its root's. CUSTOM1: x half its width, mm,
// and side, y its rank, z root to tip, w how deep in the beard, mm. UV: its root. NORMAL: root to tip. COLOR: tone, chance, density, width / 0.25 mm.
render_mode cull_disabled, skip_vertex_transform;

uniform sampler2D field_place : filter_linear, repeat_disable;
uniform sampler2D field_out : filter_linear, repeat_disable;
uniform sampler2DArray field_moves : filter_linear, repeat_disable;
uniform int move_count = 0; // the face shapes that are on now, set by who moves the face
uniform int move_layer[24];
uniform float move_much[24];
uniform vec4 window = vec4(0.14, 0.28, 0.72, 0.68);

uniform float least_pixels = 0.4; // measured: wider shimmers more, thinner gains nothing at 4x MSAA
uniform float width = 1.0;
uniform float share = 1.0; // of the hairs
uniform vec3 tint : source_color = vec3(0.2, 0.14, 0.104);
uniform vec3 other : source_color = vec3(0.36, 0.2, 0.115);
uniform float differs = 0.75; // light and dark hairs
uniform float shine = 0.35;
uniform float roughness = 0.36;
uniform float glow = 0.3;
uniform float bounce = 1.1;
uniform float room = 1.2;
uniform float dense = 0.19; // light lost a millimetre of beard
uniform float floor_light = 0.36; // what still comes to the lowest hairs
uniform float far_from = 1.0; // hairs this much thinner than can be drawn begin to share one shade and one shine, or they glitter
uniform float far_to = 2.6;
uniform float calm = 0.3;
uniform float shadow_out = 0.004;

varying vec3 v_way;
varying vec3 v_out;
varying vec3 v_colour;
varying float v_deep;
varying float v_across;
varying float v_differs;
varying float v_far;

void vertex() {
	vec2 p = (CUSTOM0.xy - window.xy) / window.zw;
	vec3 out_ = normalize(textureLod(field_out, p, 0.0).xyz);
	vec3 at = textureLod(field_place, p, 0.0).xyz + out_ * CUSTOM0.z;
	vec2 carried = (mix(UV, CUSTOM0.xy, CUSTOM0.w) - window.xy) / window.zw;
	for (int i = 0; i < move_count; i++) {
		at += textureLod(field_moves, vec3(carried, float(move_layer[i])), 0.0).xyz * move_much[i];
	}
	vec3 eye_at = (MODELVIEW_MATRIX * vec4(at * 0.001, 1.0)).xyz;
	vec3 way = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	bool flat_view = PROJECTION_MATRIX[3][3] > 0.5;
	vec3 to_eye = flat_view ? vec3(0.0, 0.0, 1.0) : normalize(-eye_at);
	float pixel = 2000.0 * (flat_view ? 1.0 : -eye_at.z) / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y); // mm
	float own = COLOR.a * 0.25 * width;
	float wider = max(1.0, least_pixels * pixel / own);
	float stays = clamp((share / wider - CUSTOM1.y) * 12.0 + 0.5, 0.0, 1.0) ;
	vec3 side = normalize(cross(to_eye, way));
	eye_at += side * CUSTOM1.x * 0.001 * width * wider * stays;
	VERTEX = eye_at;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(out_, 0.0)).xyz);
	v_out = NORMAL;
	v_way = way;
	v_across = sign(CUSTOM1.x);
	v_deep = CUSTOM1.w;
	v_far = smoothstep(far_from, far_to, wider);
	v_differs = (COLOR.r - 0.5) * 2.0;
	vec3 c = mix(tint, other, smoothstep(0.35, 1.0, COLOR.g) * 0.8);
	v_colour = clamp(c * exp(v_differs * differs * 1.6 * (1.0 - v_far * calm)) * mix(0.8, 1.15, CUSTOM1.z), 0.002, 0.95);
}

// With MSAA a pixel's middle may lie outside a ribbon this thin, and what is handed over is then guessed beyond its ends: a colour under nought,
// divided by its own brightness, came out as a blinding spot.
vec3 colour_of(vec3 c) { return clamp(c, 0.002, 0.95); }
float depth_of(float d) { return max(d, 0.0); }

void fragment() {
	vec3 t = normalize(v_way);
	vec3 n = normalize(v_out - t * dot(v_out, t) * 0.7);
	NORMAL = normalize(n + cross(t, n) * v_across * 0.35);
	ALBEDO = min(colour_of(v_colour) * room, vec3(0.9));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	AO = mix(floor_light, 1.0, exp(-depth_of(v_deep) * dense * 0.45));
	AO_LIGHT_AFFECT = 0.0;
	LIGHT_VERTEX = VERTEX + v_out * (shadow_out + depth_of(v_deep) * 0.001);
}

float bell(float x, float w) {
	return exp(-0.5 * x * x / (w * w)) / (w * 2.5066);
}

// The three ways light leaves a hair and the stand-in for light handed from hair to hair, as in hair_sheets_v2.gdshaderinc (after Karis 2016).
void light() {
	vec3 t = normalize(v_way);
	vec3 out_ = normalize(v_out);
	float up = dot(out_, LIGHT);
	float passed = depth_of(v_deep) / max(up, 0.3); // mm of beard between here and the lamp
	float shadow = mix(floor_light * 0.6, 1.0, exp(-passed * dense)) * smoothstep(-0.45, 0.25, up);
	float tl = dot(t, LIGHT);
	float tv = dot(t, VIEW);
	float half_theta = cos(0.5 * abs(asin(clamp(tv, -1.0, 1.0)) - asin(clamp(tl, -1.0, 1.0))));
	vec3 lp = LIGHT - tl * t;
	vec3 vp = VIEW - tv * t;
	float cos_phi = dot(lp, vp) / sqrt(dot(lp, lp) * dot(vp, vp) + 1e-4);
	float cos_half = sqrt(clamp(0.5 + 0.5 * cos_phi, 0.0, 1.0));
	float a = 0.035 + v_differs * 0.06 * (1.0 - v_far);
	float rough = roughness * exp(v_differs * 0.25);
	float b = rough * rough + 0.08 * v_far;
	float across = tl + tv;
	vec3 c = colour_of(v_colour);
	float f = 0.0466 + 0.9534 * pow(1.0 - sqrt(clamp(0.5 + 0.5 * dot(VIEW, LIGHT), 0.0, 1.0)), 5.0);
	vec3 lobes = vec3((bell(across + 2.0 * a, b * 0.5 + 0.04) * 0.11 + bell(across + 0.07, b * 0.5 + 0.2) * 0.045 * exp(v_differs * 3.0 * (1.0 - v_far))) * cos_half * f * shine);
	float thin = 1.0 / (1.19 / half_theta + 0.36 * half_theta);
	float h = cos_half * (1.0 + thin * (0.6 - 0.8 * cos_phi));
	float ft = 1.0 - (0.0466 + 0.9534 * pow(1.0 - clamp(half_theta * sqrt(clamp(1.0 - h * h, 0.0, 1.0)), 0.0, 1.0), 5.0));
	lobes += bell(across - a, b * 0.5 + 0.05) * exp(-3.65 * cos_phi - 3.98) * ft * ft * pow(c, vec3(0.5 * sqrt(max(1.0 - h * h * thin * thin, 0.0)) / half_theta)) * glow;
	float fi = 1.0 - (0.0466 + 0.9534 * pow(1.0 - half_theta * 0.5, 5.0));
	lobes += bell(across - 4.0 * a, b * 2.0) * exp(17.0 * cos_phi - 16.78) * fi * fi * (1.0 - fi) * pow(c, vec3(0.8 / half_theta)) * shine;
	vec3 fake = normalize(mix(normalize(VIEW - t * tv), NORMAL, 0.75));
	float wrap = clamp((dot(fake, LIGHT) + 0.6) / 1.6, 0.0, 1.0) * 0.5;
	float lum = dot(c, vec3(0.3, 0.59, 0.11));
	float dark = pow(min(lum / 0.03, 1.0), 0.48);
	vec3 many = dark * 1.3 * pow(lum, 0.64) * (wrap / PI) * pow(c / lum, vec3(mix(1.25, 0.95, shadow))) * bounce;
	SPECULAR_LIGHT += (lobes + many) * shadow * LIGHT_COLOR * ATTENUATION;
}
