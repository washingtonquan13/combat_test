// water_droplets.mat (WaterDroplets graph = the StormyWater graph, droplet parameters) on mid_sphere
// particles (n = 8 double-sided cube-sphere). ForceOpaqueNoShadow, SpecGlossPbrMaterial lighting via light(), then VTX_DisplacementField
// (muddle_double flow map, freq 0.075, turbulence (0.2, 0.2, 0.25)) in world space.
shader_type spatial;
render_mode skip_vertex_transform, blend_mix, depth_draw_opaque, cull_back, shadows_disabled;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"
#include "res://tools/water_lab/hydrosphere/shaders/stormy_water.gdshaderinc"

uniform vec4 scatter_color = vec4(0.12662482, 0.23161948, 0.51972878, 1.9);
uniform vec4 depth_color = vec4(0.80163741, 1.0, 0.71697944, 10.0);
uniform float subsurface_glow = 5.0;
uniform vec2 fresnel_cs = vec2(0.8, 0.4472);
uniform sampler2D field_tex : filter_linear_mipmap, repeat_enable; // muddle_double (NO SRGB)
uniform vec3 field_turbulence = vec3(0.2, 0.2, 0.25);
uniform float field_freq = 0.075;

varying vec2 v_planar;
varying vec3 v_n;
varying vec3 v_t;
varying vec3 v_b;
varying float v_tr;

void vertex() {
	v_planar = UV * sw_material_freq;
	// WorldTransform stage: the offset is in world units (as is VTX_DisplacementField), so undo the particle's
	// scale per axis (stretch makes it non-uniform). On a ~3 cm droplet a several-cm offset crumples the shell:
	// that is the method, not an error.
	vec3 s = max(vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz)), vec3(1e-5));
	vec3 off = sw_vertex_offset(v_planar, NORMAL, TANGENT, BINORMAL, TIME);
	VERTEX += off * 0.01 / s;
	v_world = pet_vertex(VERTEX, NORMAL, TANGENT, BINORMAL, MODEL_MATRIX, VIEW_MATRIX, MODELVIEW_MATRIX, 0.0);
	// VTX_DisplacementField: uv = world.xy / (freq * 1000) + (seed - 0.5) * 200 (scroll and turbulence
	// speed unset = 0); offset = (2 * rgb - 1) * turbulence * 100 units, PoE world z-down -> Godot.
	vec2 poe_xy = v_world.xz * 100.0;
	vec2 fuv = poe_xy / (field_freq * 1000.0) + (INSTANCE_CUSTOM.x - 0.5) * 2.0 * 100.0;
	vec3 fd = (2.0 * textureLod(field_tex, fuv, 0.0).rgb - 1.0) * field_turbulence * 100.0;
	vec3 woff = vec3(fd.x, -fd.z, fd.y) * 0.01;
	v_world += woff;
	VERTEX += mat3(VIEW_MATRIX) * woff;
}

void fragment() {
	SwPixel sp = sw_pixel(v_planar, TIME, sw_foam_bias);
	vec3 n = normalize(TANGENT * sp.normal_ts.x + BINORMAL * sp.normal_ts.y + NORMAL * sp.normal_ts.z);
	float fs = poe_ss(0.1618, 0.8022, sp.foam.a);
	float depth = mix(0.0699, 0.1617, poe_ss(0.9527, 0.5595, sp.thickness));
	float cl = mix(0.015, 0.6, poe_ss(0.0, 0.5, sp.foam_density));
	vec3 sub;
	vec3 em;
	vec3 ray = normalize(VERTEX);
	vec4 sc = vec4(srgb_to_lin(scatter_color.rgb), scatter_color.a); // "srgb": true in the graph
	vec4 dc = vec4(srgb_to_lin(depth_color.rgb), depth_color.a);
	sw_subsurface(ray, n, TANGENT, BINORMAL, v_planar, sc, dc, depth, subsurface_glow, 0.145, 0.0, cl, sub, em);
	vec3 sub_col = mix(sub, sp.foam.rgb, sp.foam.a);
	NORMAL = n;
	ALBEDO = sub_col;
	SPECULAR = 0.5;
	ROUGHNESS = clamp(1.0 - mix(1.0, 0.3388, fs), 0.0447, 1.0);
	v_tr = mix(5.0, 0.7944, fs);
	EMISSION = em * sw_fresnel_emissive(n, -ray, fresnel_cs.x, fresnel_cs.y);
}

void light() {
	DIFFUSE_LIGHT += sw_poe_wrap(NORMAL, LIGHT, v_tr) * ATTENUATION * LIGHT_COLOR / PI;
	SPECULAR_LIGHT += sw_poe_ggx(NORMAL, LIGHT, VIEW, ROUGHNESS, 0.04) * ATTENUATION * LIGHT_COLOR / PI;
}
