shader_type canvas_item;
// Swings a person's hair, once for all of it: a picture with a row for each guide hair and a column for each of its places, root to tip. Out come
// how far each place has gone from where it rests, in metres, and in alpha how much of it runs through the body. hair_strips.gdshader lets
// every hair follow its two nearest guides. Drawn off screen each frame by systems/unit_system/hair_guides.gd.
render_mode unshaded, blend_disabled;

#define GUIDES
#include "res://tools/body_lab/godot/hair_moves.gdshaderinc"

uniform float most_a_metre = 0.0; // as in hair_wind.gd: the most push a hair takes, for each metre it is long
uniform sampler2D rest_picture : repeat_disable, filter_nearest; // xyz where it rests, w chance
uniform sampler2D which_picture : repeat_disable, filter_nearest; // four bones
uniform sampler2D weight_picture : repeat_disable, filter_nearest; // and how much of each
uniform sampler2D bones : repeat_disable, filter_nearest; // a row for each bone: how it has gone from its rest

void fragment() {
	ivec2 size = textureSize(rest_picture, 0);
	ivec2 here = ivec2(UV * vec2(size));
	vec4 rest = texelFetch(rest_picture, here, 0);
	vec3 arm_ = rest.xyz - texelFetch(rest_picture, ivec2(0, here.y), 0).xyz;
	float arm = length(arm_);
	float tip = float(here.x) / float(size.x - 1);
	float chance = rest.w;
	vec3 at = rest.xyz;
	float lost = 0.0;
	if (arm > 0.004) {
		vec3 along = normalize(arm_);
		vec3 outward = vec3(0.0, 0.0, 1.0);
		vec4 which = texelFetch(which_picture, here, 0);
		vec4 much = texelFetch(weight_picture, here, 0);
		vec3 went = vec3(0.0);
		for (int i = 0; i < 4; i++) {
			int bone = int(which[i] + 0.5);
			for (int row = 0; row < 3; row++) {
				went[row] += dot(texelFetch(bones, ivec2(row, bone), 0), vec4(rest.xyz, 1.0)) * much[i];
			}
		}
		at = went;
		float blown = min(length(wind_now), 1.5);
		if (dot(wind_now, wind_now) + dot(wind_late, wind_late) + abs(wind_beat.z) > 1e-6) {
			float most = length(texelFetch(rest_picture, ivec2(size.x - 1, here.y), 0).xyz - texelFetch(rest_picture, ivec2(0, here.y), 0).xyz) * most_a_metre;
			swing(arm_, chance, lock_swing * (most_a_metre > 0.0 ? most / (most + blown) : 1.0), at, along, outward);
		}
		if (blown > 0.01) {
			vec3 up = normalize(at - vec3(0.0, 0.02, -0.03));
			float lee = 0.5 + 0.5 * dot(up, wind_now / max(length(wind_now), 0.001));
			at += up * crown_lift * (1.0 + 0.25 * sin(wind_beat.x * 1.3 + chance * 6.0)) * mix(0.45, 1.0, lee) * mix(0.8, 1.1, fract(chance * 15.1)) * smoothstep(0.3, 1.1, blown)
					* smoothstep(0.03, 0.5, tip) * (1.0 - 0.5 * smoothstep(0.6, 1.0, tip)) * (1.0 - smoothstep(-0.035, 0.06, at.z)) * smoothstep(0.02, 0.06, arm);
			if (tip > 0.25) {
				at = off_face(at, smoothstep(0.1, 0.6, blown) * smoothstep(0.25, 0.5, tip));
				at = beside_face(at, arm_, chance, smoothstep(0.1, 0.6, blown) * smoothstep(0.02, 0.07, arm) * round_it);
			}
		}
		if (body_on > 0.0 && at.y < 0.1 && tip > 0.1 && arm > 0.02) {
			off_body(at, along, chance, body_on * smoothstep(0.1, 0.3, tip), 0.0, lost);
		}
	}
	COLOR = vec4(at - rest.xyz, lost);
}
