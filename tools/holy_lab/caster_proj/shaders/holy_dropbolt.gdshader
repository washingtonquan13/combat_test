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

#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "res://tools/poe_lib/lab_graphs/caster_proj_graphs.gdshaderinc"
#include "holy_sprite.gdshaderinc"

uniform sampler2D tex_bolt : filter_linear_mipmap, repeat_enable;   // strike02_4x1 (our bake)
uniform sampler2D tex_flow : filter_linear_mipmap, repeat_enable;   // flow_muddle_01 (our bake)
PCURVE_U(c_flicker);   // PoE: Flickering Curve [0:0S .515:0F .81:1F 1:1S]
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
	mat4 M = MODEL_MATRIX;
	vec3 sc = holy_model_scale_poe(M);
	// @LocalTransform: VTX_BoltDisplacement, flow freq 1, flow-along power 4, Cap Ends 1.
	// INFERRED order: PoE runs this before Scale/Rotate_Local/RandomScale in LocalTransform;
	// the process shader folds those into MODEL_MATRIX, so here it acts on the raw mesh
	// vertex (the same LocalTransform input up to those factors).
	vec3 lp = VERTEX;
	poeg_vtx_boltdisplacement(lp, UV, COLOR, seed, sc, tex_flow, 1.0, 4.0, bd_flow_speed, bd_mip, bd_xyz, bd_global, 1.0);
	// Lab glue: local -> world per face lock.
	vec3 wn;
	vec3 wp = holy_sprite_world(face_lock, M, INV_VIEW_MATRIX, CAMERA_POSITION_WORLD, lp, NORMAL, wn);
	// @WorldTransform.
	poeg_vtx_jacobsladder(wp, UV, COLOR, seed, sc, jl_amp_var, jl_amp, jl_heat);
	// @WorldTransform_Final.
	poeg_cameradepthbias(wp, CAMERA_POSITION_WORLD, cam_bias_cm);
	HOLY_SPRITE_END
}

void fragment() {
	float seed = v_cus.z;
	float T = POE_T;
	vec4 tmp1 = vec4(0.0);                    // PoE PixelTmp1
	vec4 albedo = vec4(0.0, 1.0, 0.0, 1.0);   // PoE InitMaterial
	vec2 uv = UV;
	// @PixelInit, mat order.
	poeg_selector_particlerandomseed(tmp1, seed);
	poeg_lightning_flicker(tmp1, v_vc, seed, T, flicker_speed, c_flicker);
	// @UVSetup, mat order. PerParticle_VMove: Steepness unset (0, 0), Force Integers unset.
	poeg_perparticle_vmove(uv, seed, vec2(0.0), vmove_range, 0.0);
	poeg_uv_ctrls(uv, uv_ctrls);
	// @UVSetup_Calc.
	poeg_uv_randomflipv(uv, seed);
	// @UVSetup/Texturing_Init/Texturing. AlphaTest threshold 0: clip(a - 0) never discards.
	poeg_lightning_main(albedo, tmp1, uv, v_vc, steep_vib, tex_bolt, decay_power, bolt_color);

	ALBEDO = albedo.rgb;
	ALPHA = albedo.w;
}
