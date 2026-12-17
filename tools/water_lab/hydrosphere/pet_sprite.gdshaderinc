// Shared helpers for the Hydrosphere draw shaders.
// Draw shaders use render_mode skip_vertex_transform and call v_world = pet_vertex() so the same shader
// serves camera-facing quads (face 0) and local-basis meshes (face 2) written by
// pet_emitter_process.gdshader. COLOR.a = the emitter's alpha curve, INSTANCE_CUSTOM.y = age 0..1,
// INSTANCE_CUSTOM.z = random rotation angle.

uniform int face = 0;
// Only shaders that #define PET_SOFT_FADE before the include get the depth texture: Godot moves any
// material that reads the depth texture into the transparent pass, which would take the opaque ball
// out of the screen copy the caustic shimmer refracts.
#ifdef PET_SOFT_FADE
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
#endif

varying vec3 v_world;

// PoE "SmoothStep" node: an S-curve through (c, c); steepness 0 is linear, near 1 is a step.
float poe_ss(float c, float steep, float x) {
	float p = clamp(2.0 / max(1e-3, 1.0 - steep) - 1.0, -1e5, 1e5);
	float cl = (abs(c) < 1e-4) ? 1e-4 : c; // keep the sign: a negative centre (ground mask -0.0035) gives lo = c
	float ch = (abs(1.0 - c) < 1e-4) ? 1e-4 : 1.0 - c;
	float lo = pow(clamp(min(c, x) / cl, 0.0, 1.0), p) * c;
	float hi = pow(clamp((1.0 - max(c, x)) / ch, 0.0, 1.0), p) * (1.0 - c);
	return 1.0 - c - hi + lo;
}

// PoE "FitRange" / "FitRangeFromInput": ((v - in_min) x (out_max - out_min) / divisor) + out_min, the
// divisor (in_max - in_min) replaced by 1 when it is 0. Not saturated.
float fit_range(float v, float a, float b, float c, float d) {
	float dv = b - a;
	return (v - a) * (d - c) / (dv != 0.0 ? dv : 1.0) + c;
}

// PoE "Power": pow(max(abs(base), 1e-7), exp).
float pet_pow(float b, float e) {
	return pow(max(abs(b), 1e-7), e);
}

// Colour parameters flagged "srgb": true in a .mat are decoded to linear before use.
// INFERRED: the decode curve is not in the extracted shaders; the piecewise sRGB curve the Siren port uses.
vec3 pet_srgb_to_lin(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

// PoE "ScaleUVMaya": the pivot is in Maya UV space, so real_pivot = (p.x, 1 - p.y).
vec2 pet_scale_uv_maya(vec2 uv, vec2 scale, vec2 pivot) {
	vec2 rp = vec2(pivot.x, 1.0 - pivot.y);
	return (uv - rp) * scale + rp;
}

// PoE RGBMult_Albedo_HDR (Texturing): RemapHueInput(tint x albedo x FinalIntensity, hue 1,
// saturation FitRange(clamp(Saturation 0, -1, 1); 0..1 -> 0.5..1) = 0.5, brightness 0.5).
// RemapHueHelper: angle = hue / 180 x 3.1425 (PoE's pi), Rodrigues turn about the grey axis, + (2 x
// brightness - 1) = 0, then lerp(Rec.601 luma, c, 2 x saturation = 1) = c. `tint` is the mat's sRGB-flagged value.
vec3 pet_rgbmult(vec3 albedo, vec3 tint_srgb, float final_intensity) {
	vec3 c = pet_srgb_to_lin(tint_srgb) * albedo * final_intensity;
	float ang = (1.0 / 180.0) * 3.1425;
	vec3 k = vec3(0.57735);
	float ca = cos(ang);
	vec3 h = c * ca + cross(k, c) * sin(ang) + k * dot(k, c) * (1.0 - ca);
	vec3 b = h + (0.5 * 2.0 - 1.0);
	float i = dot(b, vec3(0.299, 0.587, 0.114));
	return mix(vec3(i), b, 0.5 * 2.0);
}

// PoE MuddleTex_ByAlpha (UVSetup), defaults "Sample from Vertex UV" false, "Random UV Per Particle" false,
// Mip Level 0 (lod = 10 x 0), Alpha Power Curve 1, Alpha Range (0, 1), U & V Intensity (1, 1):
// uv + (flow.SampleLod(uv x freq + scroll x t, 0).xy - 0.5) x FitRange(sat(FitRange(pow(sat(a), 1); 0..1)); 0..1 -> v0..v1).
vec2 pet_muddle_by_alpha(sampler2D flow, vec2 uv, float freq, vec2 scroll, float t, float a, float v0, float v1) {
	float p = clamp(fit_range(pet_pow(clamp(a, 0.0, 1.0), 1.0), 0.0, 1.0, 0.0, 1.0), 0.0, 1.0);
	float k = fit_range(p, 0.0, 1.0, v0, v1);
	return uv + (textureLod(flow, uv * freq + scroll * t, 0.0).xy - 0.5) * k * vec2(1.0);
}

float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

vec2 muddle_uv(sampler2D mtex, vec2 uv, float freq, vec2 scroll, float t, float intensity) {
	return uv + (texture(mtex, uv * freq + scroll * t).rg - 0.5) * intensity;
}

vec3 pet_vertex(inout vec3 vtx, inout vec3 nrm, inout vec3 tan, inout vec3 bin, mat4 M, mat4 V, mat4 MV, float ang) {
	vec3 world = (M * vec4(vtx, 1.0)).xyz;
	if (face == 0) {
		vec3 c = (V * vec4(M[3].xyz, 1.0)).xyz;
		float w = length(M[0].xyz);
		vec3 hv = M[1].xyz;
		float h = length(hv);
		vec3 hvv = mat3(V) * hv;
		vec2 up2 = vec2(0.0, 1.0);
		if (length(hvv.xy) > 1e-4 * max(h, 1e-6)) up2 = normalize(hvv.xy);
		float ca = cos(ang);
		float sa = sin(ang);
		up2 = vec2(up2.x * ca - up2.y * sa, up2.x * sa + up2.y * ca);
		vec2 side2 = vec2(up2.y, -up2.x);
		vec3 off = vec3(side2 * vtx.x * w + up2 * vtx.y * h, 0.0);
		world = (inverse(V) * vec4(c + off, 1.0)).xyz;
		vtx = c + off;
		nrm = vec3(0.0, 0.0, 1.0);
		tan = vec3(side2, 0.0);
		bin = vec3(up2, 0.0);
	} else {
		vtx = (MV * vec4(vtx, 1.0)).xyz;
		nrm = normalize(mat3(MV) * nrm);
		tan = normalize(mat3(MV) * tan);
		bin = normalize(mat3(MV) * bin);
	}
	return world;
}

#ifdef PET_SOFT_FADE
// PoE "DepthDistance": length(scene point - camera) - length(pixel - camera), the distance along the view ray
// from this pixel to the opaque scene behind it (PoE units are cm; this returns metres). PoE discards the pixel
// when it is negative; the caller does that. `frag_view` is the (possibly ZBias-moved) view-space position.
float pet_depth_distance(vec2 screen_uv, vec3 frag_view, mat4 inv_proj) {
	float d = texture(depth_tex, screen_uv).r;
	vec4 vp = inv_proj * vec4(screen_uv * 2.0 - 1.0, d, 1.0);
	vp.xyz /= vp.w;
	return length(vp.xyz) - length(frag_view);
}

// Soft particle contact: fade where the sprite is within `dist` metres of the scene depth.
float soft_fade(vec2 screen_uv, vec3 frag_view, mat4 inv_proj, float dist) {
	float d = texture(depth_tex, screen_uv).r;
	vec4 ndc = vec4(screen_uv * 2.0 - 1.0, d, 1.0);
	vec4 vp = inv_proj * ndc;
	vp.xyz /= vp.w;
	return clamp((frag_view.z - vp.z) / dist, 0.0, 1.0);
}
#endif

// PoE "RemapHueHelper" (RemapHueInput / HueShift nodes): angle = hue / 180 x 3.1425 (PoE's pi), Rodrigues turn
// about the grey axis k = 0.57735 x (1, 1, 1), + (2 x brightness - 1), then lerp(Rec.601 luma, c, 2 x saturation).
vec3 pet_remap_hue(float hue_deg, float sat, float bright, vec3 c) {
	float ang = hue_deg / 180.0 * 3.1425;
	vec3 k = vec3(0.57735);
	float ca = cos(ang);
	vec3 h = c * ca + cross(k, c) * sin(ang) + k * dot(k, c) * (1.0 - ca);
	vec3 b = h + (2.0 * bright - 1.0);
	return mix(vec3(dot(b, vec3(0.299, 0.587, 0.114))), b, 2.0 * sat);
}

// PoE RGBMult_Albedo_HDR with its "02. Saturation" parameter: RemapHueInput(tint x albedo x FinalIntensity,
// hue 1, saturation FitRange(clamp(Saturation, -1, 1); 0..1 -> 0.5..1), brightness 0.5).
vec3 pet_rgbmult_sat(vec3 albedo, vec3 tint_srgb, float final_intensity, float saturation) {
	vec3 c = pet_srgb_to_lin(tint_srgb) * albedo * final_intensity;
	return pet_remap_hue(1.0, fit_range(clamp(saturation, -1.0, 1.0), 0.0, 1.0, 0.5, 1.0), 0.5, c);
}

// PoE MuddleTex_ByAlpha with its "03. Alpha Power Curve" parameter (pet_muddle_by_alpha is power 1):
// uv + (flow.SampleLod(uv x freq + scroll x t, 0).xy - 0.5) x FitRange(sat(FitRange(pow(sat(a), power); 0..1)); 0..1 -> v0..v1).
vec2 pet_muddle_by_alpha_pw(sampler2D flow, vec2 uv, float freq, vec2 scroll, float t, float a, float v0, float v1, float power) {
	float p = clamp(fit_range(pet_pow(clamp(a, 0.0, 1.0), power), 0.0, 1.0, 0.0, 1.0), 0.0, 1.0);
	float k = fit_range(p, 0.0, 1.0, v0, v1);
	return uv + (textureLod(flow, uv * freq + scroll * t, 0.0).xy - 0.5) * k * vec2(1.0);
}

// PoE "NormalTexToTbn": xy = (2 x (x, y) - 1) x scale, z = sqrt(max(1 - dot(xy, xy), 0)).
vec3 pet_tex_to_tbn(float x, float y, float scale) {
	vec2 xy = (2.0 * vec2(x, y) - 1.0) * scale;
	return vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0)));
}

// PoE "CombineTbnNormals": xy = n1.xy x s1 + n2.xy x s2, z rebuilt as in NormalTexToTbn.
vec3 pet_combine_tbn(vec3 n1, vec3 n2, float s1, float s2) {
	vec2 xy = n1.xy * s1 + n2.xy * s2;
	return vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0)));
}

// Tangent-space normal -> Godot NORMAL_MAP (use NORMAL_MAP_DEPTH 1). Godot rebuilds z from xy the same way.
// INFERRED: PoE tangent-space xy = Godot NORMAL_MAP xy (no G flip), as in the earlier ports.
vec3 pet_tbn_to_normal_map(vec3 n) {
	return vec3(n.xy * 0.5 + 0.5, n.z);
}
