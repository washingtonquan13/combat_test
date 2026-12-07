shader_type spatial;
// The look an invisible party member wears, after BG3's: the body all but
// gone, a faint dark film of the world behind it, and its edges drawn as
// bright near-white lines. InvisibleLook swaps it in for every surface of
// the body (one copy per surface that cuts holes, e.g. hair cards).
//
// Only the outermost surface shows: every pixel is written fully (ALPHA 1)
// with the scene behind the character (the screen texture, taken before
// see-through things draw) and depth is written, so the nearest layer wins
// and the layers under it (skin under clothes, the body under armour) are
// covered, as they are when solid.
//
// - The line is a fresnel rim: brightest where the surface turns away from
//   the eye, so the silhouette and the outer layer's own edges show.
// - `refraction` bends the world seen through the body along its normals
//   (0 = none, which is BG3's own setting).
// - The body skin keeps CC skin's hide mask (hidden_binds, set by
//   CCLook.wear), so skin under what is worn (feet in boots) stays hidden.
// - `flash` (per mesh, driven by InvisibleLook) floods the body white the
//   moment the spell lands, fading back to the lines.
render_mode unshaded, blend_mix, depth_draw_always, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap, repeat_disable;

uniform vec4 tint : source_color = vec4(0.9, 0.95, 1.0, 1.0);
// How strong the line is; above 1 the rim saturates to solid white wider.
uniform float strength : hint_range(0.0, 6.0) = 2.5;
// Higher: the line hugs the edges more tightly.
uniform float rim_power : hint_range(0.5, 8.0) = 3.0;
// How much darker the world looks through the body.
uniform float darken : hint_range(0.0, 1.0) = 0.12;
// How far (in screen fractions) the world behind is bent; 0 is off.
uniform float refraction : hint_range(0.0, 0.1) = 0.0;

// Holes the original surface cuts (hair cards, cut-out cloth): its alpha
// texture, which channel holds the alpha, and the cut. cutoff 0 = solid.
uniform sampler2D alpha_tex : hint_default_white, filter_linear_mipmap;
uniform vec4 alpha_channel = vec4(0.0, 0.0, 0.0, 1.0);
uniform float cutoff = 0.0;
// A film over the eyes (occlusion, tear line): not drawn at all.
uniform bool hidden = false;
// The body skin: honour its hide mask (see cc_skin.gdshaderinc).
uniform bool hide_mask = false;
instance uniform ivec4 hidden_binds : instance_index(2) = ivec4(0);
varying float v_hidden;

// 1 the instant the spell lands, falling to 0; InvisibleLook drives it.
instance uniform float flash : hint_range(0.0, 1.0), instance_index(0) = 0.0;

void vertex() {
	v_hidden = 0.0;
	if (hide_mask) {
		for (int i = 0; i < 4; i++) {
			int b = int(CUSTOM0[i] + 0.5);
			if (b < 128 && ((hidden_binds[b / 32] >> (b % 32)) & 1) != 0) {
				v_hidden += CUSTOM1[i];
			}
		}
	}
}

void fragment() {
	if (hidden || v_hidden > 0.5 || (cutoff > 0.0 && dot(texture(alpha_tex, UV), alpha_channel) < cutoff)) {
		discard;
	}
	vec3 n = normalize(NORMAL);
	float facing = clamp(dot(n, normalize(VIEW)), 0.0, 1.0);
	float line = clamp(pow(1.0 - facing, rim_power) * strength, 0.0, 1.0);
	vec2 uv = clamp(SCREEN_UV + vec2(n.x, -n.y) * refraction, vec2(0.0), vec2(1.0));
	vec3 behind = textureLod(screen, uv, 0.0).rgb * (1.0 - darken);
	vec3 white = tint.rgb * (1.0 + flash);
	ALBEDO = mix(behind, white, max(line, flash * 0.85));
	ALPHA = 1.0;
}
