// water_grd.mat: flat wet decal on the ground (alpha blend, lit). Disc radius 2.5 m on a PlaneMesh.
// COLOR.a / fade uniform = hydro_grd fadein/fadeout.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"

uniform sampler2D water_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D grad : filter_linear_mipmap, repeat_disable;
uniform sampler2D muddle : filter_linear_mipmap, repeat_enable;
uniform sampler2D bubbles : filter_linear_mipmap, repeat_enable;
uniform sampler2D grit : filter_linear_mipmap, repeat_enable;
uniform float fade = 1.0;

vec3 srgb_to_lin_g(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 puv = v_world.xz * 100.0 * 0.007;                   // ProjectiveUVs 0.007 per unit
	puv += (texture(bubbles, puv * 0.55 + vec2(0.005) * TIME).rg - 0.5) * 0.25;
	puv += (texture(muddle, puv * 2.0 - vec2(0.005) * TIME).rg - 0.5) * 0.7;
	vec4 n = texture(water_normal, puv);
	// Albedo: solid_mask (1) x RGBMult_Albedo_HDR (0.55, 0.75, 1) [srgb: true] x 0.008.
	vec3 alb = srgb_to_lin_g(vec3(0.55, 0.75, 1.0)) * 0.008;
	// Mask_LumaTex: alpha *= luma(grad_radial3) (power 1, local UV muddled by muddle freq 1.5 x 0.25).
	vec2 luv = UV + (texture(muddle, UV * 1.5).rg - 0.5) * 0.25;
	float a = luma(texture(grad, luv).rgb);
	// Mask_InputChannel: alpha *= sat(SmoothStep(luma(albedo.rgb), -0.0035, 0.98)^1). It reads the albedo's
	// luminance (~0.004), not the grad, so on this material it is a constant factor (~0.52).
	a *= clamp(poe_ss(-0.0035, 0.98, luma(alb)), 0.0, 1.0);
	float g = pow(texture(grit, v_world.xz).a, 0.15);
	ALBEDO = alb;
	NORMAL_MAP = n.rgb;
	SPECULAR = 0.5;
	ROUGHNESS = 1.0 - 0.55; // my water_normal bake has no gloss channel: gloss 1 x 0.55 (approximation)
	ALPHA = clamp(a * g * fade, 0.0, 1.0);
}
