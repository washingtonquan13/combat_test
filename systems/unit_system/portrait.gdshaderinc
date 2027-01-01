// A face is never drawn from nearer than portrait_head.w (portrait_lens.gd): closer than that, the head is flattened along the line
// from the camera to its middle by just enough to look as it does from there. Only the place on screen changes: depth, normals,
// shadows and light keep the true head. Every shader worn on or near a head ends its vertex() with this, or the parts come apart.
// Slot 8, which no other shader on a body uses: instance uniforms share slots across a mesh's materials (docs/systems/unit.md, row 40).
instance uniform vec4 portrait_head : instance_index(8) = vec4(0.0); // the middle of the head in the world; w: metres, 0 for off
const float PORTRAIT_MOST = 0.7; // never flatter than this
const float PORTRAIT_WHOLE = 0.16; // metres from the middle: the whole effect
const float PORTRAIT_GONE = 0.32; // and none, down the neck

// `at` is in view space.
vec4 portrait_clip(vec3 at, mat4 projection, mat4 view, mat4 inv_view, mat4 main_inv_view) {
	vec4 clip = projection * vec4(at, 1.0);
	// A shadow is drawn from the lamp, and keeps the true shape.
	if (portrait_head.w <= 0.0 || distance(inv_view[3].xyz, main_inv_view[3].xyz) + distance(inv_view[2].xyz, main_inv_view[2].xyz) > 0.0001) {
		return clip;
	}
	vec3 head = (view * vec4(portrait_head.xyz, 1.0)).xyz;
	float away = length(head);
	float flatter = clamp(1.0 - away / portrait_head.w, 0.0, PORTRAIT_MOST) * (1.0 - smoothstep(PORTRAIT_WHOLE, PORTRAIT_GONE, distance(at, head)));
	vec3 line = head / max(away, 0.001);
	vec4 moved = projection * vec4(at - line * dot(at - head, line) * flatter, 1.0);
	if (moved.w <= 0.001 || clip.w <= 0.001) {
		return clip;
	}
	moved.z = clip.z / clip.w * moved.w;
	return moved;
}
