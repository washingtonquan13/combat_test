// LAB ONLY. PoE2 core_r.mat (light_proj_impact.pet, emitter E5), low_sphere mesh,
// face lock Z (full world basis from the process).
// Stack (PoE mat order): VertexColour [process: COLOR], Scale_OverLife [process],
// DisableLighting, UV_CTRLs, BasicColour, LuminanceAlpha, MuddleTex_ByAlpha,
// DarkenTex_ByAlphaPreLight, ForceAlpha, DisableZWrites, AlbedoSaturation,
// RGBMult_HDR, RenderOrder_01 (no maths), Rotate_Local [process],
// VTX_DisplacementField, Alpha_Lifetime_Mask_Texturing.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;

#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "res://tools/poe_lib/lab_graphs/caster_proj_graphs.gdshaderinc"
#include "holy_sprite.gdshaderinc"

uniform sampler2D tex_base : filter_linear_mipmap, repeat_enable;     // noise_caustic_04, PoE srgb
uniform sampler2D tex_muddle : filter_linear_mipmap, repeat_enable;   // muddle (our bake)
uniform sampler2D tex_field : filter_linear_mipmap, repeat_enable;    // muddle_double, PoE no srgb
PCURVE_U(c_alife);   // PoE: Alpha Mask Curve default [0:1 1:0]
uniform vec4 uv_ctrls = vec4(1.0, 2.0, 0.0, 0.0);   // PoE: Scale & Move UV
uniform float muddle_intensity = 0.25;             // PoE: MuddleTex intensity (freq 1, scroll 0 defaults)
uniform float muddle_fade = 0.5;                   // PoE: FadeIn_Curve
uniform vec3 rgb_mult = vec3(1.0, 0.6515119671821594, 0.14418603479862213);   // PoE
uniform float rgb_intensity = 10.0;                // PoE: Final Intensity
uniform vec3 field_xyz = vec3(0.25);               // PoE: X Y Z Turbulence Intensity
uniform vec2 field_scroll = vec2(-0.1, 0.1);       // PoE: Flowmap Scrolling
uniform float field_freq = 0.5;                    // PoE: Flowmap Frequency (x 1000 cm)
uniform float alife_er = 0.37720999121665955;      // PoE: Erosion Intensity

void vertex() {
	HOLY_SPRITE_BEGIN
	// @WorldTransform: VTX_DisplacementField. "03. Turbulence Speed" unset: 0 -> no rotation.
	poeg_vtx_displacementfield(wp, COLOR, INSTANCE_CUSTOM.z, POE_T, tex_field, 0.0, field_scroll, field_freq, field_xyz, 1.0);
	HOLY_SPRITE_END
}

void fragment() {
	float phase = v_cus.y;
	float T = POE_T;
	vec2 uv = UV;
	vec4 albedo = vec4(0.0, 1.0, 0.0, 1.0);   // PoE InitMaterial
	// @UVSetup, mat order. MuddleTex freq 1, scroll 0 (defaults), Reverse unset.
	poeg_uv_ctrls(uv, uv_ctrls);
	poeg_muddletex_byalpha(uv, v_vc, T, tex_muddle, 1.0, vec2(0.0), muddle_intensity, muddle_fade, 0.0);
	// @Texturing_Init.
	poeg_basiccolour(albedo, uv, v_vc, tex_base, true);
	// @Texturing, mat order.
	poeg_luminancealpha(albedo, 0.5, 0.5);
	poeg_albedosaturation(albedo, 0.0);   // Target Saturation unset
	poeg_rgbmult_albedo_hdr(albedo, 0.0, rgb_mult, rgb_intensity);   // Saturation unset
	poeg_alpha_lifetime_mask_texturing(albedo, phase, c_alife, alife_er);
	// @PreLighting.
	poeg_darkentex_byalphaprelight(albedo, v_vc, 0.0, 25.0, 1.100000023841858, 5.0);

	ALBEDO = albedo.rgb;
	ALPHA = albedo.w;
}
