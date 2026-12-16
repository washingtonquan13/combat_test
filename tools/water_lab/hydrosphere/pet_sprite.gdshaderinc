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

float fit_range(float v, float a, float b, float c, float d) {
	return (v - a) * (d - c) / (b - a) + c;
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
// Soft particle contact: fade where the sprite is within `dist` metres of the scene depth.
float soft_fade(vec2 screen_uv, vec3 frag_view, mat4 inv_proj, float dist) {
	float d = texture(depth_tex, screen_uv).r;
	vec4 ndc = vec4(screen_uv * 2.0 - 1.0, d, 1.0);
	vec4 vp = inv_proj * ndc;
	vp.xyz /= vp.w;
	return clamp((frag_view.z - vp.z) / dist, 0.0, 1.0);
}
#endif
