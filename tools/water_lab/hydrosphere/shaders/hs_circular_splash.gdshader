// water_circular_splash.mat (Additive on every emitter that uses it).
// Graph instances in .mat order: BasicColour (srgb), NoLighting, MuddleTex2 muddle_double (srgb TRUE;
// params1 (Freq 1, ScrollX 0, ScrollY 0.0932, Intensity 0.2609), params2 default (1, 0, 0, 0)),
// SoftAlphaParticle (defaults), DarkenTex (scale 1), IndirectLightMult (0.1), MuddleTex_ByAlpha (freq 1,
// Values Over Range (0.1, 0)), ZBias (DepthChange 0.125).
// Stages: UVSetup (MuddleTex2, MuddleTex_ByAlpha, ZBias) -> Texturing_Init (BasicColour) ->
// Texturing (SoftAlphaParticle, DarkenTex).
shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#define PET_SOFT_FADE
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;     // PoE: BasicColour, srgb true
uniform sampler2D muddle2 : source_color, filter_linear_mipmap, repeat_enable;  // PoE: muddle_double, srgb true
uniform sampler2D flow_tex : filter_linear_mipmap, repeat_enable;               // PoE: FlowMap default turbulent_flow

varying float v_alpha;

void vertex() {
	v_alpha = COLOR.a;
	v_world = pet_vertex(VERTEX, NORMAL, TANGENT, BINORMAL, MODEL_MATRIX, VIEW_MATRIX, MODELVIEW_MATRIX, INSTANCE_CUSTOM.z);
}

void fragment() {
	float a = v_alpha;
	// ---- UVSetup
	// PoE: MuddleTex2: uv + (tex(uv x f1 + t x s1).rg - 0.5) x i1 + (tex(uv x f2 + t x s2).rg - 0.5) x i2.
	vec2 uv = UV;
	poeg_muddletex2(uv, TIME, muddle2, vec4(1.0, 0.0, 0.0932, 0.2609), vec4(1.0, 0.0, 0.0, 0.0));
	// PoE: MuddleTex_ByAlpha, Scroll XY & Frequency (0, 0, 1), Values Over Range (0.1, 0).
	poeg_muddletex_byalpha(uv, TIME, a, flow_tex, vec3(0.0, 0.0, 1.0), 1.0, vec2(0.1, 0.0), vec2(1.0));
	// PoE: ZBias 0.125 m at a pixel stage; the moved point writes the depth and feeds DepthDistance below,
	// the quad keeps its projected size.
	vec3 zp = VERTEX;
	float zdepth;
	poeg_zbias(zp, zdepth, PROJECTION_MATRIX, 0.125);
	DEPTH = zdepth;

	// ---- Texturing_Init
	vec4 albedo;
	poeg_basiccolour(albedo, uv, vec4(1.0, 1.0, 1.0, a), tex);

	// ---- Texturing
	// PoE: SoftAlphaParticle, Distance 20 cm = 0.2 m, Center & Steepness default (0, 0) = linear.
	// DepthDistance discards behind the scene.
	float dd = pet_depth_distance(SCREEN_UV, zp, INV_PROJECTION_MATRIX);
	if (dd < 0.0) discard;
	poeg_softalphaparticle(albedo, dd, vec2(0.0, 0.0), 0.2);
	poeg_darkentex(albedo, 1.0);
	// PoE: NoLighting + IndirectLightMult 0.1: no lighting, so the indirect multiplier has nothing to act on.

	ALBEDO = albedo.rgb;
	ALPHA = albedo.a;
}
