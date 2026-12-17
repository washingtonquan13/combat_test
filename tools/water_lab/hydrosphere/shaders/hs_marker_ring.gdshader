// marker_ring.mat (exposure_marker.pet, Additive, flat on the ground on the tessellated sprite).
// Graph instances in .mat order: DisableLighting, BasicColour marker_ring (srgb), Collapse_UVs (Values Over
// Alpha (-5, 1), Offset Scale 0.8), RGBMult_Albedo_HDR ((1.1, 1.65, 2) srgb x1.5), MuddleTex_ByAlpha (freq 2,
// Values Over Range (-0.1, 0)), AlbedoMulti_Tex (noise_caustic_02 srgb, Tile & Scroll (1, 1, 0.25, 0.25),
// Color Multi (5, 5, 5, 12) srgb, Texture Smoothstep (1, 0.65), muddle (1, 2, 0.5, 0.5), Muddle Scroll from
// Texture Scroll on), Mask_Radial (Ground Projection on, Radial Frequency 0.3, Center & Steepness (0.45, 0.85)).
// Run per stage: UVSetup (Collapse, MuddleTex_ByAlpha) -> Texturing_Init (BasicColour, Collapse albedo,
// Mask_Radial) -> Texturing (RGBMult) -> PreLighting (AlbedoMulti_Tex).
shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"
#include "res://tools/water_lab/hydrosphere/shaders/hs_collapse.gdshaderinc"

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;     // PoE: BasicColour, srgb true
uniform sampler2D caustic : source_color, filter_linear_mipmap, repeat_enable;  // PoE: Luma Tex, srgb true
uniform sampler2D muddle : filter_linear_mipmap, repeat_enable;                 // PoE: muddle_Uncompressed, srgb false
uniform sampler2D flow_tex : filter_linear_mipmap, repeat_enable;               // PoE: FlowMap default turbulent_flow
// INFERRED: PoE's ModelOrigin for a GPU particle; the lab passes the emitter origin (one ring per emitter).
uniform vec3 centre_world = vec3(0.0);

varying float v_alpha;

void vertex() {
	v_alpha = COLOR.a;
	v_world = pet_vertex(VERTEX, NORMAL, TANGENT, BINORMAL, MODEL_MATRIX, VIEW_MATRIX, MODELVIEW_MATRIX, INSTANCE_CUSTOM.z);
}

void fragment() {
	float a = v_alpha;
	// ---- UVSetup
	// PoE: Collapse_UVs; the field is taken from the incoming UV and reused at Texturing_Init.
	float field = collapse_field(UV);
	vec2 uv = collapse_uvs(UV, a, -5.0, 1.0, 0.8);
	// PoE: MuddleTex_ByAlpha on the collapsed UV, Scroll XY & Frequency (0, 0, 2), Values Over Range (-0.1, 0).
	uv = pet_muddle_by_alpha(flow_tex, uv, 2.0, vec2(0.0), TIME, a, -0.1, 0.0);

	// ---- Texturing_Init
	// PoE: BasicColour albedo = tex(uv) x vertex colour; vertex colour = (1, 1, 1, alpha curve).
	vec4 albedo = texture(tex, uv) * vec4(1.0, 1.0, 1.0, a);
	// PoE: Collapse_UVs albedo part (grey, radially masked; alpha untouched).
	albedo.rgb = collapse_albedo(albedo.rgb, field, 0.8);
	// PoE: Mask_Radial, ground projection: in = sin(0.01 x Freq / ModelOrigin.scale x
	// length((world - origin).xy + 100 x Move.xy)) in PoE units (cm). PoE's ground plane is xy (z is height);
	// ours is xz in metres, so x100. ModelOrigin.scale = 1 for a GPU particle. Move (0, 0, 0). No remap, no clamp.
	float dist_cm = length((v_world.xz - centre_world.xz) * 100.0 + 100.0 * vec2(0.0));
	float rad_in = sin(0.01 * 0.3 / 1.0 * dist_cm);
	albedo.a *= poe_ss(0.45, 0.85, rad_in);

	// ---- Texturing
	// PoE: RGBMult_Albedo_HDR.
	albedo.rgb = pet_rgbmult(albedo.rgb, vec3(1.1, 1.65, 2.0), 1.5);

	// ---- PreLighting
	// PoE: AlbedoMulti_Tex. tuv = UV x tile.xy + tile.zw x t; MuddleTexHelper(tuv, variance 0, freq 1,
	// scroll = -tile.zw (Muddle Scroll from Texture Scroll), intensity 2). INFERRED: the variance input is unlinked (0).
	vec2 tuv = uv * vec2(1.0) + vec2(0.25) * TIME;
	tuv = poe_muddletex(muddle, false, tuv, 1.0, -vec2(0.25), 2.0, 0.0, TIME);
	// PoE: Luma Tex .x at lod 10 x Mip Level 0, x Texture Intensity 1; Alpha Mask off, OneMinus MaskTex off,
	// Multi Tex By Alpha off.
	float sel = 1.0 * textureLod(caustic, tuv, 0.0).x;
	float am = poe_ss(1.0, 0.65, sel);
	vec4 cm = vec4(poe_srgb(vec3(5.0)), 12.0);
	albedo.rgb = mix(albedo.rgb, albedo.rgb * cm.xyz * cm.w, am);

	ALBEDO = albedo.rgb;
	ALPHA = albedo.a;
}
