// LAB ONLY. PoE2 light_proj_dropbolt_01_r.mat (light_proj_impact.pet, emitter E4),
// dropbolt crossed-quad mesh, face lock Along (full world basis from the process).
// Stack (PoE mat order): ForceAlpha, LifetimeData_to_VertexColor [process: COLOR.a],
// DisableLighting, DisableZWrites, Selector_ParticleRandomSeed, PerParticle_VMove,
// UV_CTRLs, UV_RandomFlipV, Lightning_Main, Lightning_Flicker, Scale_OverLife [process],
// Rotate_Local x2 [process], VTX_JacobsLadder, VTX_BoltDisplacement,
// IndirectLightMult 0.35 (no-op unlit), MeshParticle_RandomScale [process],
// CameraDepthBias.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;

#include "holy_common.gdshaderinc"
#include "holy_sprite.gdshaderinc"

uniform sampler2D tex_bolt : filter_linear_mipmap, repeat_enable;   // strike02_4x1 (our bake)
uniform sampler2D tex_flow : filter_linear_mipmap, repeat_enable;   // flow_muddle_01 (our bake)
HCURVE_U(c_flicker);   // PoE: Flickering Curve [0:0S .515:0F .81:1F 1:1S]
uniform vec4 uv_ctrls = vec4(-0.75, -0.5, -0.5, 0.0);   // PoE: Scale & Move UV
uniform vec2 vmove_range = vec2(-10.0, 10.0);           // PoE: Min & Max Variance
uniform vec2 steep_vib = vec2(0.7450000047683716, 0.39100000262260437);   // PoE
uniform vec3 bolt_color = vec3(0.1658163070678711, 0.12103798985481262, 0.06708960235118866);   // PoE
uniform float decay_power = 1.0;          // PoE
uniform vec2 flicker_speed = vec2(-7.5, 67.5);   // PoE
uniform float jl_amp = 20.0;              // PoE: Amplitude
uniform float jl_amp_var = 1.0;           // PoE: Amplitude Variance
uniform float jl_heat = 0.5;              // PoE: Heat Field Curve
uniform vec3 bd_xyz = vec3(0.5);          // PoE: XYZ Amplitude
uniform float bd_global = 0.25;           // PoE: Global Amplitude
uniform float bd_flow_speed = 0.5;        // PoE: Flow Along Bolt Speed
uniform float bd_mip = 5.0;               // PoE: Flow Map Mip
uniform float cam_bias_cm = 20.0;         // PoE: Camera Distance Bias

void vertex() {
	v_vc = COLOR;
	v_cus = INSTANCE_CUSTOM;
	float seed = INSTANCE_CUSTOM.z;
	float vcw = COLOR.a;
	mat4 M = MODEL_MATRIX;
	vec3 sc = holy_model_scale_poe(M);
	// PoE VTX_BoltDisplacement (@LocalTransform), PoE local frame:
	//   uvb = meshUV * 1 * sqrt(scale.y) + (0, pow(vc.w, 4) * .5); flow = tex lod 5
	//   sgn = floor(Noise33(seed) * 2) * 2 - 1; amp = XYZ * sgn * .25
	//   ang = RGBToTbn(flow) * amp * 3.14 * sat(scale.y) * sat(4 v (1 - v) + sat(1 - CapEnds))
	//   pos = Rotate3(ang, pos)
	// INFERRED: Noise33 = holy_hash33 on vec3(seed); ModelTransformDecompose.scale =
	// basis column lengths. INFERRED order: PoE runs this before Scale/Rotate_Local/RandomScale
	// in LocalTransform; the process shader folds those into MODEL_MATRIX, so here it acts
	// on the raw mesh vertex (the same LocalTransform input up to those factors).
	vec2 uvb = UV * 1.0 * sqrt(sc.y) + vec2(0.0, pow(vcw, 4.0) * bd_flow_speed);
	vec3 flow = textureLod(tex_flow, uvb, bd_mip).rgb;
	vec3 n33 = holy_hash33(vec3(seed));
	vec3 sgn = floor(n33 * 2.0) * 2.0 - 1.0;
	vec3 ang = (flow * 2.0 - 1.0) * (bd_xyz * sgn * bd_global) * 3.14 * holy_sat(sc.y);
	ang *= holy_sat(4.0 * UV.y * (1.0 - UV.y) + holy_sat(1.0 - 1.0));
	vec3 lp = holy_p2g_dir(holy_rot3(ang, holy_g2p_dir(VERTEX)));
	vec3 wn;
	vec3 wp = holy_sprite_world(face_lock, M, INV_VIEW_MATRIX, CAMERA_POSITION_WORLD, lp, NORMAL, wn);
	// PoE VTX_JacobsLadder (@WorldTransform), PoE world z (cm):
	//   h3 = pow(vc.w, .5); amp = -(sat(URV(seed).y + sat(1 - var)) * 20) * sat(1 - frac(h3))
	//   k = SS(sat(1 - frac(h3)), sat(URV.z * (0 - 0) + 0))(meshUV.y)
	//   z += amp * 4 k (1 - k) * sat(sqrt(scale.y))
	// INFERRED: UniqueRandomValue = holy_hash33(vec3(seed)).
	vec3 urv = holy_hash33(vec3(seed));
	float h3 = pow(vcw, jl_heat);
	float amp = -(holy_sat(urv.y + holy_sat(1.0 - jl_amp_var)) * jl_amp) * holy_sat(1.0 - fract(h3));
	float st = holy_sat(urv.z * (0.0 - 0.0) + 0.0);
	float k = holy_ss(holy_sat(1.0 - fract(h3)), st, UV.y);
	vec3 pp = holy_g2p(wp);
	pp.z += amp * (4.0 * k * (1.0 - k)) * holy_sat(sqrt(sc.y));
	wp = holy_p2g(pp);
	wp = holy_cam_bias(wp, CAMERA_POSITION_WORLD, cam_bias_cm);
	HOLY_SPRITE_END
}

void fragment() {
	float seed = v_cus.z;
	float vcw = v_vc.a;
	float T = HOLY_T;
	vec4 tmp1 = vec4(0.0);
	// PoE Selector_ParticleRandomSeed (@PixelInit): tmp1.w = HS(NodeID1, seed, NodeID0).y.
	tmp1.w = holy_hs(vec3(holy_nid(41.0), seed, holy_nid(40.0))).y;
	// PoE Lightning_Flicker (@PixelInit):
	//   h = HS(seed, NodeID1, NodeID0); s = T * lerp(-7.5, 67.5, h.y) + vc.w
	//   tmp1.z = sat(SS(.55, .95)(Noise31(s + h.z, s + h.x, h.z)) * curve(1 - vc.w))
	vec3 hf = holy_hs(vec3(seed, holy_nid(91.0), holy_nid(90.0)));
	float s = T * mix(flicker_speed.x, flicker_speed.y, hf.y) + vcw;
	float fn = holy_vn(vec3(s + hf.z, s + hf.x, hf.z));
	tmp1.z = holy_sat(holy_ss(0.55, 0.95, fn) * HCURVE(c_flicker, 1.0 - vcw));
	// PoE PerParticle_VMove (@UVSetup): v += lerp(f, trunc(f), 0), f = fit(SS(0, 0)(HS(NodeID0, seed, NodeID1).y), 0..1 -> -10..10).
	vec2 uv = UV;
	float hv = holy_hs(vec3(holy_nid(50.0), seed, holy_nid(51.0))).y;
	float f = mix(vmove_range.x, vmove_range.y, holy_ss(0.0, 0.0, hv));
	uv.y += mix(f, trunc(f), 0.0);
	// PoE UV_CTRLs: scale = FitRange(xy; 0..1 -> 1..2) = 1 + xy; ScaleUVMaya pivot (0,1); + zw.
	uv = holy_scale_uv_maya(uv, 1.0 + uv_ctrls.xy) + uv_ctrls.zw;
	// PoE UV_RandomFlipV (@UVSetup_Calc).
	uv.y = mix(uv.y, 1.0 - uv.y, holy_sat(floor(seed * 2.0)));
	// PoE Lightning_Main. ($0 atlas UV and $1 frame index are computed but unused in the source.)
	vec4 t2 = texture(tex_bolt, uv);
	float p3 = pow(vcw, decay_power);
	float a4 = t2.x - (1.0 - holy_sat(p3));
	float a5 = holy_sat(a4) - tmp1.x;
	float a6 = holy_ss(0.0, steep_vib.x, holy_sat(a5));
	float a7 = t2.x - tmp1.y - tmp1.z;
	float a = holy_sat(holy_sat(a6) * holy_sat(a7));
	float vv = holy_sat(a * (1.0 - steep_vib.y) + steep_vib.y);
	vec3 rgb = holy_vibrance(vv, bolt_color) * (bolt_color * 100.0);
	// PoE AlphaTest threshold 0: clip(a - 0) never discards (a >= 0).
	ALBEDO = rgb;
	ALPHA = a;
}
