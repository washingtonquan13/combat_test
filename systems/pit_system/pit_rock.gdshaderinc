// What a hole is cut through, for its walls and its lip: the ground it was
// opened in, soil under that, rock under the soil, and rubble on the bottom.
// UV.y is how far below the ground outside a point lies, UV.x how far below
// the top of the rock (Pit._into_rock).
#include "res://systems/world_system/layered_ground.gdshaderinc"

uniform sampler2D top_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D top_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rubble_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rubble_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stones_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable; // in the soil
uniform sampler2D stones_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float stones_tile = 0.7;
uniform vec3 stones_tint = vec3(1.5, 1.25, 1.0); // against the soil
uniform float top_tile = 0.6;
uniform float soil_tile = 0.6;
uniform float rock_tile = 0.4;
uniform float rubble_tile = 0.57;
uniform vec3 top_tint = vec3(1.0);
uniform vec3 soil_tint = vec3(1.0);
uniform vec3 rock_tint = vec3(1.0);
uniform vec3 rubble_tint = vec3(1.0);
uniform float top_deep = 0.12;  // metres of the ground's own texture
uniform float relief = 1.3;

void rock_surface(vec3 w, float in_rock_by, float deep, mat4 view, inout vec3 normal, out vec3 colour, out float rough, out float ao) {
	vec3 n = normalize((vec4(normal, 0.0) * view).xyz);
	GroundMix g = ground_mix(w, n);
	float drift = ground_drift(g, rock_albedo, 0.11), small = ground_drift(g, soil_albedo, 0.5);
	float under_top = smoothstep(-0.08, 0.08, deep - top_deep * (1.0 + 0.6 * small));
	float in_rock = smoothstep(-0.12, 0.12, in_rock_by + 0.05 * small);
	float lying = smoothstep(0.35, 0.8, n.y) * smoothstep(0.5, 1.5, deep);
	float top = 1.0 - under_top, rock = under_top * in_rock * (1.0 - lying), soil = under_top * (1.0 - in_rock) * (1.0 - lying);
	float stones = soil * smoothstep(-0.25, 0.7, drift + small * 0.8 + 0.3 * deep);
	soil -= stones * 0.6;
	if (top > 0.0) ground_add(g, top_albedo, top_normal, top_tile, top_tint, top);
	if (soil > 0.0) ground_add(g, soil_albedo, soil_normal, soil_tile, soil_tint, soil);
	if (rock > 0.0) ground_add(g, rock_albedo, rock_normal, rock_tile, rock_tint, rock);
	if (lying > 0.0) ground_add(g, rubble_albedo, rubble_normal, rubble_tile, rubble_tint, lying);
	if (stones > 0.0) ground_add(g, stones_albedo, stones_normal, stones_tile, soil_tint * stones_tint, stones);
	ground_done(g);
	float damp = smoothstep(0.8, 4.0, deep + drift * 0.8);
	colour = g.albedo * (1.0 + 0.25 * drift) * mix(1.0, 0.62, damp);
	rough = clamp(g.rough - 0.18 * damp, 0.05, 1.0);
	ao = g.ao;
	normal = normalize((view * vec4(normalize(n + g.bend * relief), 0.0)).xyz);
}
