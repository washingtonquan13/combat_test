// water_droplets.mat: WaterDroplets graph (StormyWater variant), VTX_DisplacementField (muddle_double flow map,
// freq 0.075, turbulence (0.2, 0.2, 0.25)), ForceOpaqueNoShadow, Fresnel_Emissive_Multi, on mid_sphere
// particles (n = 8 double-sided cube-sphere). SpecGlossPbrMaterial lighting via light().
// INFERRED: whether PoE's engine compiles GPU-particle meshes with PARTICLE defined is not in the shader text.
// If it does (and the mat has no ForceCorrectLighting), ComputeLight takes the omni path: direct light =
// intensity * albedo (0), no subsurface or specular. We keep the full SpecGloss path here.
shader_type spatial;
render_mode skip_vertex_transform, blend_mix, depth_draw_opaque, cull_back, shadows_disabled;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"
#include "res://tools/water_lab/hydrosphere/shaders/stormy_water.gdshaderinc"

uniform vec4 scatter_color = vec4(0.12662482, 0.23161948, 0.51972878, 1.9); // PoE: "00. Scatter Color" (srgb)
uniform vec4 depth_color = vec4(0.80163741, 1.0, 0.71697944, 10.0);        // PoE: "01. Depth Color" (srgb)
uniform float subsurface_glow = 5.0;                     // PoE: "04. Subsurface Glow" (water_droplets.mat)
uniform vec2 fresnel_cs = vec2(0.8, 0.4472);             // PoE: Fresnel Center & Steepness (water_droplets.mat)
uniform sampler2D field_tex : filter_linear_mipmap, repeat_enable; // muddle_double (NO SRGB)
uniform vec3 field_turbulence = vec3(0.2, 0.2, 0.25);   // PoE: "00. X Y Z Turbulence Intensity"
uniform float field_freq = 0.075;                        // PoE: "02. Flowmap Frequency"

// PoE: ConstantFloat#2 "11. Turbulence & Foam" {1}, Max with 1e-4.
const float TURB_FOAM = 1.0;

varying vec2 v_planar;
varying float v_tr;
varying float v_rough;

// INFERRED: PoE world (x, y, z) -> Godot (x, -z, y), the port's convention (z is PoE's vertical axis).
vec3 poe_to_godot(vec3 p) {
	return vec3(p.x, -p.z, p.y);
}

void vertex() {
	v_planar = UV * sw_material_freq; // PoE: VertexUV = Material Frequency * (UV * 1)
	// PoE: vertex stage is WorldTransform: world-space tangent frame and offset (vertex turbulence = Turbulence Bias).
	// INFERRED: world vectors are unit length; the normal goes through the normal matrix.
	// On a ~3 cm droplet a several-cm offset crumples the shell: that is the method, not an error.
	mat3 m3 = mat3(MODEL_MATRIX);
	vec3 wn = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	vec3 wt = normalize(m3 * TANGENT);
	vec3 wb = normalize(m3 * BINORMAL);
	vec3 off_w = sw_vertex_offset(v_planar, wn, wt, wb, TIME) * 0.01; // PoE units (cm) -> m
	VERTEX += inverse(m3) * off_w;
	v_world = pet_vertex(VERTEX, NORMAL, TANGENT, BINORMAL, MODEL_MATRIX, VIEW_MATRIX, MODELVIEW_MATRIX, 0.0);
	// PoE: VTX_DisplacementField: uv = world.xy / (freq * 1000) + (seed - 0.5) * 200 (scroll and turbulence
	// speed unset = 0); offset = (2 * rgb - 1) * turbulence * 100 units.
	vec2 poe_xy = v_world.xz * 100.0;
	vec2 fuv = poe_xy / (field_freq * 1000.0) + (INSTANCE_CUSTOM.x - 0.5) * 2.0 * 100.0;
	vec3 fd = (2.0 * textureLod(field_tex, fuv, 0.0).rgb - 1.0) * field_turbulence * 100.0;
	vec3 woff = poe_to_godot(fd) * 0.01;
	v_world += woff;
	VERTEX += mat3(VIEW_MATRIX) * woff;
}

void fragment() {
	float mx = max(TURB_FOAM, 1e-4);
	// PoE: WaterDroplets pixel inputs: turbulence = Max (1), foam_amount = Foam Bias (1.3) * Max (no vertex-colour term).
	SwPixel sp = sw_pixel(v_planar, TIME, mx, sw_foam_bias * mx);
	// PoE: TbnNormal = StormyWaterPixel.normal (perturbed normal through the TBN).
	vec3 n = normalize(TANGENT * sp.normal_ts.x + BINORMAL * sp.normal_ts.y + NORMAL * sp.normal_ts.z);
	float fs = poe_ss(0.1618, 0.8022, sp.foam.a);                    // PoE: SmoothStep#2(foam_color.w)
	float depth = mix(0.0699, 0.1617, poe_ss(0.9527, 0.5595, sp.thickness)); // PoE: Lerp#2 / SmoothStep#0
	float cl = mix(0.015, 0.6, poe_ss(0.0, 0.5, sp.foam_density));   // PoE: Lerp#3, SmoothStep#1 only
	vec3 sub;
	vec3 em;
	vec3 ray = normalize(VERTEX); // PoE: normalize(world_pos - camera), here in view space
	vec4 sc = vec4(srgb_to_lin(scatter_color.rgb), scatter_color.a);
	vec4 dc = vec4(srgb_to_lin(depth_color.rgb), depth_color.a);
	// PoE: SubsurfaceRefraction world_normal = InputWorldNormal@PreLighting, read before this graph's
	// WorldNormal write, so the TBN-mapped normal n. Dispersion 0.145, Blurriness {} = 0 (* 10).
	sw_subsurface(ray, n, TANGENT, BINORMAL, NORMAL, v_planar, sc, dc, depth, subsurface_glow, 0.145, 0.0, cl, sub, em);
	vec3 sub_col = mix(sub, sp.foam.rgb, sp.foam.a); // PoE: Lerp4(subsurface, foam_color, foam.w).xyz
	// PoE: WorldNormal@PreLighting = StormyWaterPixel.normal, the tangent-space vector written as a WORLD normal.
	// INFERRED: mapped PoE world -> Godot world (poe_to_godot), then to view space.
	vec3 nw = normalize(mat3(VIEW_MATRIX) * poe_to_godot(sp.normal_ts));
	NORMAL = nw;
	ALBEDO = sub_col; // PoE: AlbedoColor 0, SubsurfaceColor sub_col (see hs_sphere for the INFERRED mapping)
	SPECULAR = 0.5;   // PoE: SpecularColor 0.04
	v_rough = clamp(1.0 - mix(1.0, 0.3388, fs), 0.0, 1.0); // PoE: Glossiness Lerp#0 -> GlossinessToRoughness
	// NOT IN SOURCE: Godot ambient roughness floor; PoE's alpha floor is in sw_poe_ggx.
	ROUGHNESS = clamp(v_rough, 0.0447, 1.0);
	v_tr = mix(5.0, 0.7944, fs); // PoE: SubsurfaceTranslucency Lerp#1
	// PoE: Fresnel_Emissive_Multi (after WaterDroplets in the mat) reads InputWorldNormal.
	// INFERRED: that is the value WaterDroplets wrote (nw), since the later graph sees the earlier write.
	EMISSION = em * sw_fresnel_emissive(nw, -ray, fresnel_cs.x, fresnel_cs.y);
}

void light() {
	// PoE: ComputeDiffuse subsurface term (front scattering 1) and GGXSpecular, with WorldNormal = nw.
	DIFFUSE_LIGHT += sw_poe_wrap(NORMAL, LIGHT, v_tr) * ATTENUATION * LIGHT_COLOR / PI;
	SPECULAR_LIGHT += sw_poe_ggx(NORMAL, LIGHT, VIEW, v_rough, 0.04) * ATTENUATION * LIGHT_COLOR / PI;
}
