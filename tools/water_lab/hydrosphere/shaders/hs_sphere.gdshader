// water_sphere.mat on the ball: WaterSphere graph + Fresnel_Emissive_Multi. OpaqueNoShadow
// (the node's cast_shadow is off in hydrosphere.gd), SpecGlossPbrMaterial lighting via light().
// Mesh: geo_waterballShape cube-sphere ~0.994 m (99.4 units), node scale = ball-bone scale x 0.8 (may be non-uniform).
// INFERRED: the ball is an .ao mesh, not a particle, so the PARTICLE / FORCE_OMNILIGHT light path does not apply.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;
#include "res://tools/water_lab/hydrosphere/pet_sprite.gdshaderinc"
#include "res://tools/water_lab/hydrosphere/shaders/stormy_water.gdshaderinc"

uniform vec4 scatter_color = vec4(0.12662482, 0.23161948, 0.51972878, 1.9); // PoE: "00. Scatter Color" (srgb), a = 1/free run
uniform vec4 depth_color = vec4(0.80163741, 1.0, 0.71697944, 10.0);        // PoE: "01. Depth Color" (srgb)
uniform vec2 subsurface_depth = vec2(0.0699, 0.1617);   // PoE: "08. Subsurface Depth"
uniform vec2 subsurface_depth_ss = vec2(0.9527, 0.5595); // PoE: ConstantPixel2#3 (SmoothStep#0 centre, steepness)
uniform float subsurface_glow = 1.5;                     // PoE: "04. Subsurface Glow" (water_sphere.mat)
uniform float dispersion = 0.145;                        // PoE: "06. Dispersion"
uniform float blurriness = 0.0;                          // PoE: "03. Blurriness" {} = 0, then MultiplyConst 10
uniform vec4 cloudiness = vec4(0.0, 0.5, 0.015, 0.6);    // PoE: "05. Cloudiness & Cloudiness Color"
uniform vec2 gloss_range = vec2(1.0, 0.3388);            // PoE: ConstantPixel2#1 (Lerp#0)
uniform vec2 gloss_ss = vec2(0.1618, 0.8022);            // PoE: ConstantPixel2#7 (SmoothStep#2)
uniform vec2 translucency = vec2(5.0, 0.7944);           // PoE: ConstantPixel2#2 (Lerp#1)
uniform vec2 fresnel_cs = vec2(0.75, 0.6584);            // PoE: Fresnel Center & Steepness (water_sphere.mat)

// PoE: ConstantFloat#2 "11. Turbulence & Foam" {1}, Max with ConstantFloat#3 1e-4.
const float TURB_FOAM = 1.0;
// PoE: FromVertexColor.w = VertexColor@VertexOutput_Calc .w = Zero.
const float FOAM_VERTEX_ALPHA = 0.0;

varying vec2 v_planar;
varying float v_tr;
varying float v_rough;

void vertex() {
	v_planar = UV * sw_material_freq; // PoE: VertexUV = Material Frequency * (UV * Material Frequency Bias 1)
	// PoE: vertex stage is WorldTransform: tangent/binormal/normal and the offset are in world space.
	// INFERRED: world vectors are unit length; the normal goes through the normal matrix.
	mat3 m3 = mat3(MODEL_MATRIX);
	vec3 wn = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	vec3 wt = normalize(m3 * TANGENT);
	vec3 wb = normalize(m3 * BINORMAL);
	vec3 off_w = sw_vertex_offset(v_planar, wn, wt, wb, TIME) * 0.01; // PoE units (cm) -> m
	VERTEX += inverse(m3) * off_w;
	// PoE: VertexNormal / Tangent / Binormal pass through unchanged (not re-derived after displacement).
}

void fragment() {
	float mx = max(TURB_FOAM, 1e-4);
	float vfit = poe_fit(FOAM_VERTEX_ALPHA, 1.0, 0.0, 0.0, 1.0); // PoE: FitRange {1; 0; 1} (out 0..1)
	// PoE: foam_amount = (Max * Foam Bias) * pow(saturate(FitRange(w)), 0.65)
	float fa = mx * sw_foam_bias * pow(clamp(vfit, 0.0, 1.0), 0.65);
	// PoE: turbulence = FromVertexColor.x (Turbulence Bias) * Max
	SwPixel sp = sw_pixel(v_planar, TIME, sw_turbulence * mx, fa);
	// PoE: TbnNormal = StormyWaterPixel.normal; WorldNormal@PreLighting = InputWorldNormal (pass-through).
	vec3 n = normalize(TANGENT * sp.normal_ts.x + BINORMAL * sp.normal_ts.y + NORMAL * sp.normal_ts.z);
	float fs = poe_ss(gloss_ss.x, gloss_ss.y, sp.foam.a);         // PoE: SmoothStep#2(foam_color.w)
	float gloss = mix(gloss_range.x, gloss_range.y, fs);          // PoE: Glossiness = Lerp#0
	float tr = mix(translucency.x, translucency.y, fs);           // PoE: SubsurfaceTranslucency = Lerp#1
	float depth = mix(subsurface_depth.x, subsurface_depth.y, poe_ss(subsurface_depth_ss.x, subsurface_depth_ss.y, sp.thickness));
	// PoE: cloudiness = Lerp(z, w, SmoothStep#1(foam_density) * saturate(pow(FitRange(w), 5)))
	float cl = mix(cloudiness.z, cloudiness.w, poe_ss(cloudiness.x, cloudiness.y, sp.foam_density) * clamp(pow(vfit, 5.0), 0.0, 1.0));
	vec3 sub;
	vec3 em;
	vec4 sc = vec4(poe_srgb(scatter_color.rgb), scatter_color.a);
	vec4 dc = vec4(poe_srgb(depth_color.rgb), depth_color.a);
	vec3 ray = normalize(VERTEX); // PoE: normalize(world_pos - camera), here in view space
	// PoE: SubsurfaceRefraction world_normal = InputWorldNormal (the TBN-mapped StormyWater normal), tbn_basis = InputTbnBasis.
	sw_subsurface(ray, n, TANGENT, BINORMAL, NORMAL, v_planar, sc, dc, depth, subsurface_glow, dispersion, blurriness * 10.0, cl, sub, em);
	vec3 sub_col = mix(sub, sp.foam.rgb, sp.foam.a); // PoE: SubsurfaceColor = Lerp4(subsurface, foam_color, foam.w).xyz
	NORMAL = n;
	// PoE: AlbedoColor = 0; SubsurfaceColor = sub_col. INFERRED: Godot's ALBEDO multiplies both the light()
	// diffuse and the ambient diffuse, which is where PoE uses albedo + subsurface colour.
	ALBEDO = sub_col;
	SPECULAR = 0.5; // PoE: SpecularColor 0.04 (Godot 0.5 = F0 0.04 for ambient reflections)
	v_rough = clamp(1.0 - gloss, 0.0, 1.0); // PoE: GlossinessToRoughness
	// NOT IN SOURCE: Godot ambient roughness floor; PoE's alpha floor max(r^2, 2e-3) is applied in sw_poe_ggx.
	ROUGHNESS = clamp(v_rough, 0.0447, 1.0);
	v_tr = tr;
	// PoE: Fresnel_Emissive_Multi on the emissive, FresnelFactor uses InputWorldNormal (= n).
	// Fresnel Center & Steepness = fresnel_cs, Fresnel Exponent 0.1.
	poeg_fresnel_emissive_multi(em, n, -ray, fresnel_cs, 0.1);
	EMISSION = em;
}

void light() {
	// PoE: ComputeDiffuse subsurface term (front scattering 1) and GGXSpecular.
	DIFFUSE_LIGHT += sw_poe_wrap(NORMAL, LIGHT, v_tr) * ATTENUATION * LIGHT_COLOR / PI;
	SPECULAR_LIGHT += sw_poe_ggx(NORMAL, LIGHT, VIEW, v_rough, 0.04) * ATTENUATION * LIGHT_COLOR / PI;
}
