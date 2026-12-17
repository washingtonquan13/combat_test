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
	vec2 m1 = texture(muddle2, uv * 1.0 + TIME * vec2(0.0, 0.0932)).rg;
	vec2 m2 = texture(muddle2, uv * 1.0 + TIME * vec2(0.0, 0.0)).rg;
	uv = uv + (m1 - 0.5) * 0.2609 + (m2 - 0.5) * 0.0;
	// PoE: MuddleTex_ByAlpha, Scroll XY & Frequency (0, 0, 1), Values Over Range (0.1, 0).
	uv = pet_muddle_by_alpha(flow_tex, uv, 1.0, vec2(0.0), TIME, a, 0.1, 0.0);
	// PoE: ZBias: WorldPos += normalize(camera - WorldPos) x 100 x DepthChange (cm) = 0.125 m, at a pixel stage;
	// the moved point writes the depth and feeds DepthDistance below, the quad keeps its projected size.
	// NOT IN SOURCE: the step is capped short of the camera (as the Siren port does).
	float vlen = length(VERTEX);
	vec3 zp = VERTEX - VERTEX / max(vlen, 1e-6) * min(0.125, max(vlen - 0.01, 0.0));
	vec4 zc = PROJECTION_MATRIX * vec4(zp, 1.0);
	DEPTH = clamp(zc.z / zc.w, 0.0, 1.0);

	// ---- Texturing_Init
	// PoE: BasicColour albedo = tex(uv) x vertex colour (1, 1, 1, alpha curve).
	vec4 albedo = texture(tex, uv) * vec4(1.0, 1.0, 1.0, a);

	// ---- Texturing
	// PoE: SoftAlphaParticle: a *= sat(SS(c, s)(DepthDistance / Distance)), Distance 20 cm = 0.2 m,
	// Center & Steepness default (0, 0) = linear. DepthDistance discards behind the scene.
	float dd = pet_depth_distance(SCREEN_UV, zp, INV_PROJECTION_MATRIX);
	if (dd < 0.0) discard;
	albedo.a *= clamp(poe_ss(0.0, 0.0, dd / 0.2), 0.0, 1.0);
	// PoE: DarkenTex: rgb x scale 1.
	albedo.rgb *= 1.0;
	// PoE: NoLighting + IndirectLightMult 0.1: no lighting, so the indirect multiplier has nothing to act on.

	ALBEDO = albedo.rgb;
	ALPHA = albedo.a;
}
