shader_type spatial;
// X-ray silhouette: a unit drawn through whatever hides it, and ONLY
// where it is hidden. Worn as a material_overlay on a unit's body meshes
// by XRaySilhouettes (see xray_silhouettes.gd for who gets one and why).
//
// Needs the project's patched engine (godot_patches/stencil.patch): every
// unit and see-through plant leaves 1 in the stencil wherever it is what
// the player sees (project setting rendering/stencil/marked_layers). The
// pass ignores the depth test, so every fragment of the body reaches it,
// wall or no wall, and it draws where
//   - the pixel is not marked: what is seen there is level, never another
//     unit, a shield, the unit's own arm or the grass it stands in;
//   - that level is nearer than the body by more than occlusion_bias.
//
// It marks what it draws, so each pixel is tinted once: a shirt over a
// torso or hair on a scalp do not darken it again, and the body reads as
// one flat shape however many meshes it is.
//
// The bias covers a foot sunk a little into the floor. Only opaque
// geometry hides: clouds, fire and fog never trigger the tint.
//
// Skinned meshes need nothing special: overlays run on the skinned
// vertices, so the silhouette follows the animated pose.
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_back, fog_disabled, shadows_disabled;
stencil_mode read, write, compare_not_equal, 1;

uniform vec4 silhouette_color : source_color = vec4(0.34, 0.71, 0.91, 1.0);
// How much of the tint covers the wall, across the whole hidden body.
uniform float fill_alpha : hint_range(0.0, 1.0) = 0.45;
// Metres something must sit in front of the body before it counts as hiding it.
uniform float occlusion_bias : hint_range(0.0, 2.0) = 0.1;

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;

// How far over and under a pit's centre the ground on its mouth may be
// (Pit.MAX_SLOPE across it, and Pit.SLAB for bumps).
const float MOUTH_DEEP = 0.7;

// Open pits: centre, radius. The ground still has depth over them.
uniform vec4 mouths[8];
uniform int mouth_count = 0;

bool in_mouth(vec3 at) {
	for (int i = 0; i < mouth_count; i++) {
		vec3 from = at - mouths[i].xyz;
		float a = atan(from.z, from.x);
		// Pit._wave
		float wave = 1.0 + 0.05 * sin(a * 3.0 + 1.0) + 0.03 * sin(a * 7.0) + 0.015 * sin(a * 13.0 + 2.0);
		if (abs(from.y) < MOUTH_DEEP && length(from.xz) < mouths[i].w * wave) {
			return true;
		}
	}
	return false;
}

void fragment() {
	float depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	// Reversed Z: 0 is the far plane, nothing drawn.
	if (depth <= 0.0) {
		discard;
	}
	vec4 seen = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	seen.xyz /= seen.w;
	if (-VERTEX.z <= -seen.z + occlusion_bias) {
		discard;
	}
	if (mouth_count > 0 && in_mouth((INV_VIEW_MATRIX * vec4(seen.xyz, 1.0)).xyz)) {
		discard;
	}
	ALBEDO = silhouette_color.rgb;
	ALPHA = fill_alpha * silhouette_color.a;
}
