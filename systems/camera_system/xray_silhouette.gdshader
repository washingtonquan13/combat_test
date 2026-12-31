shader_type spatial;
// X-ray silhouette: a unit drawn through whatever hides it, and ONLY
// where it is hidden. Worn as a material_overlay on a unit's body meshes
// by XRaySilhouettes (see xray_silhouettes.gd for who gets one and why).
//
// No stencil. The pass ignores the depth buffer (depth_test_disabled), so
// every fragment of the body reaches fragment(), wall or no wall. It then
// asks level_depth how far away the LEVEL is at this pixel: if the level
// is behind the body, the body is in view there and the fragment is
// discarded; if the level is nearer by more than occlusion_bias, a wall
// hides the body there and the tint is drawn.
//
// level_depth, not the screen's own depth texture, because the screen's
// holds every opaque thing: another unit, a shield, the unit's own arm.
// Tested against that, a unit behind a unit tinted, and so did a torso
// behind its own swung arm. level_depth is rendered by XRaySilhouettes
// from a camera that mirrors this one and leaves Unit.RENDER_LAYER out
// (see level_depth_capture.gdshader), so only level geometry hides.
//
// One flat shape, however many meshes make up the body. Every mesh of
// the body wears this overlay with no depth test, so a shirt over a
// torso, an arm across a chest or hair on a scalp all reach the same
// pixel more than once. Blended, each layer would darken it again and
// the body would read as its parts. Instead each fragment reads the
// screen as it was before transparents (hint_screen_texture), mixes the
// tint into that, and writes the result opaque: every layer writes the
// same colour, so overlap changes nothing.
//
// The bias covers a foot sunk a little into the floor and the coarser
// edges of a reduced-resolution level_depth. Only opaque geometry is in
// it: clouds, fire and fog never trigger the tint.
//
// Skinned meshes need nothing special: overlays run on the skinned
// vertices, so the silhouette follows the animated pose.
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_back, fog_disabled;

uniform vec4 silhouette_color : source_color = vec4(0.34, 0.71, 0.91, 1.0);
// How much of the tint covers the wall, across the whole hidden body.
uniform float fill_alpha : hint_range(0.0, 1.0) = 0.45;
// Metres something must sit in front of the body before it counts as hiding it.
uniform float occlusion_bias : hint_range(0.0, 2.0) = 0.1;

// Linear metres to the nearest level surface, in R. Set by XRaySilhouettes.
uniform sampler2D level_depth : filter_nearest, repeat_disable;
// The part of the screen level_depth covers: corner, size (0 to 1).
uniform vec4 level_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform sampler2D screen_texture : hint_screen_texture, filter_nearest, repeat_disable;

void fragment() {
	float scene_distance = textureLod(level_depth, (SCREEN_UV - level_rect.xy) / level_rect.zw, 0.0).r;
	float own_distance = -VERTEX.z;
	if (own_distance <= scene_distance + occlusion_bias) {
		discard;
	}

	vec3 behind = textureLod(screen_texture, SCREEN_UV, 0.0).rgb;
	ALBEDO = mix(behind, silhouette_color.rgb, fill_alpha * silhouette_color.a);
	ALPHA = 1.0;
}
