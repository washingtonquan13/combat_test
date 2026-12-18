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
	// PoE: Collapse_UVs (Values Over Alpha (-5, 1), Offset Scale 0.8); the incoming UV is reused at Texturing_Init.
	vec2 uv = UV;
	poeg_collapse_uvs_uvsetup(uv, a, vec2(-5.0, 1.0), 0.8);
	// PoE: MuddleTex_ByAlpha on the collapsed UV, Scroll XY & Frequency (0, 0, 2), Values Over Range (-0.1, 0).
	poeg_muddletex_byalpha(uv, TIME, a, flow_tex, vec3(0.0, 0.0, 2.0), 1.0, vec2(-0.1, 0.0), vec2(1.0));

	// ---- Texturing_Init
	vec4 albedo;
	poeg_basiccolour(albedo, uv, vec4(1.0, 1.0, 1.0, a), tex);
	poeg_collapse_uvs_texturing_init(albedo, UV, 0.8);
	// PoE: Mask_Radial, ground projection, Radial Frequency 0.3, Center & Steepness (0.45, 0.85), Move (0, 0, 0).
	// ModelOrigin.scale = 1 for a GPU particle.
	poeg_mask_radial(albedo, v_world.xz, centre_world.xz, 1.0, vec2(0.45, 0.85), 0.3, vec3(0.0));

	// ---- Texturing
	poeg_rgbmult_albedo_hdr(albedo, vec3(1.1, 1.65, 2.0), 1.5);

	// ---- PreLighting
	// PoE: AlbedoMulti_Tex noise_caustic_02, Tile & Scroll (1, 1, 0.25, 0.25), Color Multi (5, 5, 5, 12) srgb,
	// Texture Smoothstep (1, 0.65), muddle (1, 2, 0.5, 0.5), Muddle Scroll from Texture Scroll on.
	poeg_albedomulti_tex(albedo, uv, TIME, vec4(5.0, 5.0, 5.0, 12.0), vec2(1.0, 0.65), caustic, vec4(1.0, 1.0, 0.25, 0.25),
			vec4(1.0, 2.0, 0.5, 0.5), true, muddle, 1.0);

	ALBEDO = albedo.rgb;
	ALPHA = albedo.a;
}
