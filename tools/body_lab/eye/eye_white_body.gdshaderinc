// Vitruvian's group "Sclera", node for node: half the picture goes through its ambient-occlusion node, gamma 0.6, a hundredth of
// (0.534, 0.076, 0.019). That node traces rays; here the lids' edge tells it. Its roughness is the height picture, which is nowhere above 0, so a mirror. Its glass is 1.376.
#include "eye_look.gdshaderinc"
#include "res://systems/unit_system/portrait.gdshaderinc"
uniform sampler2D white_colour : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D white_relief : hint_normal, filter_linear_mipmap;
const float GLASS = 1.376;
const float SHINE = 0.3956; // what Godot calls the shine of that glass: its mirror strength head-on, 0.025, is 0.16 times this squared
const float MIRROR = 0.03; // theirs is 0; Godot shows no lamp in a perfect mirror
varying vec3 on_ball;
const int EDGE = 24;
uniform vec3 lid_edge[EDGE]; // round the lids' opening, in ball radii (eye_shade.gd)
uniform int edge_points = 0;
varying float open; // how much of its surroundings a point sees past the lids

// What a lid hides falls off with the way to its edge. The two numbers are fitted to traced rays on Vitruvian's face, lids open and
// half shut: there this is within 0.1 of them, and the white's colour within 3 to 4 %.
float past_edge(vec3 at) {
	float hidden = 0.0;
	for (int i = 0; i < edge_points; i++) {
		vec3 a = lid_edge[i] - at;
		vec3 b = lid_edge[(i + 1) % edge_points] - at;
		a -= at * dot(a, at);
		b -= at * dot(b, at);
		float far_a = length(a);
		float far_b = length(b);
		float share = acos(clamp(dot(a, b) / max(far_a * far_b, 1e-6), -1.0, 1.0)) / TAU;
		hidden += share * 2.847 * exp(-0.5 * (far_a + far_b) / 0.137);
	}
	return clamp(1.0 - hidden, 0.0, 1.0);
}

void vertex() {
	on_ball = VERTEX;
	open = past_edge(normalize(VERTEX));
	POSITION = portrait_clip((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX, MAIN_CAM_INV_VIEW_MATRIX);
}

vec4 eye_white(vec2 uv) {
	vec4 c = texture(white_colour, uv);
	if (redness != 1.0) {
		c.rgb = white_as(c.rgb);
	}
	c.rgb = mix(c.rgb * open, c.rgb, 0.5); // the occlusion node
	c.rgb = mix(pow(c.rgb, vec3(0.6)), vec3(0.5341, 0.0764, 0.0188), 0.01) * white_tint;
	return c;
}
