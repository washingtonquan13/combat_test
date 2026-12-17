// PoE staffheat.mat (stafffx.epk): 0 animation_timeline, 1 staffeffects (holy_firebeam graph),
// 2 fadebytime_nooverride, 3 animation_tochannel.
// Lab mesh: CylinderMesh stand-in staff (top_level). INFERRED: no force-blend node; drawn additive.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform float start_time = 0.0;   // PoE StartTime (materials.gd sets it at creation)
// NOT IN SOURCE: PoE TimelineFloat (epk timeline position) is not available; 1 = fully on.
uniform float timeline = 1.0;
uniform float time_override = -1.0;
#define SH_T (time_override >= 0.0 ? time_override : TIME)
varying float v_d;

float sh_ss(float c, float s, float x) {
	float p = clamp(2.0 / max(1e-3, 1.0 - s) - 1.0, -1e5, 1e5);
	float hi_d = 1.0 - c;
	float hi = abs(hi_d) > 1e-6 ? clamp((1.0 - max(c, x)) / hi_d, 0.0, 1.0) : 0.0;
	float lo = abs(c) > 1e-6 ? clamp(min(c, x) / c, 0.0, 1.0) : 0.0;
	return 1.0 - c + (-pow(hi, p) * hi_d + pow(lo, p) * c);
}
vec3 sh_vibrance(float v, vec3 color) {
	float s = clamp(3.0 * v * v - 2.0 * v * v * v, 0.0, 1.0);
	return pow(vec3(s), 1.0 / (color + 1e-6));
}

void vertex() {
	// @WorldTransform 1: pos += N .01 cm; d = pos.z / -100 (PoE world z, cm).
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
	wp = wp + wn * 0.0001;
	// PoE z = -Godot y * 100 (poe_g2p), so z / -100 = Godot world y in m.
	v_d = (-wp.y * 100.0) / -100.0;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(wp, 1.0)).xyz;
}

void fragment() {
	// @VertexInit / PixelInit 0: Tmp5.w = curve [0:0 1:1](TimelineFloat).
	float tw = timeline;
	// INFERRED: ALB before node 1 = (1, 1, 1, 1); EM = 0.
	vec4 alb = vec4(1.0);
	vec3 em = vec3(0.0);
	// @Texturing_Init 1: Color (.7, .40698, .21).
	vec3 col = vec3(0.699999988079071, 0.4069799780845642, 0.21000000834465027);
	float s3 = sh_ss(1.0, 0.4000000059604645, v_d);
	em = em + sh_vibrance(clamp(s3 * 0.6650000214576721, 0.0, 1.0), col) * (col * 10.0);
	alb.rgb = vec3(0.0);
	// @Texturing 3: Channel 1, Operation 1: a = sat(a - curve[0:1 1:0](Tmp5.w)).
	alb.a = clamp(alb.a - (1.0 - tw), 0.0, 1.0);
	// @PreLighting 2: FadeOut .48, Time Speed 2. INFERRED: Noise_tex None samples white (1).
	float f0 = (SH_T - start_time) * 2.0;
	float f1 = mix(f0, 1.0 - f0, 0.479999989271164);
	float f2 = alb.a * 1.0;
	alb.a = clamp(alb.a * (clamp(f1, 0.0, 1.0) * 2.0 + (f2 - 1.0)), 0.0, 1.0);
	ALBEDO = alb.rgb + em;
	ALPHA = alb.a;
}
