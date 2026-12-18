// LAB/REFERENCE ONLY: PoE2 water renderer (renderer/water.ffx) lab material. Never ships.
// Put on a flat, finely subdivided plane (PlaneMesh with ~100+ subdivisions) lying at the water level.
//
// lab_water_mode:
//   0 = ocean   (GetTotalWaveSurfaceNumerical: tidal/clashing shore waves + wind, shoreline map driven)
//   1 = flowing (GetFlowingSurface: river water following the flowmap)
//   2 = uv      (GetTotalWaveSurfaceUV: legacy general/uvwater.fxgraph wind waves in mesh UV space)
// All three finish with BuildWaterRefraction (screen-space refraction, dispersion, caustics, SSR, foam).
//
// Engine data PoE provides that the lab feeds by hand (all unverified-partial):
//   * lab_shoreline_tex / lab_flowmap_tex: PoE bakes these from the level terrain. Flat defaults (black) give open
//     water with zero shore intensity (wind waves only) and zero flow.
//   * lab_wave_data_tex / lab_wave_gradient_tex: PoE swell LUTs (u = tide phase, v = shore distance).
//   * lab_surface_tex: wave height texture, r = height, gb = height gradient. lab_distortion_tex: rgba noise
//     (0.5 = no offset). lab_water_tex: foam texture (rgba). lab_caustics_tex: caustics pattern (g used).
//     Any tiling NoiseTexture2D will do for a look test; the encodings above are what PoE expects.
//   * Engine lighting is replaced by one directional light + ambient + PoE's procedural sky as the
//     environment reflection (see poe_water_apply_surface_lighting).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded;

#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "res://tools/poe_lib/poe_water.gdshaderinc"

uniform int lab_water_mode : hint_range(0, 2) = 0;
uniform int lab_debug_view : hint_range(0, 4) = 0; // 0 final, 1 foam, 2 surface normal, 3 Godot vs depth-rebuilt scene normal, 4 water_to_terrain

group_uniforms material; // PoeWaterProps
uniform vec4 lab_water_color_open : source_color = vec4(0.1, 0.19, 0.22, 0.01);
uniform float lab_water_wind_intensity = 1.0;
uniform float lab_water_caustics_mult = 1.0;
uniform float lab_water_refraction_index = 1.33;
uniform float lab_water_dispersion = 0.1;
uniform float lab_water_reflectiveness = 1.0;
uniform float lab_water_clarity = 0.0;
uniform float lab_water_uv_freq_mult = 1.0;  // uv mode only
uniform float lab_water_uv_time_mult = 1.0;  // uv mode only
uniform float lab_water_terrain_mult = 0.01; // BuildWaterRefraction lab_water_terrain_mult (uv path passes 1e3); unverified-partial
uniform bool lab_water_force_tracing_step = false; // FORCE_TRACING_STEP

group_uniforms pass_globals; // PoeWaterGlobals (unverified-partial: PoE per-scene pass uniforms)
uniform vec4 lab_water_color_terrain : source_color = vec4(0.12, 0.16, 0.1, 0.05);
uniform vec2 lab_water_wind_direction = vec2(1.0, 0.0);
uniform float lab_water_wind_speed = 1.0;
uniform float lab_water_directionness : hint_range(0.0, 1.0) = 0.5;
uniform float lab_water_swell_intensity = 1.0;
uniform float lab_water_swell_height = 50.0;
uniform float lab_water_swell_angle = 0.0;
uniform float lab_water_swell_period = 1.0;
uniform float lab_water_flow_intensity = 1.0;
uniform float lab_water_flow_foam = 1.0;
uniform float lab_shoreline_sum_longitude = 1.0;
uniform vec4 lab_shoreline_coords_minmax = vec4(-5000.0, -5000.0, 5000.0, 5000.0); // PoE world cm, xy min / xy max
uniform vec4 lab_flowmap_minmax = vec4(-5000.0, -5000.0, 5000.0, 5000.0);          // PoE world cm
uniform float lab_water_subsurface_scattering = 0.0;
uniform bool lab_water_debug = false;

group_uniforms lighting; // engine lighting stand-in (unverified-partial)
uniform vec3 lab_light_direction = vec3(0.5, 0.7, 0.3); // Godot world, towards the light
uniform vec3 lab_light_color : source_color = vec3(1.0, 0.95, 0.85);
uniform vec3 lab_ambient_color : source_color = vec3(0.08, 0.1, 0.12);
uniform float lab_environment_intensity = 0.15;

group_uniforms engine_textures; // flat defaults; see header
uniform sampler2D lab_surface_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D lab_distortion_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D lab_water_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D lab_caustics_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D lab_shoreline_tex : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D lab_flowmap_tex : hint_default_black, filter_linear, repeat_disable;
uniform sampler2D lab_wave_data_tex : hint_default_black, filter_linear, repeat_enable;
uniform sampler2D lab_wave_gradient_tex : hint_default_black, filter_linear, repeat_enable;

uniform sampler2D lab_screen_tex : hint_screen_texture, filter_nearest;
uniform sampler2D lab_depth_tex : hint_depth_texture, filter_linear;
uniform sampler2D lab_normal_rough_tex : hint_normal_roughness_texture, filter_nearest;

varying vec3 v_poe_plane_pos; // undisplaced PoE world position (cm)

PoeWaterProps lab_water_props() {
	return poe_water_init_props(lab_water_color_open, lab_water_wind_intensity, lab_water_caustics_mult, lab_water_refraction_index, lab_water_dispersion, lab_water_reflectiveness, lab_water_clarity);
}

PoeWaterGlobals lab_water_globals() {
	PoeWaterGlobals g;
	g.water_color_terrain = lab_water_color_terrain;
	g.wind_direction = normalize(lab_water_wind_direction);
	g.wind_speed = lab_water_wind_speed;
	g.directionness = lab_water_directionness;
	g.swell_intensity = lab_water_swell_intensity;
	g.swell_height = lab_water_swell_height;
	g.swell_angle = lab_water_swell_angle;
	g.swell_period = lab_water_swell_period;
	g.flow_intensity = lab_water_flow_intensity;
	g.flow_foam = lab_water_flow_foam;
	g.sum_longitude = lab_shoreline_sum_longitude;
	g.shoreline_aabb = lab_shoreline_coords_minmax;
	g.flowmap_aabb = lab_flowmap_minmax;
	g.subsurface_scattering = lab_water_subsurface_scattering;
	g.debug = lab_water_debug;
	return g;
}

void vertex() {
	vec3 gw = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 pw = poe_g2p(gw);
	v_poe_plane_pos = pw;
	float t = POE_T;
	PoeWaterProps props = lab_water_props();
	PoeWaterGlobals g = lab_water_globals();
	// Procedural waves in vertex(): the same planar state the fragment solver uses, height only.
	// All wave texture reads in these paths are textureLod(..., 0.0).
	// unverified-partial: the vertex stage has no gbuffer depth; a deep-water value is used.
	float h = 0.0;
	if (lab_water_mode == 0) {
		h = poe_water_ocean_state(lab_surface_tex, lab_distortion_tex, lab_water_tex, lab_shoreline_tex, lab_wave_data_tex, lab_wave_gradient_tex, pw.xy, 1e4, t, true, props, g).height_field.x;
	} else if (lab_water_mode == 1) {
		h = poe_water_flowing_state(lab_surface_tex, lab_distortion_tex, lab_flowmap_tex, pw, 1e4, t, true, g).height_field.x;
	}
	// PoE height lifts the surface along -Z (cm) = Godot +Y (m).
	vec3 lift = (inverse(MODEL_MATRIX) * vec4(0.0, h * 0.01, 0.0, 0.0)).xyz;
	VERTEX += lift;
}

void fragment() {
	float t = POE_T;
	PoeWaterProps props = lab_water_props();
	PoeWaterGlobals g = lab_water_globals();
	PoeWaterScreen sc;
	sc.proj = PROJECTION_MATRIX;
	sc.inv_proj = INV_PROJECTION_MATRIX;
	sc.view = VIEW_MATRIX;
	sc.inv_view = INV_VIEW_MATRIX;
	sc.screen_size = VIEWPORT_SIZE;

	vec3 cam = poe_g2p(CAMERA_POSITION_WORLD);
	vec3 surf_world = poe_g2p((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	// opaque scene point under this pixel (PoE ReadNonlinearDepth -> GetWorldPoint)
	vec3 bottom = poe_water_get_world_point(SCREEN_UV, poe_water_read_nonlinear_depth(lab_depth_tex, SCREEN_UV), sc);
	float bottom_dist = length(bottom - cam);

	PoeWaterVolumeState vs;
	float wtm = lab_water_terrain_mult;
	if (lab_water_mode == 0) {
		vs = poe_water_surface_numerical(lab_surface_tex, lab_distortion_tex, lab_water_tex, lab_shoreline_tex, lab_wave_data_tex, lab_wave_gradient_tex, v_poe_plane_pos, cam, bottom_dist, t, props, g);
	} else if (lab_water_mode == 1) {
		vs = poe_water_flowing_surface(lab_surface_tex, lab_distortion_tex, lab_flowmap_tex, v_poe_plane_pos, cam, bottom_dist - length(v_poe_plane_pos - cam), t, g);
	} else {
		vec3 tw = poe_g2p_dir((INV_VIEW_MATRIX * vec4(TANGENT, 0.0)).xyz);
		vec3 bw = poe_g2p_dir((INV_VIEW_MATRIX * vec4(BINORMAL, 0.0)).xyz);
		vec3 nw = poe_g2p_dir((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		vs = poe_water_surface_uv(lab_surface_tex, UV, surf_world, tw, bw, nw, t, lab_water_uv_freq_mult, lab_water_uv_time_mult, props, g);
		wtm = 1e3; // legacy uvwater passes 1e3
	}

	// gbuffer_depth for BuildWaterRefraction: water column along the view ray (bottom - surface distance).
	float gbd = bottom_dist - length(vs.world_pos - cam);
	vec3 ld = normalize(poe_g2p_dir(lab_light_direction));
	float wtr;
	vec4 col = poe_water_build_refraction(lab_screen_tex, lab_depth_tex, lab_distortion_tex, lab_caustics_tex, vs, gbd, wtm, cam, t, lab_water_force_tracing_step, ld, lab_light_color, lab_ambient_color, lab_environment_intensity, props, g, sc, wtr);
	if (wtr > 0.999999) discard; // PoE: water fully replaced by terrain here

	vec3 outc = col.rgb;
	if (lab_debug_view == 1) {
		outc = vs.wave_state.foam_color.rgb * vs.wave_state.foam_color.a;
	} else if (lab_debug_view == 2) {
		outc = vs.normal * 0.5 + 0.5;
	} else if (lab_debug_view == 3) {
		// left: Godot's scene normal buffer (view space), right: PoE GetScreenDepthNorm (rebuilt from depth, world)
		vec3 gn = textureLod(lab_normal_rough_tex, SCREEN_UV, 0.0).xyz * 2.0 - 1.0;
		vec3 dn = poe_water_get_screen_depth_norm(lab_depth_tex, SCREEN_UV, 50.0, sc);
		outc = SCREEN_UV.x < 0.5 ? gn * 0.5 + 0.5 : dn * 0.5 + 0.5;
	} else if (lab_debug_view == 4) {
		outc = vec3(wtr);
	}
	ALBEDO = outc;
	ALPHA = 1.0;
}
