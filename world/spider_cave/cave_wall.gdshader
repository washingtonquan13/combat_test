shader_type spatial;
// The spider cave's rock: walls, roof, bridge and fallen blocks. The floor
// is Terrain3D's; this lays the same textures the same way
// (layered_ground.gdshaderinc), so where the two cross they are one ground.
//
// Dirt and stones lie on what looks up, and creep up the wall from the floor.
// The generator (tools/cave/cave_volume.py) hands over the rock's shape:
// COLOR.r open air close by, .g hollow (above 0.5) or crest, .b seeping
// water, .a open air several metres out; UV.x metres above the floor.
// Loose stones have none of that: `loose` leaves it out.
#include "res://systems/world_system/layered_ground.gdshaderinc"

uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D earth_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D earth_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stones_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stones_normal : filter_linear_mipmap_anisotropic, repeat_enable;

// Repeats a metre and tints: the floor's own, SLOTS in bake_spider_cave.gd.
uniform float rock_tile = 0.25;
uniform float earth_tile = 0.33;
uniform float stones_tile = 0.33;
uniform vec3 rock_tint = vec3(1.0);
uniform vec3 earth_tint = vec3(1.0);
uniform vec3 stones_tint = vec3(1.0);
uniform float relief : hint_range(0.0, 3.0) = 1.3;
uniform bool loose = false;

varying vec3 at;
varying vec3 facing;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 n = normalize(facing);
	vec4 shape = loose ? vec4(1.0, 0.45, 0.0, 1.0) : COLOR;
	float high = loose ? 1.0 : UV.x;
	GroundMix g = ground_mix(at, n);
	float drift = ground_drift(g, rock_albedo, 0.06);
	float grain = ground_drift(g, stones_albedo, 0.23);

	// Beds: the same tilt as the blocks break along, each its own shade.
	float bed = at.y * 0.988 - at.x * 0.156 + at.z * 0.06 + drift * 0.25;
	float shade = 0.5 + 0.5 * sin(bed * 1.9 + 1.7 * sin(bed * 0.83));

	// Dirt on what looks up; a skirt of it up the foot of the wall.
	float up = smoothstep(0.5, 0.86, n.y + grain * 0.12);
	float skirt = smoothstep(0.75 + 0.45 * drift, 0.0, high) * smoothstep(-0.5, 0.2, n.y + 0.3);
	float soil = loose ? up * 0.35 : clamp(max(up, skirt * 0.85), 0.0, 1.0);
	float rubble = soil * smoothstep(-0.1, 0.5, grain + drift * 0.5 + (shape.g - 0.5));

	vec3 rock = rock_tint * mix(0.78, 1.16, shade) * (1.0 + 0.16 * drift);
	ground_add(g, rock_albedo, rock_normal, rock_tile, rock, 1.0 - soil * 0.96);
	if (soil > 0.01) {
		ground_add(g, earth_albedo, earth_normal, earth_tile, earth_tint, soil * (1.0 - rubble));
	}
	if (rubble > 0.01) {
		ground_add(g, stones_albedo, stones_normal, stones_tile, stones_tint, rubble);
	}
	ground_done(g);

	// Hollows dark and damp, crests worn pale, water down the wall in streaks.
	float bend = (shape.g - 0.5) * 2.0;
	vec3 albedo = g.albedo * (1.0 - bend * (bend > 0.0 ? 0.28 : 0.22));
	float wet = shape.b * (0.65 + 0.35 * grain) * (1.0 - up);
	albedo *= mix(1.0, 0.48, wet);
	float ao = mix(0.3, 1.0, smoothstep(0.0, 0.75, shape.r)) * mix(0.8, 1.0, smoothstep(0.0, 0.5, shape.a));
	ALBEDO = albedo * mix(0.7, 1.0, ao);
	AO = g.ao * ao;
	AO_LIGHT_AFFECT = 0.5;
	ROUGHNESS = clamp(mix(g.rough, 0.22, wet), 0.05, 1.0);
	SPECULAR = 0.4;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(n + g.bend * relief), 0.0)).xyz);
}
