shader_type spatial;
// A piece of thrown-up ground. One slab mesh, bent into a different piece by
// each instance's seed. Its top still wears the floor it came from; its broken
// sides show earth and rock. INSTANCE_CUSTOM: birth x, z (metres), seed.
//
// Drawn after the screen's picture is taken (ALPHA puts it in the
// see-through pass, still writing depth): the cracks, ring and blur, which
// work on the ground's picture, then never land on a flying piece. Its shadow
// is thrown by a second, shadow-only copy.
render_mode cull_back, depth_draw_always;

uniform sampler2D ground : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D rock : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float ground_scale = 0.3;
uniform vec3 ground_tint : source_color = vec3(1.0);
uniform vec3 earth_tint = vec3(1.0, 0.9, 0.78);

varying vec3 place;
varying vec2 floor_at;
varying float top;

float hash(float n) {
	return fract(sin(n * 91.7) * 43758.5453);
}

void vertex() {
	float seed = INSTANCE_CUSTOM.z;
	// UV.x is the corner's number, UV.y its ring.
	VERTEX.xz *= 0.55 + 0.75 * hash(UV.x + seed * 17.0) + 0.18 * hash(UV.x + UV.y * 9.0 + seed * 5.0);
	VERTEX.y += (hash(UV.x + UV.y * 3.0 + seed * 11.0) - 0.5) * 0.35 * (1.0 - COLOR.r);
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	place = VERTEX * size + seed * 3.0;
	floor_at = INSTANCE_CUSTOM.xy + VERTEX.xz * size.xz;
	top = COLOR.r;
}

void fragment() {
	vec3 flat_normal = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
	flat_normal *= sign(dot(flat_normal, VIEW));
	vec3 mean = textureLod(ground, vec2(0.5), 20.0).rgb;
	vec2 at = place.xy + place.zz * vec2(0.7, 0.4);
	vec4 stone = texture(rock, at * 0.9);
	vec3 earth = mean * earth_tint * (0.35 + 0.9 * stone.w) * mix(0.5, 1.0, stone.z);
	float t = smoothstep(0.75, 0.95, top + (stone.w - 0.5) * 0.3);
	ALBEDO = mix(earth, texture(ground, floor_at * ground_scale).rgb * earth_tint * 0.85, t) * ground_tint;
	ALPHA = 1.0;
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
	vec3 across = normalize(dFdx(VERTEX));
	vec3 along = cross(flat_normal, across);
	vec2 dent = (stone.xy * 2.0 - 1.0) * mix(0.9, 0.2, t);
	NORMAL = normalize(flat_normal + across * dent.x + along * dent.y);
}
