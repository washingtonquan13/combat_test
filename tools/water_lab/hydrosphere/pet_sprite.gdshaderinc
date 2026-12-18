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

#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "res://tools/poe_lib/lab_graphs/hydrosphere_graphs.gdshaderinc"

varying vec3 v_world;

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

#endif

// Tangent-space normal -> Godot NORMAL_MAP (use NORMAL_MAP_DEPTH 1). Godot rebuilds z from xy the same way.
// INFERRED: PoE tangent-space xy = Godot NORMAL_MAP xy (no G flip), as in the earlier ports.
vec3 pet_tbn_to_normal_map(vec3 n) {
	return vec3(n.xy * 0.5 + 0.5, n.z);
}
