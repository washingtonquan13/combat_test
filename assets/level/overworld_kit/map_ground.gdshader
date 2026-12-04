shader_type spatial;
render_mode cull_back;

// The overworld map's ground (docs/systems/overworld_kit.md): vertex colour
// for the land, and over it every road that lies on the land, read from one
// painted map the generator writes (paint_roads in
// tools/overworld_kit/build_tile_world.py). The pavement is one shape, the
// union of all the roads, so junctions are joined rather than overlapped.
// Road map, a metre a pixel: red the distance to the pavement edge
// (0.5 = the edge, 16 m across the range), green the sidewalk width over 4
// (0 = a dirt road), blue how broken the pavement is. Centre dashes are geometry.

uniform sampler2D road_map : filter_linear_mipmap, repeat_disable;
uniform float map_half = 1600.0;
uniform vec3 asphalt : source_color = vec3(0.227, 0.231, 0.251);
uniform vec3 dirt : source_color = vec3(0.29, 0.275, 0.247);
uniform vec3 walk : source_color = vec3(0.49, 0.47, 0.43);
uniform float roughness = 1.0;

varying vec3 world_pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 col = COLOR.rgb;
	vec2 uv = (world_pos.xz + map_half) / (2.0 * map_half);
	if (uv.x > 0.0 && uv.x < 1.0 && uv.y > 0.0 && uv.y < 1.0) {
		vec3 m = texture(road_map, uv).rgb;
		float sd = (m.r - 0.5) * 16.0;
		float sw = m.g * 4.0;
		float paved = smoothstep(0.2, 1.2, sw);
		// Worn patches, and long streaks of tone, so a road is not one flat band.
		float tone = 0.86 + 0.26 * noise(world_pos.xz * 0.11) + 0.08 * (noise(world_pos.xz * 0.9) - 0.5);
		// A dirt road frays into the land; a street keeps its kerb.
		float fray = (noise(world_pos.xz * 0.11) - 0.5) * 2.6 + (noise(world_pos.xz * 0.45) - 0.5) * 0.7;
		float edge = sd + fray * (1.0 - paved);
		float aa = max(fwidth(sd), 0.05);
		// Broken road: the pavement survives in ragged pieces, fewer the worse it is.
		float chunk = noise(world_pos.xz * 0.2) * 0.6 + noise(world_pos.xz * 0.75 + vec2(3.1, 7.7)) * 0.4;
		float whole = 1.0 - smoothstep(chunk - 0.05, chunk + 0.05, m.b * 1.25 - 0.12);
		float on_walk = whole * paved * (1.0 - smoothstep(sw - aa, sw + aa, sd));
		col = mix(col, walk * (0.92 + 0.16 * noise(world_pos.xz * 0.5)), on_walk);
		// The kerb's shadow line.
		col *= 1.0 - 0.35 * whole * paved * (1.0 - smoothstep(0.0, 0.45 + aa, abs(sd - 0.15)));
		float on_road = whole * (1.0 - smoothstep(-aa, aa, edge));
		col = mix(col, mix(dirt, asphalt, paved) * tone, on_road * mix(0.88, 1.0, paved));
	}
	ALBEDO = col;
	ROUGHNESS = roughness;
}
