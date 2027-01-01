// Twists and braids, with the hair lying round them: the pictures of hair_sheets.gdshaderinc, the light of hair_sheets_v2.gdshaderinc, and
// kept out of the skin a whole twist at a time, so that it stays round. Made ready by reports/body_lab/cast/hair/m1_v2/scripts/ropes.py.
// NORMAL: out of the twist. TANGENT: root to tip. COLOR.r: lighter or darker, 0.5 = as it is. COLOR.a: how deep it lies, 1 = on top.
// CUSTOM0: how much hair lies towards any light, blocked = 1 / (1 + exp(-(a + b.L))), L in the corner's own frame (along, out, across).
// CUSTOM1: xyz from here to the middle of the twist, along NORMAL, TANGENT and across, which bend with the bones; w how far that middle is
// from the skin at rest, metres, 9 = does not hang.

uniform sampler2D colour_picture : repeat_disable, filter_linear_mipmap_anisotropic; // r shade, g strand number, a cover
uniform sampler2D normal_picture : hint_normal, repeat_disable, filter_linear_mipmap_anisotropic;
uniform vec3 tint : source_color = vec3(0.082, 0.070, 0.066);
uniform float strand_contrast : hint_range(0.0, 1.0) = 0.8;
uniform float cut : hint_range(0.0, 1.0) = 0.35;
uniform float roughness : hint_range(0.1, 1.0) = 0.5;
uniform float shine : hint_range(0.0, 2.0) = 0.22;
uniform float glow : hint_range(0.0, 2.0) = 0.25; // light coming through from behind
uniform float bounce : hint_range(0.0, 3.0) = 0.8; // light handed from hair to hair
uniform float room : hint_range(0.0, 3.0) = 1.0; // the same for the light of the room
uniform float shadow_strength : hint_range(0.0, 3.0) = 1.0;
uniform float shadow_out : hint_range(0.0, 0.05) = 0.014; // others' shadows are looked up this far outside the hair, whose own are baked

uniform sampler3D body_shape : repeat_disable, filter_linear; // the head: rgb the way out, a how far out
uniform vec3 body_low;
uniform vec3 body_high;
uniform vec2 body_range = vec2(0.03, 0.03);
uniform float body_on : hint_range(0.0, 1.0) = 0.0;

varying vec3 along;
varying vec4 block;
varying vec3 hair_way;
varying vec3 colour;
varying float differs;
varying float open;
varying float lustre;
varying float hangs; // 0 for the brushed hair, which has next to no shine

float blocked(vec4 b, vec3 l) {
	return 1.0 / (1.0 + exp(-(b.x + dot(b.yzw, l))));
}

#include "res://systems/unit_system/portrait.gdshaderinc"

void vertex() {
	block = CUSTOM0;
	hangs = step(CUSTOM1.w, 5.0);
	along = (MODELVIEW_MATRIX * vec4(TANGENT, 0.0)).xyz;
	if (body_on > 0.0 && CUSTOM1.w < 5.0) {
		vec3 n = normalize(NORMAL);
		vec3 t = normalize(TANGENT - n * dot(TANGENT, n));
		vec3 middle = VERTEX + n * CUSTOM1.x + t * CUSTOM1.y + cross(n, t) * CUSTOM1.z;
		vec3 was = middle;
		for (int i = 0; i < 2; i++) {
			vec3 where = (middle - body_low) / (body_high - body_low);
			if (all(greaterThan(where, vec3(0.0))) && all(lessThan(where, vec3(1.0)))) {
				vec4 shape = textureLod(body_shape, where, 0.0);
				float deep = CUSTOM1.w - (shape.a * (body_range.x + body_range.y) - body_range.x);
				middle += normalize(shape.rgb * 2.0 - 1.0 + vec3(1e-5)) * max(deep, 0.0);
			}
		}
		VERTEX += middle - was;
	}
	POSITION = portrait_clip((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

void fragment() {
	vec4 hair = texture(colour_picture, UV);
#ifdef SOFT_EDGE
	if (hair.a >= cut || hair.a < 0.004) {
		discard;
	}
	ALPHA = hair.a / cut;
#else
	ALPHA = hair.a;
	ALPHA_SCISSOR_THRESHOLD = cut;
#endif
	vec3 bent = texture(normal_picture, UV).xyz * 2.0 - 1.0;
	vec3 n = normalize(FRONT_FACING ? NORMAL : -NORMAL); // undoes the engine's flip: always the hair's own way out
	vec3 s = normalize(along - n * dot(along, n));
	vec3 across = cross(n, s);
	differs = hair.g - 0.5;
	hair_way = normalize(s + across * bent.x * 0.6 + n * differs * 0.34);
	float relief = mix(1.0, hair.r * 2.0, strand_contrast); // painted shade between the strands
	open = min(relief, 1.0);
	colour = clamp(tint * COLOR.r * 2.0 * relief, 0.002, 0.95);
	float free = 1.0 - (blocked(block, vec3(0.0, 0.95, 0.0)) + blocked(block, vec3(0.8, 0.5, 0.0)) + blocked(block, vec3(-0.8, 0.5, 0.0)) + blocked(block, vec3(0.0, 0.5, 0.8)) + blocked(block, vec3(0.0, 0.5, -0.8))) / 5.0;
	lustre = smoothstep(0.05, 0.6, free) * open * mix(0.2, 1.0, hangs);
	NORMAL = normalize(n + across * bent.x * 0.6);
	ALBEDO = min(colour * room, vec3(0.9));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	AO = mix(0.12, 1.0, min(free * 1.4, 1.0)) * mix(0.35, 1.0, COLOR.a);
	AO_LIGHT_AFFECT = 0.0;
	LIGHT_VERTEX = VERTEX + n * shadow_out;
}

float bell(float x, float w) {
	return exp(-0.5 * x * x / (w * w)) / (w * 2.5066);
}

// As hair_sheets_v2.gdshaderinc (Karis 2016, after Marschner 2003).
void light() {
	vec3 t = hair_way;
	vec3 n = NORMAL;
	vec3 s = normalize(along - n * dot(along, n));
	float shadow = pow(1.0 - blocked(block, vec3(dot(s, LIGHT), dot(n, LIGHT), dot(cross(n, s), LIGHT))), shadow_strength);
	float tl = dot(t, LIGHT);
	float tv = dot(t, VIEW);
	float half_theta = cos(0.5 * abs(asin(clamp(tv, -1.0, 1.0)) - asin(clamp(tl, -1.0, 1.0))));
	vec3 lp = LIGHT - tl * t;
	vec3 vp = VIEW - tv * t;
	float cos_phi = dot(lp, vp) / sqrt(dot(lp, lp) * dot(vp, vp) + 1e-4);
	float cos_half = sqrt(clamp(0.5 + 0.5 * cos_phi, 0.0, 1.0));
	float a = 0.035 + differs * 0.12;
	float b = roughness * roughness;
	float over = tl + tv;
	vec3 c = colour;
	float f = 0.0466 + 0.9534 * pow(1.0 - sqrt(clamp(0.5 + 0.5 * dot(VIEW, LIGHT), 0.0, 1.0)), 5.0);
	vec3 lobes = vec3(bell(over + 2.0 * a, b) * 0.25 * cos_half * f * shine);
	float thin = 1.0 / (1.19 / half_theta + 0.36 * half_theta);
	float h = cos_half * (1.0 + thin * (0.6 - 0.8 * cos_phi));
	float ft = 1.0 - (0.0466 + 0.9534 * pow(1.0 - clamp(half_theta * sqrt(clamp(1.0 - h * h, 0.0, 1.0)), 0.0, 1.0), 5.0));
	lobes += bell(over - a, b * 0.5) * exp(-3.65 * cos_phi - 3.98) * ft * ft * pow(c, vec3(0.5 * sqrt(max(1.0 - h * h * thin * thin, 0.0)) / half_theta)) * glow;
	float fi = 1.0 - (0.0466 + 0.9534 * pow(1.0 - half_theta * 0.5, 5.0));
	lobes += bell(over - 4.0 * a, b * 2.0) * exp(17.0 * cos_phi - 16.78) * fi * fi * (1.0 - fi) * pow(c, vec3(0.8 / half_theta)) * shine;
	lobes *= lustre * clamp(dot(n, LIGHT) * 2.0 + 0.6, 0.0, 1.0); // a twist is solid: no shine on its far side
	vec3 fake = normalize(mix(normalize(VIEW - t * tv), n, 0.75));
	float wrap = clamp((dot(fake, LIGHT) + 0.5) / 2.25, 0.0, 1.0);
	float lum = max(dot(c, vec3(0.3, 0.59, 0.11)), 0.001);
	vec3 many = 1.3 * c * (wrap * 2.25 / 1.5 / PI) * pow(c / lum, vec3(0.6 * (1.0 - shadow))) * bounce;
	SPECULAR_LIGHT += (lobes + many) * shadow * LIGHT_COLOR * ATTENUATION;
}
