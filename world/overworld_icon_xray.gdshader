shader_type spatial;
// An overworld icon seen through whatever hides it: the party, a chaser
// or an NPC standing under a forest canopy or behind a building. Worn as
// the icon body material's next_pass (overworld_avatar.tscn,
// overworld_npc.tscn), so only where the icon is hidden does it draw, as
// a flat shape in the icon's own colour; where it is in view, the lit
// body underneath shows unchanged.
//
// No depth test, so every fragment of the icon reaches fragment(). It
// asks the screen's depth how far away the nearest opaque surface is at
// this pixel: the icon's own body wrote that depth where it is in view,
// so it is no nearer and the fragment is discarded; a tree or roof in
// front is nearer by more than occlusion_bias, and the shape is drawn.
// Unlike the units' x-ray (xray_silhouette.gdshader) one icon hiding
// another counts as hiding: on the map that is still the right picture.
//
// Every face of the icon draws the same opaque colour, so where faces
// overlap nothing darkens.
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_back, fog_disabled, shadows_disabled;

// The same per-instance colour the lit body reads (overworld_avatar.gdshader).
instance uniform vec3 body_color : source_color = vec3(0.55, 0.62, 0.55);
// How bright the hidden shape is, against the body's own colour.
uniform float brightness : hint_range(0.0, 2.0) = 1.0;
// Metres something must sit in front of the icon before it counts as hiding it.
uniform float occlusion_bias : hint_range(0.0, 4.0) = 0.3;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;

void fragment() {
	float depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float scene_distance = -view.z / view.w;
	if (-VERTEX.z <= scene_distance + occlusion_bias) {
		discard;
	}
	ALBEDO = body_color * brightness;
	ALPHA = 1.0;
}
