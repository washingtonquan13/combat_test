shader_type spatial;
// The outline on the player's screen, from ScreenOutlines' mask (see
// outline_mask.gdshader: R metres, G palette slot, B COVERED). Worn by one
// full-screen quad on ScreenOutlines.COMPOSITE_BIT, a layer only the
// player's camera sees. A pixel the mask leaves uncovered, with a covered
// pixel within `width` of it, is outline, in the nearest covered pixel's
// colour; unless what the player's camera sees there is in front of that
// covered pixel (a wall, another body), which hides it.
//
// Reading the depth texture puts it in the transparent pass, after every
// opaque object. The vertex shader pins it to the screen.
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled, ambient_light_disabled;

const float COVERED = 6.5;

uniform sampler2D mask : filter_nearest, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec4 palette[8] : source_color;
// Pixels from the silhouette the line reaches.
uniform float width : hint_range(0.5, 6.0) = 2.0;
// Metres something may stand in front of the outlined surface and still
// not hide its line (the ground a foot rests on).
uniform float occlusion_bias = 0.15;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec2 texel = 1.0 / vec2(textureSize(mask, 0));
	if (textureLod(mask, SCREEN_UV, 0.0).b > COVERED) {
		discard;
	}
	float nearest = 1e9;
	float slot = -1.0;
	float inner = 0.0;
	for (int i = 0; i < 8; i++) {
		float angle = float(i) * 0.7853982;
		vec2 direction = vec2(cos(angle), sin(angle));
		for (int ring = 0; ring < 2; ring++) {
			float reach = ring == 0 ? width * 0.5 : width;
			vec4 tap = textureLod(mask, SCREEN_UV + direction * reach * texel, 0.0);
			if (tap.b > COVERED) {
				if (ring == 0) {
					inner = 1.0;
				}
				if (tap.r < nearest) {
					nearest = tap.r;
					slot = tap.g;
				}
			}
		}
	}
	if (slot < 0.0) {
		discard;
	}
	float depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	if (depth > 0.0) {
		vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
		if (-view.z / view.w < nearest - occlusion_bias) {
			discard;
		}
	}
	vec4 color = palette[clamp(int(slot + 0.5), 0, 7)];
	ALBEDO = color.rgb;
	// The outer ring alone is the line's soft edge.
	ALPHA = color.a * mix(0.55, 1.0, inner);
}
