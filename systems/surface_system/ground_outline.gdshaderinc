// The outline of the ground surface a VFX layer lies on (GroundOutline
// feeds it from the surface's DecalSurface distance field), so the
// layer stops where the laid surface stops: at walls, ledges and slopes
// the surface didn't reach, not at the spell's circle. ground_clip 0
// (the default, or no surface found) leaves the layer whole.
uniform sampler2D ground_sdf : filter_linear, repeat_disable;
uniform vec2 ground_sdf_origin = vec2(0.0);
uniform vec2 ground_sdf_size = vec2(1.0);
uniform float ground_clip = 0.0;

// 1 inside the surface, 0 from 0.35 m outside it: a ring riding the
// edge stays whole, and 0.35 m runs out inside any wall a unit is
// stopped by, so nothing shows past one.
float ground_outline(vec2 world_xz) {
	if (ground_clip < 0.5) {
		return 1.0;
	}
	vec2 uv = (world_xz - ground_sdf_origin) / ground_sdf_size;
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		return 0.0;
	}
	return smoothstep(-0.35, 0.0, texture(ground_sdf, uv).r);
}
