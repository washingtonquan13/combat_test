// water_sphere.mat on the ball (WaterSphere graph + Fresnel_Emissive_Multi). OpaqueNoShadow
// (the node's cast_shadow is off in hydrosphere.gd), SpecGlossPbrMaterial lighting via light().
// Mesh: geo_waterballShape cube-sphere ~0.994 m (99.4 units), node scale = ball-bone scale x 0.8 (may be non-uniform).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"
#include "res://tools/water_lab/hydrosphere/shaders/stormy_water.gdshaderinc"

uniform vec4 scatter_color = vec4(0.12662482, 0.23161948, 0.51972878, 1.9); // rgb as stored, a = 1/free run
uniform vec4 depth_color = vec4(0.80163741, 1.0, 0.71697944, 10.0);
uniform vec2 subsurface_depth = vec2(0.0699, 0.1617);
uniform vec2 subsurface_depth_ss = vec2(0.9527, 0.5595);
uniform float subsurface_glow = 1.5;
uniform float dispersion = 0.145;
uniform float blurriness = 0.0;
uniform vec4 cloudiness = vec4(0.0, 0.5, 0.015, 0.6);
uniform vec2 gloss_range = vec2(1.0, 0.3388);
uniform vec2 gloss_ss = vec2(0.1618, 0.8022);
uniform vec2 translucency = vec2(5.0, 0.7944);
uniform vec2 fresnel_cs = vec2(0.75, 0.6584);
uniform float foam_vertex_alpha = 0.0; // vertex colour w (0 = full foam amount)

varying vec2 v_planar;
varying float v_tr;

void vertex() {
	v_planar = UV * sw_material_freq;
	vec3 off = sw_vertex_offset(v_planar, NORMAL, TANGENT, BINORMAL, TIME);
	// The graph's vertex stage is WorldTransform: the offset is in world units, so undo the node scale
	// per axis (travel_01 squashes the ball non-uniformly).
	VERTEX += off * 0.01 / max(vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz)), vec3(1e-5));
}

void fragment() {
	float fa = sw_foam_bias * pow(clamp(fit_range(foam_vertex_alpha, 1.0, 0.0, 0.0, 1.0), 0.0, 1.0), 0.65);
	SwPixel sp = sw_pixel(v_planar, TIME, fa);
	vec3 n = normalize(TANGENT * sp.normal_ts.x + BINORMAL * sp.normal_ts.y + NORMAL * sp.normal_ts.z);
	float fs = poe_ss(gloss_ss.x, gloss_ss.y, sp.foam.a);
	float gloss = mix(gloss_range.x, gloss_range.y, fs);
	float tr = mix(translucency.x, translucency.y, fs);
	float depth = mix(subsurface_depth.x, subsurface_depth.y, poe_ss(subsurface_depth_ss.x, subsurface_depth_ss.y, sp.thickness));
	float cl = mix(cloudiness.z, cloudiness.w, poe_ss(cloudiness.x, cloudiness.y, sp.foam_density) * clamp(pow(fit_range(foam_vertex_alpha, 1.0, 0.0, 0.0, 1.0), 5.0), 0.0, 1.0));
	vec3 sub;
	vec3 em;
	// Scatter Color and Depth Color are flagged "srgb": true in the graph: decoded to linear (rgb only).
	vec4 sc = vec4(srgb_to_lin(scatter_color.rgb), scatter_color.a);
	vec4 dc = vec4(srgb_to_lin(depth_color.rgb), depth_color.a);
	vec3 ray = normalize(VERTEX);
	sw_subsurface(ray, n, TANGENT, BINORMAL, v_planar, sc, dc, depth, subsurface_glow, dispersion, blurriness * 10.0, cl, sub, em);
	vec3 sub_col = mix(sub, sp.foam.rgb, sp.foam.a);
	NORMAL = n;
	// AlbedoColor = 0; SubsurfaceColor = sub_col. Godot's ALBEDO multiplies both the light() diffuse and
	// the ambient diffuse, which is where PoE uses albedo + subsurface colour.
	ALBEDO = sub_col;
	SPECULAR = 0.5;          // F0 0.04 (ambient reflections)
	ROUGHNESS = clamp(1.0 - gloss, 0.0447, 1.0); // PoE alpha = max(r^2, 2e-3)
	v_tr = tr;
	EMISSION = em * sw_fresnel_emissive(n, -ray, fresnel_cs.x, fresnel_cs.y);
}

void light() {
	DIFFUSE_LIGHT += sw_poe_wrap(NORMAL, LIGHT, v_tr) * ATTENUATION * LIGHT_COLOR / PI;
	SPECULAR_LIGHT += sw_poe_ggx(NORMAL, LIGHT, VIEW, ROUGHNESS, 0.04) * ATTENUATION * LIGHT_COLOR / PI;
}
