shader_type spatial;
render_mode cull_back;

// The overworld kit's one surface (docs/systems/overworld_kit.md). Pieces
// carry no UVs: the texture is laid on by world position (triplanar), so
// its density is the same on every piece and neighbours never mismatch.
// Vertex colour rgb is the surface's own colour (paint, cloth dye, a
// slab's tone); UV.x is how rusted or worn that surface is, 0..1 (the UV
// channel carries no texture mapping).

// A grey-ish detail texture multiplied over the vertex colour. White = none.
uniform sampler2D detail_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// Repeats per metre.
uniform float detail_scale = 0.25;
// Brings a texture's average up to about 1 so it tints rather than darkens.
uniform float detail_gain = 1.0;
uniform float detail_strength = 1.0;
uniform vec3 rust_dark : source_color = vec3(0.19, 0.10, 0.06);
uniform vec3 rust_light : source_color = vec3(0.44, 0.23, 0.11);
// 0 switches rust off for a material whatever the wear in UV.x says.
uniform float rust_strength = 1.0;
uniform float roughness = 0.8;
uniform float rust_roughness = 0.95;
uniform float metallic = 0.0;
// Dirt climbing up from the ground the piece stands on.
uniform vec3 dirt_color : source_color = vec3(0.24, 0.19, 0.13);
uniform float dirt_height = 0.9;
uniform float dirt_strength = 0.6;
// Sun-bleach on faces that look up, and broad tone drift across the world,
// so two copies of a piece never match.
uniform float bleach = 0.12;
uniform float drift = 0.14;
uniform float emission_energy = 0.0;

varying vec3 world_pos;
varying vec3 world_nrm;
varying float base_y;

float hash3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y),
		f.z);
}

float fbm(vec3 p) {
	return noise3(p) * 0.55 + noise3(p * 2.1 + 7.3) * 0.3 + noise3(p * 4.3 + 19.1) * 0.15;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
	base_y = MODEL_MATRIX[3].y;
}

void fragment() {
	vec3 n = normalize(world_nrm);
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	vec3 p = world_pos * detail_scale;
	vec3 tex = texture(detail_tex, p.zy).rgb * w.x + texture(detail_tex, p.xz).rgb * w.y + texture(detail_tex, p.xy).rgb * w.z;
	vec3 col = COLOR.rgb * mix(vec3(1.0), tex * detail_gain, detail_strength);

	// Broad drift and bleach.
	float d = fbm(world_pos * 0.35);
	col *= 1.0 + drift * (d - 0.5) * 2.0;
	float up = clamp(n.y, 0.0, 1.0);
	col = mix(col, vec3(dot(col, vec3(0.3, 0.59, 0.11))) * 1.25, bleach * up);

	// Rust: patches where the noise falls under the surface's wear, pulled
	// down the face in streaks (stretched noise on the vertical axis).
	float wear = UV.x * rust_strength;
	float patches = fbm(world_pos * 1.3) * 0.65 + fbm(world_pos * vec3(5.0, 0.6, 5.0) + 3.1) * 0.35;
	// Half-worn is about half covered; lightly worn only spots.
	float rust = smoothstep(-0.05, 0.05, wear * 0.9 + 0.05 - patches) * step(0.001, wear);
	vec3 rust_col = mix(rust_dark, rust_light, fbm(world_pos * 3.7 + 11.0));
	col = mix(col, rust_col, rust);

	// Ground dirt, with a ragged top.
	float h = world_pos.y - base_y;
	float dirt = (1.0 - smoothstep(0.0, dirt_height * (0.5 + fbm(world_pos * 1.9 + 5.0)), h)) * dirt_strength;
	col = mix(col, dirt_color, dirt);

	ALBEDO = col;
	ROUGHNESS = mix(mix(roughness, rust_roughness, rust), 1.0, dirt);
	METALLIC = metallic * (1.0 - rust) * (1.0 - dirt);
	EMISSION = COLOR.rgb * emission_energy;
}
