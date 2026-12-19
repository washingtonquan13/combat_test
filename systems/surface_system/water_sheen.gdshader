shader_type spatial;
// The sheet of water over a Water film (DecalSurface `sheen`): a thin
// mesh draped over the puddle's cells that mirrors the sky. A Decal
// can't reflect - and real water seen from the game camera only
// reflects a few percent - so this is the art-directed cheat: a
// metallic, mirror-smooth sheet tinted like the sky, laid at part
// opacity over the decal's darkened stone, more opaque toward glancing
// angles and on the ripple crests, where the sun glints. Its light is
// the sky's radiance and the scene's lights, so it follows time of day.
//
// Where the water is comes from the decal's own ORM pass: its roughness
// runs wet_roughness (soaked stone) to water_roughness (water), so the
// coverage is read back from that - one picture, no extra pass.
// Ripples are the decal's looping normal pictures.
render_mode blend_mix, depth_draw_never, cull_disabled;

uniform sampler2D orm_map : filter_linear, repeat_disable;
uniform sampler2D ripple_map : hint_normal, filter_linear, repeat_disable;
// The decal's box on the ground (world x/z of its corner, its size).
uniform vec2 box_corner;
uniform vec2 box_size = vec2(1.0);
// The film's roughness range, to read coverage back out of orm_map.
uniform float wet_roughness = 0.38;
uniform float water_roughness = 0.03;
// What the sky's reflection is tinted by (a metal's F0).
uniform vec3 mirror_tint : source_color = vec3(0.8, 0.84, 0.88);
// The cheat proper: the sky's reflection turned up past physical. Sunlit
// stone is far brighter than the sky it would mirror, so true-strength
// water reads as a stain from above; this lifts it over the ground
// while still following the sky's colour through the day.
uniform float sky_gain = 2.6;
// The sheet's opacity looking down on it, and at a glancing angle.
uniform float opacity_face : hint_range(0.0, 1.0) = 0.55;
uniform float opacity_edge : hint_range(0.0, 1.0) = 0.92;
// More opaque where a ripple tilts it: crests catch the sky.
uniform float crest_opacity = 2.5;
uniform float ripple_depth = 1.0;
uniform float roughness_sheen : hint_range(0.0, 1.0) = 0.06;

varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 uv = (world_xz - box_corner) / box_size;
	float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	float g = texture(orm_map, uv).g;
	float w = clamp((wet_roughness - g) / max(wet_roughness - water_roughness, 0.001), 0.0, 1.0) * inside;
	// Soften the shoreline a touch: the coverage edge is a single texel ramp.
	w = smoothstep(0.1, 0.9, w);
	vec3 rip = texture(ripple_map, uv).rgb;
	NORMAL_MAP = rip;
	NORMAL_MAP_DEPTH = ripple_depth;
	float tilt = clamp(length(rip.xy * 2.0 - 1.0) * crest_opacity, 0.0, 1.0);
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = pow(1.0 - facing, 4.0);
	ALBEDO = mirror_tint * sky_gain;
	METALLIC = 1.0;
	ROUGHNESS = roughness_sheen;
	ALPHA = w * clamp(mix(opacity_face, opacity_edge, fres) + tilt * 0.35, 0.0, 1.0);
}
